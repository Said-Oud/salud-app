import Foundation

/// Limpieza de la entrada antes de calcular: Salud puede traer valores imposibles (sensores mal puestos,
/// datos de otras apps, unidades equivocadas) y un NaN que llegue a `Int(...)` cierra la app.
extension Double {
    /// El valor si es finito y está dentro del rango fisiológico; si no, nil.
    func within(_ range: ClosedRange<Double>) -> Double? {
        isFinite && range.contains(self) ? self : nil
    }
}

extension SleepSummary {
    /// La noche si tiene sentido (fin después del inicio, menos de 20 h); los tiempos se recortan a ≥ 0.
    func sanitized() -> SleepSummary? {
        let length = end.timeIntervalSince(start)
        guard length > 0, length < 20 * 3600 else { return nil }
        func clean(_ v: TimeInterval) -> TimeInterval { v.isFinite ? min(max(v, 0), length) : 0 }
        var s = self
        s.inBed = clean(inBed) > 0 ? clean(inBed) : length
        s.asleep = clean(asleep)
        s.deep = clean(deep)
        s.rem = clean(rem)
        s.core = clean(core)
        s.awake = clean(awake)
        guard s.asleep > 0 else { return nil }
        s.stages = stages?.filter { $0.end > $0.start }
        return s
    }
}

extension DayInput {
    /// Copia sin valores imposibles. Los rangos son amplios: solo quitan lo que no puede ser de una persona.
    public func sanitized() -> DayInput {
        var d = self
        d.hrv = hrv?.within(3...300)
        d.rmssd = rmssd?.within(3...300)
        d.restingHR = restingHR?.within(25...130)
        d.respiratoryRate = respiratoryRate?.within(4...40)
        d.spo2 = spo2?.within(50...100)
        d.wristTemp = wristTemp?.within(25...42)
        d.vo2max = vo2max?.within(10...95)
        d.steps = steps?.within(0...150_000)
        d.activeEnergy = activeEnergy?.within(0...15_000)
        d.naps = naps.within(0...(6 * 3600)) ?? 0
        d.sleep = sleep?.sanitized()
        d.heartRate = heartRate.filter { $0.value.isFinite && (25...240).contains($0.value) }.sorted { $0.date < $1.date }
        d.hrvSamples = hrvSamples.filter { $0.value.isFinite && (3...300).contains($0.value) }.sorted { $0.date < $1.date }
        d.stepsByHour = stepsByHour.filter { $0.value.isFinite && $0.value >= 0 }
        d.stepsByQuarter = stepsByQuarter.filter { $0.value.isFinite && $0.value >= 0 }
        d.energyByQuarter = energyByQuarter.filter { $0.value.isFinite && $0.value >= 0 }
        d.workouts = workouts.filter { $0.end > $0.start }
        d.workoutInfos = workoutInfos.filter { $0.end > $0.start }
        d.extras = extras.filter { $0.value.isFinite }
        return d
    }
}

extension DayInput {
    /// Es de madrugada y todavía no hay sueño de esta noche.
    func isAwaitingSleep(now: Date, calendar: Calendar = .current) -> Bool {
        let start = calendar.startOfDay(for: date)
        return sleep == nil && now >= start && now < start.addingTimeInterval(5 * 3600)
    }

    /// Sin las constantes nocturnas: lo medido despierto después de medianoche no es de la noche.
    func withoutNight() -> DayInput {
        var d = self
        d.hrv = nil
        d.restingHR = nil
        d.rmssd = nil
        d.respiratoryRate = nil
        d.spo2 = nil
        d.wristTemp = nil
        return d
    }
}

extension Array where Element == DayInput {
    /// Limpia cada día, ordena y deja uno por fecha (el último que llegó gana).
    public func prepared(calendar: Calendar = .current) -> [DayInput] {
        var byDay: [Date: DayInput] = [:]
        for input in self { byDay[calendar.startOfDay(for: input.date)] = input.sanitized() }
        return byDay.values.sorted { $0.date < $1.date }
    }
}

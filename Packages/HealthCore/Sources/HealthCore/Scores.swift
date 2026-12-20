import Foundation

/// Línea base personal: media y desviación de los últimos días.
public struct Baseline: Equatable, Sendable {
    public var mean: Double
    public var sd: Double
    public var count: Int

    /// Robusta: descarta valores a más de 3 desviaciones (estimadas con la MAD) de la mediana antes de
    /// calcular media y desviación, para que una noche rara (reloj flojo, fiebre) no mueva la referencia.
    /// `sdFloor` evita que una racha muy estable dispare los z-scores.
    public static func from(_ values: [Double], minCount: Int = 5, sdFloor: Double) -> Baseline? {
        guard values.count >= minCount else { return nil }
        let med = median(values)
        let mad = median(values.map { abs($0 - med) }) * 1.4826
        let kept = mad > 0 ? values.filter { abs($0 - med) <= 3 * mad } : values
        let used = kept.count >= minCount ? kept : values
        let mean = used.reduce(0, +) / Double(used.count)
        let variance = used.map { ($0 - mean) * ($0 - mean) }.reduce(0, +) / Double(max(used.count - 1, 1))
        return Baseline(mean: mean, sd: max(variance.squareRoot(), sdFloor), count: used.count)
    }

    public func z(_ value: Double) -> Double { (value - mean) / sd }
}

func clamp(_ x: Double, _ lo: Double, _ hi: Double) -> Double { min(max(x, lo), hi) }

func median(_ values: [Double]) -> Double {
    guard !values.isEmpty else { return 0 }
    let s = values.sorted()
    return s.count % 2 == 1 ? s[s.count / 2] : (s[s.count / 2 - 1] + s[s.count / 2]) / 2
}

func percentile(_ values: [Double], _ p: Double) -> Double? {
    guard !values.isEmpty else { return nil }
    let s = values.sorted()
    return s[min(s.count - 1, max(0, Int((Double(s.count - 1) * p).rounded())))]
}

func mean(_ values: [Double]) -> Double? {
    values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
}

// MARK: - Recuperación

public enum Recovery {
    public struct Extras: Sendable {
        public var respiratoryRate: Double?
        public var respiratoryHistory: [Double] = []
        public var wristTempDelta: Double?
        public var spo2: Double?
        public init(respiratoryRate: Double? = nil, respiratoryHistory: [Double] = [], wristTempDelta: Double? = nil, spo2: Double? = nil) {
            self.respiratoryRate = respiratoryRate
            self.respiratoryHistory = respiratoryHistory
            self.wristTempDelta = wristTempDelta
            self.spo2 = spo2
        }
    }

    /// 0–100. HRV nocturna (55 %), FC en reposo nocturna (30 %) y sueño (15 %) frente a tu línea base de 60 días.
    /// Como en Whoop, respiración, temperatura y oxígeno solo restan cuando se salen de lo normal.
    /// En un día igual a tu media sale ~60.
    public static func score(hrv: Double?, restingHR: Double?, sleepScore: Int?,
                             hrvHistory: [Double], restingHRHistory: [Double], extras: Extras = Extras()) -> Int? {
        guard let hrv, hrv > 0,
              let hrvBase = Baseline.from(hrvHistory.filter { $0 > 0 }.map(log), sdFloor: 0.08) else { return nil }

        var parts: [(z: Double, w: Double)] = [(hrvBase.z(log(hrv)), 0.55)]
        if let restingHR, let base = Baseline.from(restingHRHistory, sdFloor: 2) {
            parts.append((-base.z(restingHR), 0.30))
        }
        if let sleepScore {
            parts.append(((Double(sleepScore) - 75) / 15, 0.15))
        }
        let totalWeight = parts.map(\.w).reduce(0, +)
        var composite = parts.map { $0.z * $0.w }.reduce(0, +) / totalWeight

        if let rr = extras.respiratoryRate, let base = Baseline.from(extras.respiratoryHistory, sdFloor: 0.4) {
            let z = base.z(rr)
            if z > 1.5 { composite -= (z - 1.5) * 0.35 }
        }
        if let t = extras.wristTempDelta, t > 0.4 { composite -= (t - 0.4) * 1.2 }
        if let o = extras.spo2, o < 94 { composite -= (94 - o) * 0.15 }

        let score = 100 / (1 + exp(-(1.25 * clamp(composite, -3, 3) + 0.4)))
        return Int(clamp(score.rounded(), 1, 99))
    }

    /// Señales que, juntas, suelen preceder a un resfriado o a una sobrecarga.
    public static func illnessSignals(hrv: Double?, restingHR: Double?, hrvHistory: [Double], restingHRHistory: [Double],
                                      extras: Extras) -> [String] {
        var s: [String] = []
        if let restingHR, let b = Baseline.from(restingHRHistory, sdFloor: 2), b.z(restingHR) > 1.5 {
            s.append("FC en reposo alta (+\(Int((restingHR - b.mean).rounded())) lpm)")
        }
        if let hrv, hrv > 0, let b = Baseline.from(hrvHistory.filter { $0 > 0 }.map(log), sdFloor: 0.08), b.z(log(hrv)) < -1.5 {
            s.append("HRV baja (\(Int(hrv)) ms frente a \(Int(exp(b.mean))))")
        }
        if let rr = extras.respiratoryRate, let b = Baseline.from(extras.respiratoryHistory, sdFloor: 0.4), b.z(rr) > 1.5 {
            s.append(String(format: "Respiración alta (%.1f rpm)", rr))
        }
        if let t = extras.wristTempDelta, t > 0.5 {
            s.append(String(format: "Temperatura +%.1f °C", t))
        }
        if let o = extras.spo2, o < 94 {
            s.append("Oxígeno bajo (\(Int(o)) %)")
        }
        return s.count >= 2 ? s : []
    }
}

// MARK: - Sueño

public enum SleepScore {
    /// 0–100: rendimiento frente al sueño necesario (50 %), eficiencia (20 %), fases profunda+REM (20 %)
    /// y regularidad de la hora de dormir (10 %).
    public static func score(_ sleep: SleepSummary, needHours: Double, previousBedtimes: [Date]) -> Int {
        let duration = clamp(sleep.asleep / (needHours * 3600), 0, 1)

        let inBed = max(sleep.inBed, sleep.asleep + sleep.awake, 1)
        let efficiency = clamp((sleep.asleep / inBed - 0.75) / 0.20, 0, 1)

        let stages: Double
        if sleep.hasStages, sleep.asleep > 0 {
            stages = clamp(((sleep.deep + sleep.rem) / sleep.asleep) / 0.40, 0, 1)
        } else {
            stages = 0.7
        }

        let consistency: Double
        if previousBedtimes.count >= 3 {
            let minutes = previousBedtimes.map(minutesAfter6pm)
            let avg = minutes.reduce(0, +) / Double(minutes.count)
            consistency = clamp(1 - abs(minutesAfter6pm(sleep.start) - avg) / 120, 0, 1)
        } else {
            consistency = 0.8
        }

        let total = 0.5 * duration + 0.2 * efficiency + 0.2 * stages + 0.1 * consistency
        return Int((total * 100).rounded())
    }

    /// Sueño que necesitas esta noche, al estilo Whoop: base + esfuerzo de hoy + deuda de las últimas noches − siestas.
    /// `recentNights` son (dormido, necesidad) de las 3 últimas noches, de más reciente a más antigua.
    public static func need(baseHours: Double, strain: Double?, recentNights: [(asleep: TimeInterval, need: TimeInterval)],
                            naps: TimeInterval) -> SleepNeed {
        let base = baseHours * 3600
        // Hasta 45 min más con un esfuerzo de 21; nada por debajo de 8.
        let strainExtra = max(0, ((strain ?? 0) - 8) / 13) * 0.75 * 3600
        // La deuda pesa más cuanto más reciente; se recupera poco a poco y nunca suma más de 1,5 h.
        // `need` de cada noche debe ser base + esfuerzo (sin su propia deuda), para que no se acumule sobre sí misma.
        let weights = [0.5, 0.3, 0.2]
        let debt = zip(recentNights, weights).map { night, w in max(0, night.need - night.asleep) * w }.reduce(0, +)
        return SleepNeed(base: base, strain: strainExtra, debt: min(debt, 1.5 * 3600), naps: naps)
    }

    /// Hora para acostarse: hora habitual de despertar menos lo que necesitas (contando ~8 % despierto en la cama).
    public static func bedtime(need: SleepNeed, recentWakeTimes: [Date], tonight: Date) -> Date? {
        guard recentWakeTimes.count >= 3 else { return nil }
        let cal = Calendar.current
        let wakeMinutes = recentWakeTimes.map { Double(cal.component(.hour, from: $0) * 60 + cal.component(.minute, from: $0)) }
        let wake = median(wakeMinutes)
        guard let tomorrow = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: tonight)) else { return nil }
        let wakeDate = tomorrow.addingTimeInterval(wake * 60)
        let rounded = (wakeDate.addingTimeInterval(-need.total / 0.92).timeIntervalSinceReferenceDate / 900).rounded() * 900
        return Date(timeIntervalSinceReferenceDate: rounded)
    }

    /// Minutos desde las 18:00, para comparar horas de acostarse que cruzan la medianoche.
    static func minutesAfter6pm(_ date: Date) -> Double {
        let c = Calendar.current.dateComponents([.hour, .minute], from: date)
        let minutes = Double((c.hour ?? 0) * 60 + (c.minute ?? 0))
        return (minutes - 18 * 60 + 24 * 60).truncatingRemainder(dividingBy: 24 * 60)
    }
}

// MARK: - Esfuerzo

public enum Strain {
    /// Zonas por FC de reserva (Karvonen): 50-60, 60-70, 70-80, 80-90 y 90-100 %.
    public static func zone(_ hr: Double, restingHR: Double, maxHR: Double) -> Int {
        let reserve = max(maxHR - restingHR, 20)
        let f = (hr - restingHR) / reserve
        switch f {
        case ..<0.5: return 0
        case ..<0.6: return 1
        case ..<0.7: return 2
        case ..<0.8: return 3
        case ..<0.9: return 4
        default: return 5
        }
    }

    /// TRIMP de Edwards (minutos en cada zona ponderados de 1 a 5) y minutos por zona.
    public static func trimp(heartRate: [Sample], restingHR: Double, maxHR: Double) -> (trimp: Double, zones: [Double]) {
        let samples = heartRate.sorted { $0.date < $1.date }
        var trimp = 0.0
        var zones = [Double](repeating: 0, count: 5)
        for (i, sample) in samples.enumerated() {
            let next = i + 1 < samples.count ? samples[i + 1].date : sample.date.addingTimeInterval(60)
            let minutes = min(next.timeIntervalSince(sample.date), 600) / 60
            let z = zone(sample.value, restingHR: restingHR, maxHR: maxHR)
            if z > 0 {
                trimp += minutes * Double(z)
                zones[z - 1] += minutes
            }
        }
        return (trimp, zones)
    }

    /// 0–21, curva logarítmica: cuesta cada vez más subir.
    public static func fromTrimp(_ trimp: Double) -> Double {
        ((21 * (1 - exp(-trimp / 220))) * 10).rounded() / 10
    }

    public static func score(heartRate: [Sample], profile: Profile, restingHR: Double? = nil) -> Double? {
        guard heartRate.count >= 2 else { return nil }
        return fromTrimp(trimp(heartRate: heartRate, restingHR: restingHR ?? 60, maxHR: profile.maxHR).trimp)
    }
}

// MARK: - Estrés

public enum Stress {
    static let quarter: TimeInterval = 900

    /// Estrés 0–100 de un tramo en reposo: FC por encima de tu FC en reposo y HRV por debajo de tu línea base.
    static func value(meanHR: Double, hrv: Double?, restingHR: Double, hrvBase: Baseline?) -> Int {
        // Despierto y sentado, el pulso normal ya está ~10 % sobre el de reposo nocturno: eso no cuenta.
        // Estrés máximo al llegar a +60 % (p. ej. 58 → 93 lpm sin moverte).
        let hrPart = clamp((meanHR - restingHR * 1.1) / (0.5 * restingHR), 0, 1)
        var raw = hrPart
        if let hrv, hrv > 0, let hrvBase {
            let z = hrvBase.z(log(hrv))
            raw = 0.5 * hrPart + 0.5 * clamp(0.5 - z / 3, 0, 1)
        }
        return Int((raw * 100).rounded())
    }

    /// Estrés cada 15 minutos. Se saltan los tramos con entrenamiento o con más de 120 pasos (movimiento ≠ estrés)
    /// y las horas de sueño.
    public static func timeline(day: Date, heartRate: [Sample], hrvSamples: [Sample], stepsByQuarter: [Int: Double],
                                workouts: [Interval], sleep: Interval?, restingHR: Double?, hrvHistory: [Double]) -> [TimePoint] {
        guard let restingHR, restingHR > 0 else { return [] }
        let start = Calendar.current.startOfDay(for: day)
        let hrvBase = Baseline.from(hrvHistory.filter { $0 > 0 }.map(log), sdFloor: 0.08)
        let hrByQuarter = Sample.byQuarter(heartRate, dayStart: start)

        var result: [TimePoint] = []
        for q in 0..<96 {
            if (stepsByQuarter[q] ?? 0) > 120 { continue }
            let from = start.addingTimeInterval(Double(q) * quarter)
            let to = from.addingTimeInterval(quarter)
            if workouts.contains(where: { $0.start < to && $0.end > from }) { continue }
            if let sleep, sleep.start < to, sleep.end > from { continue }
            guard let m = mean((hrByQuarter[q] ?? []).map(\.value)) else { continue }
            // HRV del tramo o de la media hora alrededor (el reloj la mide pocas veces al día).
            let near = hrvSamples.filter { abs($0.date.timeIntervalSince(from.addingTimeInterval(quarter / 2))) < 1800 }.map(\.value)
            result.append(TimePoint(minute: q * 15, value: value(meanHR: m, hrv: mean(near), restingHR: restingHR, hrvBase: hrvBase)))
        }
        return result
    }

    /// Estrés ahora mismo con las lecturas de los últimos 15 minutos. nil si no hay pulso reciente o te estás moviendo.
    public static func now(recentHR: [Sample], recentHRV: [Sample], recentSteps: Double, restingHR: Double?,
                           hrvHistory: [Double], at date: Date = Date()) -> Int? {
        guard let restingHR, recentSteps <= 120 else { return nil }
        let hr = recentHR.filter { date.timeIntervalSince($0.date) <= quarter }.map(\.value)
        guard let m = mean(hr) else { return nil }
        let hrv = recentHRV.filter { date.timeIntervalSince($0.date) <= 3600 }.map(\.value)
        return value(meanHR: m, hrv: mean(hrv), restingHR: restingHR,
                     hrvBase: Baseline.from(hrvHistory.filter { $0 > 0 }.map(log), sdFloor: 0.08))
    }

    /// Media de los tramos de vigilia.
    public static func daily(_ points: [TimePoint]) -> Int? {
        guard let m = mean(points.map { Double($0.value) }) else { return nil }
        return Int(m.rounded())
    }

    /// Minutos en Relajado, Normal, Medio y Alto.
    public static func minutes(_ points: [TimePoint]) -> [Int] {
        var m = [0, 0, 0, 0]
        for p in points { m[level(p.value)] += 15 }
        return m
    }

    public static func level(_ value: Int) -> Int {
        switch value {
        case ..<26: return 0
        case ..<51: return 1
        case ..<76: return 2
        default: return 3
        }
    }

    public static func label(_ value: Int) -> String {
        ["Relajado", "Normal", "Medio", "Alto"][level(value)]
    }

    /// Compatibilidad: media por hora a partir de la línea de 15 minutos.
    public static func hourly(_ points: [TimePoint]) -> [HourStress] {
        let groups: [Int: [TimePoint]] = Dictionary(grouping: points) { $0.minute / 60 }
        var result: [HourStress] = []
        for (hour, group) in groups {
            let total: Int = group.reduce(0) { $0 + $1.value }
            let average: Double = Double(total) / Double(group.count)
            result.append(HourStress(hour: hour, value: Int(average.rounded())))
        }
        return result.sorted { $0.hour < $1.hour }
    }
}

// MARK: - Batería de energía

public enum Battery {
    /// Energía disponible cada 15 minutos desde que te despiertas.
    /// Empieza según la recuperación, la gastan el estrés y el esfuerzo, y la recargan los ratos de calma.
    public static func timeline(day: Date, wake: Date?, recovery: Int?, stress: [TimePoint], heartRate: [Sample],
                                restingHR: Double?, maxHR: Double, until end: Date) -> [TimePoint] {
        let start = Calendar.current.startOfDay(for: day)
        let wakeMinute = wake.map { max(0, Int($0.timeIntervalSince(start) / 60)) } ?? 7 * 60
        let lastMinute = min(24 * 60, Int(end.timeIntervalSince(start) / 60))
        guard lastMinute > wakeMinute else { return [] }

        let stressByQuarter = Dictionary(stress.map { ($0.minute / 15, $0.value) }, uniquingKeysWith: { a, _ in a })
        let rhr = restingHR ?? 60
        var level = 10 + 0.85 * Double(recovery ?? 60)
        var points = [TimePoint(minute: wakeMinute, value: Int(level.rounded()))]

        let hrByQuarter = Sample.byQuarter(heartRate, dayStart: start)
        var q = wakeMinute / 15
        while (q + 1) * 15 <= lastMinute {
            let hr = hrByQuarter[q] ?? []
            let effort = Strain.trimp(heartRate: hr, restingHR: rhr, maxHR: maxHR).trimp
            if effort > 0 {
                level -= effort * 0.08 + 0.3
            } else if let s = stressByQuarter[q] {
                switch s {
                case ..<26: level += 0.5                                  // calma: recarga
                case ..<51: level -= 0.2                                  // normal: gasto basal
                default: level -= 0.2 + Double(s - 50) / 50 * 0.9          // tensión: hasta −1,1 cada 15 min
                }
            } else {
                level -= 0.25 // despierto sin datos: gasto basal
            }
            level = clamp(level, 0, 100)
            q += 1
            points.append(TimePoint(minute: q * 15, value: Int(level.rounded())))
        }
        return points
    }

    public static func label(_ value: Int) -> String {
        switch value {
        case 75...: return "Llena"
        case 50..<75: return "Buena"
        case 25..<50: return "Baja"
        default: return "Agotada"
        }
    }
}

// MARK: - Cálculo de toda la serie

public enum ScoreEngine {
    /// Media de pulso cada 5 minutos del día, para dibujarla.
    static func fiveMinute(_ heartRate: [Sample], day: Date) -> [TimePoint] {
        var buckets: [Int: (Double, Int)] = [:]
        for s in heartRate {
            let minute = Int(s.date.timeIntervalSince(day) / 60)
            guard (0..<1440).contains(minute) else { continue }
            let b = minute / 5 * 5
            let current = buckets[b] ?? (0, 0)
            buckets[b] = (current.0 + s.value, current.1 + 1)
        }
        return buckets.keys.sorted().map { k in
            let v = buckets[k]!
            return TimePoint(minute: k, value: Int((v.0 / Double(v.1)).rounded()))
        }
    }

    /// Calcula los días en orden; cada día usa como línea base los 60 días anteriores.
    public static func compute(_ inputs: [DayInput], profile: Profile, now: Date = Date()) -> [DayScores] {
        let sorted = inputs.prepared()
        var results: [DayScores] = []
        let cal = Calendar.current

        for (i, input) in sorted.enumerated() {
            let history = sorted[max(0, i - 60)..<i]
            let hrvHistory = history.compactMap(\.hrv)
            let rhrHistory = history.compactMap(\.restingHR)
            let rrHistory = history.compactMap(\.respiratoryRate)
            let bedtimes = history.suffix(14).compactMap { $0.sleep?.start }
            let restingHR = input.restingHR ?? rhrHistory.last

            // Sueño necesario para la noche que acaba hoy: se decidió ayer (esfuerzo y siestas de ayer).
            let previous = results.last
            let recentNights: [(asleep: TimeInterval, need: TimeInterval)] = results.suffix(3).reversed().compactMap { d in
                guard let s = d.sleep, let n = d.sleepNeed else { return nil }
                return (asleep: s.asleep, need: n.base + n.strain)
            }
            let lastNight = SleepScore.need(baseHours: profile.sleepNeedHours, strain: previous?.strain,
                                            recentNights: recentNights, naps: i > 0 ? sorted[i - 1].naps : 0)
            let sleepScore = input.sleep.map {
                SleepScore.score($0, needHours: lastNight.total / 3600, previousBedtimes: bedtimes)
            }
            let performance = input.sleep.map { Int(clamp($0.asleep / lastNight.total, 0, 1.2) * 100) }

            let tempDelta: Double? = input.wristTemp.flatMap { t in
                Baseline.from(history.compactMap(\.wristTemp), minCount: 5, sdFloor: 0.1).map { t - $0.mean }
            }
            let extras = Recovery.Extras(respiratoryRate: input.respiratoryRate, respiratoryHistory: rrHistory,
                                         wristTempDelta: tempDelta, spo2: input.spo2)

            let workoutIntervals = input.workoutInfos.isEmpty ? input.workouts : input.workoutInfos.map(\.interval)
            let steps = input.stepsByQuarter.isEmpty
                ? Dictionary(uniqueKeysWithValues: input.stepsByHour.flatMap { h, v in (0..<4).map { (h * 4 + $0, v / 4) } })
                : input.stepsByQuarter
            let sleepInterval = input.sleep.map { Interval(start: $0.start, end: $0.end) }
            let stress = Stress.timeline(day: input.date, heartRate: input.heartRate, hrvSamples: input.hrvSamples,
                                         stepsByQuarter: steps, workouts: workoutIntervals, sleep: sleepInterval,
                                         restingHR: restingHR, hrvHistory: hrvHistory)

            let effort = input.heartRate.count >= 2
                ? Strain.trimp(heartRate: input.heartRate, restingHR: restingHR ?? 60, maxHR: profile.maxHR) : nil
            let strain = effort.map { Strain.fromTrimp($0.trimp) }
            let workouts = input.workoutInfos.map { w -> WorkoutInfo in
                var w = w
                let hr = input.heartRate.filter { $0.date >= w.start && $0.date <= w.end }
                if hr.count >= 2 {
                    w.strain = Strain.fromTrimp(Strain.trimp(heartRate: hr, restingHR: restingHR ?? 60, maxHR: profile.maxHR).trimp)
                    w.avgHR = w.avgHR ?? mean(hr.map(\.value))
                }
                return w
            }

            let recovery = Recovery.score(hrv: input.hrv, restingHR: input.restingHR, sleepScore: sleepScore,
                                          hrvHistory: hrvHistory, restingHRHistory: rhrHistory, extras: extras)
            let dayEnd = cal.date(byAdding: .day, value: 1, to: input.date) ?? input.date
            let battery = input.heartRate.isEmpty ? nil : Battery.timeline(
                day: input.date, wake: input.sleep?.end, recovery: recovery, stress: stress,
                heartRate: input.heartRate, restingHR: restingHR, maxHR: profile.maxHR, until: min(now, dayEnd))

            // Necesidad para esta noche (la que se muestra hoy).
            var tonightNights = Array(recentNights.prefix(2))
            if let s = input.sleep { tonightNights.insert((asleep: s.asleep, need: lastNight.base + lastNight.strain), at: 0) }
            let tonight = SleepScore.need(baseHours: profile.sleepNeedHours, strain: strain,
                                          recentNights: tonightNights, naps: input.naps)
            let wakeTimes = (history.suffix(7).compactMap { $0.sleep?.end } + [input.sleep?.end].compactMap { $0 })
            let strains = (results.suffix(27).compactMap(\.strain) + [strain].compactMap { $0 })

            var day = DayScores(
                date: input.date,
                hrv: input.hrv,
                restingHR: input.restingHR,
                sleep: input.sleep,
                sleepScore: sleepScore,
                recovery: recovery,
                strain: strain,
                stress: Stress.daily(stress),
                stressByHour: Stress.hourly(stress),
                hrvBaseline: Baseline.from(hrvHistory.filter { $0 > 0 }.map(log), sdFloor: 0.08).map { exp($0.mean) },
                restingHRBaseline: Baseline.from(rhrHistory, sdFloor: 2)?.mean
            )
            day.rmssd = input.rmssd
            day.respiratoryRate = input.respiratoryRate
            day.respiratoryRateBaseline = Baseline.from(rrHistory, sdFloor: 0.4)?.mean
            day.spo2 = input.spo2
            day.wristTempDelta = tempDelta
            day.sleepNeed = lastNight
            day.sleepPerformance = performance
            day.recommendedBedtime = SleepScore.bedtime(need: tonight, recentWakeTimes: wakeTimes, tonight: input.date)
            day.stressTimeline = stress
            day.stressMinutes = Stress.minutes(stress)
            day.battery = battery
            day.zoneMinutes = effort?.zones
            day.workouts = workouts
            day.load = strains.count >= 7
                ? TrainingLoad(acute: strains.suffix(7).reduce(0, +) / Double(min(7, strains.count)),
                               chronic: strains.reduce(0, +) / Double(strains.count))
                : nil
            day.illnessSignals = Recovery.illnessSignals(hrv: input.hrv, restingHR: input.restingHR, hrvHistory: hrvHistory,
                                                         restingHRHistory: rhrHistory, extras: extras)
            day.tonightNeed = tonight
            day.vo2max = input.vo2max ?? previous?.vo2max
            day.steps = input.steps ?? (steps.isEmpty ? nil : steps.values.reduce(0, +))
            day.activeEnergy = input.activeEnergy
            day.extras = input.extras.isEmpty ? nil : input.extras
            day.strengthMinutes = workouts.filter { $0.name == "Fuerza" }
                .map { $0.end.timeIntervalSince($0.start) / 60 }.reduce(0, +)
            day.sleepConsistency = SleepConsistency.score(results.suffix(3).compactMap(\.sleep) + [input.sleep].compactMap { $0 })
            if i >= sorted.count - 2 { day.heartRate5m = fiveMinute(input.heartRate, day: input.date) }
            results.append(day)
        }
        if !results.isEmpty {
            results[results.count - 1].healthspan = Longevity.healthspan(age: profile.age, sex: profile.sex, days: results)
        }
        return results
    }
}

extension Sample {
    /// Reparte las muestras de un día en cuartos de hora (0–95) en una sola pasada.
    static func byQuarter(_ samples: [Sample], dayStart: Date) -> [Int: [Sample]] {
        var out: [Int: [Sample]] = [:]
        for s in samples {
            let offset = s.date.timeIntervalSince(dayStart)
            guard offset >= 0, offset < 86_400 else { continue }
            out[Int(offset / 900), default: []].append(s)
        }
        for k in out.keys { out[k]?.sort { $0.date < $1.date } }
        return out
    }
}

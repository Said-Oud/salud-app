import Foundation
import HealthKit
import HealthCore
import os

let healthLog = Logger(subsystem: "es.saiid.pulso", category: "health")

/// Lee de Salud y prepara los datos de cada día para HealthCore.
final class HealthKitService {
    let store = HKHealthStore()
    private let calendar = Calendar.current
    /// Tipos con datos del Apple Watch ya vistos: al releer solo los últimos días se sigue la misma fuente.
    private let watchTypes = OSAllocatedUnfairLock(initialState: Set<String>())

    static var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    var readTypes: Set<HKObjectType> { Self.baseTypes.union(HealthExtra.allCases.map(\.objectType)) }

    private static let baseTypes: Set<HKObjectType> = [
        HKQuantityType(.heartRateVariabilitySDNN),
        HKQuantityType(.restingHeartRate),
        HKQuantityType(.heartRate),
        HKQuantityType(.stepCount),
        HKQuantityType(.respiratoryRate),
        HKQuantityType(.oxygenSaturation),
        HKQuantityType(.appleSleepingWristTemperature),
        HKQuantityType(.activeEnergyBurned),
        HKQuantityType(.vo2Max),
        HKCharacteristicType(.biologicalSex),
        HKCharacteristicType(.dateOfBirth),
        HKCategoryType(.sleepAnalysis),
        HKSeriesType.heartbeat(),
        HKObjectType.workoutType(),
    ]

    /// true si hay que dar permiso (algún tipo sin preguntar todavía).
    func needsAuthorization() async -> Bool {
        let status = try? await store.statusForAuthorizationRequest(toShare: [], read: readTypes)
        return status != .unnecessary
    }

    // MARK: Carga de días

    /// Edad y sexo de la ficha médica de Salud, si están puestos.
    func characteristics() -> (age: Int?, sex: Sex?) {
        var age: Int?
        if let birth = try? store.dateOfBirthComponents(), let date = calendar.date(from: birth) {
            age = calendar.dateComponents([.year], from: date, to: .now).year
        }
        var sex: Sex?
        switch (try? store.biologicalSex())?.biologicalSex {
        case .male: sex = .male
        case .female: sex = .female
        default: sex = nil
        }
        return (age, sex)
    }

    func loadInputs(days: Int = 90) async throws -> [DayInput] {
        let today = calendar.startOfDay(for: .now)
        guard let start = calendar.date(byAdding: .day, value: -days, to: today) else { return [] }
        let end = Date.now
        let bpm = HKUnit.count().unitDivided(by: .minute())
        let clock = ContinuousClock.now

        async let hrvQ = quantity(.heartRateVariabilitySDNN, unit: .secondUnit(with: .milli), from: start - 86400, to: end)
        async let rhrQ = quantity(.restingHeartRate, unit: bpm, from: start, to: end)
        async let rrQ = quantity(.respiratoryRate, unit: bpm, from: start - 86400, to: end)
        async let spo2Q = quantity(.oxygenSaturation, unit: .percent(), from: start - 86400, to: end)
        async let tempQ = quantity(.appleSleepingWristTemperature, unit: .degreeCelsius(), from: start - 86400, to: end)
        // FC como media cada 5 minutos: con el Watch puede haber cientos de miles de lecturas.
        async let hrQ = averages(.heartRate, unit: bpm, from: start - 86400, to: end)
        async let sleepQ = sleep(from: start - 86400, to: end)
        async let workoutQ = orEmpty([]) { try await self.workouts(from: start, to: end) }
        // Pasos y entrenos no se dan por vacíos si fallan (iPhone bloqueado…): sin ellos, moverse pasaría por estrés.
        async let stepsQ = orEmpty([:]) { try await self.quarterSums(.stepCount, unit: .count(), from: start, to: end) }
        async let quarterEnergyQ = orEmpty([:]) { try await self.quarterSums(.activeEnergyBurned, unit: .kilocalorie(), from: start, to: end) }
        async let dailyStepsQ = dailySums(.stepCount, unit: .count(), from: start, to: end)
        async let energyQ = dailySums(.activeEnergyBurned, unit: .kilocalorie(), from: start, to: end)
        async let extrasQ = loadExtras(from: start, to: end)
        async let vo2Q = quantity(.vo2Max, unit: HKUnit(from: "ml/kg*min"), from: start - 180 * 86400, to: end)

        let hrv = preferWatch(try await hrvQ, .heartRateVariabilitySDNN)
        let rhr = preferWatch(try await rhrQ, .restingHeartRate)
        let rr = preferWatch((try? await rrQ) ?? [], .respiratoryRate)
        let spo2 = preferWatch((try? await spo2Q) ?? [], .oxygenSaturation)
        let temp = (try? await tempQ) ?? []
        let hr = try await hrQ
        let sleepAll = try await sleepQ
        let workoutList = try await workoutQ
        let steps = try await stepsQ
        let quarterEnergy = try await quarterEnergyQ
        let dailySteps = (try? await dailyStepsQ) ?? [:]
        let energy = (try? await energyQ) ?? [:]
        let vo2 = (try? await vo2Q) ?? []
        let extras = await extrasQ
        healthLog.notice("Salud leída en \(String(describing: ContinuousClock.now - clock), privacy: .public): HRV \(hrv.count) FCr \(rhr.count) FC5m \(hr.count) sueño \(sleepAll.count) entrenos \(workoutList.count)")

        var inputs: [DayInput] = []
        var day = start
        while day <= today {
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            let night = sleepSummary(for: day, samples: sleepAll)
            // Ventana nocturna: el sueño registrado o, si no hay, la madrugada (00–09 h).
            let window = night.map { ($0.start, $0.end) } ?? (day, day.addingTimeInterval(9 * 3600))
            let inNight: (Q) -> Bool = { $0.startDate >= window.0 && $0.startDate <= window.1 }
            let dayHR = hr.filter { $0.startDate >= day && $0.startDate < next }
            let appleResting = mean(rhr.filter { $0.startDate >= day && $0.startDate < next }.map(\.value))
            let nightHR = hr.filter(inNight)
            // Sin sueño registrado, la madrugada puede ser rato despierto y daría un reposo demasiado alto:
            // manda el dato de Apple y, si falta, solo valen 3 h o más de pulso.
            let restingHR = night != nil
                ? overnightRestingHR(nightHR) ?? appleResting
                : appleResting ?? (nightHR.count >= 36 ? overnightRestingHR(nightHR) : nil)

            var input = DayInput(
                date: day,
                hrv: mean(hrv.filter(inNight).map(\.value)),
                restingHR: restingHR,
                sleep: night,
                heartRate: dayHR.map { Sample(date: $0.startDate, value: $0.value) },
                hrvSamples: hrv.filter { $0.startDate >= day && $0.startDate < next }.map { Sample(date: $0.startDate, value: $0.value) }
            )
            input.respiratoryRate = mean(rr.filter(inNight).map(\.value))
            input.spo2 = mean(spo2.filter(inNight).map { $0.value * 100 })
            input.wristTemp = temp.last { $0.startDate >= window.0 - 3600 && $0.startDate <= window.1 + 3600 }?.value
            input.stepsByQuarter = steps[day] ?? [:]
            input.energyByQuarter = quarterEnergy[day] ?? [:]
            input.workoutInfos = workoutList.filter { $0.end >= day && $0.start < next }
            input.naps = naps(on: day, samples: sleepAll)
            input.extras = extras[day] ?? [:]
            input.steps = dailySteps[day]
            input.activeEnergy = energy[day]
            input.vo2max = vo2.last { $0.startDate < next }?.value
            inputs.append(input)
            day = next
        }

        // RMSSD latido a latido solo de las últimas noches (cada serie es una consulta aparte).
        for i in inputs.indices.suffix(7) {
            if let s = inputs[i].sleep { inputs[i].rmssd = try? await nightlyRMSSD(from: s.start, to: s.end) }
        }
        healthLog.notice("Días preparados en \(String(describing: ContinuousClock.now - clock), privacy: .public)")
        return inputs
    }

    /// FC en reposo nocturna como en Athlytic: la media de 30 minutos más baja durante el sueño.
    private func overnightRestingHR(_ fiveMinute: [Q]) -> Double? {
        guard fiveMinute.count >= 12 else { return nil }
        let values = fiveMinute.map(\.value)
        var best = Double.infinity
        for i in 0...(values.count - 6) {
            best = min(best, values[i..<(i + 6)].reduce(0, +) / 6)
        }
        return best.isFinite ? best : nil
    }

    // MARK: Ahora mismo (estrés en directo)

    struct LiveReadings {
        var heartRate: [Sample]
        var hrv: [Sample]
        /// Pasos por cada 15 minutos, desde un cuarto de hora antes de la última lectura de pulso.
        var steps: Double
        /// Kcal activas por cada 15 minutos en ese mismo rato.
        var energy: Double
        /// Entrenos de las últimas horas, aunque el día aún no se haya recalculado.
        var workouts: [Interval]
    }

    func liveReadings() async throws -> LiveReadings {
        let end = Date.now
        let bpm = HKUnit.count().unitDivided(by: .minute())
        async let hrvQ = quantity(.heartRateVariabilitySDNN, unit: .secondUnit(with: .milli), from: end - 3 * 3600, to: end)
        async let workoutQ = orEmpty([]) { try await self.workouts(from: end - 3 * 3600, to: end) }
        let hr = try await quantity(.heartRate, unit: bpm, from: end - 3 * 3600, to: end).map { Sample(date: $0.startDate, value: $0.value) }
        let since = (hr.last?.date ?? end) - 900
        let steps = try await orEmpty(0) { try await self.sum(.stepCount, unit: .count(), from: since, to: end) }
        let energy = try await orEmpty(0) { try await self.sum(.activeEnergyBurned, unit: .kilocalorie(), from: since, to: end) }
        // Si la última lectura es de hace rato, la ventana dura más de 15 minutos: se pasa a "por 15 minutos".
        let share = 900 / max(900, end.timeIntervalSince(since))
        return LiveReadings(heartRate: hr,
                            hrv: ((try? await hrvQ) ?? []).map { Sample(date: $0.startDate, value: $0.value) },
                            steps: steps * share,
                            energy: energy * share,
                            workouts: try await workoutQ.map(\.interval))
    }

    // MARK: Consultas

    /// "No hay datos" no es un fallo. Cualquier otro error sí, y se propaga.
    private func orEmpty<T: Sendable>(_ empty: T, _ query: @Sendable () async throws -> T) async throws -> T {
        do { return try await query() } catch let error as HKError where error.code == .errorNoData { return empty }
    }

    struct Q {
        var startDate: Date
        var value: Double
        var isWatch: Bool
    }

    private func quantity(_ id: HKQuantityTypeIdentifier, unit: HKUnit, from: Date, to: Date) async throws -> [Q] {
        let predicate = HKQuery.predicateForSamples(withStart: from, end: to)
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.quantitySample(type: HKQuantityType(id), predicate: predicate)],
            sortDescriptors: [SortDescriptor(\.startDate)]
        )
        return try await descriptor.result(for: store).map {
            Q(startDate: $0.startDate, value: $0.quantity.doubleValue(for: unit), isWatch: Self.isWatch($0))
        }
    }

    private func sum(_ id: HKQuantityTypeIdentifier, unit: HKUnit, from: Date, to: Date) async throws -> Double {
        let predicate = HKQuery.predicateForSamples(withStart: from, end: to)
        let descriptor = HKStatisticsQueryDescriptor(predicate: .quantitySample(type: HKQuantityType(id), predicate: predicate),
                                                     options: .cumulativeSum)
        return try await descriptor.result(for: store)?.sumQuantity()?.doubleValue(for: unit) ?? 0
    }

    /// Media de cada intervalo de 5 minutos.
    private func averages(_ id: HKQuantityTypeIdentifier, unit: HKUnit, from: Date, to: Date) async throws -> [Q] {
        let predicate = HKQuery.predicateForSamples(withStart: from, end: to)
        let descriptor = HKStatisticsCollectionQueryDescriptor(
            predicate: .quantitySample(type: HKQuantityType(id), predicate: predicate),
            options: .discreteAverage,
            anchorDate: calendar.startOfDay(for: from),
            intervalComponents: DateComponents(minute: 5)
        )
        let collection = try await descriptor.result(for: store)
        var result: [Q] = []
        collection.enumerateStatistics(from: from, to: to) { stats, _ in
            if let avg = stats.averageQuantity()?.doubleValue(for: unit) {
                result.append(Q(startDate: stats.startDate, value: avg, isWatch: true))
            }
        }
        return result
    }

    /// Suma por cuarto de hora (pasos, kcal activas), agrupada por día.
    private func quarterSums(_ id: HKQuantityTypeIdentifier, unit: HKUnit, from: Date, to: Date) async throws -> [Date: [Int: Double]] {
        let predicate = HKQuery.predicateForSamples(withStart: from, end: to)
        let descriptor = HKStatisticsCollectionQueryDescriptor(
            predicate: .quantitySample(type: HKQuantityType(id), predicate: predicate),
            options: .cumulativeSum,
            anchorDate: calendar.startOfDay(for: from),
            intervalComponents: DateComponents(minute: 15)
        )
        let collection = try await descriptor.result(for: store)
        var result: [Date: [Int: Double]] = [:]
        collection.enumerateStatistics(from: from, to: to) { stats, _ in
            guard let sum = stats.sumQuantity()?.doubleValue(for: unit) else { return }
            let day = self.calendar.startOfDay(for: stats.startDate)
            let quarter = Int(stats.startDate.timeIntervalSince(day) / 900)
            result[day, default: [:]][quarter] = sum
        }
        return result
    }

    /// Suma de cada día completo.
    private func dailySums(_ id: HKQuantityTypeIdentifier, unit: HKUnit, from: Date, to: Date) async throws -> [Date: Double] {
        let predicate = HKQuery.predicateForSamples(withStart: from, end: to)
        let descriptor = HKStatisticsCollectionQueryDescriptor(
            predicate: .quantitySample(type: HKQuantityType(id), predicate: predicate),
            options: .cumulativeSum,
            anchorDate: calendar.startOfDay(for: from),
            intervalComponents: DateComponents(day: 1)
        )
        let collection = try await descriptor.result(for: store)
        var result: [Date: Double] = [:]
        collection.enumerateStatistics(from: from, to: to) { stats, _ in
            if let sum = stats.sumQuantity()?.doubleValue(for: unit) { result[self.calendar.startOfDay(for: stats.startDate)] = sum }
        }
        return result
    }

    private func sleep(from: Date, to: Date) async throws -> [HKCategorySample] {
        let predicate = HKQuery.predicateForSamples(withStart: from, end: to)
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.categorySample(type: HKCategoryType(.sleepAnalysis), predicate: predicate)],
            sortDescriptors: [SortDescriptor(\.startDate)]
        )
        return try await descriptor.result(for: store)
    }

    private func workouts(from: Date, to: Date) async throws -> [WorkoutInfo] {
        let predicate = HKQuery.predicateForSamples(withStart: from, end: to)
        let descriptor = HKSampleQueryDescriptor(predicates: [.workout(predicate)], sortDescriptors: [SortDescriptor(\.startDate)])
        return try await descriptor.result(for: store).map { w in
            let kcal = w.statistics(for: HKQuantityType(.activeEnergyBurned))?.sumQuantity()?.doubleValue(for: .kilocalorie())
            let avg = w.statistics(for: HKQuantityType(.heartRate))?.averageQuantity()?.doubleValue(for: .count().unitDivided(by: .minute()))
            return WorkoutInfo(start: w.startDate, end: w.endDate, name: w.workoutActivityType.nombre, kcal: kcal, avgHR: avg)
        }
    }

    /// RMSSD de las series latido a latido que el reloj guarda durante la noche.
    private func nightlyRMSSD(from: Date, to: Date) async throws -> Double? {
        let predicate = HKQuery.predicateForSamples(withStart: from, end: to)
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.sample(type: HKSeriesType.heartbeat(), predicate: predicate)],
            sortDescriptors: [SortDescriptor(\.startDate)]
        )
        let series = try await descriptor.result(for: store).compactMap { $0 as? HKHeartbeatSeriesSample }
        var values: [Double] = []
        for s in series.prefix(20) {
            if let v = try await rmssd(of: s) { values.append(v) }
        }
        return mean(values)
    }

    private func rmssd(of sample: HKHeartbeatSeriesSample) async throws -> Double? {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Double?, Error>) in
            var beats: [(t: Double, gap: Bool)] = []
            var finished = false
            let query = HKHeartbeatSeriesQuery(heartbeatSeries: sample) { _, t, gap, done, error in
                guard !finished else { return }
                if let error { finished = true; cont.resume(throwing: error); return }
                beats.append((t, gap))
                guard done else { return }
                finished = true
                // Intervalos entre latidos; si el latido viene tras un hueco, ese intervalo no vale.
                var rr: [Double?] = []
                if beats.count > 1 {
                    for i in 1..<beats.count { rr.append(beats[i].gap ? nil : (beats[i].t - beats[i - 1].t) * 1000) }
                }
                var diffs: [Double] = []
                if rr.count > 1 {
                    for i in 1..<rr.count {
                        if let a = rr[i - 1], let b = rr[i], (300...2000).contains(a), (300...2000).contains(b) {
                            diffs.append((b - a) * (b - a))
                        }
                    }
                }
                cont.resume(returning: diffs.count >= 10 ? (diffs.reduce(0, +) / Double(diffs.count)).squareRoot() : nil)
            }
            store.execute(query)
        }
    }

    // MARK: Fuentes y sueño

    static func isWatch(_ sample: HKSample) -> Bool {
        sample.sourceRevision.productType?.hasPrefix("Watch") ?? false
    }

    /// Si hay datos del Apple Watch se usan solo esos; si no (por ejemplo, solo Whoop), los demás.
    private func preferWatch(_ samples: [Q], _ type: HKQuantityTypeIdentifier) -> [Q] {
        let watch = samples.filter(\.isWatch)
        let usesWatch = watchTypes.withLock { known in
            if !watch.isEmpty { known.insert(type.rawValue) }
            return known.contains(type.rawValue)
        }
        return usesWatch ? watch : samples
    }

    /// Noche que termina el día `day`: fases que acaban entre las 18:00 del día anterior y las 14:00.
    /// Si hay varias fuentes (Watch y Whoop), se queda con la que registró más sueño.
    func sleepSummary(for day: Date, samples: [HKCategorySample]) -> SleepSummary? {
        let windowStart = day.addingTimeInterval(-6 * 3600)
        let windowEnd = day.addingTimeInterval(14 * 3600)
        let night = samples.filter { $0.endDate > windowStart && $0.endDate <= windowEnd }
        guard !night.isEmpty else { return nil }
        let bySource = Dictionary(grouping: night) { $0.sourceRevision.source.bundleIdentifier }
        return bySource.values.compactMap(summarize).max { $0.asleep < $1.asleep }
    }

    /// Siestas: sueño que acaba entre las 14:00 y las 21:00 (de la fuente que más registró).
    private func naps(on day: Date, samples: [HKCategorySample]) -> TimeInterval {
        let from = day.addingTimeInterval(14 * 3600), to = day.addingTimeInterval(21 * 3600)
        let naps = samples.filter { $0.endDate > from && $0.endDate <= to && Self.isAsleep($0) }
        let bySource = Dictionary(grouping: naps) { $0.sourceRevision.source.bundleIdentifier }
        return bySource.values.map { $0.reduce(0) { $0 + $1.endDate.timeIntervalSince($1.startDate) } }.max() ?? 0
    }

    static func isAsleep(_ s: HKCategorySample) -> Bool {
        guard let v = HKCategoryValueSleepAnalysis(rawValue: s.value) else { return false }
        return v != .inBed && v != .awake
    }

    private func summarize(_ samples: [HKCategorySample]) -> SleepSummary? {
        var inBed = 0.0, asleep = 0.0, deep = 0.0, rem = 0.0, core = 0.0, awake = 0.0
        var asleepStart: Date?, asleepEnd: Date?
        var stages: [SleepStage] = []
        for s in samples {
            let kind: SleepStage.Kind? = switch HKCategoryValueSleepAnalysis(rawValue: s.value) {
            case .awake: .awake
            case .asleepREM: .rem
            case .asleepCore, .asleepUnspecified: .core
            case .asleepDeep: .deep
            default: nil
            }
            if let kind { stages.append(SleepStage(start: s.startDate, end: s.endDate, kind: kind)) }
        }
        for s in samples {
            let d = s.endDate.timeIntervalSince(s.startDate)
            switch HKCategoryValueSleepAnalysis(rawValue: s.value) {
            case .inBed: inBed += d
            case .awake: awake += d
            case .asleepDeep: deep += d; asleep += d
            case .asleepREM: rem += d; asleep += d
            case .asleepCore: core += d; asleep += d
            case .asleepUnspecified: asleep += d
            default: continue
            }
            if Self.isAsleep(s) {
                asleepStart = min(asleepStart ?? s.startDate, s.startDate)
                asleepEnd = max(asleepEnd ?? s.endDate, s.endDate)
            }
        }
        guard asleep > 30 * 60, let asleepStart, let asleepEnd else { return nil }
        var summary = SleepSummary(start: asleepStart, end: asleepEnd, inBed: max(inBed, asleep + awake),
                                   asleep: asleep, deep: deep, rem: rem, core: core, awake: awake)
        summary.stages = stages.sorted { $0.start < $1.start }
        return summary
    }

    private func mean(_ values: [Double]) -> Double? {
        values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
    }

    // MARK: Avisos de Salud

    /// Avisa cuando llegan datos nuevos, también con la app cerrada (iOS decide cada cuánto).
    func observeChanges(_ onChange: @escaping @Sendable (HKSampleType) async -> Void) {
        let background: [HKSampleType] = [
            HKQuantityType(.heartRateVariabilitySDNN),
            HKQuantityType(.restingHeartRate),
            HKCategoryType(.sleepAnalysis),
            HKObjectType.workoutType(),
        ]
        for type in background + [HKQuantityType(.heartRate)] {
            let query = HKObserverQuery(sampleType: type, predicate: nil) { _, completion, error in
                guard error == nil else { completion(); return }
                Task {
                    await onChange(type)
                    completion()
                }
            }
            store.execute(query)
        }
        // Pulso, sueño y entrenos en cuanto lleguen del reloj: de ellos dependen los avisos y los widgets.
        let urgent: [HKSampleType] = [HKQuantityType(.heartRate), HKCategoryType(.sleepAnalysis), HKObjectType.workoutType()]
        for type in background + [HKQuantityType(.heartRate)] {
            store.enableBackgroundDelivery(for: type, frequency: urgent.contains(type) ? .immediate : .hourly) { _, _ in }
        }
    }
}

extension HKWorkoutActivityType {
    var nombre: String {
        switch self {
        case .running: "Carrera"
        case .walking: "Caminata"
        case .cycling: "Ciclismo"
        case .swimming: "Natación"
        case .hiking: "Senderismo"
        case .traditionalStrengthTraining, .functionalStrengthTraining: "Fuerza"
        case .highIntensityIntervalTraining: "HIIT"
        case .yoga: "Yoga"
        case .elliptical: "Elíptica"
        case .rowing: "Remo"
        case .soccer: "Fútbol"
        case .basketball: "Baloncesto"
        case .tennis, .badminton, .squash, .racquetball, .tableTennis: "Raqueta"
        case .cardioDance, .socialDance: "Baile"
        case .coreTraining: "Core"
        case .mixedCardio: "Cardio"
        case .stairClimbing, .stairs: "Escaleras"
        case .boxing, .kickboxing, .martialArts: "Combate"
        case .pilates: "Pilates"
        case .cooldown, .flexibility: "Estiramientos"
        default: "Entrenamiento"
        }
    }
}

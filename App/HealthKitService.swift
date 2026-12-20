import Foundation
import HealthKit
import HealthCore
import os

let healthLog = Logger(subsystem: "es.saiid.pulso", category: "health")

/// Lee de Salud y prepara los datos de cada día para HealthCore.
final class HealthKitService {
    let store = HKHealthStore()
    private let calendar = Calendar.current

    static var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    let readTypes: Set<HKObjectType> = [
        HKQuantityType(.heartRateVariabilitySDNN),
        HKQuantityType(.restingHeartRate),
        HKQuantityType(.heartRate),
        HKQuantityType(.stepCount),
        HKQuantityType(.respiratoryRate),
        HKQuantityType(.oxygenSaturation),
        HKCategoryType(.sleepAnalysis),
        HKObjectType.workoutType(),
    ]

    /// true si hay que enseñar la ventana de permisos (algún tipo sin preguntar todavía).
    func needsAuthorization() async -> Bool {
        let status = try? await store.statusForAuthorizationRequest(toShare: [], read: readTypes)
        return status != .unnecessary
    }

    // MARK: Carga de días

    /// `days` días de historia (para las líneas base); FC y pasos solo de los últimos `detailDays`.
    func loadInputs(days: Int = 60, detailDays: Int = 14) async throws -> [DayInput] {
        let today = calendar.startOfDay(for: .now)
        guard let start = calendar.date(byAdding: .day, value: -days, to: today),
              let detailStart = calendar.date(byAdding: .day, value: -detailDays, to: today) else { return [] }
        let end = Date.now

        async let hrvSamples = quantity(.heartRateVariabilitySDNN, unit: .secondUnit(with: .milli), from: start.addingTimeInterval(-86400), to: end)
        async let rhrSamples = quantity(.restingHeartRate, unit: .count().unitDivided(by: .minute()), from: start, to: end)
        // FC como media cada 5 minutos: con el Watch puede haber cientos de miles de lecturas
        async let hrSamples = averages(.heartRate, unit: .count().unitDivided(by: .minute()), from: detailStart, to: end)
        async let sleepSamples = sleep(from: start.addingTimeInterval(-86400), to: end)
        async let workouts = workouts(from: detailStart, to: end)
        async let steps = hourlySteps(from: detailStart, to: end)

        let clock = ContinuousClock.now
        let hrv = preferWatch(try await hrvSamples)
        let rhr = preferWatch(try await rhrSamples)
        let hr = try await hrSamples
        let sleepAll = try await sleepSamples
        let workoutIntervals = try await workouts
        let stepsByHour = try await steps
        healthLog.notice("Salud leída en \(String(describing: ContinuousClock.now - clock), privacy: .public): HRV \(hrv.count) FCr \(rhr.count) FC5m \(hr.count) sueño \(sleepAll.count) entrenos \(workoutIntervals.count)")

        var inputs: [DayInput] = []
        var day = start
        while day <= today {
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            let night = sleepSummary(for: day, samples: sleepAll)

            // HRV nocturna: lecturas durante el sueño; si no hay, las de la madrugada (00–09 h).
            let window: (Date, Date) = night.map { ($0.start, $0.end) } ?? (day, day.addingTimeInterval(9 * 3600))
            let nightHRV = hrv.filter { $0.startDate >= window.0 && $0.startDate <= window.1 }.map(\.value)
            let dayRHR = rhr.filter { $0.startDate >= day && $0.startDate < next }.map(\.value)
            let isDetail = day >= detailStart

            inputs.append(DayInput(
                date: day,
                hrv: mean(nightHRV),
                restingHR: mean(dayRHR),
                sleep: night,
                heartRate: isDetail ? hr.filter { $0.startDate >= day && $0.startDate < next }.map { Sample(date: $0.startDate, value: $0.value) } : [],
                hrvSamples: isDetail ? hrv.filter { $0.startDate >= day && $0.startDate < next }.map { Sample(date: $0.startDate, value: $0.value) } : [],
                stepsByHour: isDetail ? (stepsByHour[day] ?? [:]) : [:],
                workouts: isDetail ? workoutIntervals.filter { $0.end >= day && $0.start < next } : []
            ))
            day = next
        }
        return inputs
    }

    // MARK: Consultas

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

    private func sleep(from: Date, to: Date) async throws -> [HKCategorySample] {
        let predicate = HKQuery.predicateForSamples(withStart: from, end: to)
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.categorySample(type: HKCategoryType(.sleepAnalysis), predicate: predicate)],
            sortDescriptors: [SortDescriptor(\.startDate)]
        )
        return try await descriptor.result(for: store)
    }

    private func workouts(from: Date, to: Date) async throws -> [Interval] {
        let predicate = HKQuery.predicateForSamples(withStart: from, end: to)
        let descriptor = HKSampleQueryDescriptor(predicates: [.workout(predicate)], sortDescriptors: [SortDescriptor(\.startDate)])
        return try await descriptor.result(for: store).map { Interval(start: $0.startDate, end: $0.endDate) }
    }

    /// Pasos por hora, agrupados por día.
    private func hourlySteps(from: Date, to: Date) async throws -> [Date: [Int: Double]] {
        let predicate = HKQuery.predicateForSamples(withStart: from, end: to)
        let descriptor = HKStatisticsCollectionQueryDescriptor(
            predicate: .quantitySample(type: HKQuantityType(.stepCount), predicate: predicate),
            options: .cumulativeSum,
            anchorDate: calendar.startOfDay(for: from),
            intervalComponents: DateComponents(hour: 1)
        )
        let collection = try await descriptor.result(for: store)
        var result: [Date: [Int: Double]] = [:]
        collection.enumerateStatistics(from: from, to: to) { stats, _ in
            guard let sum = stats.sumQuantity()?.doubleValue(for: .count()) else { return }
            let day = self.calendar.startOfDay(for: stats.startDate)
            let hour = self.calendar.component(.hour, from: stats.startDate)
            result[day, default: [:]][hour] = sum
        }
        return result
    }

    // MARK: Fuentes y sueño

    static func isWatch(_ sample: HKSample) -> Bool {
        sample.sourceRevision.productType?.hasPrefix("Watch") ?? false
    }

    /// Si hay datos del Apple Watch se usan solo esos; si no (por ejemplo, solo Whoop), los demás.
    private func preferWatch(_ samples: [Q]) -> [Q] {
        let watch = samples.filter(\.isWatch)
        return watch.isEmpty ? samples : watch
    }

    /// Noche que termina el día `day`: fases que acaban entre las 18:00 del día anterior y las 14:00.
    /// Si hay varias fuentes (Watch y Whoop), se queda con la que registró más sueño.
    func sleepSummary(for day: Date, samples: [HKCategorySample]) -> SleepSummary? {
        let windowStart = day.addingTimeInterval(-6 * 3600)
        let windowEnd = day.addingTimeInterval(14 * 3600)
        let night = samples.filter { $0.endDate > windowStart && $0.endDate <= windowEnd }
        guard !night.isEmpty else { return nil }

        let bySource = Dictionary(grouping: night) { $0.sourceRevision.source.bundleIdentifier }
        let summaries = bySource.values.compactMap(summarize)
        return summaries.max { $0.asleep < $1.asleep }
    }

    private func summarize(_ samples: [HKCategorySample]) -> SleepSummary? {
        var inBed = 0.0, asleep = 0.0, deep = 0.0, rem = 0.0, core = 0.0, awake = 0.0
        var asleepStart: Date?, asleepEnd: Date?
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
            if HKCategoryValueSleepAnalysis(rawValue: s.value) != .inBed && HKCategoryValueSleepAnalysis(rawValue: s.value) != .awake {
                asleepStart = min(asleepStart ?? s.startDate, s.startDate)
                asleepEnd = max(asleepEnd ?? s.endDate, s.endDate)
            }
        }
        guard asleep > 30 * 60, let asleepStart, let asleepEnd else { return nil }
        return SleepSummary(start: asleepStart, end: asleepEnd, inBed: max(inBed, asleep + awake),
                            asleep: asleep, deep: deep, rem: rem, core: core, awake: awake)
    }

    private func mean(_ values: [Double]) -> Double? {
        values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
    }

    // MARK: Segundo plano

    /// Avisa cuando llegan HRV, FC en reposo o sueño nuevos, aunque la app esté cerrada.
    func observeChanges(_ onChange: @escaping @Sendable () async -> Void) {
        let types: [HKSampleType] = [
            HKQuantityType(.heartRateVariabilitySDNN),
            HKQuantityType(.restingHeartRate),
            HKCategoryType(.sleepAnalysis),
        ]
        for type in types {
            let query = HKObserverQuery(sampleType: type, predicate: nil) { _, completion, error in
                guard error == nil else { completion(); return }
                Task {
                    await onChange()
                    completion()
                }
            }
            store.execute(query)
            store.enableBackgroundDelivery(for: type, frequency: .hourly) { _, _ in }
        }
    }
}

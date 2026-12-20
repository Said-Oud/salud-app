import Foundation
import HealthKit

/// Lectura mínima de HealthKit para la prueba de viabilidad.
final class HealthReader {
    let store = HKHealthStore()

    static var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    private let readTypes: Set<HKObjectType> = [
        HKQuantityType(.heartRateVariabilitySDNN),
        HKQuantityType(.restingHeartRate),
        HKQuantityType(.heartRate),
        HKCategoryType(.sleepAnalysis),
    ]

    func requestAuthorization() async throws {
        try await store.requestAuthorization(toShare: [], read: readTypes)
    }

    func latest(_ id: HKQuantityTypeIdentifier, unit: HKUnit) async throws -> (value: Double, date: Date)? {
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.quantitySample(type: HKQuantityType(id))],
            sortDescriptors: [SortDescriptor(\.endDate, order: .reverse)],
            limit: 1
        )
        guard let sample = try await descriptor.result(for: store).first else { return nil }
        return (sample.quantity.doubleValue(for: unit), sample.endDate)
    }

    func snapshot() async throws -> HealthSnapshot {
        let hrv = try await latest(.heartRateVariabilitySDNN, unit: .secondUnit(with: .milli))
        let rhr = try await latest(.restingHeartRate, unit: .count().unitDivided(by: .minute()))
        return HealthSnapshot(hrv: hrv?.value, hrvDate: hrv?.date, restingHR: rhr?.value, updated: .now)
    }
}

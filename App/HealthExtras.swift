import Foundation
import HealthKit
import SwiftUI

/// Otros datos diarios de Salud que la app lee y muestra (y algunos usa en los cálculos).
enum HealthExtra: String, CaseIterable, Identifiable {
    case timeInDaylight, appleExerciseTime, appleStandTime, distanceWalkingRunning, flightsClimbed, basalEnergyBurned
    case walkingHeartRateAverage, heartRateRecoveryOneMinute
    case bodyMass, bodyFatPercentage, leanBodyMass
    case mindfulMinutes, sleepingBreathingDisturbances
    case environmentalAudioExposure, headphoneAudioExposure
    case dietaryCaffeine, dietaryWater
    case walkingSpeed, walkingSteadiness

    var id: String { rawValue }

    enum Aggregation { case sum, average, latest, mindful }

    var group: String {
        switch self {
        case .timeInDaylight, .appleExerciseTime, .appleStandTime, .distanceWalkingRunning, .flightsClimbed, .basalEnergyBurned:
            "Actividad"
        case .walkingHeartRateAverage, .heartRateRecoveryOneMinute: "Corazón"
        case .bodyMass, .bodyFatPercentage, .leanBodyMass: "Cuerpo"
        case .mindfulMinutes, .sleepingBreathingDisturbances: "Mente y sueño"
        case .environmentalAudioExposure, .headphoneAudioExposure: "Entorno"
        case .dietaryCaffeine, .dietaryWater: "Nutrición"
        case .walkingSpeed, .walkingSteadiness: "Movilidad"
        }
    }

    static let groups = ["Actividad", "Corazón", "Cuerpo", "Mente y sueño", "Movilidad", "Nutrición", "Entorno"]

    var name: String {
        switch self {
        case .timeInDaylight: "Luz del día"
        case .appleExerciseTime: "Minutos de ejercicio"
        case .appleStandTime: "Minutos de pie"
        case .distanceWalkingRunning: "Distancia a pie"
        case .flightsClimbed: "Pisos subidos"
        case .basalEnergyBurned: "Energía en reposo"
        case .walkingHeartRateAverage: "Pulso caminando"
        case .heartRateRecoveryOneMinute: "Recuperación del pulso (1 min)"
        case .bodyMass: "Peso"
        case .bodyFatPercentage: "Grasa corporal"
        case .leanBodyMass: "Masa magra"
        case .mindfulMinutes: "Minutos de atención plena"
        case .sleepingBreathingDisturbances: "Alteraciones respiratorias"
        case .environmentalAudioExposure: "Ruido ambiental"
        case .headphoneAudioExposure: "Volumen de auriculares"
        case .dietaryCaffeine: "Cafeína"
        case .dietaryWater: "Agua"
        case .walkingSpeed: "Velocidad al caminar"
        case .walkingSteadiness: "Estabilidad al caminar"
        }
    }

    var symbol: String {
        switch self {
        case .timeInDaylight: "sun.max.fill"
        case .appleExerciseTime: "figure.run"
        case .appleStandTime: "figure.stand"
        case .distanceWalkingRunning: "point.topleft.down.to.point.bottomright.curvepath"
        case .flightsClimbed: "figure.stairs"
        case .basalEnergyBurned: "flame"
        case .walkingHeartRateAverage: "figure.walk.motion"
        case .heartRateRecoveryOneMinute: "arrow.down.heart"
        case .bodyMass: "scalemass.fill"
        case .bodyFatPercentage: "figure.arms.open"
        case .leanBodyMass: "figure.strengthtraining.traditional"
        case .mindfulMinutes: "brain.head.profile"
        case .sleepingBreathingDisturbances: "lungs"
        case .environmentalAudioExposure: "ear"
        case .headphoneAudioExposure: "headphones"
        case .dietaryCaffeine: "cup.and.saucer.fill"
        case .dietaryWater: "drop.fill"
        case .walkingSpeed: "speedometer"
        case .walkingSteadiness: "figure.walk"
        }
    }

    var color: Color {
        switch group {
        case "Actividad": .green
        case "Corazón": .red
        case "Cuerpo": .purple
        case "Mente y sueño": .indigo
        case "Entorno": .orange
        case "Nutrición": .brown
        default: .teal
        }
    }

    var unitLabel: String {
        switch self {
        case .timeInDaylight, .appleExerciseTime, .appleStandTime, .mindfulMinutes: "min"
        case .distanceWalkingRunning: "km"
        case .flightsClimbed: ""
        case .basalEnergyBurned: "kcal"
        case .walkingHeartRateAverage, .heartRateRecoveryOneMinute: "lpm"
        case .bodyMass, .leanBodyMass: "kg"
        case .bodyFatPercentage, .walkingSteadiness: "%"
        case .sleepingBreathingDisturbances: "por hora"
        case .environmentalAudioExposure, .headphoneAudioExposure: "dB"
        case .dietaryCaffeine: "mg"
        case .dietaryWater: "ml"
        case .walkingSpeed: "km/h"
        }
    }

    var decimals: Int {
        switch self {
        case .distanceWalkingRunning, .bodyMass, .bodyFatPercentage, .leanBodyMass, .walkingSpeed, .sleepingBreathingDisturbances: 1
        default: 0
        }
    }

    var aggregation: Aggregation {
        switch self {
        case .timeInDaylight, .appleExerciseTime, .appleStandTime, .distanceWalkingRunning, .flightsClimbed, .basalEnergyBurned,
             .dietaryCaffeine, .dietaryWater: .sum
        case .walkingHeartRateAverage, .heartRateRecoveryOneMinute, .sleepingBreathingDisturbances,
             .environmentalAudioExposure, .headphoneAudioExposure, .walkingSpeed: .average
        case .bodyMass, .bodyFatPercentage, .leanBodyMass, .walkingSteadiness: .latest
        case .mindfulMinutes: .mindful
        }
    }

    /// Los de "último valor" se arrastran a los días siguientes (el peso no se mide a diario).
    var carriesForward: Bool { aggregation == .latest }

    var quantity: HKQuantityTypeIdentifier? {
        switch self {
        case .timeInDaylight: .timeInDaylight
        case .appleExerciseTime: .appleExerciseTime
        case .appleStandTime: .appleStandTime
        case .distanceWalkingRunning: .distanceWalkingRunning
        case .flightsClimbed: .flightsClimbed
        case .basalEnergyBurned: .basalEnergyBurned
        case .walkingHeartRateAverage: .walkingHeartRateAverage
        case .heartRateRecoveryOneMinute: .heartRateRecoveryOneMinute
        case .bodyMass: .bodyMass
        case .bodyFatPercentage: .bodyFatPercentage
        case .leanBodyMass: .leanBodyMass
        case .sleepingBreathingDisturbances: .appleSleepingBreathingDisturbances
        case .environmentalAudioExposure: .environmentalAudioExposure
        case .headphoneAudioExposure: .headphoneAudioExposure
        case .dietaryCaffeine: .dietaryCaffeine
        case .dietaryWater: .dietaryWater
        case .walkingSpeed: .walkingSpeed
        case .walkingSteadiness: .appleWalkingSteadiness
        case .mindfulMinutes: nil
        }
    }

    var unit: HKUnit {
        switch self {
        case .timeInDaylight, .appleExerciseTime, .appleStandTime: .minute()
        case .distanceWalkingRunning: .meterUnit(with: .kilo)
        case .flightsClimbed, .sleepingBreathingDisturbances: .count()
        case .basalEnergyBurned: .kilocalorie()
        case .walkingHeartRateAverage, .heartRateRecoveryOneMinute: .count().unitDivided(by: .minute())
        case .bodyMass, .leanBodyMass: .gramUnit(with: .kilo)
        case .bodyFatPercentage, .walkingSteadiness: .percent()
        case .environmentalAudioExposure, .headphoneAudioExposure: .decibelAWeightedSoundPressureLevel()
        case .dietaryCaffeine: .gramUnit(with: .milli)
        case .dietaryWater: .literUnit(with: .milli)
        case .walkingSpeed: HKUnit(from: "km/hr")
        case .mindfulMinutes: .minute()
        }
    }

    /// Los porcentajes de Salud van de 0 a 1.
    var scale: Double { unit == .percent() ? 100 : 1 }

    var objectType: HKObjectType {
        if let quantity { return HKQuantityType(quantity) }
        return HKCategoryType(.mindfulSession)
    }

    func format(_ v: Double) -> String {
        v.formatted(.number.precision(.fractionLength(decimals)))
    }
}

extension HealthKitService {
    /// Valor de cada día para todos los datos extra. Si un tipo falla o no tiene permiso, se omite.
    func loadExtras(from start: Date, to end: Date) async -> [Date: [String: Double]] {
        let all = await withTaskGroup(of: (HealthExtra, [Date: Double]).self) { group in
            for extra in HealthExtra.allCases {
                group.addTask { (extra, (try? await self.daily(extra, from: start, to: end)) ?? [:]) }
            }
            var r: [(HealthExtra, [Date: Double])] = []
            for await item in group { r.append(item) }
            return r
        }
        var result: [Date: [String: Double]] = [:]
        let cal = Calendar.current
        for (extra, values) in all {
            if extra.carriesForward {
                var last: Double?
                var day = cal.startOfDay(for: start)
                while day <= end {
                    if let v = values[day] { last = v }
                    if let last { result[day, default: [:]][extra.rawValue] = last }
                    day = cal.date(byAdding: .day, value: 1, to: day) ?? end.addingTimeInterval(1)
                }
            } else {
                for (d, v) in values { result[d, default: [:]][extra.rawValue] = v }
            }
        }
        return result
    }

    private func daily(_ extra: HealthExtra, from start: Date, to end: Date) async throws -> [Date: Double] {
        let cal = Calendar.current
        let predicate = HKQuery.predicateForSamples(withStart: extra.carriesForward ? start - 365 * 86400 : start, end: end)
        switch extra.aggregation {
        case .sum, .average:
            guard let id = extra.quantity else { return [:] }
            let descriptor = HKStatisticsCollectionQueryDescriptor(
                predicate: .quantitySample(type: HKQuantityType(id), predicate: predicate),
                options: extra.aggregation == .sum ? .cumulativeSum : .discreteAverage,
                anchorDate: cal.startOfDay(for: start),
                intervalComponents: DateComponents(day: 1)
            )
            let collection = try await descriptor.result(for: store)
            var result: [Date: Double] = [:]
            collection.enumerateStatistics(from: start, to: end) { stats, _ in
                let q = extra.aggregation == .sum ? stats.sumQuantity() : stats.averageQuantity()
                if let v = q?.doubleValue(for: extra.unit) { result[cal.startOfDay(for: stats.startDate)] = v * extra.scale }
            }
            return result
        case .latest:
            guard let id = extra.quantity else { return [:] }
            let descriptor = HKSampleQueryDescriptor(
                predicates: [.quantitySample(type: HKQuantityType(id), predicate: predicate)],
                sortDescriptors: [SortDescriptor(\.startDate)]
            )
            var result: [Date: Double] = [:]
            for s in try await descriptor.result(for: store) {
                let day = max(cal.startOfDay(for: s.startDate), cal.startOfDay(for: start))
                result[day] = s.quantity.doubleValue(for: extra.unit) * extra.scale
            }
            return result
        case .mindful:
            let descriptor = HKSampleQueryDescriptor(
                predicates: [.categorySample(type: HKCategoryType(.mindfulSession), predicate: predicate)],
                sortDescriptors: [SortDescriptor(\.startDate)]
            )
            var result: [Date: Double] = [:]
            for s in try await descriptor.result(for: store) {
                result[cal.startOfDay(for: s.startDate), default: 0] += s.endDate.timeIntervalSince(s.startDate) / 60
            }
            return result
        }
    }
}

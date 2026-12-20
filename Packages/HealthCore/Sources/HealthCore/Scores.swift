import Foundation

/// Línea base personal: media y desviación de los últimos días.
public struct Baseline: Equatable, Sendable {
    public var mean: Double
    public var sd: Double
    public var count: Int

    /// `sdFloor` evita que una racha muy estable dispare los z-scores.
    public static func from(_ values: [Double], minCount: Int = 5, sdFloor: Double) -> Baseline? {
        guard values.count >= minCount else { return nil }
        let mean = values.reduce(0, +) / Double(values.count)
        let variance = values.map { ($0 - mean) * ($0 - mean) }.reduce(0, +) / Double(max(values.count - 1, 1))
        return Baseline(mean: mean, sd: max(variance.squareRoot(), sdFloor), count: values.count)
    }

    public func z(_ value: Double) -> Double { (value - mean) / sd }
}

func clamp(_ x: Double, _ lo: Double, _ hi: Double) -> Double { min(max(x, lo), hi) }

// MARK: - Recuperación

public enum Recovery {
    /// 0–100. HRV nocturna (60 %), FC en reposo (25 %) y sueño (15 %) frente a tu línea base de 60 días.
    /// En un día igual a tu media sale ~60.
    public static func score(hrv: Double?, restingHR: Double?, sleepScore: Int?,
                             hrvHistory: [Double], restingHRHistory: [Double]) -> Int? {
        guard let hrv, hrv > 0,
              let hrvBase = Baseline.from(hrvHistory.filter { $0 > 0 }.map(log), sdFloor: 0.08) else { return nil }

        var parts: [(z: Double, w: Double)] = [(hrvBase.z(log(hrv)), 0.60)]
        if let restingHR, let base = Baseline.from(restingHRHistory, sdFloor: 2) {
            parts.append((-base.z(restingHR), 0.25))
        }
        if let sleepScore {
            parts.append(((Double(sleepScore) - 75) / 15, 0.15))
        }
        let totalWeight = parts.map(\.w).reduce(0, +)
        let composite = clamp(parts.map { $0.z * $0.w }.reduce(0, +) / totalWeight, -3, 3)
        let score = 100 / (1 + exp(-(1.25 * composite + 0.4)))
        return Int(clamp(score.rounded(), 1, 99))
    }
}

// MARK: - Sueño

public enum SleepScore {
    /// 0–100: duración frente a la necesidad (50 %), eficiencia (20 %), fases profunda+REM (20 %)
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
            let mean = minutes.reduce(0, +) / Double(minutes.count)
            consistency = clamp(1 - abs(minutesAfter6pm(sleep.start) - mean) / 120, 0, 1)
        } else {
            consistency = 0.8
        }

        let total = 0.5 * duration + 0.2 * efficiency + 0.2 * stages + 0.1 * consistency
        return Int((total * 100).rounded())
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
    /// 0–21 a partir del TRIMP de Edwards: minutos en cada zona de FC máxima ponderados de 1 a 5.
    public static func score(heartRate: [Sample], profile: Profile) -> Double? {
        guard heartRate.count >= 2 else { return nil }
        let samples = heartRate.sorted { $0.date < $1.date }
        var trimp = 0.0
        for (i, sample) in samples.enumerated() {
            let next = i + 1 < samples.count ? samples[i + 1].date : sample.date.addingTimeInterval(60)
            let minutes = min(next.timeIntervalSince(sample.date), 600) / 60
            trimp += minutes * zoneWeight(sample.value / profile.maxHR)
        }
        let strain = 21 * (1 - exp(-trimp / 220))
        return (strain * 10).rounded() / 10
    }

    static func zoneWeight(_ fraction: Double) -> Double {
        switch fraction {
        case ..<0.5: return 0
        case ..<0.6: return 1
        case ..<0.7: return 2
        case ..<0.8: return 3
        case ..<0.9: return 4
        default: return 5
        }
    }
}

// MARK: - Estrés

public enum Stress {
    /// Estrés por hora (0–100) en reposo: FC por encima de tu FC en reposo y HRV por debajo de tu línea base.
    /// Se ignoran las horas con entrenamiento o con más de 300 pasos, para no confundir ejercicio con estrés.
    public static func byHour(day: Date, heartRate: [Sample], hrvSamples: [Sample], stepsByHour: [Int: Double],
                              workouts: [Interval], restingHR: Double?, hrvHistory: [Double]) -> [HourStress] {
        guard let restingHR, restingHR > 0 else { return [] }
        let calendar = Calendar.current
        let hrvBase = Baseline.from(hrvHistory.filter { $0 > 0 }.map(log), sdFloor: 0.08)

        var result: [HourStress] = []
        for hour in 0..<24 {
            if (stepsByHour[hour] ?? 0) > 300 { continue }
            guard let start = calendar.date(byAdding: .hour, value: hour, to: calendar.startOfDay(for: day)) else { continue }
            let end = start.addingTimeInterval(3600)
            let inHour: (Sample) -> Bool = { sample in
                sample.date >= start && sample.date < end && !workouts.contains { $0.contains(sample.date) }
            }

            let hr = heartRate.filter(inHour).map(\.value)
            guard !hr.isEmpty else { continue }
            let meanHR = hr.reduce(0, +) / Double(hr.count)
            let hrPart = clamp((meanHR - restingHR) / (0.35 * restingHR), 0, 1)

            var raw = hrPart
            let hrv = hrvSamples.filter(inHour).map(\.value).filter { $0 > 0 }
            if let hrvBase, !hrv.isEmpty {
                let z = hrvBase.z(log(hrv.reduce(0, +) / Double(hrv.count)))
                raw = 0.5 * hrPart + 0.5 * clamp(0.5 - z / 3, 0, 1)
            }
            result.append(HourStress(hour: hour, value: Int((raw * 100).rounded())))
        }
        return result
    }

    /// Media de las horas de vigilia (7–23 h).
    public static func daily(_ hours: [HourStress]) -> Int? {
        let awake = hours.filter { $0.hour >= 7 }
        guard !awake.isEmpty else { return nil }
        return Int((Double(awake.map(\.value).reduce(0, +)) / Double(awake.count)).rounded())
    }

    public static func label(_ value: Int) -> String {
        switch value {
        case ..<26: return "Relajado"
        case ..<51: return "Normal"
        case ..<76: return "Medio"
        default: return "Alto"
        }
    }
}

// MARK: - Cálculo de toda la serie

public enum ScoreEngine {
    /// Calcula los días en orden; cada día usa como línea base los 60 días anteriores.
    public static func compute(_ inputs: [DayInput], profile: Profile) -> [DayScores] {
        let sorted = inputs.sorted { $0.date < $1.date }
        var results: [DayScores] = []
        for (i, input) in sorted.enumerated() {
            let history = sorted[max(0, i - 60)..<i]
            let hrvHistory = history.compactMap(\.hrv)
            let rhrHistory = history.compactMap(\.restingHR)
            let bedtimes = history.suffix(14).compactMap { $0.sleep?.start }

            let sleepScore = input.sleep.map { SleepScore.score($0, needHours: profile.sleepNeedHours, previousBedtimes: bedtimes) }
            let hours = Stress.byHour(day: input.date, heartRate: input.heartRate, hrvSamples: input.hrvSamples,
                                      stepsByHour: input.stepsByHour, workouts: input.workouts,
                                      restingHR: input.restingHR ?? rhrHistory.last, hrvHistory: hrvHistory)

            results.append(DayScores(
                date: input.date,
                hrv: input.hrv,
                restingHR: input.restingHR,
                sleep: input.sleep,
                sleepScore: sleepScore,
                recovery: Recovery.score(hrv: input.hrv, restingHR: input.restingHR, sleepScore: sleepScore,
                                         hrvHistory: hrvHistory, restingHRHistory: rhrHistory),
                strain: Strain.score(heartRate: input.heartRate, profile: profile),
                stress: Stress.daily(hours),
                stressByHour: hours,
                hrvBaseline: Baseline.from(hrvHistory.filter { $0 > 0 }.map(log), sdFloor: 0.08).map { exp($0.mean) },
                restingHRBaseline: Baseline.from(rhrHistory, sdFloor: 2)?.mean
            ))
        }
        return results
    }
}

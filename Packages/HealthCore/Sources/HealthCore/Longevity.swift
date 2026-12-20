import Foundation

// MARK: - Edad biológica (al estilo WHOOP Age / Bevel)

/// Un factor de la edad biológica: cuánto suma o resta en años.
public struct AgeFactor: Codable, Equatable, Sendable, Identifiable {
    public var name: String
    public var symbol: String
    /// Valor medio del periodo, ya en sus unidades.
    public var value: Double
    public var unit: String
    public var decimals: Int
    /// Años que suma (+) o resta (−) a tu edad.
    public var years: Double
    /// Lo que conviene alcanzar.
    public var target: String
    public var id: String { name }

    public init(name: String, symbol: String, value: Double, unit: String, decimals: Int = 0, years: Double, target: String) {
        self.name = name
        self.symbol = symbol
        self.value = value
        self.unit = unit
        self.decimals = decimals
        self.years = years
        self.target = target
    }
}

public struct Healthspan: Codable, Equatable, Sendable {
    /// Edad biológica con los datos de todo el periodo disponible (hasta 90 días).
    public var age: Double
    public var chronological: Int
    /// Ritmo de envejecimiento: 1× es envejecer al ritmo del calendario; <1× más despacio.
    public var pace: Double?
    public var factors: [AgeFactor]
    public var days: Int

    public init(age: Double, chronological: Int, pace: Double?, factors: [AgeFactor], days: Int) {
        self.age = age
        self.chronological = chronological
        self.pace = pace
        self.factors = factors
        self.days = days
    }

    public var difference: Double { age - Double(chronological) }
}

public enum Longevity {
    /// Interpolación lineal por tramos, con los extremos fijos.
    static func interp(_ x: Double, _ points: [(Double, Double)]) -> Double {
        guard let first = points.first, let last = points.last else { return 0 }
        if x <= first.0 { return first.1 }
        if x >= last.0 { return last.1 }
        for (a, b) in zip(points, points.dropFirst()) where x <= b.0 {
            return a.1 + (b.1 - a.1) * (x - a.0) / (b.0 - a.0)
        }
        return last.1
    }

    /// VO2max medio de la población por edad y sexo (estudio HUNT, Noruega).
    public static func vo2Norm(age: Int, sex: Sex?) -> Double {
        let a = Double(age)
        let male = 54.4 - 0.41 * (a - 25)
        let female = 43.0 - 0.30 * (a - 25)
        switch sex {
        case .male: return male
        case .female: return female
        case nil: return (male + female) / 2
        }
    }

    /// Edad "de forma física": la edad a la que tu VO2max sería la media.
    public static func fitnessAge(vo2max: Double, sex: Sex?) -> Double {
        switch sex {
        case .male: return 25 + (54.4 - vo2max) / 0.41
        case .female: return 25 + (43.0 - vo2max) / 0.30
        case nil: return 25 + (48.7 - vo2max) / 0.355
        }
    }

    /// HRV (SDNN nocturna del Watch) media esperada por edad.
    static func hrvNorm(age: Int) -> Double { max(20, 62 - 0.55 * Double(age)) }

    /// Factores y edad biológica de un periodo. nil si hay menos de 14 días con datos.
    public static func factors(age: Int, sex: Sex?, days: [DayScores]) -> (age: Double, factors: [AgeFactor])? {
        let withData = days.filter { $0.sleep != nil || ($0.steps ?? 0) > 0 }
        guard withData.count >= 14 else { return nil }
        let weeks = Double(days.count) / 7
        var f: [AgeFactor] = []

        if let h = mean(days.compactMap { $0.sleep?.asleepHours }) {
            f.append(AgeFactor(name: "Horas de sueño", symbol: "bed.double.fill", value: h, unit: "h", decimals: 1,
                               years: interp(h, [(5, 3), (6, 1.5), (7, -1), (9, -1), (10, 0.5)]), target: "Entre 7 y 9 h"))
        }
        if let c = mean(days.compactMap { $0.sleepConsistency.map(Double.init) }) {
            f.append(AgeFactor(name: "Regularidad del sueño", symbol: "clock.arrow.circlepath", value: c, unit: "%",
                               years: interp(c, [(40, 2), (60, 0.5), (75, -0.5), (90, -1.5)]), target: "Más del 80 %"))
        }
        if let s = mean(days.compactMap(\.steps).filter { $0 > 0 }) {
            f.append(AgeFactor(name: "Pasos al día", symbol: "figure.walk", value: s, unit: "",
                               years: interp(s, [(3000, 2.5), (5000, 1), (8000, -0.5), (10000, -1.2), (14000, -2)]),
                               target: "8.000 o más"))
        }
        let zones = days.compactMap(\.zoneMinutes)
        if !zones.isEmpty {
            let moderate = zones.map { $0.prefix(3).reduce(0, +) }.reduce(0, +) / weeks
            let vigorous = zones.map { $0.suffix(2).reduce(0, +) }.reduce(0, +) / weeks
            f.append(AgeFactor(name: "Zonas 1–3 a la semana", symbol: "heart", value: moderate, unit: "min",
                               years: interp(moderate, [(0, 2), (60, 1), (150, -0.5), (300, -1.5), (450, -2)]),
                               target: "150 min o más"))
            f.append(AgeFactor(name: "Zonas 4–5 a la semana", symbol: "bolt.heart", value: vigorous, unit: "min",
                               years: interp(vigorous, [(0, 0.8), (20, 0), (75, -1), (150, -1.5)]),
                               target: "75 min o más"))
        }
        let strength = days.compactMap(\.strengthMinutes).reduce(0, +) / weeks
        f.append(AgeFactor(name: "Fuerza a la semana", symbol: "dumbbell.fill", value: strength, unit: "min",
                           years: interp(strength, [(0, 0.8), (60, -0.3), (120, -1), (180, -1.3)]),
                           target: "2 sesiones o más"))
        if let v = days.last(where: { $0.vo2max != nil })?.vo2max {
            let diff = fitnessAge(vo2max: v, sex: sex) - Double(age)
            f.append(AgeFactor(name: "VO2 máx.", symbol: "lungs.fill", value: v, unit: "ml/kg·min", decimals: 1,
                               years: min(max(0.3 * diff, -4), 4),
                               target: String(format: "Más de %.0f para tu edad", vo2Norm(age: age, sex: sex))))
        }
        if let r = mean(days.compactMap(\.restingHR)) {
            f.append(AgeFactor(name: "FC en reposo", symbol: "heart.fill", value: r, unit: "lpm",
                               years: interp(r, [(45, -2), (55, -1), (62, 0), (70, 1.5), (80, 3)]), target: "Menos de 60"))
        }
        if let h = mean(days.compactMap(\.hrv).filter { $0 > 0 }) {
            f.append(AgeFactor(name: "HRV", symbol: "waveform.path.ecg", value: h, unit: "ms",
                               years: min(max(-3 * log(h / hrvNorm(age: age)), -2), 2),
                               target: String(format: "Más de %.0f para tu edad", hrvNorm(age: age))))
        }
        // Grasa corporal (WHOOP usa la masa magra; la báscula da la grasa). Rango sano más alto en mujeres.
        if let fat = days.last(where: { $0.extras?["bodyFatPercentage"] != nil })?.extras?["bodyFatPercentage"] {
            let offset = sex == .female ? 8.0 : (sex == nil ? 4 : 0)
            f.append(AgeFactor(name: "Grasa corporal", symbol: "figure.arms.open", value: fat, unit: "%", decimals: 1,
                               years: interp(fat - offset, [(10, -1), (15, -0.5), (20, 0), (25, 1), (32, 2.5)]),
                               target: sex == .female ? "Entre 21 y 31 %" : "Entre 10 y 20 %"))
        }
        let total = f.map(\.years).reduce(0, +)
        let bio = min(max(Double(age) + total, Double(age) - 15), Double(age) + 15)
        return (bio, f.sorted { abs($0.years) > abs($1.years) })
    }

    /// Edad biológica del periodo completo y ritmo de envejecimiento con los últimos 30 días.
    /// Ritmo = 1 + (edad de 30 días − edad del periodo) / 3, entre −1× y 3×: si el último mes "te hace"
    /// 3 años más joven que tu media, el ritmo baja a 0×.
    public static func healthspan(age: Int, sex: Sex?, days: [DayScores]) -> Healthspan? {
        let window = Array(days.suffix(90))
        guard let long = factors(age: age, sex: sex, days: window) else { return nil }
        var pace: Double?
        if window.count >= 45, let short = factors(age: age, sex: sex, days: Array(window.suffix(30))) {
            pace = min(max(1 + (short.age - long.age) / 3, -1), 3)
        }
        return Healthspan(age: long.age, chronological: age, pace: pace, factors: long.factors, days: window.count)
    }
}

// MARK: - Regularidad del sueño

public enum SleepConsistency {
    /// 0–100 según cuánto varían la hora de acostarte y la de levantarte en las últimas 4 noches.
    /// Variación típica de 15 min ≈ 85; de 45 min ≈ 55.
    public static func score(_ nights: [SleepSummary]) -> Int? {
        let recent = nights.suffix(4)
        guard recent.count >= 3 else { return nil }
        let beds = recent.map { SleepScore.minutesAfter6pm($0.start) }
        let wakes = recent.map { SleepScore.minutesAfter6pm($0.end) }
        let sd = (standardDeviation(beds) + standardDeviation(wakes)) / 2
        return Int(min(max(100 - sd, 0), 100).rounded())
    }

    static func standardDeviation(_ v: [Double]) -> Double {
        guard v.count > 1 else { return 0 }
        let m = v.reduce(0, +) / Double(v.count)
        return (v.map { ($0 - m) * ($0 - m) }.reduce(0, +) / Double(v.count)).squareRoot()
    }
}

// MARK: - Diario de hábitos

public struct JournalImpact: Codable, Equatable, Sendable, Identifiable {
    public var tag: String
    /// Diferencia media de recuperación al día siguiente (puntos).
    public var recoveryDelta: Double
    public var withCount: Int
    public var withoutCount: Int
    public var id: String { tag }
    public init(tag: String, recoveryDelta: Double, withCount: Int, withoutCount: Int) {
        self.tag = tag
        self.recoveryDelta = recoveryDelta
        self.withCount = withCount
        self.withoutCount = withoutCount
    }
}

public enum Journal {
    /// Efecto de cada hábito en la recuperación de la mañana siguiente (como WHOOP Journal).
    /// Compara los días con el hábito frente a los días con diario sin él. Hace falta al menos 3 de cada.
    public static func impact(entries: [Date: Set<String>], recovery: [Date: Int], minimum: Int = 3) -> [JournalImpact] {
        let cal = Calendar.current
        var next: [Date: Int] = [:]
        for day in entries.keys {
            let d = cal.startOfDay(for: day)
            if let tomorrow = cal.date(byAdding: .day, value: 1, to: d), let r = recovery[tomorrow] { next[d] = r }
        }
        let tags = Set(entries.values.flatMap { $0 })
        var result: [JournalImpact] = []
        for tag in tags {
            var yes: [Double] = [], no: [Double] = []
            for (day, set) in entries {
                guard let r = next[cal.startOfDay(for: day)] else { continue }
                if set.contains(tag) { yes.append(Double(r)) } else { no.append(Double(r)) }
            }
            guard yes.count >= minimum, no.count >= minimum, let a = mean(yes), let b = mean(no) else { continue }
            result.append(JournalImpact(tag: tag, recoveryDelta: a - b, withCount: yes.count, withoutCount: no.count))
        }
        return result.sorted { abs($0.recoveryDelta) > abs($1.recoveryDelta) }
    }
}

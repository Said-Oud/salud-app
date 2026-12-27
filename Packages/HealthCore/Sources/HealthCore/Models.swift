import Foundation

/// Una muestra puntual (FC en lpm, HRV en ms, pasos…).
public struct Sample: Codable, Equatable, Sendable {
    public var date: Date
    public var value: Double
    public init(date: Date, value: Double) {
        self.date = date
        self.value = value
    }
}

/// Resumen de una noche de sueño (segundos).
public struct SleepSummary: Codable, Equatable, Sendable {
    public var start: Date
    public var end: Date
    public var inBed: TimeInterval
    public var asleep: TimeInterval
    public var deep: TimeInterval
    public var rem: TimeInterval
    public var core: TimeInterval
    public var awake: TimeInterval
    /// Tramos de cada fase, para dibujar el hipnograma.
    public var stages: [SleepStage]?

    public init(start: Date, end: Date, inBed: TimeInterval, asleep: TimeInterval,
                deep: TimeInterval = 0, rem: TimeInterval = 0, core: TimeInterval = 0, awake: TimeInterval = 0) {
        self.start = start
        self.end = end
        self.inBed = inBed
        self.asleep = asleep
        self.deep = deep
        self.rem = rem
        self.core = core
        self.awake = awake
    }

    public var hasStages: Bool { deep + rem + core > 0 }
    public var asleepHours: Double { asleep / 3600 }
}

/// Tramo de una fase de sueño.
public struct SleepStage: Codable, Equatable, Sendable, Identifiable {
    public enum Kind: Int, Codable, Sendable, CaseIterable {
        case awake = 0, rem = 1, core = 2, deep = 3
        public var name: String { ["Despierto", "REM", "Ligero", "Profundo"][rawValue] }
    }
    public var start: Date
    public var end: Date
    public var kind: Kind
    public var id: Date { start }
    public init(start: Date, end: Date, kind: Kind) {
        self.start = start
        self.end = end
        self.kind = kind
    }
}

/// Intervalo de entrenamiento (se excluye del cálculo de estrés).
public struct Interval: Codable, Equatable, Sendable {
    public var start: Date
    public var end: Date
    public init(start: Date, end: Date) {
        self.start = start
        self.end = end
    }
    public func contains(_ date: Date) -> Bool { date >= start && date <= end }
}

/// Estrés de una hora concreta.
public struct HourStress: Codable, Equatable, Sendable, Identifiable {
    public var hour: Int
    public var value: Int
    public var id: Int { hour }
    public init(hour: Int, value: Int) {
        self.hour = hour
        self.value = value
    }
}

/// Todo lo calculado para un día. Es lo que se guarda y lo que lee el widget.
public struct DayScores: Codable, Equatable, Sendable, Identifiable {
    public var date: Date
    public var hrv: Double?
    public var restingHR: Double?
    public var sleep: SleepSummary?
    public var sleepScore: Int?
    public var recovery: Int?
    public var strain: Double?
    public var stress: Int?
    public var stressByHour: [HourStress]
    public var hrvBaseline: Double?
    public var restingHRBaseline: Double?

    // v2
    public var rmssd: Double?
    public var respiratoryRate: Double?
    public var respiratoryRateBaseline: Double?
    public var spo2: Double?
    public var wristTempDelta: Double?
    /// Lo que necesitabas la noche que acaba este día.
    public var sleepNeed: SleepNeed?
    /// Lo que necesitas la noche siguiente (se muestra hoy).
    public var tonightNeed: SleepNeed?
    public var sleepPerformance: Int?
    public var recommendedBedtime: Date?
    public var stressTimeline: [TimePoint]?
    public var stressMinutes: [Int]?
    /// Tu normal despierto y quieto con el que se compara el estrés de este día.
    public var stressReference: Stress.Reference?
    /// Kcal en 15 minutos a partir de las que ese día no se te considera quieto.
    public var stillEnergy: Double?
    public var battery: [TimePoint]?
    public var zoneMinutes: [Double]?
    public var workouts: [WorkoutInfo]?
    public var load: TrainingLoad?
    public var illnessSignals: [String]?

    // v3
    public var vo2max: Double?
    public var steps: Double?
    public var activeEnergy: Double?
    /// Regularidad de horarios de las últimas 4 noches (0–100).
    public var sleepConsistency: Int?
    public var healthspan: Healthspan?
    /// Pulso medio cada 5 minutos (solo hoy y ayer, para la gráfica).
    public var heartRate5m: [TimePoint]?
    /// Minutos de entrenamiento de fuerza.
    public var strengthMinutes: Double?
    /// Otros datos diarios de Salud (luz del día, peso, grasa, ejercicio…), por identificador.
    public var extras: [String: Double]?
    /// Pasada la medianoche y aún sin dormir: la recuperación saldrá al despertar.
    public var awaitingSleep: Bool?

    public var id: Date { date }
    /// Último valor de la batería del día.
    public var batteryNow: Int? { battery?.last?.value }

    public init(date: Date, hrv: Double? = nil, restingHR: Double? = nil, sleep: SleepSummary? = nil,
                sleepScore: Int? = nil, recovery: Int? = nil, strain: Double? = nil, stress: Int? = nil,
                stressByHour: [HourStress] = [], hrvBaseline: Double? = nil, restingHRBaseline: Double? = nil) {
        self.date = date
        self.hrv = hrv
        self.restingHR = restingHR
        self.sleep = sleep
        self.sleepScore = sleepScore
        self.recovery = recovery
        self.strain = strain
        self.stress = stress
        self.stressByHour = stressByHour
        self.hrvBaseline = hrvBaseline
        self.restingHRBaseline = restingHRBaseline
    }
}

/// Datos en bruto de un día, ya filtrados por fuente.
public struct DayInput: Sendable {
    public var date: Date
    public var hrv: Double?
    public var restingHR: Double?
    public var sleep: SleepSummary?
    public var heartRate: [Sample]
    public var hrvSamples: [Sample]
    public var stepsByHour: [Int: Double]
    public var workouts: [Interval]
    /// Pasos por cuarto de hora (0–95). Si está vacío se usa stepsByHour.
    public var stepsByQuarter: [Int: Double] = [:]
    /// Kcal activas por cuarto de hora: detectan moverse sin dar pasos.
    public var energyByQuarter: [Int: Double] = [:]
    public var workoutInfos: [WorkoutInfo] = []
    public var rmssd: Double?
    public var respiratoryRate: Double?
    public var spo2: Double?
    /// Temperatura de muñeca durmiendo (°C absolutos); la desviación se calcula frente al historial.
    public var wristTemp: Double?
    /// Siestas del día (segundos).
    public var naps: TimeInterval = 0
    public var vo2max: Double?
    /// Pasos y kcal activas del día completo.
    public var steps: Double?
    public var activeEnergy: Double?
    /// Otros datos diarios de Salud, por identificador (p. ej. "bodyFatPercentage" en %).
    public var extras: [String: Double] = [:]

    public init(date: Date, hrv: Double? = nil, restingHR: Double? = nil, sleep: SleepSummary? = nil,
                heartRate: [Sample] = [], hrvSamples: [Sample] = [], stepsByHour: [Int: Double] = [:],
                workouts: [Interval] = []) {
        self.date = date
        self.hrv = hrv
        self.restingHR = restingHR
        self.sleep = sleep
        self.heartRate = heartRate
        self.hrvSamples = hrvSamples
        self.stepsByHour = stepsByHour
        self.workouts = workouts
    }
}

/// Ajustes del usuario que afectan a los cálculos.
public enum Sex: String, Codable, Sendable, CaseIterable {
    case male, female
    public var name: String { self == .male ? "Hombre" : "Mujer" }
}

public struct Profile: Codable, Equatable, Sendable {
    public var age: Int
    public var sleepNeedHours: Double
    public var sex: Sex?
    public init(age: Int = 30, sleepNeedHours: Double = 8) {
        self.age = age
        self.sleepNeedHours = sleepNeedHours
    }
    public var maxHR: Double { 208 - 0.7 * Double(age) }
}

/// Valor en un momento del día (minutos desde las 00:00).
public struct TimePoint: Codable, Equatable, Sendable, Identifiable {
    public var minute: Int
    public var value: Int
    public var id: Int { minute }
    public init(minute: Int, value: Int) {
        self.minute = minute
        self.value = value
    }
}

/// Sueño necesario esta noche y de dónde sale (segundos).
public struct SleepNeed: Codable, Equatable, Sendable {
    public var base: TimeInterval
    public var strain: TimeInterval
    public var debt: TimeInterval
    public var naps: TimeInterval
    public var total: TimeInterval { max(base + strain + debt - naps, base * 0.75) }
    public init(base: TimeInterval, strain: TimeInterval, debt: TimeInterval, naps: TimeInterval) {
        self.base = base
        self.strain = strain
        self.debt = debt
        self.naps = naps
    }
}

/// Entrenamiento con lo necesario para listarlo.
public struct WorkoutInfo: Codable, Equatable, Sendable, Identifiable {
    public var start: Date
    public var end: Date
    public var name: String
    public var kcal: Double?
    public var avgHR: Double?
    public var strain: Double?
    public var id: Date { start }
    public init(start: Date, end: Date, name: String, kcal: Double? = nil, avgHR: Double? = nil, strain: Double? = nil) {
        self.start = start
        self.end = end
        self.name = name
        self.kcal = kcal
        self.avgHR = avgHR
        self.strain = strain
    }
    public var interval: Interval { Interval(start: start, end: end) }
}

/// Carga de entrenamiento: esfuerzo medio de 7 días frente a 28 (ratio agudo:crónico).
public struct TrainingLoad: Codable, Equatable, Sendable {
    public var acute: Double
    public var chronic: Double
    public var ratio: Double { chronic > 0.5 ? acute / chronic : 1 }
    public init(acute: Double, chronic: Double) {
        self.acute = acute
        self.chronic = chronic
    }
    public var label: String {
        switch ratio {
        case ..<0.8: return "Perdiendo forma"
        case ..<1.3: return "Óptima"
        case ..<1.5: return "Alta"
        default: return "Riesgo de sobrecarga"
        }
    }
}

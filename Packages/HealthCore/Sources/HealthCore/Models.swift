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

    public var id: Date { date }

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
public struct Profile: Codable, Equatable, Sendable {
    public var age: Int
    public var sleepNeedHours: Double
    public init(age: Int = 30, sleepNeedHours: Double = 8) {
        self.age = age
        self.sleepNeedHours = sleepNeedHours
    }
    public var maxHR: Double { 208 - 0.7 * Double(age) }
}

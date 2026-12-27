import Foundation

/// Lectura más reciente para "Ahora": estrés en directo, pulso y batería.
public struct LiveState: Codable, Equatable, Sendable {
    /// Estrés de la última lectura. nil si te estabas moviendo, entrenando o no hay pulso.
    public var stress: Int?
    public var heartRate: Double?
    public var battery: Int?
    /// Hora de la última lectura de pulso.
    public var date: Date
    public var moving = false
    /// En la hora siguiente a un entrenamiento (opcional para poder leer lo guardado antes).
    public var recovering: Bool?
    /// Último estrés medido hoy y cuándo. No se borra al moverte ni cuando el reloj tarda en medir.
    public var lastStress: Int?
    public var lastStressDate: Date?

    public init(stress: Int? = nil, heartRate: Double? = nil, battery: Int? = nil, date: Date,
                moving: Bool = false, recovering: Bool? = nil) {
        self.stress = stress
        self.heartRate = heartRate
        self.battery = battery
        self.date = date
        self.moving = moving
        self.recovering = recovering
    }

    public func isFresh(at now: Date = Date()) -> Bool { now.timeIntervalSince(date) < 20 * 60 }

    /// Hace cuánto de la última lectura, en texto corto.
    public func age(at now: Date = Date()) -> String { Self.age(of: date, at: now) }

    public static func age(of date: Date, at now: Date = Date()) -> String {
        let m = Int(now.timeIntervalSince(date) / 60)
        switch m {
        case ..<1: return "ahora"
        case ..<60: return "hace \(m) min"
        case ..<(24 * 60): return "hace \(m / 60) h"
        default: return "sin lecturas"
        }
    }

    /// Estrés de ahora mismo, si la lectura es reciente.
    public func currentStress(at now: Date = Date()) -> Int? { isFresh(at: now) ? stress : nil }

    /// El último estrés medido, solo si es del mismo día que `now`.
    public func lastKnown(at now: Date = Date(), calendar: Calendar = .current) -> (value: Int, date: Date)? {
        guard let lastStress, let lastStressDate, calendar.isDate(lastStressDate, inSameDayAs: now) else { return nil }
        return (lastStress, lastStressDate)
    }

    /// Copia que recuerda el último estrés del día: el de esta lectura, el que ya se sabía
    /// o el último tramo de 15 minutos calculado; el más reciente de los tres.
    public func remembering(_ previous: LiveState?, timeline: [TimePoint], day: Date?, now: Date = Date(),
                            calendar: Calendar = .current) -> LiveState {
        var known: [(value: Int, date: Date)] = []
        if let stress { known.append((stress, date)) }
        for state in [self, previous].compactMap({ $0 }) {
            if let last = state.lastKnown(at: now, calendar: calendar) { known.append(last) }
        }
        if let previous, let s = previous.stress { known.append((s, previous.date)) }
        if let day, let p = timeline.last {
            let end = calendar.startOfDay(for: day).addingTimeInterval(Double(p.minute + 15) * 60)
            known.append((p.value, min(end, now)))
        }
        let latest = known.filter { calendar.isDate($0.date, inSameDayAs: now) }.max { $0.date < $1.date }
        var copy = self
        copy.lastStress = latest?.value
        copy.lastStressDate = latest?.date
        return copy
    }
}

extension Stress {
    /// Entrenando sin que aún esté en Salud (se guarda al acabar): el reloj pasa a medir cada pocos segundos
    /// y el pulso está muy por encima del reposo. Hacen falta las dos cosas: sentado, el reloj mide cada varios minutos.
    public static func looksLikeExercise(recentHR: [Sample], restingHR: Double?, maxHR: Double, at date: Date) -> Bool {
        guard let restingHR, restingHR > 0, maxHR > restingHR else { return false }
        let recent = recentHR.filter { (0...600).contains(date.timeIntervalSince($0.date)) }.map(\.value)
        guard recent.count >= 40, let m = mean(recent) else { return false }
        return m >= restingHR + 0.4 * (maxHR - restingHR)
    }
}

extension Array where Element == DayInput {
    /// Cambia los últimos días por los recién leídos y deja como mucho `count`. nil si quedaría un hueco entre medias:
    /// entonces hay que volver a leerlo todo.
    public func replacingRecent(with recent: [DayInput], keeping count: Int, calendar: Calendar = .current) -> [DayInput]? {
        guard let first = recent.map(\.date).min(), let last = map(\.date).max(),
              let next = calendar.date(byAdding: .day, value: 1, to: last), first <= next else { return nil }
        return Array((filter { $0.date < first } + recent.sorted { $0.date < $1.date }).suffix(count))
    }
}

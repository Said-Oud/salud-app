import Foundation
import HealthCore

/// Datos compartidos entre la app y el widget mediante el App Group.
enum SharedStore {
    /// SideStore renombra los App Groups al firmar y deja los nombres reales en ALTAppGroups.
    static var groupID: String {
        (Bundle.main.object(forInfoDictionaryKey: "ALTAppGroups") as? [String])?.first
            ?? "group.es.saiid.pulso"
    }

    static var defaults: UserDefaults { UserDefaults(suiteName: groupID) ?? .standard }

    static var containerAvailable: Bool {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: groupID) != nil
    }

    private static let daysKey = "days.v1"
    private static let profileKey = "profile.v1"
    private static let demoKey = "demo"

    private static let todayKey = "today.v1"

    /// Todos los días van a un fichero del contenedor compartido: con 90 días y las series de cada uno
    /// pasan de 1 MB, demasiado para UserDefaults (y el widget lo leería entero en cada actualización).
    private static var daysFile: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: groupID)?
            .appendingPathComponent("days.v2.json")
    }

    static func saveDays(_ days: [DayScores]) {
        guard let data = try? JSONEncoder().encode(days) else { return }
        if let url = daysFile, (try? data.write(to: url, options: .atomic)) != nil {
            defaults.removeObject(forKey: daysKey)
        } else {
            defaults.set(data, forKey: daysKey)
        }
        // Copia ligera de hoy para los widgets (sin el pulso de 5 min ni el hipnograma).
        if var today = days.last {
            today.heartRate5m = nil
            today.sleep?.stages = nil
            today.healthspan?.factors = []
            if let small = try? JSONEncoder().encode(today) { defaults.set(small, forKey: todayKey) }
        }
    }

    static func loadDays() -> [DayScores] {
        let data = daysFile.flatMap { try? Data(contentsOf: $0) } ?? defaults.data(forKey: daysKey)
        guard let data, let days = try? JSONDecoder().decode([DayScores].self, from: data) else { return [] }
        return days
    }

    /// El día más reciente, para los widgets. Si no hay copia ligera (versión anterior), lee todo.
    static func loadToday() -> DayScores? {
        if let data = defaults.data(forKey: todayKey), let d = try? JSONDecoder().decode(DayScores.self, from: data) { return d }
        return loadDays().last
    }

    /// Solo si es de hoy: pasada la medianoche, la recuperación y la energía de ayer ya no valen.
    static func loadCurrentDay() -> DayScores? {
        loadToday().flatMap { Calendar.current.isDateInToday($0.date) ? $0 : nil }
    }

    static var profile: Profile {
        get {
            guard let data = defaults.data(forKey: profileKey),
                  let p = try? JSONDecoder().decode(Profile.self, from: data) else { return Profile() }
            return p
        }
        set {
            if let data = try? JSONEncoder().encode(newValue) { defaults.set(data, forKey: profileKey) }
        }
    }

    private static let liveKey = "live.v1"
    private static let journalKey = "journal.v1"

    /// Diario de hábitos: etiquetas de cada día (clave: inicio del día en segundos).
    static var journal: [Date: Set<String>] {
        get {
            guard let raw = defaults.dictionary(forKey: journalKey) as? [String: [String]] else { return [:] }
            var result: [Date: Set<String>] = [:]
            for (k, v) in raw { if let t = Double(k) { result[Date(timeIntervalSince1970: t)] = Set(v) } }
            return result
        }
        set {
            var raw: [String: [String]] = [:]
            for (d, v) in newValue where !v.isEmpty { raw[String(Int(d.timeIntervalSince1970))] = v.sorted() }
            defaults.set(raw, forKey: journalKey)
        }
    }

    static var live: LiveState? {
        get { defaults.data(forKey: liveKey).flatMap { try? JSONDecoder().decode(LiveState.self, from: $0) } }
        set { defaults.set(newValue.flatMap { try? JSONEncoder().encode($0) }, forKey: liveKey) }
    }

    static var demoMode: Bool {
        get { defaults.bool(forKey: demoKey) }
        set { defaults.set(newValue, forKey: demoKey) }
    }
}

/// Lectura más reciente para "Ahora": estrés en directo, pulso y batería.
struct LiveState: Codable, Equatable {
    var stress: Int?
    var heartRate: Double?
    var battery: Int?
    /// Hora de la última lectura de pulso.
    var date: Date
    var moving = false
    /// En la hora siguiente a un entrenamiento (opcional para poder leer lo guardado antes).
    var recovering: Bool?

    /// Hace cuánto de la última lectura, en texto corto.
    var age: String {
        let m = Int(Date.now.timeIntervalSince(date) / 60)
        return m < 1 ? "ahora" : m < 60 ? "hace \(m) min" : "hace \(m / 60) h"
    }
    var isFresh: Bool { Date.now.timeIntervalSince(date) < 20 * 60 }
}

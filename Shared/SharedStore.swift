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

    static func saveDays(_ days: [DayScores]) {
        if let data = try? JSONEncoder().encode(days) { defaults.set(data, forKey: daysKey) }
    }

    static func loadDays() -> [DayScores] {
        guard let data = defaults.data(forKey: daysKey),
              let days = try? JSONDecoder().decode([DayScores].self, from: data) else { return [] }
        return days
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

    /// Hace cuánto de la última lectura, en texto corto.
    var age: String {
        let m = Int(Date.now.timeIntervalSince(date) / 60)
        return m < 1 ? "ahora" : m < 60 ? "hace \(m) min" : "hace \(m / 60) h"
    }
    var isFresh: Bool { Date.now.timeIntervalSince(date) < 20 * 60 }
}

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

    static var demoMode: Bool {
        get { defaults.bool(forKey: demoKey) }
        set { defaults.set(newValue, forKey: demoKey) }
    }
}

import Foundation

/// Último resumen de salud, compartido entre la app y el widget mediante el App Group.
struct HealthSnapshot: Codable, Equatable {
    var hrv: Double?          // ms (SDNN)
    var hrvDate: Date?
    var restingHR: Double?    // lpm
    var updated: Date

    static let empty = HealthSnapshot(hrv: nil, hrvDate: nil, restingHR: nil, updated: .distantPast)
}

enum SharedStore {
    /// SideStore renombra los App Groups al firmar y deja los nombres reales en ALTAppGroups.
    static var groupID: String {
        (Bundle.main.object(forInfoDictionaryKey: "ALTAppGroups") as? [String])?.first
            ?? "group.es.saiid.pulso"
    }

    static var defaults: UserDefaults? { UserDefaults(suiteName: groupID) }

    static var containerAvailable: Bool {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: groupID) != nil
    }

    private static let key = "snapshot"

    static func save(_ snapshot: HealthSnapshot) {
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        defaults?.set(data, forKey: key)
    }

    static func load() -> HealthSnapshot {
        guard let data = defaults?.data(forKey: key),
              let snapshot = try? JSONDecoder().decode(HealthSnapshot.self, from: data) else { return .empty }
        return snapshot
    }
}

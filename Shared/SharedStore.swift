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
    /// Si SideStore instala sin contenedor compartido, va a la carpeta privada de la app.
    private static var daysFile: URL? {
        let fm = FileManager.default
        let folder = fm.containerURL(forSecurityApplicationGroupIdentifier: groupID)
            ?? (try? fm.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true))
        return folder?.appendingPathComponent("days.v2.json")
    }

    // Un solo número raro (infinito, no numérico) haría fallar el guardado de todos los días: se admite como texto.
    private static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.nonConformingFloatEncodingStrategy = .convertToString(positiveInfinity: "inf", negativeInfinity: "-inf", nan: "nan")
        return e
    }()
    private static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.nonConformingFloatDecodingStrategy = .convertFromString(positiveInfinity: "inf", negativeInfinity: "-inf", nan: "nan")
        return d
    }()

    private static let weekKey = "week.v1"
    /// Última semana en pequeño, para el widget grande.
    static var week: [DayLite] {
        get { defaults.data(forKey: weekKey).flatMap { try? decoder.decode([DayLite].self, from: $0) } ?? [] }
        set { defaults.set(try? encoder.encode(newValue), forKey: weekKey) }
    }

    private static let savedAtKey = "days.savedAt"
    /// Cuándo se guardó todo por última vez (se ve en Ajustes › Diagnóstico).
    static var savedAt: Date? { defaults.object(forKey: savedAtKey) as? Date }

    private static let healthReadyKey = "health.ready"
    /// Salud ya se leyó bien alguna vez: al arrancar se puede escuchar sin preguntar antes por los permisos.
    static var healthReady: Bool {
        get { defaults.bool(forKey: healthReadyKey) }
        set { defaults.set(newValue, forKey: healthReadyKey) }
    }

    @discardableResult
    static func saveDays(_ days: [DayScores]) -> Bool {
        guard let data = try? encoder.encode(days) else { return false }
        // Legible con el iPhone bloqueado: los avisos de Salud y los widgets llegan también entonces.
        if let url = daysFile,
           (try? data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])) != nil {
            defaults.removeObject(forKey: daysKey)
        } else {
            defaults.set(data, forKey: daysKey)
        }
        // Copia ligera de hoy para los widgets (sin el pulso de 5 min ni el hipnograma).
        if var today = days.last {
            today.heartRate5m = nil
            today.sleep?.stages = nil
            today.healthspan?.factors = []
            if let small = try? encoder.encode(today) { defaults.set(small, forKey: todayKey) }
        }
        week = days.suffix(7).map { DayLite(date: $0.date, recovery: $0.recovery, stress: $0.stress) }
        defaults.set(Date.now, forKey: savedAtKey)
        return true
    }

    static func loadDays() -> [DayScores] {
        let data = daysFile.flatMap { try? Data(contentsOf: $0) } ?? defaults.data(forKey: daysKey)
        guard let data, let days = try? decoder.decode([DayScores].self, from: data) else { return [] }
        return days
    }

    /// El día más reciente, para los widgets. Si no hay copia ligera (versión anterior), lee todo.
    static func loadToday() -> DayScores? {
        if let data = defaults.data(forKey: todayKey), let d = try? decoder.decode(DayScores.self, from: data) { return d }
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

/// Lo mínimo de cada día para la tira semanal.
struct DayLite: Codable, Identifiable, Equatable {
    var date: Date
    var recovery: Int?
    var stress: Int?
    var id: Date { date }
}

import Foundation

/// Avisos que puede mandar la app.
public enum AlertKind: String, Codable, CaseIterable, Sendable, Identifiable {
    case morning, stress, bedtime, energy, journal
    public var id: String { rawValue }
}

public struct Notice: Equatable, Sendable {
    public var kind: AlertKind
    public var title: String
    public var body: String
    /// Pantalla que abre al tocarlo.
    public var link: String
    /// Cuándo sale; nil es ahora mismo.
    public var date: Date?
}

/// Decide qué avisos tocan. Sin iOS de por medio, para poder probar que avisa cuando debe y no molesta cuando no.
public enum AlertPlanner {
    /// Separación entre dos avisos de estrés.
    static let stressGap: TimeInterval = 4 * 3600

    /// - sent: cuándo salió por última vez cada aviso inmediato.
    /// - journaled: si ya hay hábitos apuntados hoy.
    public static func plan(today: DayScores?, bedtime: Date?, sleepNeed: SleepNeed?, journaled: Bool,
                            enabled: Set<AlertKind>, sent: [AlertKind: Date], now: Date = Date(),
                            calendar: Calendar = .current) -> [Notice] {
        let fresh = today.flatMap { calendar.isDate($0.date, inSameDayAs: now) ? $0 : nil }
        let hour = calendar.component(.hour, from: now)
        func sentToday(_ kind: AlertKind) -> Bool { sent[kind].map { calendar.isDate($0, inSameDayAs: now) } ?? false }
        var out: [Notice] = []

        if enabled.contains(.morning), !sentToday(.morning), let fresh, let a = morning(fresh, now: now) { out.append(a) }

        if enabled.contains(.stress), (8..<23).contains(hour), let fresh,
           now.timeIntervalSince(sent[.stress] ?? .distantPast) >= stressGap,
           let a = stress(fresh, now: now, calendar: calendar) { out.append(a) }

        if enabled.contains(.energy), (10..<22).contains(hour), !sentToday(.energy),
           let level = fresh?.batteryNow, level < 20 {
            out.append(Notice(kind: .energy, title: "Energía al \(level) %",
                             body: "Vas justo por hoy. Baja el ritmo o descansa un rato si puedes.", link: "pulso://ahora"))
        }

        if enabled.contains(.bedtime), let bedtime, let sleepNeed {
            let date = bedtime.addingTimeInterval(-30 * 60)
            // Solo la de esta noche: la de mañana se recalcula mañana.
            if date > now, date.timeIntervalSince(now) < 24 * 3600 {
                out.append(Notice(kind: .bedtime, title: "Ve cerrando el día",
                                 body: "Acuéstate a las \(clock(bedtime, calendar)) para dormir las \(length(sleepNeed.total)) que necesitas.",
                                 link: "pulso://sueno", date: date))
            }
        }

        if enabled.contains(.journal), let tonight = calendar.date(bySettingHour: 21, minute: 30, second: 0, of: now) {
            let date = journaled || tonight <= now ? calendar.date(byAdding: .day, value: 1, to: tonight) : tonight
            out.append(Notice(kind: .journal, title: "¿Qué tal el día?",
                             body: "Apunta tus hábitos en un momento y verás cómo afectan a tu recuperación.",
                             link: "pulso://diario", date: date))
        }
        return out
    }

    /// Al despertar, cuando ya hay recuperación. Pasadas 6 horas ya no es un "buenos días".
    private static func morning(_ day: DayScores, now: Date) -> Notice? {
        guard let recovery = day.recovery, let sleep = day.sleep,
              (0..<(6 * 3600)).contains(now.timeIntervalSince(sleep.end)) else { return nil }
        let advice: String
        switch recovery {
        case 67...: advice = "Buen día para entrenar fuerte."
        case 34..<67: advice = "Muévete, pero sin forzar."
        default: advice = "Hoy toca descansar."
        }
        let warning = (day.illnessSignals ?? []).isEmpty ? "" : " Ojo: varias constantes se salen de lo normal a la vez."
        return Notice(kind: .morning, title: "Recuperación \(recovery) %",
                     body: "Has dormido \(length(sleep.asleep)). \(advice)\(warning)", link: "pulso://recuperacion")
    }

    /// Tres cuartos de hora quieto con el pulso claramente por encima de tu normal, y que siga pasando.
    private static func stress(_ day: DayScores, now: Date, calendar: Calendar) -> Notice? {
        // Mientras tu normal es una estimación, avisar sería adivinar.
        guard let reference = day.stressReference, !reference.estimated else { return nil }
        let start = calendar.startOfDay(for: day.date)
        let minute = Int(now.timeIntervalSince(start) / 60)
        let recent = (day.stressTimeline ?? []).suffix(3)
        guard recent.count == 3, let first = recent.first, let last = recent.last,
              minute - (last.minute + 15) <= 45, last.minute - first.minute <= 60,
              recent.allSatisfy({ $0.value >= 60 }),
              let level = mean(recent.map { Double($0.value) }), level >= 70 else { return nil }
        let pulse = mean((day.heartRate5m ?? []).filter { (first.minute..<(last.minute + 15)).contains($0.minute) }.map { Double($0.value) })
        let detail = pulse.map { "Tu pulso va por \(Int($0.rounded())) y lo normal en ti, quieto, es \(Int(reference.calmHR.rounded())). " } ?? ""
        return Notice(kind: .stress, title: "Llevas un rato con el estrés alto",
                     body: detail + "Un minuto de respiración ayuda a bajarlo.", link: "pulso://estres")
    }

    static func clock(_ date: Date, _ calendar: Calendar) -> String {
        let c = calendar.dateComponents([.hour, .minute], from: date)
        let m = c.minute ?? 0
        return "\(c.hour ?? 0):\(m < 10 ? "0" : "")\(m)"
    }

    static func length(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite, seconds > 0 else { return "0 min" }
        let m = Int((seconds / 60).rounded())
        return m >= 60 ? (m % 60 == 0 ? "\(m / 60) h" : "\(m / 60) h \(m % 60) min") : "\(m) min"
    }
}

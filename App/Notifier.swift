import SwiftUI
import UserNotifications
import HealthCore

/// Avisos en el iPhone. Qué avisar lo decide `AlertPlanner`; aquí se piden los permisos y se envían.
@MainActor
final class Notifier: ObservableObject {
    static let shared = Notifier()

    @Published private(set) var status: UNAuthorizationStatus = .notDetermined
    @Published var enabled: Set<AlertKind> {
        didSet { defaults.set(enabled.map(\.rawValue), forKey: Self.enabledKey) }
    }

    private static let enabledKey = "alerts.enabled"
    private static let sentKey = "alerts.sent"
    nonisolated static let breatheAction = "breathe"
    private let center = UNUserNotificationCenter.current()
    private let defaults = SharedStore.defaults
    private let tapHandler = NotificationTapHandler()

    var allowed: Bool { [.authorized, .provisional, .ephemeral].contains(status) }

    private init() {
        let saved = defaults.stringArray(forKey: Self.enabledKey)
        enabled = saved.map { Set($0.compactMap(AlertKind.init(rawValue:))) } ?? [.morning, .stress, .bedtime]
    }

    /// Al arrancar: si no, tocar un aviso con la app cerrada no abriría su pantalla.
    func start() {
        center.delegate = tapHandler
        let breathe = UNNotificationAction(identifier: Self.breatheAction, title: "Respirar un minuto", options: [.foreground])
        center.setNotificationCategories([
            UNNotificationCategory(identifier: AlertKind.stress.rawValue, actions: [breathe], intentIdentifiers: []),
        ])
        Task { await refreshStatus() }
    }

    func refreshStatus() async {
        status = await center.notificationSettings().authorizationStatus
    }

    func requestPermission() async {
        _ = try? await center.requestAuthorization(options: [.alert, .sound])
        await refreshStatus()
    }

    private var sent: [AlertKind: Date] {
        get {
            var out: [AlertKind: Date] = [:]
            for (k, v) in defaults.dictionary(forKey: Self.sentKey) ?? [:] {
                if let kind = AlertKind(rawValue: k), let date = v as? Date { out[kind] = date }
            }
            return out
        }
        set {
            var raw: [String: Date] = [:]
            for (k, v) in newValue { raw[k.rawValue] = v }
            defaults.set(raw, forKey: Self.sentKey)
        }
    }

    /// Se llama cada vez que hay datos nuevos: manda lo que toque ahora y reprograma lo de esta noche.
    func update(today: DayScores?, bedtime: Date?, sleepNeed: SleepNeed?, journaled: Bool) async {
        await refreshStatus()
        guard allowed else { return }
        let notices = AlertPlanner.plan(today: today, bedtime: bedtime, sleepNeed: sleepNeed, journaled: journaled,
                                        enabled: enabled, sent: sent)
        // Los programados se rehacen siempre: la hora de dormir cambia con el día, y pueden haberse desactivado.
        center.removePendingNotificationRequests(withIdentifiers: AlertKind.allCases.map(\.rawValue))
        // Con la app delante ya lo estás viendo: no hace falta avisar.
        let inUse = UIApplication.shared.applicationState == .active
        for notice in notices {
            if notice.date == nil {
                if inUse, notice.kind == .stress { continue }
                sent[notice.kind] = Date.now
                if inUse { continue }
            }
            await send(notice)
        }
    }

    private func send(_ notice: Notice) async {
        let content = UNMutableNotificationContent()
        content.title = notice.title
        content.body = notice.body
        content.sound = .default
        content.threadIdentifier = notice.kind.rawValue
        content.categoryIdentifier = notice.kind.rawValue
        content.userInfo = ["link": notice.link]
        let trigger = notice.date.map {
            UNCalendarNotificationTrigger(dateMatching: Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: $0),
                                          repeats: false)
        }
        try? await center.add(UNNotificationRequest(identifier: notice.kind.rawValue, content: content, trigger: trigger))
    }

    /// Para comprobar que llegan, sobre todo en una app instalada con SideStore.
    func sendTest() async {
        let content = UNMutableNotificationContent()
        content.title = "Los avisos funcionan"
        content.body = "Así te avisará Pulso. Toca para volver a la app."
        content.sound = .default
        content.userInfo = ["link": "pulso://hoy"]
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 5, repeats: false)
        try? await center.add(UNNotificationRequest(identifier: "test", content: content, trigger: trigger))
    }
}

/// Abre la pantalla del aviso que se toca y enseña los que llegan con la app abierta (el de prueba).
private final class NotificationTapHandler: NSObject, UNUserNotificationCenterDelegate {
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        let link = response.actionIdentifier == Notifier.breatheAction
            ? "pulso://respira" : response.notification.request.content.userInfo["link"] as? String
        if let link, let url = URL(string: link) {
            Task { @MainActor in AppModel.shared.open(url) }
        }
        completionHandler()
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list, .sound])
    }
}

extension AlertKind {
    var name: String {
        switch self {
        case .morning: "Buenos días"
        case .stress: "Estrés alto"
        case .bedtime: "Hora de dormir"
        case .energy: "Energía baja"
        case .journal: "Diario"
        }
    }

    var detail: String {
        switch self {
        case .morning: "Tu recuperación y tu sueño al despertar"
        case .stress: "Si dura 45 minutos estando quieto; como mucho cada 4 horas"
        case .bedtime: "Media hora antes de la hora recomendada"
        case .energy: "Cuando baja del 20 %, una vez al día"
        case .journal: "A las 21:30, si no has apuntado nada"
        }
    }

    var symbol: String {
        switch self {
        case .morning: "sun.max.fill"
        case .stress: "waveform.path.ecg"
        case .bedtime: "moon.stars.fill"
        case .energy: "bolt.fill"
        case .journal: "book.fill"
        }
    }

    var color: Color {
        switch self {
        case .morning: .orange
        case .stress: .red
        case .bedtime: .indigo
        case .energy: .mint
        case .journal: .purple
        }
    }
}

// MARK: - Ajustes y tarjeta de Hoy

struct AlertSettings: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject private var notifier = Notifier.shared
    @Environment(\.openURL) private var openURL
    @State private var tested = false

    var body: some View {
        Section {
            if !notifier.allowed {
                if notifier.status == .denied {
                    Button("Permitir avisos en Ajustes del iPhone") {
                        if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
                    }
                } else {
                    Button("Activar avisos") {
                        Task {
                            await notifier.requestPermission()
                            await model.updateAlerts()
                        }
                    }
                }
            }
            ForEach(AlertKind.allCases) { kind in
                Toggle(isOn: binding(kind)) {
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(kind.name)
                            Text(kind.detail).font(.caption).foregroundStyle(.secondary)
                        }
                    } icon: {
                        Image(systemName: kind.symbol).foregroundStyle(kind.color)
                    }
                }
                .disabled(!notifier.allowed)
            }
            if notifier.allowed {
                Button(tested ? "Llegará en 5 segundos" : "Probar un aviso") {
                    tested = true
                    Task {
                        await notifier.sendTest()
                        try? await Task.sleep(for: .seconds(6))
                        tested = false
                    }
                }
                .disabled(tested)
            }
        } header: {
            Text("Avisos")
        } footer: {
            Text("Pulso mira tus datos cuando iOS le deja, así que alguno puede llegar con retraso. No suenan mientras usas la app.")
        }
        .task { await notifier.refreshStatus() }
    }

    private func binding(_ kind: AlertKind) -> Binding<Bool> {
        Binding {
            notifier.enabled.contains(kind)
        } set: { on in
            if on { notifier.enabled.insert(kind) } else { notifier.enabled.remove(kind) }
            Task { await model.updateAlerts() }
        }
    }
}

/// Se ofrece una vez en Hoy: iOS solo deja preguntar una vez, así que mejor cuando ya se entiende para qué.
struct AlertsCard: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject private var notifier = Notifier.shared
    @AppStorage("alerts.cardDismissed") private var dismissed = false

    var body: some View {
        if notifier.status == .notDetermined, !dismissed, !model.demoMode, model.today?.recovery != nil {
            Card {
                Label("¿Te aviso?", systemImage: "bell.badge.fill").font(.headline)
                Text("Tu recuperación al despertar, si el estrés se queda alto y cuándo acostarte. Se cambia en Ajustes.")
                    .font(.subheadline).foregroundStyle(.secondary)
                HStack {
                    Button("Ahora no") { withAnimation { dismissed = true } }
                        .actionButton(prominent: false)
                    Spacer()
                    Button("Activar avisos") {
                        Task {
                            await notifier.requestPermission()
                            await model.updateAlerts()
                        }
                    }
                    .actionButton()
                }
            }
        }
    }
}

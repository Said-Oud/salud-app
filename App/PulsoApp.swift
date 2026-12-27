import SwiftUI
import HealthKitUI

/// Argumentos de arranque para las capturas automáticas en el simulador (CI):
/// `-demo` datos inventados, `-tab 0|1|2` pestaña inicial, `-detail recovery|strain|sleep|stress` detalle abierto.
enum LaunchOptions {
    static let args = ProcessInfo.processInfo.arguments
    static var demo: Bool { args.contains("-demo") }
    static var tab: Int { value(after: "-tab").flatMap(Int.init) ?? 0 }
    static var detail: Metric? { value(after: "-detail").flatMap(Metric.init(rawValue:)) }
    /// Pantalla abierta al arrancar: una métrica o `edad`, `diario`, `respira`, `salud`.
    static var route: Route? {
        guard let v = value(after: "-detail") else { return nil }
        if let m = Metric(rawValue: v) { return .metric(m) }
        return Route(rawValue: v)
    }
    /// Sección de Hoy a la que bajar: ahora, dia, noche, constantes, estres, carga o fin (`-bottom`).
    static var scroll: String? { args.contains("-bottom") ? "fin" : value(after: "-scroll") }

    static func value(after flag: String) -> String? {
        guard let i = args.firstIndex(of: flag), i + 1 < args.count else { return nil }
        return args[i + 1]
    }
}

/// Pantallas a las que se navega desde Hoy.
enum Route: Hashable {
    case metric(Metric), healthspan, journal, breathe, healthData, widgets

    init?(rawValue: String) {
        switch rawValue {
        case "edad": self = .healthspan
        case "diario": self = .journal
        case "respira": self = .breathe
        case "salud": self = .healthData
        case "widgets": self = .widgets
        default: return nil
        }
    }

    /// Pantallas que abre un widget o un aviso, como `pulso://estres`; `pulso://hoy` vuelve al inicio.
    static func path(for url: URL) -> [Route]? {
        guard url.scheme == "pulso" else { return nil }
        switch url.host() {
        case "estres": return [.metric(.stress)]
        case "ahora": return [.metric(.energy)]
        case "sueno": return [.metric(.sleep)]
        case "recuperacion": return [.metric(.recovery)]
        case "respira": return [.breathe]
        case "diario": return [.journal]
        case "hoy": return []
        default: return nil
        }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        Notifier.shared.start()
        AppModel.shared.startObservingAtLaunch()
        return true
    }
}

@main
struct PulsoApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var model = AppModel.shared
    @AppStorage(AppTheme.storageKey) private var themeRaw = LaunchOptions.value(after: "-theme") ?? AppTheme.suave.rawValue
    private var theme: AppTheme { LaunchOptions.value(after: "-theme").flatMap(AppTheme.init(rawValue:)) ?? AppTheme(rawValue: themeRaw) ?? .suave }
    @AppStorage(AppTheme.glassTintedKey) private var glassTinted = false
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            TabView(selection: $model.tab) {
                Tab("Hoy", systemImage: "heart.text.square.fill", value: 0) { TodayView() }
                Tab("Tendencias", systemImage: "chart.xyaxis.line", value: 1) { TrendsView() }
                Tab("Ajustes", systemImage: "gearshape.fill", value: 2) { SettingsView() }
            }
            .tabBarMinimizeBehavior(theme == .cristal ? .onScrollDown : .automatic)
            .environmentObject(model)
            .environment(\.appTheme, theme)
            .environment(\.glassTinted, glassTinted)
            .preferredColorScheme(theme.colorScheme)
            .fontDesign(theme.fontDesign)
            .onOpenURL { model.open($0) }
            .task { await model.refresh(force: false) }
            .task(id: scenePhase) {
                while scenePhase == .active, !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(60))
                    await model.refreshLive()
                    // La gráfica del día también avanza (y cambia de día a medianoche) con la app abierta.
                    await model.backgroundRefresh()
                }
            }
            // Al volver de Salud (permisos dados a mano) se recarga solo.
            .onChange(of: scenePhase) { _, phase in
                guard phase == .active else { return }
                Task {
                    if model.needsAuthorization { await model.refresh() } else {
                        await model.refreshLive(force: true)
                        await model.backgroundRefresh()
                    }
                }
            }
            .healthDataAccessRequest(store: model.health.store, readTypes: model.health.readTypes,
                                     trigger: model.authTrigger) { result in
                Task { @MainActor in
                    if case .failure(let error) = result { model.message = "Salud: \(error.localizedDescription)" }
                    await model.refresh()
                }
            }
        }
    }
}

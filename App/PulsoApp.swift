import SwiftUI
import HealthKitUI

/// Argumentos de arranque para las capturas automáticas en el simulador (CI):
/// `-demo` datos inventados, `-tab 0|1|2` pestaña inicial, `-detail recovery|strain|sleep|stress` detalle abierto.
enum LaunchOptions {
    static let args = ProcessInfo.processInfo.arguments
    static var demo: Bool { args.contains("-demo") }
    static var tab: Int { value(after: "-tab").flatMap(Int.init) ?? 0 }
    static var detail: Metric? { value(after: "-detail").flatMap(Metric.init(rawValue:)) }
    /// Sección de Hoy a la que bajar: ahora, dia, noche, constantes, estres, carga o fin (`-bottom`).
    static var scroll: String? { args.contains("-bottom") ? "fin" : value(after: "-scroll") }

    private static func value(after flag: String) -> String? {
        guard let i = args.firstIndex(of: flag), i + 1 < args.count else { return nil }
        return args[i + 1]
    }
}

@main
struct PulsoApp: App {
    @StateObject private var model = AppModel()
    @State private var tab = LaunchOptions.tab
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            TabView(selection: $tab) {
                Tab("Hoy", systemImage: "heart.text.square.fill", value: 0) { TodayView() }
                Tab("Tendencias", systemImage: "chart.xyaxis.line", value: 1) { TrendsView() }
                Tab("Ajustes", systemImage: "gearshape.fill", value: 2) { SettingsView() }
            }
            .environmentObject(model)
            .task { await model.refresh() }
            .task(id: scenePhase) {
                while scenePhase == .active, !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(60))
                    await model.refreshLive()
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
                Task {
                    if case .failure(let error) = result { model.message = "Salud: \(error.localizedDescription)" }
                    await model.refresh()
                }
            }
        }
    }
}

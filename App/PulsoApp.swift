import SwiftUI
import HealthKitUI

@main
struct PulsoApp: App {
    @StateObject private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            TabView {
                Tab("Hoy", systemImage: "heart.text.square.fill") { TodayView() }
                Tab("Tendencias", systemImage: "chart.xyaxis.line") { TrendsView() }
                Tab("Ajustes", systemImage: "gearshape.fill") { SettingsView() }
            }
            .environmentObject(model)
            .task { await model.refresh() }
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

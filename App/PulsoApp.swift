import SwiftUI
import WidgetKit
import WatchConnectivity

@main
struct PulsoApp: App {
    var body: some Scene {
        WindowGroup { ContentView() }
    }
}

@MainActor
final class AppModel: NSObject, ObservableObject, WCSessionDelegate {
    @Published var snapshot = SharedStore.load()
    @Published var message = ""
    @Published var watchPaired = false
    @Published var watchAppInstalled = false

    private let reader = HealthReader()

    override init() {
        super.init()
        if WCSession.isSupported() {
            WCSession.default.delegate = self
            WCSession.default.activate()
        }
    }

    func refresh() async {
        guard HealthReader.isAvailable else { message = "HealthKit no disponible"; return }
        do {
            try await reader.requestAuthorization()
            snapshot = try await reader.snapshot()
            SharedStore.save(snapshot)
            WidgetCenter.shared.reloadAllTimelines()
            message = "Actualizado"
        } catch {
            message = "Error: \(error.localizedDescription)"
        }
    }

    nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        let paired = session.isPaired
        let installed = session.isWatchAppInstalled
        Task { @MainActor in
            self.watchPaired = paired
            self.watchAppInstalled = installed
        }
    }
    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}
    nonisolated func sessionDidDeactivate(_ session: WCSession) { session.activate() }
}

struct ContentView: View {
    @StateObject private var model = AppModel()

    var body: some View {
        NavigationStack {
            List {
                Section("Hoy") {
                    metric("HRV", model.snapshot.hrv.map { "\(Int($0)) ms" })
                    metric("FC en reposo", model.snapshot.restingHR.map { "\(Int($0)) lpm" })
                    if let date = model.snapshot.hrvDate {
                        metric("Última HRV", date.formatted(date: .abbreviated, time: .shortened))
                    }
                }
                Section {
                    Button("Leer de Salud") { Task { await model.refresh() } }
                    if !model.message.isEmpty { Text(model.message).foregroundStyle(.secondary) }
                }
                Section("Diagnóstico (fase 0)") {
                    metric("Bundle ID", Bundle.main.bundleIdentifier)
                    metric("App Group", SharedStore.groupID)
                    metric("Contenedor compartido", SharedStore.containerAvailable ? "sí" : "no")
                    metric("HealthKit", HealthReader.isAvailable ? "sí" : "no")
                    metric("Reloj emparejado", model.watchPaired ? "sí" : "no")
                    metric("App del reloj instalada", model.watchAppInstalled ? "sí" : "no")
                }
            }
            .navigationTitle("Pulso")
            .task { await model.refresh() }
        }
    }

    private func metric(_ title: String, _ value: String?) -> some View {
        LabeledContent(title, value: value ?? "—")
    }
}

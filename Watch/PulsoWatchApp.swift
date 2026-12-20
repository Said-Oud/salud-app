import SwiftUI

@main
struct PulsoWatchApp: App {
    var body: some Scene {
        WindowGroup { WatchContentView() }
    }
}

struct WatchContentView: View {
    @State private var snapshot = HealthSnapshot.empty
    @State private var message = ""
    private let reader = HealthReader()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                Text("HRV").font(.caption).foregroundStyle(.secondary)
                Text(snapshot.hrv.map { "\(Int($0)) ms" } ?? "—").font(.title2.bold())
                Text("Reposo").font(.caption).foregroundStyle(.secondary)
                Text(snapshot.restingHR.map { "\(Int($0)) lpm" } ?? "—").font(.title3)
                Button("Leer") { Task { await load() } }
                if !message.isEmpty { Text(message).font(.footnote).foregroundStyle(.secondary) }
            }
        }
        .task { await load() }
    }

    private func load() async {
        do {
            try await reader.requestAuthorization()
            snapshot = try await reader.snapshot()
            message = "OK"
        } catch {
            message = error.localizedDescription
        }
    }
}

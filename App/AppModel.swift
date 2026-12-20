import Foundation
import SwiftUI
import UIKit
import WidgetKit
import HealthCore

@MainActor
final class AppModel: ObservableObject {
    @Published var days: [DayScores] = SharedStore.loadDays()
    @Published var isLoading = false
    /// Paso en curso mientras carga ("Pidiendo permiso…", "Leyendo Salud…").
    @Published var status: String?
    @Published var message: String?
    /// Falta dar permiso: la pantalla muestra el botón que abre la ventana de Salud.
    @Published var needsAuthorization = false
    @Published var authTrigger = false
    /// La ventana de permisos no apareció (pasa con apps instaladas con SideStore): se explica cómo darlos a mano.
    @Published var authSheetFailed = false
    @Published var profile = SharedStore.profile {
        didSet { SharedStore.profile = profile }
    }
    @Published var demoMode = SharedStore.demoMode || LaunchOptions.demo {
        didSet {
            SharedStore.demoMode = demoMode
            Task { await refresh() }
        }
    }

    let health = HealthKitService()
    private var observing = false
    private var lastRefresh = Date.distantPast

    /// Pide la ventana de permisos; si en 3 s la app sigue activa y sin permiso, es que no se ha mostrado.
    func requestAuthorization() {
        authTrigger.toggle()
        Task {
            try? await Task.sleep(for: .seconds(3))
            if needsAuthorization, UIApplication.shared.applicationState == .active { authSheetFailed = true }
        }
    }

    var today: DayScores? { days.last }
    var yesterday: DayScores? { days.dropLast().last }

    func refresh() async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false; status = nil; lastRefresh = .now }

        if demoMode {
            apply(ScoreEngine.compute(DemoData.inputs(), profile: profile))
            message = "Modo demo: datos inventados"
            return
        }
        guard HealthKitService.isAvailable else { message = "Salud no está disponible en este dispositivo"; return }
        do {
            status = "Comprobando permisos…"
            if await health.needsAuthorization() {
                needsAuthorization = true
                message = nil
                return
            }
            needsAuthorization = false
            status = "Leyendo tus datos de Salud…"
            let inputs = try await health.loadInputs()
            status = "Calculando…"
            let profile = self.profile
            let computed = await Task.detached(priority: .userInitiated) {
                ScoreEngine.compute(inputs, profile: profile)
            }.value
            healthLog.notice("Calculados \(computed.count) días; HRV hoy: \(computed.last?.hrv ?? -1)")
            apply(computed)
            message = computed.last?.hrv == nil
                ? "Sin HRV de anoche. Revisa en Salud > Compartir > Apps > Pulso que todo esté activado."
                : nil
            startObserving()
        } catch {
            healthLog.error("Error: \(error.localizedDescription, privacy: .public)")
            message = "Error al leer Salud: \(error.localizedDescription)"
        }
    }

    private func apply(_ computed: [DayScores]) {
        days = computed
        SharedStore.saveDays(computed)
        WidgetCenter.shared.reloadAllTimelines()
    }

    private func startObserving() {
        guard !observing else { return }
        observing = true
        health.observeChanges { [weak self] in
            await self?.backgroundRefresh()
        }
    }

    /// Salud avisa de cada tipo por separado: se agrupan y como mucho se recalcula una vez por minuto.
    private func backgroundRefresh() async {
        guard !demoMode, !isLoading, Date.now.timeIntervalSince(lastRefresh) > 60 else { return }
        isLoading = true
        defer { isLoading = false; lastRefresh = .now }
        guard let inputs = try? await health.loadInputs() else { return }
        let profile = self.profile
        apply(await Task.detached { ScoreEngine.compute(inputs, profile: profile) }.value)
    }
}

/// 60 días de datos plausibles para ver la interfaz sin datos reales.
enum DemoData {
    static func inputs() -> [DayInput] {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        var rng = SeededRandom(seed: 42) // siempre los mismos datos: capturas comparables
        return (0...60).reversed().compactMap { offset -> DayInput? in
            guard let day = calendar.date(byAdding: .day, value: -offset, to: today) else { return nil }
            let wave = sin(Double(offset) / 4)
            let hrv = 52 + 9 * wave + Double.random(in: -6...6, using: &rng)
            let rhr = 57 - 2 * wave + Double.random(in: -2...2, using: &rng)
            let bed = day.addingTimeInterval(-Double.random(in: 1.0...2.5, using: &rng) * 3600)
            let asleep = Double.random(in: 6.0...8.4, using: &rng) * 3600
            let sleep = SleepSummary(start: bed, end: bed + asleep + 1800, inBed: asleep + 1800, asleep: asleep,
                                     deep: asleep * 0.17, rem: asleep * 0.22, core: asleep * 0.61, awake: 1800)
            var hr: [Sample] = []
            var hrvSamples: [Sample] = []
            if offset < 14 {
                for minute in stride(from: 7 * 60, to: 23 * 60, by: 5) {
                    let t = day.addingTimeInterval(Double(minute) * 60)
                    let workout = (18 * 60..<19 * 60).contains(minute) && offset % 2 == 0
                    let base = workout ? 150.0 : 68 + 10 * sin(Double(minute) / 90)
                    hr.append(Sample(date: t, value: base + Double.random(in: -5...5, using: &rng)))
                }
                for hour in stride(from: 8, to: 23, by: 3) {
                    hrvSamples.append(Sample(date: day.addingTimeInterval(Double(hour) * 3600 + 900),
                                             value: hrv + Double.random(in: -15...10, using: &rng)))
                }
            }
            return DayInput(date: day, hrv: hrv, restingHR: rhr, sleep: sleep, heartRate: hr,
                            hrvSamples: hrvSamples, stepsByHour: [18: offset % 2 == 0 ? 3000 : 200])
        }
    }
}

/// Generador con semilla (SplitMix64) para que el modo demo dé siempre lo mismo.
struct SeededRandom: RandomNumberGenerator {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}

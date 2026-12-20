import Foundation
import SwiftUI
import UIKit
import WidgetKit
import HealthKit
import HealthCore

@MainActor
final class AppModel: ObservableObject {
    @Published var days: [DayScores] = SharedStore.loadDays()
    @Published var live: LiveState? = SharedStore.live
    @Published var isLoading = false
    /// Paso en curso mientras carga ("Comprobando permisos…", "Leyendo Salud…").
    @Published var status: String?
    @Published var message: String?
    /// Falta dar permiso: la pantalla muestra la tarjeta para darlo.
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
    private var lastLive = Date.distantPast

    var today: DayScores? { days.last }
    var yesterday: DayScores? { days.dropLast().last }

    /// Pide la ventana de permisos; si en 3 s la app sigue activa y sin permiso, es que no se ha mostrado.
    func requestAuthorization() {
        authTrigger.toggle()
        Task {
            try? await Task.sleep(for: .seconds(3))
            if needsAuthorization, UIApplication.shared.applicationState == .active { authSheetFailed = true }
        }
    }

    // MARK: Carga completa

    func refresh() async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false; status = nil; lastRefresh = .now }

        if demoMode {
            let inputs = DemoData.inputs()
            let computed = ScoreEngine.compute(inputs, profile: profile)
            apply(computed)
            // "Ahora" en demo: la última lectura de pulso del día y su estrés, para que cuadren.
            let lastHR = inputs.last?.heartRate.last { $0.date <= .now }
            let live = lastHR.flatMap { hr in
                Stress.now(recentHR: [hr], recentHRV: [], recentSteps: 0, restingHR: computed.last?.restingHR,
                           hrvHistory: computed.dropLast().compactMap(\.hrv), at: hr.date)
            }
            setLive(LiveState(stress: live, heartRate: lastHR?.value, battery: computed.last?.batteryNow,
                              date: lastHR?.date ?? .now))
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
            authSheetFailed = false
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
                ? "Sin HRV de anoche: lleva el reloj al dormir para calcular la recuperación."
                : nil
            await refreshLive(force: true)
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

    // MARK: Estrés en directo

    /// Estrés con las lecturas de los últimos 15 minutos. Se llama cada minuto con la app abierta
    /// y cuando Salud avisa de pulso nuevo.
    func refreshLive(force: Bool = false) async {
        guard !demoMode, !needsAuthorization, force || Date.now.timeIntervalSince(lastLive) > 50 else { return }
        lastLive = .now
        guard let r = try? await health.liveReadings() else { return }
        let hrvHistory = days.suffix(61).dropLast().compactMap(\.hrv)
        let stress = Stress.now(recentHR: r.heartRate, recentHRV: r.hrv, recentSteps: r.steps,
                                restingHR: today?.restingHR ?? today?.restingHRBaseline, hrvHistory: hrvHistory)
        let last = r.heartRate.last
        setLive(LiveState(stress: stress, heartRate: last?.value, battery: today?.batteryNow,
                          date: last?.date ?? .now, moving: r.steps > 120))
    }

    private func setLive(_ state: LiveState) {
        live = state
        SharedStore.live = state
        WidgetCenter.shared.reloadTimelines(ofKind: "PulsoAhora")
    }

    private func startObserving() {
        guard !observing else { return }
        observing = true
        health.observeChanges { [weak self] type in
            if type == HKQuantityType(.heartRate) {
                await self?.refreshLive()
            } else {
                await self?.backgroundRefresh()
            }
        }
    }

    /// Salud avisa de cada tipo por separado: se agrupan y como mucho se recalcula una vez cada 5 minutos.
    func backgroundRefresh() async {
        guard !demoMode, !isLoading, Date.now.timeIntervalSince(lastRefresh) > 300 else { return }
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
            let trains = offset % 2 == 0
            var hr: [Sample] = []
            var hrvSamples: [Sample] = []
            var steps: [Int: Double] = [:]
            for minute in stride(from: 7 * 60, to: 23 * 60, by: 5) {
                let t = day.addingTimeInterval(Double(minute) * 60)
                let workout = trains && (18 * 60..<19 * 60).contains(minute)
                let base = workout ? 150 + 10 * sin(Double(minute) / 7) : 66 + 14 * max(0, sin(Double(minute) / 70))
                hr.append(Sample(date: t, value: base + Double.random(in: -4...4, using: &rng)))
            }
            for hour in stride(from: 8, to: 23, by: 2) {
                hrvSamples.append(Sample(date: day.addingTimeInterval(Double(hour) * 3600 + 900),
                                         value: hrv + Double.random(in: -15...10, using: &rng)))
            }
            for q in [32, 33, 50, 51, 52, 70] { steps[q] = Double.random(in: 300...900, using: &rng) }
            var input = DayInput(date: day, hrv: hrv, restingHR: rhr, sleep: sleep, heartRate: hr, hrvSamples: hrvSamples)
            input.stepsByQuarter = steps
            input.respiratoryRate = 14.2 + Double.random(in: -0.4...0.4, using: &rng)
            input.spo2 = Double.random(in: 95...98, using: &rng)
            input.wristTemp = 34.6 + Double.random(in: -0.2...0.2, using: &rng)
            input.rmssd = offset < 7 ? hrv * 1.15 : nil
            input.naps = offset % 9 == 3 ? 1500 : 0
            if trains {
                input.workoutInfos = [WorkoutInfo(start: day + 18 * 3600, end: day + 19 * 3600,
                                                  name: offset % 4 == 0 ? "Carrera" : "Fuerza",
                                                  kcal: Double.random(in: 380...620, using: &rng))]
            }
            return input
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

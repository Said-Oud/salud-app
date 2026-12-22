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
    @Published var journal: [Date: Set<String>] = SharedStore.journal
    @Published var isLoading = false
    /// Pantallas abiertas en Hoy; aquí para que un widget pueda abrir la suya desde cualquier pestaña.
    @Published var todayPath: [Route] = LaunchOptions.route.map { [$0] } ?? []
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

    /// Diario que se muestra: el real o, en modo demo, uno inventado coherente con los datos.
    var journalEntries: [Date: Set<String>] { demoMode ? DemoData.journal(days) : journal }

    var journalImpact: [JournalImpact] {
        var recovery: [Date: Int] = [:]
        for d in days { if let r = d.recovery { recovery[d.date] = r } }
        return Journal.impact(entries: journalEntries, recovery: recovery)
    }

    func toggle(_ tag: String, on day: Date) {
        let d = Calendar.current.startOfDay(for: day)
        var set = journal[d] ?? []
        if set.contains(tag) { set.remove(tag) } else { set.insert(tag) }
        journal[d] = set
        SharedStore.journal = journal
    }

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
            let profile = self.profile
            let inputs = await Task.detached(priority: .userInitiated) { DemoData.inputs() }.value
            let computed = await Task.detached(priority: .userInitiated) { ScoreEngine.compute(inputs, profile: profile) }.value
            apply(computed)
            // "Ahora" en demo: la última lectura de pulso del día y su estrés, para que cuadren.
            let lastHR = inputs.last?.heartRate.last { $0.date <= .now }
            // Igual que con datos reales: durante un entreno y la hora siguiente, el pulso alto no es estrés.
            let recovering = lastHR.map { hr in
                Stress.isRecovering(from: (computed.last?.workouts ?? []).map(\.interval), at: hr.date)
            } ?? false
            let live = recovering ? nil : lastHR.flatMap { hr in
                Stress.now(recentHR: [hr], recentHRV: [], recentSteps: 0, restingHR: computed.last?.restingHR,
                           reference: computed.last?.stressReference, at: hr.date)
            }
            setLive(LiveState(stress: live, heartRate: lastHR?.value, battery: computed.last?.batteryNow,
                              date: lastHR?.date ?? .now, recovering: recovering))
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
            // Edad y sexo de la ficha médica de Salud, si están puestos.
            let ch = health.characteristics()
            if let age = ch.age, age != profile.age { profile.age = age }
            if let sex = ch.sex, sex != profile.sex { profile.sex = sex }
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
        // Codificar y escribir 90 días lleva su tiempo: fuera del hilo principal para no dar tirones.
        saveTask?.cancel()
        saveTask = Task.detached(priority: .utility) {
            SharedStore.saveDays(computed)
            guard !Task.isCancelled else { return }
            WidgetCenter.shared.reloadAllTimelines()
        }
    }
    private var saveTask: Task<Void, Never>?

    // MARK: Estrés en directo

    /// Estrés con las lecturas de los últimos 15 minutos. Se llama cada minuto con la app abierta
    /// y cuando Salud avisa de pulso nuevo.
    func refreshLive(force: Bool = false) async {
        guard !demoMode, !needsAuthorization, force || Date.now.timeIntervalSince(lastLive) > 50 else { return }
        lastLive = .now
        guard let r = try? await health.liveReadings() else { return }
        let recovering = Stress.isRecovering(from: (today?.workouts ?? []).map(\.interval), at: .now)
        let stress = recovering ? nil : Stress.now(
            recentHR: r.heartRate, recentHRV: r.hrv, recentSteps: r.steps,
            restingHR: today?.restingHR ?? today?.restingHRBaseline, reference: today?.stressReference)
        let last = r.heartRate.last
        setLive(LiveState(stress: stress, heartRate: last?.value, battery: today?.batteryNow,
                          date: last?.date ?? .now, moving: r.steps > 120, recovering: recovering))
    }

    private func setLive(_ state: LiveState) {
        live = state
        SharedStore.live = state
        WidgetCenter.shared.reloadTimelines(ofKind: "PulsoAhora")
        WidgetCenter.shared.reloadTimelines(ofKind: "PulsoEstres")
    }

    private func startObserving() {
        guard !observing else { return }
        observing = true
        health.observeChanges { [weak self] type in
            if type == HKQuantityType(.heartRate) {
                await self?.refreshLive()
                // Con la app en segundo plano, recalcula también la línea de estrés del día para el widget.
                if await UIApplication.shared.applicationState != .active { await self?.backgroundRefresh() }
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
            input.steps = Double.random(in: 5500...12500, using: &rng)
            input.activeEnergy = Double.random(in: 350...850, using: &rng)
            input.vo2max = 44 + Double(60 - offset) * 0.03
            input.extras = [
                "timeInDaylight": Double.random(in: 15...95, using: &rng),
                "appleExerciseTime": trains ? Double.random(in: 50...75, using: &rng) : Double.random(in: 5...25, using: &rng),
                "appleStandTime": Double.random(in: 120...260, using: &rng),
                "distanceWalkingRunning": Double.random(in: 4...11, using: &rng),
                "flightsClimbed": Double(Int.random(in: 2...14, using: &rng)),
                "basalEnergyBurned": Double.random(in: 1650...1750, using: &rng),
                "walkingHeartRateAverage": Double.random(in: 92...102, using: &rng),
                "heartRateRecoveryOneMinute": Double.random(in: 24...32, using: &rng),
                "bodyMass": 76.5 - Double(60 - offset) * 0.02,
                "bodyFatPercentage": 17.8 - Double(60 - offset) * 0.01,
                "leanBodyMass": 62.8,
                "mindfulMinutes": offset % 3 == 0 ? 10 : 0,
                "sleepingBreathingDisturbances": Double.random(in: 1...4, using: &rng),
                "environmentalAudioExposure": Double.random(in: 58...72, using: &rng),
                "headphoneAudioExposure": Double.random(in: 60...76, using: &rng),
                "dietaryCaffeine": Double.random(in: 80...240, using: &rng),
                "dietaryWater": Double.random(in: 1200...2400, using: &rng),
                "walkingSpeed": Double.random(in: 4.8...5.6, using: &rng),
                "walkingSteadiness": 98,
            ]
            input.sleep?.stages = stages(from: sleep.start, to: sleep.end, rng: &rng)
            if trains {
                input.workoutInfos = [WorkoutInfo(start: day + 18 * 3600, end: day + 19 * 3600,
                                                  name: offset % 4 == 0 ? "Carrera" : "Fuerza",
                                                  kcal: Double.random(in: 380...620, using: &rng))]
            }
            return input
        }
    }
}

extension DemoData {
    /// Ciclos de ~90 min: más profundo al principio de la noche y más REM al final.
    static func stages(from start: Date, to end: Date, rng: inout SeededRandom) -> [SleepStage] {
        var result: [SleepStage] = []
        var t = start
        var cycle = 0
        while t < end {
            let deep = max(5, 28 - cycle * 7), rem = 10 + cycle * 6
            let plan: [(SleepStage.Kind, Int)] = [(.core, 25), (.deep, deep), (.core, 15), (.rem, rem)]
                + (Bool.random(using: &rng) ? [(.awake, 4)] : [])
            for (kind, minutes) in plan where t < end {
                let next = min(end, t.addingTimeInterval(Double(minutes + Int.random(in: -3...3, using: &rng)) * 60))
                result.append(SleepStage(start: t, end: next, kind: kind))
                t = next
            }
            cycle += 1
        }
        return result
    }

    /// Diario inventado: los días con alcohol o pantallas suelen ir antes de recuperaciones bajas.
    static func journal(_ days: [DayScores]) -> [Date: Set<String>] {
        var rng = SeededRandom(seed: 7)
        var result: [Date: Set<String>] = [:]
        for (d, next) in zip(days, days.dropFirst()).suffix(40) {
            guard let r = next.recovery else { continue }
            var tags: Set<String> = []
            if r < 55, Double.random(in: 0...1, using: &rng) < 0.7 { tags.insert("Alcohol") }
            if r < 60, Double.random(in: 0...1, using: &rng) < 0.6 { tags.insert("Pantallas en la cama") }
            if r > 62, Double.random(in: 0...1, using: &rng) < 0.7 { tags.insert("Meditación") }
            if r > 58, Double.random(in: 0...1, using: &rng) < 0.5 { tags.insert("Lectura antes de dormir") }
            if Double.random(in: 0...1, using: &rng) < 0.4 { tags.insert("Cafeína por la tarde") }
            if tags.isEmpty { tags.insert("Luz solar por la mañana") }
            result[d.date] = tags
        }
        return result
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

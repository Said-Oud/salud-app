import Foundation
import SwiftUI
import UIKit
import WidgetKit
import HealthKit
import HealthCore

@MainActor
final class AppModel: ObservableObject {
    /// Única: la usan la interfaz y los avisos de Salud, que pueden llegar sin ninguna ventana abierta.
    static let shared = AppModel()

    /// Días que se muestran y se guardan (hoy y los 90 anteriores).
    nonisolated private static let shownDays = 91

    @Published var days: [DayScores] = LaunchOptions.demo || SharedStore.demoMode ? [] : SharedStore.loadDays()
    @Published var live: LiveState? = LaunchOptions.demo || SharedStore.demoMode ? nil : SharedStore.live
    @Published var journal: [Date: Set<String>] = SharedStore.journal
    @Published var isLoading = false
    /// Pantallas abiertas en Hoy; aquí para que un widget pueda abrir la suya desde cualquier pestaña.
    @Published var todayPath: [Route] = LaunchOptions.route.map { [$0] } ?? []
    @Published var tab = LaunchOptions.tab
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
            // Los datos inventados nunca se guardan: al salir vuelven los tuyos.
            if !demoMode {
                days = SharedStore.loadDays()
                live = SharedStore.live
                message = nil
            }
            Task { await refresh() }
        }
    }

    let health = HealthKitService()
    private var observing = false
    private var lastRefresh = Date.distantPast
    /// Datos en bruto ya leídos: después solo se releen los últimos días.
    private var inputs: [DayInput] = []
    private var lastFullLoad = Date.distantPast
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

    /// Abre la pantalla de un widget o de un aviso.
    func open(_ url: URL) {
        guard let path = Route.path(for: url) else { return }
        todayPath = path
        tab = 0
    }

    func updateAlerts() async {
        guard !demoMode else { return }
        await Notifier.shared.update(today: today, bedtime: tonightBedtime, sleepNeed: tonightNeed,
                                     journaled: !(journal[Calendar.current.startOfDay(for: .now)] ?? []).isEmpty)
    }

    var today: DayScores? { days.last }
    var yesterday: DayScores? { days.dropLast().last }

    /// La noche que viene. De madrugada y sin dormir aún, es la que se calculó ayer.
    var tonightNeed: SleepNeed? { today?.awaitingSleep == true ? today?.sleepNeed : today?.tonightNeed }
    var tonightBedtime: Date? { today?.awaitingSleep == true ? yesterday?.recommendedBedtime : today?.recommendedBedtime }

    /// Pide la ventana de permisos; si en 3 s la app sigue activa y sin permiso, es que no se ha mostrado.
    func requestAuthorization() {
        authTrigger.toggle()
        Task {
            try? await Task.sleep(for: .seconds(3))
            if needsAuthorization, UIApplication.shared.applicationState == .active { authSheetFailed = true }
        }
    }

    // MARK: Cargas

    private var running: Task<Void, Never>?

    /// Una carga cada vez. Si llega otra mientras tanto, espera su turno en vez de perderse.
    private func exclusive(_ work: @escaping @MainActor () async -> Void) async {
        let previous = running
        let task = Task { @MainActor in
            await previous?.value
            await work()
        }
        running = task
        await task.value
    }

    /// Carga completa, la que se pide desde la interfaz. Sin `force`, aprovecha lo leído hace menos de un minuto.
    func refresh(force: Bool = true) async {
        await exclusive { await self.fullRefresh(force: force) }
    }

    /// Relee los últimos días y recalcula. Como mucho una vez cada 5 minutos, salvo que haya cambiado el día.
    func backgroundRefresh() async {
        await exclusive { await self.update() }
    }

    private func fullRefresh(force: Bool) async {
        isLoading = true
        defer { isLoading = false; status = nil }

        if demoMode {
            await loadDemo()
            return
        }
        guard HealthKitService.isAvailable else { message = "Salud no está disponible en este dispositivo"; return }
        let time = BackgroundTime("Leer Salud")
        defer { time.end() }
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
            if force || Date.now.timeIntervalSince(lastFullLoad) > 60 { try await loadInputs(full: true) }
            status = "Calculando…"
            let computed = await compute()
            guard !demoMode else { return } // lo han activado mientras cargaba: va detrás en la cola
            healthLog.notice("Calculados \(computed.count) días; HRV hoy: \(computed.last?.hrv ?? -1)")
            days = computed
            lastRefresh = .now
            message = computed.last?.hrv == nil && computed.last?.awaitingSleep != true
                ? "Sin HRV de anoche: lleva el reloj al dormir para calcular la recuperación."
                : nil
            SharedStore.healthReady = true
            startObserving()
            await refreshLive(force: true)
            await save(computed)
            await updateAlerts()
        } catch {
            guard !demoMode else { return }
            healthLog.error("Error: \(error.localizedDescription, privacy: .public)")
            message = "Error al leer Salud: \(error.localizedDescription)"
        }
    }

    private func update() async {
        guard !demoMode, !needsAuthorization else { return }
        let newDay = !(today.map { Calendar.current.isDateInToday($0.date) } ?? false)
        guard newDay || Date.now.timeIntervalSince(lastRefresh) > 300 else { return }
        do {
            try await loadInputs(full: Date.now.timeIntervalSince(lastFullLoad) > 6 * 3600)
        } catch {
            // Por ejemplo, con el iPhone bloqueado. Se queda lo guardado y se reintenta con el próximo aviso.
            healthLog.notice("Sin acceso a Salud: \(error.localizedDescription, privacy: .public)")
            return
        }
        let computed = await compute()
        guard !demoMode else { return }
        days = computed
        lastRefresh = .now
        if let live { setLive(live) } // el último tramo calculado puede ser más nuevo que la última lectura
        await save(computed)
        await updateAlerts()
    }

    private func loadInputs(full: Bool) async throws {
        if !full, !inputs.isEmpty,
           let merged = inputs.replacingRecent(with: try await health.loadInputs(days: 2), keeping: Self.loadedDays) {
            inputs = merged
            return
        }
        inputs = try await health.loadInputs(days: Self.loadedDays - 1)
        lastFullLoad = .now
    }

    /// Se leen 3 semanas más de las que se muestran: así el estrés de un día se compara siempre con tu normal
    /// de entonces y no cambia de un día para otro.
    nonisolated private static let loadedDays = shownDays + Stress.referenceDays

    private func compute() async -> [DayScores] {
        let inputs = self.inputs, profile = self.profile
        return await Task.detached(priority: .userInitiated) {
            Array(ScoreEngine.compute(inputs, profile: profile).suffix(Self.shownDays))
        }.value
    }

    private var saveTask: Task<Void, Never>?

    /// Escribe fuera del hilo principal (son 90 días) y en orden: un guardado viejo no puede pisar a uno nuevo.
    /// Se espera a que acabe porque, en segundo plano, iOS suspende la app en cuanto se da el aviso por atendido.
    private func save(_ computed: [DayScores]) async {
        let previous = saveTask
        previous?.cancel()
        let task = Task.detached(priority: .userInitiated) {
            await previous?.value
            guard !Task.isCancelled else { return }
            if !SharedStore.saveDays(computed) { healthLog.error("No se han podido guardar los días") }
            WidgetCenter.shared.reloadAllTimelines()
        }
        saveTask = task
        await task.value
    }

    private func loadDemo() async {
        let profile = self.profile
        let (computed, lastHR) = await Task.detached(priority: .userInitiated) { () -> ([DayScores], Sample?) in
            // Sin horas futuras. De madrugada se enseña el día hasta las 10 para que no salga vacío.
            let now = max(Date.now, Calendar.current.startOfDay(for: .now).addingTimeInterval(10 * 3600))
            var inputs = DemoData.inputs()
            if var today = inputs.popLast() {
                today.heartRate.removeAll { $0.date > now }
                today.hrvSamples.removeAll { $0.date > now }
                today.workoutInfos.removeAll { $0.start > now }
                inputs.append(today)
            }
            var last = inputs.last?.heartRate.last
            if let date = last?.date { last?.date = min(date, .now) }
            return (ScoreEngine.compute(inputs, profile: profile, now: now), last)
        }.value
        guard demoMode else { return }
        days = computed
        // "Ahora" en demo: la última lectura de pulso del día y su estrés, para que cuadren.
        // Igual que con datos reales: durante un entreno y la hora siguiente, el pulso alto no es estrés.
        let recovering = lastHR.map { hr in
            Stress.isRecovering(from: (computed.last?.workouts ?? []).map(\.interval), at: hr.date)
        } ?? false
        let stress = recovering ? nil : lastHR.flatMap { hr in
            Stress.now(recentHR: [hr], recentHRV: [], recentSteps: 0, restingHR: computed.last?.restingHR,
                       reference: computed.last?.stressReference, at: hr.date)
        }
        live = LiveState(stress: stress, heartRate: lastHR?.value, battery: computed.last?.batteryNow,
                         date: lastHR?.date ?? .now, recovering: recovering)
            .remembering(nil, timeline: computed.last?.stressTimeline ?? [], day: computed.last?.date)
        message = "Modo demo: datos inventados"
    }

    // MARK: Estrés en directo

    /// Estrés de la última lectura de pulso. Se llama cada minuto con la app abierta
    /// y cuando Salud avisa de pulso nuevo.
    func refreshLive(force: Bool = false) async {
        guard !demoMode, !needsAuthorization, force || Date.now.timeIntervalSince(lastLive) > 50 else { return }
        lastLive = .now
        guard let r = try? await health.liveReadings(), !demoMode else { return }
        let last = r.heartRate.last
        // Con la hora de la lectura, no la de ahora: el reloj mide cada varios minutos y tarda en pasarlas al iPhone.
        let at = last?.date ?? .now
        let resting = today?.restingHR ?? today?.restingHRBaseline
        let recovering = Stress.isRecovering(from: (today?.workouts ?? []).map(\.interval) + r.workouts, at: at)
        let exercising = !recovering && Stress.looksLikeExercise(recentHR: r.heartRate, restingHR: resting,
                                                                 maxHR: profile.maxHR, at: at)
        let energyLimit = today?.stillEnergy ?? Stress.stillEnergy
        let stress = recovering || exercising ? nil : Stress.now(
            recentHR: r.heartRate, recentHRV: r.hrv, recentSteps: r.steps,
            recentEnergy: r.energy, energyLimit: energyLimit, restingHR: resting,
            reference: today?.stressReference, at: at)
        // Sin pulso en las últimas horas se deja la lectura anterior con su hora, no una vacía de "ahora".
        setLive(LiveState(stress: stress, heartRate: last?.value ?? live?.heartRate, battery: today?.batteryNow,
                          date: last?.date ?? live?.date ?? .distantPast,
                          moving: r.steps > Stress.stillSteps || r.energy > energyLimit || exercising, recovering: recovering))
    }

    private func setLive(_ state: LiveState) {
        let new = state.remembering(live, timeline: today?.stressTimeline ?? [], day: today?.date)
        guard new != live else { return }
        live = new
        SharedStore.live = new
        WidgetCenter.shared.reloadTimelines(ofKind: "PulsoAhora")
        WidgetCenter.shared.reloadTimelines(ofKind: "PulsoEstres")
        WidgetCenter.shared.reloadTimelines(ofKind: "PulsoWidget")
    }

    // MARK: Avisos de Salud

    /// Al arrancar, aunque sea en segundo plano y sin ventana: si no se escucha desde el principio,
    /// iOS deja de avisar y el estrés solo se guardaría al abrir la app.
    func startObservingAtLaunch() {
        guard SharedStore.healthReady, !demoMode, HealthKitService.isAvailable else { return }
        startObserving()
    }

    private func startObserving() {
        guard !observing else { return }
        observing = true
        health.observeChanges { [weak self] type in await self?.healthChanged(type) }
    }

    private func healthChanged(_ type: HKSampleType) async {
        let time = BackgroundTime("Datos nuevos de Salud")
        defer { time.end() }
        if type == HKQuantityType(.heartRate) || type == HKObjectType.workoutType() { await refreshLive() }
        await backgroundRefresh()
    }
}

/// Pide a iOS unos segundos para acabar si la app pasa a segundo plano a mitad de una lectura o un guardado.
@MainActor
private final class BackgroundTime {
    private var id = UIBackgroundTaskIdentifier.invalid

    init(_ name: String) {
        id = UIApplication.shared.beginBackgroundTask(withName: name) { [weak self] in
            MainActor.assumeIsolated { self?.end() }
        }
    }

    func end() {
        guard id != .invalid else { return }
        UIApplication.shared.endBackgroundTask(id)
        id = .invalid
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

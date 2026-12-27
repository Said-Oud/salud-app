import SwiftUI
import Charts
import HealthCore

struct TodayView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.openURL) private var openURL
    @Environment(\.appTheme) private var theme
    @Namespace private var zoom

    private var day: DayScores? { model.today }
    private var nights: Int { model.days.suffix(60).compactMap(\.hrv).count }
    private var awaitingSleep: Bool { day?.awaitingSleep == true }
    private var tint: Color { Metric.recovery.color(day) == .gray ? .blue : Metric.recovery.color(day) }

    var body: some View {
        NavigationStack(path: $model.todayPath) {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        hero
                        if model.needsAuthorization && !model.demoMode { authCard }
                        statusLine
                        AlertsCard()
                        if day?.recovery == nil, !model.days.isEmpty, nights < Copy.nightsNeeded {
                            CalibratingCard(nights: nights)
                        }
                        if model.days.count >= 3 {
                            Card { WeekStrip(days: model.days) }
                        }
                        if let signals = day?.illnessSignals, !signals.isEmpty { illnessCard(signals) }
                        nowCard.id("ahora")
                        QuickActions()
                        section("Tu día").id("dia")
                        metricsCard
                        ActivityCard(day: day)
                        tonightCard.id("noche")
                        section("Constantes de anoche").id("constantes")
                        vitals
                        section("Estrés de hoy").id("estres")
                        stressCard
                        if let load = day?.load {
                            section("Carga de entrenamiento").id("carga")
                            LoadCard(load: load)
                        }
                        section("Longevidad").id("edad")
                        HealthspanCard(healthspan: day?.healthspan)
                        NavigationLink(value: Route.healthData) {
                            Card {
                                HStack {
                                    Label("Todos tus datos de Salud", systemImage: "list.bullet.rectangle.portrait")
                                        .font(.headline)
                                    Spacer()
                                    Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                        Color.clear.frame(height: 1).id("fin")
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 30)
                }
                .task {
                    if let target = LaunchOptions.scroll {
                        // Capturas: con los días ya calculados, para que la sección no se mueva después.
                        for _ in 0..<40 where model.days.isEmpty { try? await Task.sleep(for: .seconds(0.5)) }
                        try? await Task.sleep(for: .seconds(1))
                        proxy.scrollTo(target, anchor: target == "fin" ? .bottom : .top)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background { TintedBackground(tint: tint) }
            .navigationTitle(day.map { d in
                let s = d.date.formatted(.dateTime.weekday(.wide).day().month(.wide))
                return s.prefix(1).uppercased() + s.dropFirst()
            } ?? "Hoy")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: Route.self) { route in
                switch route {
                case .metric(let m): MetricDetailView(metric: m)
                    .navigationTransition(.zoom(sourceID: m, in: zoom))
                case .healthspan: HealthspanView()
                case .journal: JournalView()
                case .breathe: BreatheView()
                case .healthData: HealthDataView()
                case .widgets: WidgetGallery()
                }
            }
            .refreshable { await model.refresh() }
        }
    }

    // MARK: Cabecera

    private var hero: some View {
        VStack(spacing: 14) {
            NavigationLink(value: Route.metric(.recovery)) {
                if theme == .minimal {
                    ArcGauge(progress: Double(day?.recovery ?? 0) / 100,
                             color: tint,
                             value: day?.recovery.map { "\($0)%" } ?? "—",
                             caption: "Recuperación")
                } else {
                    RecoveryOrb(progress: Double(day?.recovery ?? 0) / 100,
                                color: tint,
                                value: day?.recovery.map { "\($0)%" } ?? "—",
                                caption: "Recuperación",
                                restingHR: day?.restingHR)
                }
            }
            .buttonStyle(.plain)
            .matchedTransitionSource(id: Metric.recovery, in: zoom)
            .padding(.top, 8)

            RecoveryReasons(day: day)

            VStack(spacing: 6) {
                Text(Copy.headline(day?.recovery, awaitingSleep: awaitingSleep, nights: nights))
                    .font(.system(.title, design: .rounded, weight: .bold))
                Text(Copy.body(day?.recovery, awaitingSleep: awaitingSleep, nights: nights))
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.center)

            if day?.recovery != nil {
                Label("Esfuerzo recomendado: \(Copy.targetStrain(day?.recovery))", systemImage: "flame.fill")
                    .font(.footnote.weight(.semibold))
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .modifier(Pill(color: tint))
            }
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder private var statusLine: some View {
        if let status = model.status {
            Label(status, systemImage: "arrow.triangle.2.circlepath")
                .font(.footnote).foregroundStyle(.secondary)
                .symbolEffect(.rotate, isActive: true)
        } else if let message = model.message {
            Label(message, systemImage: "info.circle")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }

    private var authCard: some View {
        Card {
            Label("Pulso necesita leer tus datos de Salud", systemImage: "heart.text.square.fill")
                .font(.headline)
            Text("HRV, pulso, sueño, respiración, temperatura, pasos y entrenamientos. Los datos no salen de tu iPhone.")
                .font(.subheadline).foregroundStyle(.secondary)
            if model.authSheetFailed {
                Text("La ventana de permisos no se ha abierto. Dalos a mano: en Salud, toca tu foto › Privacidad › Apps › Pulso › Activar todo. Al volver, Pulso se recarga sola.")
                    .font(.subheadline)
                wideButton("Abrir Salud") { if let url = URL(string: "x-apple-health://") { openURL(url) } }
            } else {
                wideButton("Dar permiso a Salud") { model.requestAuthorization() }
            }
        }
    }

    private func wideButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6)
        }
        .actionButton()
        .tint(.pink)
    }

    private func illnessCard(_ signals: [String]) -> some View {
        Card {
            Label("Tu cuerpo está luchando contra algo", systemImage: "cross.case.fill")
                .font(.headline).foregroundStyle(.red)
            Text("Varias constantes se salen de lo normal a la vez. Suele pasar antes de un resfriado o tras una sobrecarga: descansa y bebe agua.")
                .font(.subheadline).foregroundStyle(.secondary)
            ForEach(signals, id: \.self) { s in
                Label(s, systemImage: "exclamationmark.circle").font(.subheadline)
            }
        }
    }

    private func section(_ title: String) -> some View {
        Text(title).font(.title3.weight(.bold)).padding(.top, 6)
    }

    // MARK: Ahora

    private var nowCard: some View {
        NavigationLink(value: Route.metric(.energy)) {
            Card {
                HStack(spacing: 16) {
                    ZStack {
                        RingView(progress: Double(day?.batteryNow ?? 0) / 100, color: Metric.energy.color(day), lineWidth: 9)
                        VStack(spacing: 0) {
                            Image(systemName: "bolt.fill").font(.caption).foregroundStyle(Metric.energy.color(day))
                            Text(day?.batteryNow.map { "\($0)" } ?? "—")
                                .font(.system(.title2, design: .rounded, weight: .bold))
                        }
                    }
                    .frame(width: 78, height: 78)

                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("Ahora").font(.headline)
                            Spacer()
                            if let live = model.live {
                                Text(live.age()).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        Text("Energía \(day?.batteryNow.map { Battery.label($0).lowercased() } ?? "sin datos")")
                            .font(.subheadline).foregroundStyle(.secondary)
                        VStack(alignment: .leading, spacing: 4) {
                            liveStress
                            if let hr = model.live?.heartRate {
                                Label("\(Int(hr)) lpm", systemImage: "heart.fill")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.red)
                            }
                        }
                        .padding(.top, 2)
                    }
                }
            }
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder private var liveStress: some View {
        if let s = model.live?.currentStress() {
            Label("Estrés \(s) · \(Stress.label(s))", systemImage: "waveform.path.ecg").lineLimit(1)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(stressColor(s))
        } else if let live = model.live, live.isFresh(), live.moving {
            Label("En movimiento", systemImage: "figure.walk")
                .font(.subheadline.weight(.semibold)).foregroundStyle(.blue)
        } else if let live = model.live, live.isFresh(), live.recovering == true {
            Label("Recuperando del entreno", systemImage: "figure.cooldown").lineLimit(1)
                .font(.subheadline.weight(.semibold)).foregroundStyle(.blue)
        } else if let last = model.live?.lastKnown() {
            // El reloj tarda en medir o en pasar los datos: se enseña lo último, con su hora.
            Label("Estrés \(last.value) · \(LiveState.age(of: last.date))", systemImage: "waveform.path.ecg").lineLimit(1)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(stressColor(last.value))
        } else {
            Label("Estrés: esperando pulso", systemImage: "waveform.path.ecg")
                .font(.subheadline).foregroundStyle(.secondary)
        }
    }

    // MARK: Métricas

    private var metricsCard: some View {
        GlassGroup {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                tile(.sleep, day?.sleep.map { "\(hours($0.asleep)) · \(Copy.sleepQuality(day?.sleepScore))" } ?? "Sin datos de anoche")
                tile(.strain, "Objetivo \(Copy.targetStrain(day?.recovery))")
                tile(.stress, day?.stress.map { "Media · \(Stress.label($0))" } ?? "Sin lecturas en reposo")
                tile(.energy, day?.batteryNow.map { "Batería \(Battery.label($0).lowercased())" } ?? "Sin datos de hoy")
            }
        }
    }

    private func tile(_ m: Metric, _ subtitle: String) -> some View {
        NavigationLink(value: Route.metric(m)) {
            MetricTile(metric: m, day: day, history: model.days, subtitle: subtitle)
        }
        .buttonStyle(.plain)
        .matchedTransitionSource(id: m, in: zoom)
    }

    @ViewBuilder private var tonightCard: some View {
        if let need = model.tonightNeed {
            NavigationLink(value: Route.metric(.sleep)) {
                Card(title: "Esta noche", symbol: "moon.stars.fill") {
                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(hours(need.total)).font(.system(.title2, design: .rounded, weight: .bold))
                            Text("de sueño que necesitas").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if let bed = model.tonightBedtime {
                            VStack(alignment: .trailing, spacing: 2) {
                                Text(bed.formatted(date: .omitted, time: .shortened))
                                    .font(.system(.title2, design: .rounded, weight: .bold)).foregroundStyle(.indigo)
                                Text("hora para acostarte").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    NeedBreakdown(need: need)
                }
            }
            .buttonStyle(.plain)
        }
    }

    private var vitals: some View {
        GlassGroup {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                let hrvNote = deltaNote(current: day?.hrv, baseline: day?.hrvBaseline, unit: "ms", higherIsBetter: true)
                StatTile(title: "HRV", value: day?.hrv.map { "\(Int($0))" } ?? "—", unit: "ms",
                         note: hrvNote?.0, noteColor: hrvNote?.1 ?? .secondary) {
                    Sparkline(values: model.days.suffix(7).map(\.hrv), color: .pink)
                }
                let rhrNote = deltaNote(current: day?.restingHR, baseline: day?.restingHRBaseline, unit: "lpm", higherIsBetter: false)
                StatTile(title: "FC reposo", value: day?.restingHR.map { "\(Int($0))" } ?? "—", unit: "lpm",
                         note: rhrNote?.0, noteColor: rhrNote?.1 ?? .secondary) {
                    Sparkline(values: model.days.suffix(7).map(\.restingHR), color: .red)
                }
                let rrNote = deltaNote(current: day?.respiratoryRate, baseline: day?.respiratoryRateBaseline, unit: "rpm",
                                       higherIsBetter: false, decimals: true)
                StatTile(title: "Respiración", value: day?.respiratoryRate.map { dec1($0) } ?? "—", unit: "rpm",
                         note: rrNote?.0, noteColor: rrNote?.1 ?? .secondary) {
                    Sparkline(values: model.days.suffix(7).map(\.respiratoryRate), color: .teal)
                }
                StatTile(title: "Temperatura", value: day?.wristTempDelta.map { dec1Signed($0) } ?? "—", unit: "°C",
                         note: day?.wristTempDelta.map { abs($0) < 0.5 ? "Normal" : "Fuera de lo normal" },
                         noteColor: (day?.wristTempDelta ?? 0) >= 0.5 ? .orange : .secondary) {
                    Sparkline(values: model.days.suffix(7).map(\.wristTempDelta), color: .orange)
                }
            }
        }
    }

    private var stressCard: some View {
        NavigationLink(value: Route.metric(.stress)) {
            Card {
                if let points = day?.stressTimeline, !points.isEmpty {
                    StressTimeline(points: points)
                } else {
                    Text("Cuando el reloj registre tu pulso en reposo, aquí verás tu estrés cada 15 minutos.")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
            }
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Piezas

struct Sparkline: View {
    var values: [Double?]
    var color: Color

    var body: some View {
        let points = values.enumerated().compactMap { i, v in v.map { (i, $0) } }
        Chart(points, id: \.0) { p in
            LineMark(x: .value("i", p.0), y: .value("v", p.1))
                .interpolationMethod(.catmullRom)
                .foregroundStyle(color)
                .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round))
        }
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .chartYScale(domain: .automatic(includesZero: false))
        .frame(width: 54, height: 24)
    }
}

/// Estrés cada 15 minutos a lo largo del día.
struct StressTimeline: View {
    var points: [TimePoint]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            chart
            Text(caption).font(.caption).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Estrés cada 15 minutos. \(caption)")
    }

    private var caption: String {
        let measured = "\(hours(TimeInterval(points.count * 900))) medidos"
        guard let last = points.last else { return measured }
        return "\(measured) · último a las \(last.minute / 60):\(String(format: "%02d", last.minute % 60)). Sin barra: moviéndote, entrenando, dormido o sin pulso."
    }

    private var chart: some View {
        Chart(points) { p in
            // Altura mínima: un rato muy tranquilo vale casi 0 y sin ella parecería que falta.
            BarMark(x: .value("Hora", Double(p.minute) / 60), y: .value("Estrés", max(p.value, 5)), width: 3)
                .foregroundStyle(stressColor(p.value).gradient)
                .clipShape(.capsule)
        }
        .chartXScale(domain: 0...24)
        .chartYScale(domain: 0...100)
        .chartYAxis {
            AxisMarks(values: [25, 50, 75]) { _ in AxisGridLine().foregroundStyle(.quaternary) }
        }
        .chartXAxis {
            AxisMarks(values: [0, 6, 12, 18]) { v in
                AxisValueLabel { Text("\(Int(v.as(Double.self) ?? 0)) h").font(.caption2) }
            }
        }
        .frame(height: 130)
    }
}

/// Barras de base + esfuerzo + deuda − siestas.
struct NeedBreakdown: View {
    var need: SleepNeed

    private struct Part {
        var name: String
        var seconds: TimeInterval
        var color: Color
    }

    var body: some View {
        let parts = [
            Part(name: "Base", seconds: need.base, color: .indigo), Part(name: "Esfuerzo", seconds: need.strain, color: .blue),
            Part(name: "Deuda", seconds: need.debt, color: .orange), Part(name: "Siesta", seconds: -need.naps, color: .green),
        ].filter { $0.seconds != 0 }
        VStack(alignment: .leading, spacing: 6) {
            GeometryReader { geo in
                HStack(spacing: 2) {
                    ForEach(parts.filter { $0.seconds > 0 }, id: \.name) { p in
                        RoundedRectangle(cornerRadius: 3).fill(p.color)
                            .frame(width: max(4, geo.size.width * p.seconds / max(need.base + need.strain + need.debt, 1) - 2))
                    }
                }
            }
            .frame(height: 8)
            HStack(spacing: 12) {
                ForEach(parts, id: \.name) { p in
                    HStack(spacing: 4) {
                        Circle().fill(p.color).frame(width: 6, height: 6)
                        Text("\(p.name) \(p.seconds < 0 ? "−" : "")\(hours(abs(p.seconds)))").font(.caption2).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }
}

/// Carga aguda (7 días) frente a crónica (28 días).
struct LoadCard: View {
    var load: TrainingLoad

    var body: some View {
        Card {
            HStack(alignment: .firstTextBaseline) {
                Text(load.label).font(.system(.title3, design: .rounded, weight: .bold)).foregroundStyle(color)
                Spacer()
                Text(load.ratio.formatted(.number.precision(.fractionLength(2)))).font(.system(.title3, design: .rounded, weight: .bold))
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    LinearGradient(colors: [.blue, .green, .green, .orange, .red], startPoint: .leading, endPoint: .trailing)
                        .frame(height: 8).clipShape(.capsule).opacity(0.8)
                    Circle().fill(.white).frame(width: 16, height: 16)
                        .shadow(radius: 2)
                        .offset(x: geo.size.width * clamp01((load.ratio - 0.5) / 1.5) - 8)
                }
            }
            .frame(height: 16)
            Text("Esfuerzo medio de 7 días: \(load.acute.formatted(.number.precision(.fractionLength(1)))) · de 28 días: \(load.chronic.formatted(.number.precision(.fractionLength(1)))). Entre 0,8 y 1,3 mejoras sin riesgo.")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }

    private var color: Color {
        switch load.ratio {
        case ..<0.8: .blue
        case ..<1.3: .green
        case ..<1.5: .orange
        default: .red
        }
    }

    private func clamp01(_ x: Double) -> Double { min(max(x, 0), 1) }
}

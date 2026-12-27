import SwiftUI
import Charts
import HealthCore

struct MetricDetailView: View {
    var metric: Metric

    var body: some View {
        switch metric {
        case .sleep: SleepDetailView()
        default: GenericDetailView(metric: metric)
        }
    }
}

private let twoColumns = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]

// MARK: - Selector de día

/// ‹ Ayer › para ver cualquiera de los días guardados. `date` a nil es el más reciente.
struct DayStepper: View {
    @EnvironmentObject private var model: AppModel
    @Binding var date: Date?

    private var index: Int? {
        guard let date else { return model.days.indices.last }
        return model.days.firstIndex { $0.date == date } ?? model.days.indices.last
    }

    var body: some View {
        if let index {
            HStack {
                step(-1, from: index, symbol: "chevron.left", label: "Día anterior")
                Spacer()
                Text(dayTitle(model.days[index].date)).font(.subheadline.weight(.semibold))
                    .contentTransition(.numericText())
                Spacer()
                step(1, from: index, symbol: "chevron.right", label: "Día siguiente")
            }
            .sensoryFeedback(.selection, trigger: index)
        }
    }

    private func step(_ n: Int, from index: Int, symbol: String, label: String) -> some View {
        let target = index + n
        return Button {
            // El último día se deja en nil para que siga siendo "hoy" al pasar la medianoche.
            withAnimation(.snappy) { date = target == model.days.count - 1 ? nil : model.days[target].date }
        } label: {
            Image(systemName: symbol).font(.body.weight(.semibold)).frame(width: 44, height: 44).contentShape(.rect)
        }
        .disabled(!model.days.indices.contains(target))
        .accessibilityLabel(label)
    }
}

extension AppModel {
    /// El día elegido en un detalle; nil, el más reciente.
    func day(_ date: Date?) -> DayScores? { date.flatMap { d in days.first { $0.date == d } } ?? today }
}

// MARK: - Recuperación, esfuerzo, estrés y energía

struct GenericDetailView: View {
    @EnvironmentObject private var model: AppModel
    @State private var date: Date?
    var metric: Metric

    private var day: DayScores? { model.day(date) }
    private var isToday: Bool { day.map { Calendar.current.isDateInToday($0.date) } ?? true }
    private var tint: Color { metric.color(day) == .gray ? .blue : metric.color(day) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                DayStepper(date: $date).tint(tint)
                ArcGauge(progress: (metric.value(day) ?? 0) / metric.maxValue,
                         color: tint, value: metric.text(day), caption: subtitle, size: 180)
                    .frame(maxWidth: .infinity)

                switch metric {
                case .recovery: recoveryContent
                case .strain: strainContent
                case .stress: stressContent
                case .energy: energyContent
                case .sleep: EmptyView()
                }

                Card(title: "Últimos 30 días", symbol: "calendar") {
                    TrendChart(series: Series(metric), days: Array(model.days.suffix(30)))
                }
                Card(title: "Cómo se calcula", symbol: "function") {
                    Text(explanation).font(.footnote).foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 30)
        }
        .background { TintedBackground(tint: tint) }
        .navigationTitle(metric.title)
        .navigationBarTitleDisplayMode(.inline)
    }

    private var subtitle: String {
        switch metric {
        case .stress: day?.stress.map { "Media · \(Stress.label($0))" } ?? "Estrés"
        case .energy: day?.batteryNow.map { "Batería \(Battery.label($0).lowercased())" } ?? "Energía"
        case .strain: "de 21"
        default: metric.title
        }
    }

    // MARK: Recuperación

    @ViewBuilder private var recoveryContent: some View {
        if let signals = day?.illnessSignals, !signals.isEmpty {
            Card(title: "Posible enfermedad", symbol: "cross.case.fill") {
                ForEach(signals, id: \.self) { Label($0, systemImage: "exclamationmark.circle").font(.subheadline) }
            }
        }
        LazyVGrid(columns: twoColumns, spacing: 12) {
            let hrv = deltaNote(current: day?.hrv, baseline: day?.hrvBaseline, unit: "ms", higherIsBetter: true)
            StatTile(title: "HRV (SDNN)", value: day?.hrv.map { "\(Int($0))" } ?? "—", unit: "ms", note: hrv?.0, noteColor: hrv?.1 ?? .secondary)
            let rhr = deltaNote(current: day?.restingHR, baseline: day?.restingHRBaseline, unit: "lpm", higherIsBetter: false)
            StatTile(title: "FC reposo", value: day?.restingHR.map { "\(Int($0))" } ?? "—", unit: "lpm", note: rhr?.0, noteColor: rhr?.1 ?? .secondary)
            StatTile(title: "Sueño", value: day?.sleepScore.map { "\($0)" } ?? "—", unit: "/100", note: Copy.sleepQuality(day?.sleepScore))
            StatTile(title: "RMSSD", value: day?.rmssd.map { "\(Int($0))" } ?? "—", unit: "ms", note: "Latido a latido")
            let rr = deltaNote(current: day?.respiratoryRate, baseline: day?.respiratoryRateBaseline, unit: "rpm", higherIsBetter: false, decimals: true)
            StatTile(title: "Respiración", value: day?.respiratoryRate.map { dec1($0) } ?? "—", unit: "rpm",
                     note: rr?.0, noteColor: rr?.1 ?? .secondary)
            StatTile(title: "Oxígeno", value: day?.spo2.map { "\(Int($0.rounded()))" } ?? "—", unit: "%",
                     note: day?.spo2.map { $0 >= 95 ? "Normal" : "Algo bajo" }, noteColor: (day?.spo2 ?? 100) < 95 ? .orange : .secondary)
            StatTile(title: "Temperatura", value: day?.wristTempDelta.map { dec1Signed($0) } ?? "—", unit: "°C",
                     note: "Frente a tu media")
            StatTile(title: "Media de HRV", value: day?.hrvBaseline.map { "\(Int($0))" } ?? "—", unit: "ms", note: "Últimos 60 días")
        }
    }

    // MARK: Esfuerzo

    @ViewBuilder private var strainContent: some View {
        if let hr = day?.heartRate5m, hr.count > 12 {
            Card(title: "Pulso del día", symbol: "heart.text.square") {
                HeartRateDayChart(points: hr, restingHR: day?.restingHR ?? 60, maxHR: model.profile.maxHR)
            }
        }
        if let zones = day?.zoneMinutes, zones.reduce(0, +) > 0 {
            Card(title: "Tiempo por zonas", symbol: "heart.circle") {
                ZoneBars(minutes: zones)
            }
        }
        if let workouts = day?.workouts, !workouts.isEmpty {
            Card(title: "Entrenamientos", symbol: "figure.run") {
                ForEach(workouts) { w in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(w.name).font(.headline)
                            Text("\(w.start.formatted(date: .omitted, time: .shortened)) · \(Int(w.end.timeIntervalSince(w.start) / 60)) min"
                                 + (w.kcal.map { " · \(Int($0)) kcal" } ?? "")
                                 + (w.avgHR.map { " · \(Int($0)) lpm" } ?? ""))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(w.strain.map { dec1($0) } ?? "—")
                            .font(.system(.title3, design: .rounded, weight: .bold)).foregroundStyle(.blue)
                    }
                    if w.id != workouts.last?.id { Divider() }
                }
            }
        }
        if let load = day?.load { LoadCard(load: load) }
    }

    // MARK: Estrés

    @ViewBuilder private var stressContent: some View {
        if isToday, let live = model.live {
            if let s = live.currentStress() {
                liveCard("Ahora", s, note: "Última lectura \(live.age())", heartRate: live.heartRate)
            } else if let last = live.lastKnown() {
                liveCard("Última medida", last.value, note: LiveState.age(of: last.date), heartRate: nil)
            }
        }
        if let points = day?.stressTimeline, !points.isEmpty {
            Card(title: "Cada 15 minutos", symbol: "clock") { StressTimeline(points: points) }
        } else {
            Card(title: "Cada 15 minutos", symbol: "clock") {
                Text(isToday ? "Aún no hay ratos quietos con pulso hoy. Aparecerán aquí según los mida el reloj."
                             : "Ese día no hay ratos quietos con pulso del reloj.")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
        }
        if let ref = day?.stressReference { StressReferenceCard(reference: ref, live: isToday ? model.live : nil) }
        NavigationLink(value: Route.breathe) {
            Card {
                HStack {
                    Label("Bajar el estrés: respiración guiada", systemImage: "wind").font(.headline).foregroundStyle(.teal)
                    Spacer()
                    Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                }
            }
        }
        .buttonStyle(.plain)
        if let minutes = day?.stressMinutes {
            LazyVGrid(columns: twoColumns, spacing: 12) {
                ForEach(Array(zip(["Relajado", "Normal", "Medio", "Alto"], [Color.teal, .green, .orange, .red]).enumerated()), id: \.offset) { i, item in
                    StatTile(title: item.0, value: hours(TimeInterval(minutes[i] * 60))) {
                        Circle().fill(item.1).frame(width: 10, height: 10)
                    }
                }
            }
        }
    }

    private func liveCard(_ title: String, _ s: Int, note: String, heartRate: Double?) -> some View {
        Card(title: title, symbol: "dot.radiowaves.left.and.right") {
            HStack {
                Text("\(s)").font(.system(size: 40, weight: .bold, design: .rounded)).foregroundStyle(stressColor(s))
                VStack(alignment: .leading) {
                    Text(Stress.label(s)).font(.headline)
                    Text(note).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if let heartRate { Label("\(Int(heartRate)) lpm", systemImage: "heart.fill").foregroundStyle(.red) }
            }
        }
    }

    // MARK: Energía

    @ViewBuilder private var energyContent: some View {
        if let points = day?.battery, points.count > 1 {
            Card(title: "A lo largo del día", symbol: "bolt.fill") {
                Chart(points) { p in
                    AreaMark(x: .value("Hora", Double(p.minute) / 60), y: .value("Energía", p.value))
                        .foregroundStyle(LinearGradient(colors: [.mint.opacity(0.35), .mint.opacity(0)], startPoint: .top, endPoint: .bottom))
                        .interpolationMethod(.monotone)
                    LineMark(x: .value("Hora", Double(p.minute) / 60), y: .value("Energía", p.value))
                        .foregroundStyle(.mint)
                        .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round))
                        .interpolationMethod(.monotone)
                }
                .chartXScale(domain: Double(min(6, (points.first?.minute ?? 360) / 60))...24)
                .chartYScale(domain: 0...100)
                .chartXAxis {
                    AxisMarks(values: [6, 12, 18, 24]) { v in
                        AxisValueLabel { Text("\(Int(v.as(Double.self) ?? 0)) h").font(.caption2) }
                    }
                }
                .frame(height: 170)
            }
            LazyVGrid(columns: twoColumns, spacing: 12) {
                StatTile(title: "Al despertar", value: "\(points.first?.value ?? 0)", unit: "%", note: "Según tu recuperación")
                StatTile(title: isToday ? "Ahora" : "Al acabar el día", value: "\(points.last?.value ?? 0)", unit: "%",
                         note: "\(((points.last?.value ?? 0) - (points.first?.value ?? 0)).formatted(.number.sign(strategy: .always(includingZero: false)))) desde que te levantaste",
                         noteColor: (points.last?.value ?? 0) >= (points.first?.value ?? 0) ? .green : .orange)
            }
        }
    }

    private var explanation: String {
        switch metric {
        case .recovery:
            "Compara tu HRV nocturna (55 %), tu FC en reposo nocturna (30 %) y la nota de sueño (15 %) con tus últimos 60 días, descartando noches raras. Un día igual a tu media da ~60 %. Si la respiración, la temperatura o el oxígeno se salen de lo normal, la recuperación baja; si fallan varias constantes a la vez, avisa de posible enfermedad."
        case .strain:
            "Carga cardiovascular de 0 a 21. Cada minuto cuenta según tu zona de FC de reserva (entre tu FC en reposo y tu máxima): de 1 en la zona 1 a 5 en la zona 5. Cuanto más alto, más cuesta subir. La carga compara tu esfuerzo medio de 7 días con el de 28."
        case .stress:
            "Cada 15 minutos quieto se compara tu pulso con el que sueles tener despierto y sin moverte, según tus últimos 21 días. Con tu pulso de siempre sale 25; por cada escalón de lo que tú sueles variar, sube un nivel: Normal, Medio y Alto. Una lectura de HRV cercana lo corrige un poco. No cuentan los ratos en movimiento (por pasos o por gasto de energía), los 10 minutos siguientes, los entrenamientos y su recuperación, ni el sueño. El estrés de ahora usa la última lectura de pulso y los 15 minutos anteriores; mientras te mueves o el reloj no mide, se queda la última medida."
        case .energy:
            "Empiezas el día con la energía que marca tu recuperación. El esfuerzo y el estrés la gastan, los ratos más tranquilos de lo habitual la recargan poco a poco y, despierto sin más datos, baja despacio."
        case .sleep:
            ""
        }
    }
}

/// De dónde sale el número: tu pulso normal y a partir de cuánto cambia de nivel.
struct StressReferenceCard: View {
    var reference: Stress.Reference
    var live: LiveState?

    var body: some View {
        Card(title: "Por qué sale este número", symbol: "questionmark.circle") {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text("\(Int(reference.calmHR.rounded()))").font(.system(.title, design: .rounded, weight: .bold))
                Text("lpm es tu pulso normal despierto y quieto").font(.subheadline).foregroundStyle(.secondary)
            }
            HStack(spacing: 8) {
                level("Normal", 0.05, .green)
                level("Medio", 1.04, .orange)
                level("Alto", 2.05, .red)
            }
            if let live, live.isFresh(), let hr = live.heartRate {
                Text("Ahora tienes \(Int(hr.rounded())): \(difference(hr)).").font(.subheadline)
            }
            Text(reference.estimated
                 ? "Todavía es una estimación. Tras unos días con el reloj puesto se ajustará a ti."
                 : "Calculado con tus \(Stress.referenceDays) días anteriores.\(reference.hrv == nil ? "" : " La HRV puede mover el resultado hasta tres cuartos de nivel.")")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private func level(_ name: String, _ steps: Double, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(name).font(.caption).foregroundStyle(.secondary)
            Text("desde \(Int((reference.calmHR + steps * reference.spread).rounded(.up)))")
                .font(.subheadline.weight(.semibold)).foregroundStyle(color)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func difference(_ hr: Double) -> String {
        let d = Int((hr - reference.calmHR).rounded())
        if abs(d) <= 1 { return "lo de siempre" }
        return d > 0 ? "\(d) por encima de lo normal en ti" : "\(-d) por debajo de lo normal en ti"
    }
}

/// Minutos en cada zona de pulso.
struct ZoneBars: View {
    var minutes: [Double]
    private let colors: [Color] = [.gray, .blue, .green, .orange, .red]

    var body: some View {
        let maxValue = max(minutes.max() ?? 1, 1)
        VStack(spacing: 8) {
            ForEach(Array(minutes.enumerated()), id: \.offset) { i, m in
                HStack(spacing: 10) {
                    Text("Z\(i + 1)").font(.caption.weight(.bold)).frame(width: 24, alignment: .leading)
                    GeometryReader { geo in
                        RoundedRectangle(cornerRadius: 4).fill(colors[i].gradient)
                            .frame(width: max(4, geo.size.width * m / maxValue))
                    }
                    .frame(height: 12)
                    Text(hours(m * 60)).font(.caption).foregroundStyle(.secondary).frame(width: 64, alignment: .trailing)
                }
            }
        }
    }
}

// MARK: - Sueño (oscuro)

struct SleepDetailView: View {
    @EnvironmentObject private var model: AppModel
    @State private var date: Date?

    private var day: DayScores? { model.day(date) }
    private var isToday: Bool { day.map { Calendar.current.isDateInToday($0.date) } ?? true }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                DayStepper(date: $date).tint(.white)
                VStack(alignment: .leading, spacing: 6) {
                    Text("Calidad del sueño").font(.subheadline).foregroundStyle(.secondary)
                    Text(Copy.sleepQuality(day?.sleepScore))
                        .font(.system(size: 40, weight: .bold, design: .rounded))
                    Text(summary).font(.callout).foregroundStyle(.secondary)
                }
                .padding(.top, 8)

                if let sleep = day?.sleep {
                    if let stages = sleep.stages, stages.count > 2 {
                        Card(title: "Fases de la noche", symbol: "chart.bar.xaxis") {
                            Hypnogram(stages: stages)
                        }
                    }
                    LazyVGrid(columns: twoColumns, spacing: 12) {
                        StatTile(title: "Dormido", value: hours(sleep.asleep),
                                 note: day?.sleepNeed.map { "Necesitabas \(hours($0.total))" })
                        StatTile(title: "Rendimiento", value: "\(day?.sleepPerformance ?? 0)", unit: "%", note: "Dormido / necesidad")
                        StatTile(title: "Te dormiste", value: sleep.start.formatted(date: .omitted, time: .shortened))
                        StatTile(title: "Te despertaste", value: sleep.end.formatted(date: .omitted, time: .shortened))
                        StatTile(title: "Eficiencia", value: "\(Int(100 * sleep.asleep / max(sleep.inBed, 1)))", unit: "%", note: "Dormido / en cama")
                        StatTile(title: "Respiración", value: day?.respiratoryRate.map { dec1($0) } ?? "—", unit: "rpm", note: "Media de la noche")
                    }

                    if let c = day?.sleepConsistency {
                        StatTile(title: "Regularidad (4 noches)", value: "\(c)", unit: "%",
                                 note: c >= 80 ? "Horario muy constante" : (c >= 60 ? "Algo irregular" : "Horario irregular"),
                                 noteColor: c >= 80 ? .green : .orange)
                    }
                    if sleep.hasStages {
                        Text("Fases").font(.title3.weight(.bold)).padding(.top, 6)
                        LazyVGrid(columns: twoColumns, spacing: 12) {
                            stage("Profundo", sleep.deep, of: sleep.asleep, color: .indigo)
                            stage("REM", sleep.rem, of: sleep.asleep, color: .cyan)
                            stage("Ligero", sleep.core, of: sleep.asleep, color: .blue)
                            stage("Despierto", sleep.awake, of: sleep.asleep + sleep.awake, color: .orange)
                        }
                    }
                }

                if isToday, let need = model.tonightNeed {
                    Card(title: "Esta noche", symbol: "moon.stars.fill") {
                        HStack(alignment: .firstTextBaseline) {
                            Text(hours(need.total)).font(.system(.title2, design: .rounded, weight: .bold))
                            Spacer()
                            if let bed = model.tonightBedtime {
                                Text("Acuéstate a las \(bed.formatted(date: .omitted, time: .shortened))")
                                    .font(.subheadline.weight(.semibold)).foregroundStyle(.indigo)
                            }
                        }
                        NeedBreakdown(need: need)
                    }
                }

                Card(title: "Últimos 30 días", symbol: "calendar") {
                    TrendChart(series: .sleep, days: Array(model.days.suffix(30)))
                }
                Card(title: "Cómo se calcula", symbol: "function") {
                    Text("La necesidad de cada noche es tu base más un extra por el esfuerzo del día y la deuda de las 3 noches anteriores, menos las siestas. La nota combina el rendimiento frente a esa necesidad (50 %), la eficiencia (20 %), el sueño profundo y REM (20 %) y la regularidad de tu hora de acostarte (10 %).")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 30)
        }
        .background { TintedBackground(tint: .indigo, dark: true) }
        .environment(\.colorScheme, .dark)
        .navigationTitle("Sueño")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarColorScheme(.dark, for: .navigationBar)
    }

    private var summary: String {
        guard let sleep = day?.sleep else { return isToday ? "No hay datos de sueño de anoche." : "No hay datos de sueño de esa noche." }
        let need = day?.sleepNeed?.total ?? model.profile.sleepNeedHours * 3600
        let diff = sleep.asleep - need
        if diff >= 0 { return "Dormiste lo que necesitabas, con \(hours(diff)) de margen." }
        return "Te faltaron \(hours(-diff)) para lo que necesitabas. Esa deuda se suma a lo que necesitas la noche siguiente."
    }

    private func stage(_ name: String, _ seconds: TimeInterval, of total: TimeInterval, color: Color) -> some View {
        let share = total > 0 ? seconds / total : 0
        return StatTile(title: name, value: hours(seconds), note: "\(Int(share * 100)) %", noteColor: color) {
            RingView(progress: share, color: color, lineWidth: 4).frame(width: 26, height: 26)
        }
    }
}

/// Fases de la noche en el tiempo, como en la app Salud: una fila por fase, tramos redondeados
/// y líneas finas que unen cada cambio de fase.
struct Hypnogram: View {
    var stages: [SleepStage]

    /// Fila de cada fase (arriba despierto, abajo profundo).
    static func row(_ k: SleepStage.Kind) -> Double {
        switch k {
        case .awake: 3
        case .rem: 2
        case .core: 1
        case .deep: 0
        }
    }

    static func color(_ k: SleepStage.Kind) -> Color {
        switch k {
        case .awake: .orange
        case .rem: .cyan
        case .core: .blue
        case .deep: .indigo
        }
    }

    private struct Transition: Identifiable {
        var id: Date { time }
        var time: Date
        var from: Double
        var to: Double
    }

    /// Une tramos seguidos de la misma fase y quita huecos de menos de un minuto.
    private var merged: [SleepStage] {
        var out: [SleepStage] = []
        for s in stages.sorted(by: { $0.start < $1.start }) where s.end > s.start {
            if let last = out.last, last.kind == s.kind, s.start.timeIntervalSince(last.end) < 60 {
                out[out.count - 1].end = max(last.end, s.end)
            } else {
                out.append(s)
            }
        }
        return out
    }

    var body: some View {
        let segs = merged
        let transitions = zip(segs, segs.dropFirst()).compactMap { a, b -> Transition? in
            b.start.timeIntervalSince(a.end) < 300 ? Transition(time: b.start, from: Self.row(a.kind), to: Self.row(b.kind)) : nil
        }
        VStack(alignment: .leading, spacing: 12) {
            Chart {
                ForEach(transitions) { tr in
                    RuleMark(x: .value("Hora", tr.time), yStart: .value("De", tr.from), yEnd: .value("A", tr.to))
                        .foregroundStyle(.white.opacity(0.25))
                        .lineStyle(StrokeStyle(lineWidth: 1))
                }
                ForEach(segs) { s in
                    RectangleMark(xStart: .value("Inicio", s.start), xEnd: .value("Fin", max(s.end, s.start.addingTimeInterval(90))),
                                  yStart: .value("Bajo", Self.row(s.kind) - 0.32), yEnd: .value("Alto", Self.row(s.kind) + 0.32))
                        .foregroundStyle(Self.color(s.kind).gradient)
                        .clipShape(.rect(cornerRadius: 4))
                }
            }
            .chartYScale(domain: -0.5...3.5)
            .chartXScale(range: .plotDimension(startPadding: 4, endPadding: 18))
            .chartYAxis {
                AxisMarks(position: .leading, values: [0.0, 1, 2, 3]) { v in
                    AxisValueLabel {
                        let k = [SleepStage.Kind.deep, .core, .rem, .awake][Int(v.as(Double.self) ?? 0)]
                        Text(k.name).font(.caption2).foregroundStyle(Self.color(k))
                    }
                }
            }
            .chartXAxis {
                AxisMarks(preset: .aligned, values: .stride(by: .hour, count: 2)) { _ in
                    AxisGridLine().foregroundStyle(.white.opacity(0.08))
                    AxisValueLabel(format: .dateTime.hour(.defaultDigits(amPM: .omitted)).minute())
                }
            }
            .frame(height: 190)

            StageShareBar(stages: segs)
        }
    }
}

/// Barra con el reparto de fases de la noche y sus porcentajes.
struct StageShareBar: View {
    var stages: [SleepStage]

    private struct Share: Identifiable {
        var kind: SleepStage.Kind
        var seconds: TimeInterval
        var id: Int { kind.rawValue }
    }

    var body: some View {
        let totals = SleepStage.Kind.allCases.map { k in
            Share(kind: k, seconds: stages.filter { $0.kind == k }.map { $0.end.timeIntervalSince($0.start) }.reduce(0, +))
        }
        let sum = max(totals.map(\.seconds).reduce(0, +), 1)
        VStack(alignment: .leading, spacing: 8) {
            GeometryReader { geo in
                HStack(spacing: 2) {
                    ForEach(totals.filter { $0.seconds > 0 }) { item in
                        Hypnogram.color(item.kind)
                            .frame(width: max(3, geo.size.width * item.seconds / sum - 2))
                    }
                }
                .clipShape(.capsule)
            }
            .frame(height: 10)
            HStack {
                ForEach(totals) { item in
                    VStack(alignment: .leading, spacing: 0) {
                        Text(item.kind.name).font(.caption2).foregroundStyle(Hypnogram.color(item.kind))
                        Text("\(Int((item.seconds / sum * 100).rounded())) %").font(.caption.weight(.semibold).monospacedDigit())
                    }
                    if item.kind != .deep { Spacer() }
                }
            }
        }
    }
}

/// Pulso del día cada 5 minutos sobre las bandas de las zonas.
struct HeartRateDayChart: View {
    var points: [TimePoint]
    var restingHR: Double
    var maxHR: Double

    private struct Zone: Identifiable {
        var id: Int
        var low: Double
        var high: Double
        var color: Color
    }

    private var zones: [Zone] {
        let r = maxHR - restingHR
        let colors: [Color] = [.gray, .blue, .green, .orange, .red]
        return (0..<5).map { i in
            Zone(id: i + 1, low: restingHR + r * (0.5 + Double(i) * 0.1), high: restingHR + r * (0.6 + Double(i) * 0.1), color: colors[i])
        }
    }

    var body: some View {
        let top = Double(points.map(\.value).max() ?? 120) + 8
        let bottom = max(30, Double(points.map(\.value).min() ?? 50) - 8)
        let peak = points.max { $0.value < $1.value }
        VStack(alignment: .leading, spacing: 8) {
            Chart {
                ForEach(zones.filter { $0.low < top }) { z in
                    RectangleMark(xStart: .value("Desde", 0), xEnd: .value("Hasta", 24),
                                  yStart: .value("Bajo", z.low), yEnd: .value("Alto", min(z.high, top)))
                        .foregroundStyle(z.color.opacity(0.10))
                }
                ForEach(points) { p in
                    LineMark(x: .value("Hora", Double(p.minute) / 60), y: .value("Pulso", p.value))
                        .foregroundStyle(.red.gradient)
                        .lineStyle(StrokeStyle(lineWidth: 1.8, lineCap: .round))
                        .interpolationMethod(.monotone)
                }
                if let peak {
                    PointMark(x: .value("Hora", Double(peak.minute) / 60), y: .value("Pulso", peak.value))
                        .foregroundStyle(.red)
                        .annotation(position: .top) {
                            Text("\(peak.value)").font(.caption2.weight(.bold)).foregroundStyle(.red)
                        }
                }
            }
            .chartXScale(domain: 0...24)
            .chartYScale(domain: bottom...top)
            .chartXAxis {
                AxisMarks(values: [0, 6, 12, 18, 24]) { v in
                    AxisGridLine().foregroundStyle(.quaternary)
                    AxisValueLabel { Text("\(Int(v.as(Double.self) ?? 0)) h").font(.caption2) }
                }
            }
            .chartYAxis {
                AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) { _ in
                    AxisGridLine().foregroundStyle(.quaternary)
                    AxisValueLabel()
                }
            }
            .frame(height: 180)
            HStack(spacing: 10) {
                ForEach(zones) { z in
                    HStack(spacing: 3) {
                        RoundedRectangle(cornerRadius: 2).fill(z.color.opacity(0.6)).frame(width: 10, height: 10)
                        Text("Z\(z.id) \(Int(z.low))").font(.caption2).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }
}

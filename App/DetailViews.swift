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

// MARK: - Recuperación, esfuerzo, estrés y energía

struct GenericDetailView: View {
    @EnvironmentObject private var model: AppModel
    var metric: Metric

    private var day: DayScores? { model.today }
    private var tint: Color { metric.color(day) == .gray ? .blue : metric.color(day) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                ArcGauge(progress: (metric.value(day) ?? 0) / metric.maxValue,
                         color: tint, value: metric.text(day), caption: subtitle, size: 180)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 8)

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
            StatTile(title: "Respiración", value: day?.respiratoryRate.map { String(format: "%.1f", $0) } ?? "—", unit: "rpm",
                     note: rr?.0, noteColor: rr?.1 ?? .secondary)
            StatTile(title: "Oxígeno", value: day?.spo2.map { "\(Int($0.rounded()))" } ?? "—", unit: "%",
                     note: day?.spo2.map { $0 >= 95 ? "Normal" : "Algo bajo" }, noteColor: (day?.spo2 ?? 100) < 95 ? .orange : .secondary)
            StatTile(title: "Temperatura", value: day?.wristTempDelta.map { String(format: "%+.1f", $0) } ?? "—", unit: "°C",
                     note: "Frente a tu media")
            StatTile(title: "Media de HRV", value: day?.hrvBaseline.map { "\(Int($0))" } ?? "—", unit: "ms", note: "Últimos 60 días")
        }
    }

    // MARK: Esfuerzo

    @ViewBuilder private var strainContent: some View {
        if let hr = day?.heartRate5m, hr.count > 12 {
            Card(title: "Pulso de hoy", symbol: "heart.text.square") {
                HeartRateDayChart(points: hr, restingHR: day?.restingHR ?? 60, maxHR: model.profile.maxHR)
            }
        }
        if let zones = day?.zoneMinutes, zones.reduce(0, +) > 0 {
            Card(title: "Tiempo por zonas", symbol: "heart.circle") {
                ZoneBars(minutes: zones)
            }
        }
        if let workouts = day?.workouts, !workouts.isEmpty {
            Card(title: "Entrenamientos de hoy", symbol: "figure.run") {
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
                        Text(w.strain.map { String(format: "%.1f", $0) } ?? "—")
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
        if let live = model.live, live.isFresh, let s = live.stress {
            Card(title: "Ahora", symbol: "dot.radiowaves.left.and.right") {
                HStack {
                    Text("\(s)").font(.system(size: 40, weight: .bold, design: .rounded)).foregroundStyle(stressColor(s))
                    VStack(alignment: .leading) {
                        Text(Stress.label(s)).font(.headline)
                        Text("Última lectura \(live.age)").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if let hr = live.heartRate { Label("\(Int(hr)) lpm", systemImage: "heart.fill").foregroundStyle(.red) }
                }
            }
        }
        if let points = day?.stressTimeline, !points.isEmpty {
            Card(title: "Cada 15 minutos", symbol: "clock") { StressTimeline(points: points) }
        }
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

    // MARK: Energía

    @ViewBuilder private var energyContent: some View {
        if let points = day?.battery, points.count > 1 {
            Card(title: "Hoy", symbol: "bolt.fill") {
                Chart(points) { p in
                    AreaMark(x: .value("Hora", Double(p.minute) / 60), y: .value("Energía", p.value))
                        .foregroundStyle(LinearGradient(colors: [.mint.opacity(0.35), .mint.opacity(0)], startPoint: .top, endPoint: .bottom))
                        .interpolationMethod(.monotone)
                    LineMark(x: .value("Hora", Double(p.minute) / 60), y: .value("Energía", p.value))
                        .foregroundStyle(.mint)
                        .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round))
                        .interpolationMethod(.monotone)
                }
                .chartXScale(domain: 6...24)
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
                StatTile(title: "Ahora", value: "\(points.last?.value ?? 0)", unit: "%",
                         note: "\(points.last!.value - points.first!.value) desde que te levantaste",
                         noteColor: points.last!.value >= points.first!.value ? .green : .orange)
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
            "Cada 15 minutos en reposo: cuánto sube tu pulso sobre tu FC en reposo y, si hay lectura de HRV cerca, cuánto baja respecto a tu media. Se ignoran los ratos con entrenamiento, con más de 120 pasos o durmiendo. El estrés de ahora usa las lecturas de los últimos 15 minutos."
        case .energy:
            "Empiezas el día con la energía que marca tu recuperación. El esfuerzo y el estrés la gastan, los ratos de calma la recargan poco a poco y, despierto sin más datos, baja despacio."
        case .sleep:
            ""
        }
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

    private var day: DayScores? { model.today }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Calidad del sueño").font(.subheadline).foregroundStyle(.secondary)
                    Text(Copy.sleepQuality(day?.sleepScore))
                        .font(.system(size: 40, weight: .bold, design: .rounded))
                    Text(summary).font(.callout).foregroundStyle(.secondary)
                }
                .padding(.top, 8)

                if let sleep = day?.sleep {
                    LazyVGrid(columns: twoColumns, spacing: 12) {
                        StatTile(title: "Dormido", value: hours(sleep.asleep),
                                 note: day?.sleepNeed.map { "Necesitabas \(hours($0.total))" })
                        StatTile(title: "Rendimiento", value: "\(day?.sleepPerformance ?? 0)", unit: "%", note: "Dormido / necesidad")
                        StatTile(title: "Te dormiste", value: sleep.start.formatted(date: .omitted, time: .shortened))
                        StatTile(title: "Te despertaste", value: sleep.end.formatted(date: .omitted, time: .shortened))
                        StatTile(title: "Eficiencia", value: "\(Int(100 * sleep.asleep / max(sleep.inBed, 1)))", unit: "%", note: "Dormido / en cama")
                        StatTile(title: "Respiración", value: day?.respiratoryRate.map { String(format: "%.1f", $0) } ?? "—", unit: "rpm")
                    }

                    if let stages = sleep.stages, stages.count > 2 {
                        Card(title: "Hipnograma", symbol: "chart.bar.xaxis") {
                            Hypnogram(stages: stages)
                        }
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

                if let need = day?.tonightNeed {
                    Card(title: "Esta noche", symbol: "moon.stars.fill") {
                        HStack(alignment: .firstTextBaseline) {
                            Text(hours(need.total)).font(.system(.title2, design: .rounded, weight: .bold))
                            Spacer()
                            if let bed = day?.recommendedBedtime {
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
        guard let sleep = day?.sleep else { return "No hay datos de sueño de anoche." }
        let need = day?.sleepNeed?.total ?? model.profile.sleepNeedHours * 3600
        let diff = sleep.asleep - need
        if diff >= 0 { return "Dormiste lo que necesitabas, con \(hours(diff)) de margen." }
        return "Te faltaron \(hours(-diff)) para lo que necesitabas. Esa deuda se suma a lo que necesitas esta noche."
    }

    private func stage(_ name: String, _ seconds: TimeInterval, of total: TimeInterval, color: Color) -> some View {
        let share = total > 0 ? seconds / total : 0
        return StatTile(title: name, value: hours(seconds), note: "\(Int(share * 100)) %", noteColor: color) {
            RingView(progress: share, color: color, lineWidth: 4).frame(width: 26, height: 26)
        }
    }
}

/// Fases de la noche en el tiempo, como en la app Salud.
struct Hypnogram: View {
    var stages: [SleepStage]
    private let order = ["Despierto", "REM", "Ligero", "Profundo"]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Chart(stages) { s in
                RectangleMark(xStart: .value("Inicio", s.start), xEnd: .value("Fin", s.end),
                              y: .value("Fase", s.kind.name), height: .ratio(0.8))
                    .foregroundStyle(by: .value("Fase", s.kind.name))
                    .clipShape(.rect(cornerRadius: 3))
            }
            .chartForegroundStyleScale(domain: order, range: [Color.orange, .cyan, .blue, .indigo])
            .chartYScale(domain: order)
            .chartLegend(.hidden)
            .chartXAxis {
                AxisMarks(values: .stride(by: .hour, count: 2)) { _ in
                    AxisGridLine().foregroundStyle(.quaternary)
                    AxisValueLabel(format: .dateTime.hour())
                }
            }
            .frame(height: 170)
            if let first = stages.first?.start, let last = stages.last?.end {
                HStack {
                    Text(first.formatted(date: .omitted, time: .shortened))
                    Spacer()
                    Text(last.formatted(date: .omitted, time: .shortened))
                }
                .font(.caption).foregroundStyle(.secondary)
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

import SwiftUI
import Charts
import HealthCore

/// Serie de una métrica para las gráficas.
enum Series: String, CaseIterable, Identifiable {
    case recovery = "Recuperación", hrv = "HRV", rhr = "FC reposo", sleep = "Sueño", strain = "Esfuerzo", stress = "Estrés",
         energy = "Energía", respiration = "Respiración", vo2max = "VO2 máx.", steps = "Pasos", consistency = "Regularidad",
         daylight = "Luz del día", load = "Carga"
    var id: String { rawValue }

    func value(_ d: DayScores) -> Double? {
        switch self {
        case .recovery: d.recovery.map(Double.init)
        case .hrv: d.hrv
        case .rhr: d.restingHR
        case .sleep: d.sleep?.asleepHours
        case .strain: d.strain
        case .stress: d.stress.map(Double.init)
        case .energy: d.batteryNow.map(Double.init)
        case .respiration: d.respiratoryRate
        case .vo2max: d.vo2max
        case .steps: d.steps
        case .consistency: d.sleepConsistency.map(Double.init)
        case .daylight: d.extras?["timeInDaylight"]
        case .load: d.load.map { $0.ratio }
        }
    }

    /// Se muestra con un decimal.
    var decimal: Bool { [.strain, .sleep, .respiration, .load, .vo2max].contains(self) }

    /// Barras (valor de cada día) o línea (constante que evoluciona).
    var bars: Bool { [.recovery, .sleep, .strain, .stress, .energy, .steps, .consistency, .daylight].contains(self) }

    /// Si subir es bueno (para colorear la comparación semanal).
    var higherIsBetter: Bool? {
        switch self {
        case .recovery, .hrv, .sleep, .energy, .vo2max, .steps, .consistency, .daylight: true
        case .rhr, .stress, .respiration: false
        case .strain, .load: nil
        }
    }

    var unit: String {
        switch self {
        case .recovery, .energy, .consistency: "%"
        case .respiration: "rpm"
        case .load, .strain, .steps, .stress: ""
        case .hrv: "ms"
        case .rhr: "lpm"
        case .sleep: "h"
        case .vo2max: "ml/kg·min"
        case .daylight: "min"
        }
    }

    var color: Color {
        switch self {
        case .recovery: .green
        case .hrv: .pink
        case .rhr: .red
        case .sleep: .indigo
        case .strain: .blue
        case .stress: .orange
        case .energy: .mint
        case .respiration: .teal
        case .vo2max: .cyan
        case .steps: .green
        case .consistency: .purple
        case .daylight: .yellow
        case .load: .purple
        }
    }

    /// Color de una barra según su valor (recuperación y estrés por niveles, como Whoop).
    func barColor(_ v: Double) -> Color {
        switch self {
        case .recovery: v >= 67 ? .green : (v >= 34 ? .yellow : .red)
        case .stress: stressColor(Int(v))
        case .energy: v >= 50 ? .mint : (v >= 25 ? .yellow : .red)
        default: color
        }
    }

    func format(_ v: Double) -> String {
        if self == .steps { return v.formatted(.number.precision(.fractionLength(0))) }
        if self == .sleep { return hours(v * 3600) }
        return decimal ? v.formatted(.number.precision(.fractionLength(1))) : "\(Int(v.rounded()))"
    }

    init(_ metric: Metric) {
        switch metric {
        case .recovery: self = .recovery
        case .strain: self = .strain
        case .sleep: self = .sleep
        case .stress: self = .stress
        case .energy: self = .energy
        }
    }
}

/// Gráfica de días: se recorre con el dedo (muestra valor y fecha), con banda de rango habitual
/// y media móvil de 7 días.
struct TrendChart: View {
    var series: Series
    var days: [DayScores]
    var height: CGFloat = 220

    @State private var selected: Date?

    struct Point: Identifiable {
        var date: Date
        var value: Double
        var id: Date { date }
    }

    var body: some View {
        let points = days.compactMap { d in series.value(d).map { Point(date: d.date, value: $0) } }
        let values = points.map(\.value)
        let average: Double? = values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
        let rolling = Self.rollingMean(points)
        let band: (Double, Double)? = values.count >= 7 ? (Self.q(values, 0.25), Self.q(values, 0.75)) : nil
        let picked = selected.flatMap { s in points.min { abs($0.date.timeIntervalSince(s)) < abs($1.date.timeIntervalSince(s)) } }

        VStack(alignment: .leading, spacing: 10) {
            header(picked: picked, average: average, points: points)
            chart(points: points, rolling: rolling, band: band, picked: picked)
                .frame(height: height)
                .sensoryFeedback(.selection, trigger: picked?.date)
            HStack(spacing: 14) {
                legend(series.bars ? Color.primary.opacity(0.55) : series.color, "Media de 7 días")
                if band != nil && !series.bars { legend(series.color.opacity(0.25), "Tu rango habitual") }
            }
        }
    }

    private func chart(points: [Point], rolling: [Point], band: (Double, Double)?, picked: Point?) -> some View {
        Chart {
            if let band, let first = points.first, let last = points.last, !series.bars {
                RectangleMark(xStart: .value("Desde", first.date), xEnd: .value("Hasta", last.date),
                              yStart: .value("Bajo", band.0), yEnd: .value("Alto", band.1))
                    .foregroundStyle(series.color.opacity(0.08))
            }
            ForEach(points) { p in
                if series.bars {
                    BarMark(x: .value("Día", p.date, unit: .day), y: .value("Valor", p.value))
                        .foregroundStyle(series.barColor(p.value).gradient)
                        .cornerRadius(4)
                        .opacity(picked == nil || picked?.date == p.date ? 1 : 0.35)
                } else {
                    // Sin área: rellenaría hasta 0 y aplastaría la curva.
                    LineMark(x: .value("Día", p.date, unit: .day), y: .value("Valor", p.value), series: .value("Serie", "dato"))
                        .foregroundStyle(series.color.opacity(0.45))
                        .lineStyle(StrokeStyle(lineWidth: 1.5))
                    PointMark(x: .value("Día", p.date, unit: .day), y: .value("Valor", p.value))
                        .foregroundStyle(series.color.opacity(0.6))
                        .symbolSize(14)
                        .interpolationMethod(.monotone)
                }
            }
            ForEach(rolling) { p in
                LineMark(x: .value("Día", p.date, unit: .day), y: .value("Valor", p.value), series: .value("Serie", "media"))
                    .foregroundStyle(series.bars ? Color.primary.opacity(0.55) : series.color)
                    .lineStyle(StrokeStyle(lineWidth: series.bars ? 2 : 3, lineCap: .round))
                    .interpolationMethod(.monotone)
            }
            if let picked {
                RuleMark(x: .value("Día", picked.date, unit: .day))
                    .foregroundStyle(Color.secondary.opacity(0.5))
                    .lineStyle(StrokeStyle(lineWidth: 1))
                if !series.bars {
                    PointMark(x: .value("Día", picked.date, unit: .day), y: .value("Valor", picked.value))
                        .foregroundStyle(series.color)
                        .symbolSize(90)
                }
            }
        }
        .chartYScale(domain: .automatic(includesZero: series.bars))
        // Sitio para que la primera fecha no se salga de la tarjeta.
        .chartXScale(range: .plotDimension(startPadding: points.count <= 8 ? 0 : 18, endPadding: 0))
        .chartXSelection(value: $selected)
        .chartXAxis {
            if points.count <= 8 {
                AxisMarks(values: .stride(by: .day)) { _ in
                    AxisValueLabel(format: .dateTime.weekday(.narrow), centered: true)
                }
            } else {
                AxisMarks(values: Self.ticks(points)) { _ in
                    AxisGridLine().foregroundStyle(.quaternary)
                    AxisValueLabel(format: .dateTime.day().month(.abbreviated), anchor: .top)
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) { _ in
                AxisGridLine().foregroundStyle(.quaternary)
                AxisValueLabel()
            }
        }
    }

    private func header(picked: Point?, average: Double?, points: [Point]) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(picked == nil ? "MEDIA" : "VALOR")
                .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text((picked?.value ?? average).map(series.format) ?? "—")
                    .font(.system(.title, design: .rounded, weight: .bold))
                    .contentTransition(.numericText())
                if !series.unit.isEmpty, series != .sleep {
                    Text(series.unit).font(.subheadline).foregroundStyle(.secondary)
                }
            }
            Text(dateText(picked: picked, points: points))
                .font(.caption).foregroundStyle(.secondary)
        }
        .animation(.snappy, value: picked?.date)
    }

    private func dateText(picked: Point?, points: [Point]) -> String {
        if let picked { return picked.date.formatted(.dateTime.weekday(.wide).day().month(.wide)) }
        guard let first = points.first?.date, let last = points.last?.date else { return "Sin datos en este periodo" }
        return "\(first.formatted(.dateTime.day().month(.abbreviated))) – \(last.formatted(.dateTime.day().month(.abbreviated)))"
    }

    private func legend(_ color: Color, _ text: String) -> some View {
        HStack(spacing: 5) {
            RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 14, height: 4)
            Text(text).font(.caption2).foregroundStyle(.secondary)
        }
    }

    static func rollingMean(_ points: [Point]) -> [Point] {
        guard points.count >= 7 else { return [] }
        var result: [Point] = []
        for i in points.indices {
            let window = points[max(0, i - 6)...i].filter { points[i].date.timeIntervalSince($0.date) < 7 * 86400 }
            guard window.count >= 3 else { continue }
            let total = window.map(\.value).reduce(0, +)
            result.append(Point(date: points[i].date, value: total / Double(window.count)))
        }
        return result
    }

    /// Cuatro o cinco fechas con dato, centradas en su barra. Las automáticas llegaban a poner el día siguiente al último.
    /// Se salta la que caería pegada al borde derecho, porque saldría cortada.
    static func ticks(_ points: [Point]) -> [Date] {
        let step = max(1, Int((Double(points.count) / 4.5).rounded(.up)))
        let n = Double(points.count)
        return stride(from: 0, to: points.count, by: step).filter { (n - Double($0) - 0.5) / n > 0.07 }.map { points[$0].date.addingTimeInterval(12 * 3600) }
    }

    static func q(_ values: [Double], _ p: Double) -> Double {
        let s = values.sorted()
        let pos = p * Double(s.count - 1)
        let lo = Int(pos.rounded(.down)), hi = Int(pos.rounded(.up))
        return s[lo] + (s[hi] - s[lo]) * (pos - Double(lo))
    }
}

/// Esta semana frente a la anterior en las métricas principales.
struct WeekComparison: View {
    var days: [DayScores]
    private let rows: [Series] = [.recovery, .hrv, .rhr, .sleep, .strain, .stress, .steps]

    var body: some View {
        Card(title: "Esta semana frente a la anterior", symbol: "calendar.badge.clock") {
            VStack(spacing: 10) {
                ForEach(rows) { s in row(s) }
            }
        }
    }

    private func row(_ s: Series) -> some View {
        let now = avg(s, Array(days.suffix(7)))
        let before = avg(s, Array(days.dropLast(7).suffix(7)))
        return HStack {
            Circle().fill(s.color).frame(width: 8, height: 8)
            Text(s.rawValue).font(.subheadline)
            Spacer()
            Text(now.map(s.format) ?? "—").font(.subheadline.weight(.semibold).monospacedDigit())
            delta(s, now: now, before: before).frame(width: 74, alignment: .trailing)
        }
    }

    private func avg(_ s: Series, _ d: [DayScores]) -> Double? {
        let v = d.compactMap(s.value)
        return v.isEmpty ? nil : v.reduce(0, +) / Double(v.count)
    }

    @ViewBuilder
    private func delta(_ s: Series, now: Double?, before: Double?) -> some View {
        if let now, let before, before != 0 {
            let pct = (now - before) / abs(before) * 100
            let flat = abs(pct) < 2
            let good = s.higherIsBetter.map { (pct > 0) == $0 }
            let color: Color = flat || good == nil ? .secondary : (good! ? .green : .orange)
            Label("\(Int(abs(pct).rounded())) %", systemImage: flat ? "equal" : (pct > 0 ? "arrow.up.right" : "arrow.down.right"))
                .font(.caption.weight(.semibold))
                .foregroundStyle(color)
        } else {
            Text("—").font(.caption).foregroundStyle(.secondary)
        }
    }
}

struct TrendsView: View {
    @EnvironmentObject private var model: AppModel
    @State private var series: Series = LaunchOptions.value(after: "-series").flatMap(Series.init(rawValue:)) ?? .recovery
    @State private var range = 30

    private var summary: some View {
        let values = model.days.suffix(range).compactMap(series.value)
        let unit = series == .sleep ? "" : series.unit
        return LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
            StatTile(title: "Último", value: values.last.map(series.format) ?? "—", unit: unit)
            StatTile(title: "Días con dato", value: "\(values.count)", unit: "de \(min(range, model.days.count))")
            StatTile(title: "Mínimo", value: values.min().map(series.format) ?? "—", unit: unit)
            StatTile(title: "Máximo", value: values.max().map(series.format) ?? "—", unit: unit)
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    Picker("Periodo", selection: $range) {
                        Text("7 días").tag(7)
                        Text("30 días").tag(30)
                        Text("90 días").tag(90)
                    }
                    .pickerStyle(.segmented)

                    ScrollView(.horizontal, showsIndicators: false) {
                        GlassGroup {
                            HStack(spacing: 8) {
                                ForEach(Series.allCases) { s in chip(s) }
                            }
                        }
                        .padding(.vertical, 2)
                    }
                    .scrollClipDisabled() // si no, recorta la sombra del cristal en un rectángulo
                    .sensoryFeedback(.selection, trigger: series)

                    Card {
                        TrendChart(series: series, days: Array(model.days.suffix(range)), height: 240)
                    }
                    summary
                    WeekComparison(days: model.days)
                }
                .padding()
            }
            .background { TintedBackground(tint: series.color) }
            .navigationTitle("Tendencias")
        }
    }

    private func chip(_ s: Series) -> some View {
        Button { withAnimation(.snappy) { series = s } } label: {
            Text(s.rawValue)
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 14).padding(.vertical, 8)
                .foregroundStyle(series == s ? .white : .primary)
                .surface(.capsule, tint: series == s ? s.color : nil, interactive: true)
        }
        .buttonStyle(.plain)
    }
}

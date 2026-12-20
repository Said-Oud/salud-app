import SwiftUI
import Charts
import HealthCore

/// Serie de una métrica para las gráficas.
enum Series: String, CaseIterable, Identifiable {
    case recovery = "Recuperación", hrv = "HRV", rhr = "FC reposo", sleep = "Sueño", strain = "Esfuerzo", stress = "Estrés",
         energy = "Energía", respiration = "Respiración", load = "Carga"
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
        case .load: d.load.map { $0.ratio }
        }
    }

    /// Se muestra con un decimal.
    var decimal: Bool { [.strain, .sleep, .respiration, .load].contains(self) }

    var unit: String {
        switch self {
        case .recovery, .stress, .energy: "%"
        case .respiration: "rpm"
        case .load: ""
        case .hrv: "ms"
        case .rhr: "lpm"
        case .sleep: "h"
        case .strain: ""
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
        case .load: .purple
        }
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

struct TrendChart: View {
    var series: Series
    var days: [DayScores]

    var body: some View {
        let points = days.compactMap { d in series.value(d).map { (d.date, $0) } }
        let average = points.isEmpty ? nil : points.map(\.1).reduce(0, +) / Double(points.count)
        VStack(alignment: .leading, spacing: 8) {
            if let average {
                Text("Media: \(format(average)) \(series.unit)").font(.subheadline).foregroundStyle(.secondary)
            }
            Chart {
                ForEach(points, id: \.0) { p in
                    if series == .strain || series == .sleep {
                        BarMark(x: .value("Día", p.0, unit: .day), y: .value(series.rawValue, p.1))
                            .foregroundStyle(series.color.gradient)
                            .cornerRadius(3)
                    } else {
                        AreaMark(x: .value("Día", p.0, unit: .day), y: .value(series.rawValue, p.1))
                            .foregroundStyle(LinearGradient(colors: [series.color.opacity(0.25), series.color.opacity(0)],
                                                            startPoint: .top, endPoint: .bottom))
                            .interpolationMethod(.catmullRom)
                        LineMark(x: .value("Día", p.0, unit: .day), y: .value(series.rawValue, p.1))
                            .foregroundStyle(series.color)
                            .interpolationMethod(.catmullRom)
                        PointMark(x: .value("Día", p.0, unit: .day), y: .value(series.rawValue, p.1))
                            .foregroundStyle(series.color)
                            .symbolSize(18)
                    }
                }
                if let average {
                    RuleMark(y: .value("Media", average))
                        .foregroundStyle(.secondary)
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                }
            }
            .frame(height: 220)
        }
    }

    private func format(_ v: Double) -> String {
        series.decimal ? String(format: "%.1f", v) : "\(Int(v.rounded()))"
    }
}

struct TrendsView: View {
    private var summary: some View {
        let values = model.days.suffix(range).compactMap(series.value)
        let fmt: (Double) -> String = { series.decimal ? String(format: "%.1f", $0) : "\(Int($0.rounded()))" }
        return LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
            StatTile(title: "Último", value: values.last.map(fmt) ?? "—", unit: series.unit)
            StatTile(title: "Media", value: values.isEmpty ? "—" : fmt(values.reduce(0, +) / Double(values.count)), unit: series.unit)
            StatTile(title: "Mínimo", value: values.min().map(fmt) ?? "—", unit: series.unit)
            StatTile(title: "Máximo", value: values.max().map(fmt) ?? "—", unit: series.unit)
        }
    }

    @EnvironmentObject private var model: AppModel
    @State private var series: Series = .recovery
    @State private var range = 30

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    Picker("Periodo", selection: $range) {
                        Text("7 días").tag(7)
                        Text("30 días").tag(30)
                        Text("60 días").tag(60)
                    }
                    .pickerStyle(.segmented)

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(Series.allCases) { s in
                                Button { withAnimation(.snappy) { series = s } } label: {
                                    Text(s.rawValue)
                                        .font(.subheadline.weight(.semibold))
                                        .padding(.horizontal, 14).padding(.vertical, 8)
                                        .background(series == s ? s.color : Color(.secondarySystemGroupedBackground), in: .capsule)
                                        .foregroundStyle(series == s ? .white : .primary)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    Card(title: series.rawValue, symbol: "chart.xyaxis.line") {
                        TrendChart(series: series, days: Array(model.days.suffix(range)))
                    }
                    summary
                }
                .padding()
            }
            .background { TintedBackground(tint: series.color) }
            .navigationTitle("Tendencias")
        }
    }
}

import SwiftUI
import Charts
import HealthCore

/// Serie de una métrica para las gráficas.
enum Series: String, CaseIterable, Identifiable {
    case recovery = "Recuperación", hrv = "HRV", rhr = "FC reposo", sleep = "Sueño", strain = "Esfuerzo", stress = "Estrés"
    var id: String { rawValue }

    func value(_ d: DayScores) -> Double? {
        switch self {
        case .recovery: d.recovery.map(Double.init)
        case .hrv: d.hrv
        case .rhr: d.restingHR
        case .sleep: d.sleep?.asleepHours
        case .strain: d.strain
        case .stress: d.stress.map(Double.init)
        }
    }

    var unit: String {
        switch self {
        case .recovery, .stress: "%"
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
        }
    }

    init(_ metric: Metric) {
        switch metric {
        case .recovery: self = .recovery
        case .strain: self = .strain
        case .sleep: self = .sleep
        case .stress: self = .stress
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
        series == .strain || series == .sleep ? String(format: "%.1f", v) : "\(Int(v.rounded()))"
    }
}

struct TrendsView: View {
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
                        HStack {
                            ForEach(Series.allCases) { s in
                                Button(s.rawValue) { series = s }
                                    .buttonStyle(.glass)
                                    .tint(series == s ? s.color : nil)
                            }
                        }
                    }

                    Card(title: series.rawValue, symbol: "chart.xyaxis.line") {
                        TrendChart(series: series, days: Array(model.days.suffix(range)))
                    }
                }
                .padding()
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Tendencias")
        }
    }
}

struct MetricDetailView: View {
    @EnvironmentObject private var model: AppModel
    var metric: Metric

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                MetricRing(metric: metric, day: model.today, size: 140, lineWidth: 16, showsTitle: false)
                    .padding(.top)
                Card(title: "Últimos 30 días", symbol: "calendar") {
                    TrendChart(series: Series(metric), days: Array(model.days.suffix(30)))
                }
                Card(title: "Cómo se calcula", symbol: "function") {
                    Text(explanation).font(.footnote).foregroundStyle(.secondary)
                }
            }
            .padding()
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle(metric.title)
    }

    private var explanation: String {
        switch metric {
        case .recovery:
            "Compara tu HRV de anoche (60 %), tu FC en reposo (25 %) y la nota de sueño (15 %) con tu media de los últimos 60 días. Un día igual a tu media da alrededor del 60 %. Verde a partir del 67 %, rojo por debajo del 34 %."
        case .strain:
            "Carga cardiovascular del día de 0 a 21: los minutos en cada zona de frecuencia cardiaca máxima (según tu edad) cuentan de 1 a 5 (método TRIMP de Edwards). Cuanto más alto, más cuesta subir."
        case .sleep:
            "Duración frente a tu necesidad de sueño (50 %), eficiencia (20 %), proporción de sueño profundo y REM (20 %) y regularidad de la hora de acostarte (10 %)."
        case .stress:
            "Por cada hora en reposo: cuánto sube tu pulso sobre tu FC en reposo y, si hay lectura de HRV, cuánto baja respecto a tu media. Se ignoran las horas con entrenamiento o con más de 300 pasos."
        }
    }
}

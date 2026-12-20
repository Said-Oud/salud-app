import SwiftUI
import Charts
import HealthCore

struct TodayView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    ringsCard
                    if let message = model.message {
                        Label(message, systemImage: "info.circle")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 4)
                    }
                    vitalsCard
                    sleepCard
                    stressCard
                    strainCard
                }
                .padding()
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Hoy")
            .navigationDestination(for: Metric.self) { MetricDetailView(metric: $0) }
            .refreshable { await model.refresh() }
            .toolbar {
                if model.isLoading { ProgressView() }
            }
        }
    }

    // MARK: Tarjetas

    private var ringsCard: some View {
        Card {
            HStack {
                ForEach(Metric.allCases) { metric in
                    NavigationLink(value: metric) {
                        MetricRing(metric: metric, day: model.today, size: 70)
                    }
                    .buttonStyle(.plain)
                    .frame(maxWidth: .infinity)
                }
            }
            if let r = model.today?.recovery {
                Text(recoveryAdvice(r))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 8)
            }
        }
    }

    private var vitalsCard: some View {
        Card(title: "Constantes de anoche", symbol: "waveform.path.ecg.rectangle") {
            HStack(alignment: .top) {
                Vital(title: "HRV", value: model.today?.hrv.map { "\(Int($0))" }, unit: "ms",
                      baseline: model.today?.hrvBaseline, current: model.today?.hrv, higherIsBetter: true)
                Divider()
                Vital(title: "FC en reposo", value: model.today?.restingHR.map { "\(Int($0))" }, unit: "lpm",
                      baseline: model.today?.restingHRBaseline, current: model.today?.restingHR, higherIsBetter: false)
            }
        }
    }

    private var sleepCard: some View {
        NavigationLink(value: Metric.sleep) {
            Card(title: "Sueño", symbol: "bed.double.fill") {
                if let sleep = model.today?.sleep {
                    HStack(alignment: .firstTextBaseline) {
                        Text(hours(sleep.asleep)).font(.title2.bold())
                        Text("dormido").foregroundStyle(.secondary)
                        Spacer()
                        Text(sleep.start.formatted(date: .omitted, time: .shortened) + " – " + sleep.end.formatted(date: .omitted, time: .shortened))
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    if sleep.hasStages { StageBar(sleep: sleep) }
                } else {
                    Text("Sin datos de sueño de anoche").foregroundStyle(.secondary)
                }
            }
        }
        .buttonStyle(.plain)
    }

    private var stressCard: some View {
        NavigationLink(value: Metric.stress) {
            Card(title: "Estrés de hoy", symbol: "brain.head.profile") {
                if let day = model.today, !day.stressByHour.isEmpty {
                    if let s = day.stress {
                        Text("\(s) · \(Stress.label(s))").font(.title3.bold())
                    }
                    Chart(day.stressByHour) { h in
                        BarMark(x: .value("Hora", h.hour), y: .value("Estrés", h.value))
                            .foregroundStyle(stressColor(h.value))
                            .cornerRadius(3)
                    }
                    .chartXScale(domain: 0...23)
                    .chartYScale(domain: 0...100)
                    .chartXAxis { AxisMarks(values: [0, 6, 12, 18]) { AxisValueLabel("\($0.as(Int.self) ?? 0)h") } }
                    .frame(height: 110)
                } else {
                    Text("Aún no hay lecturas de pulso en reposo hoy").foregroundStyle(.secondary)
                }
            }
        }
        .buttonStyle(.plain)
    }

    private var strainCard: some View {
        NavigationLink(value: Metric.strain) {
            Card(title: "Esfuerzo", symbol: "flame.fill") {
                HStack(alignment: .firstTextBaseline) {
                    Text(Metric.strain.text(model.today)).font(.title2.bold())
                    Text("de 21").foregroundStyle(.secondary)
                    Spacer()
                    if let r = model.today?.recovery {
                        Text("Objetivo: \(targetStrain(r))").font(.footnote).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .buttonStyle(.plain)
    }

    // MARK: Textos

    private func recoveryAdvice(_ r: Int) -> String {
        switch r {
        case 67...: return "Estás bien recuperado. Buen día para entrenar fuerte."
        case 34..<67: return "Recuperación media. Entrena con moderación."
        default: return "Recuperación baja. Prioriza descansar y dormir bien."
        }
    }

    private func targetStrain(_ r: Int) -> String {
        switch r {
        case 67...: return "14–18"
        case 34..<67: return "10–14"
        default: return "0–10"
        }
    }
}

// MARK: - Piezas reutilizables

struct Card<Content: View>: View {
    var title: String?
    var symbol: String?
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let title {
                Label(title, systemImage: symbol ?? "circle")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            content
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassEffect(.regular, in: .rect(cornerRadius: 22))
    }
}

struct Vital: View {
    var title: String
    var value: String?
    var unit: String
    var baseline: Double?
    var current: Double?
    var higherIsBetter: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value ?? "—").font(.title.bold())
                Text(unit).font(.caption).foregroundStyle(.secondary)
            }
            if let baseline, let current {
                let diff = current - baseline
                let good = higherIsBetter ? diff >= 0 : diff <= 0
                Label("\(diff >= 0 ? "+" : "")\(Int(diff.rounded())) vs. tu media (\(Int(baseline)))",
                      systemImage: diff >= 0 ? "arrow.up.right" : "arrow.down.right")
                    .font(.caption2)
                    .foregroundStyle(good ? .green : .orange)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct StageBar: View {
    var sleep: SleepSummary

    var body: some View {
        let parts: [(String, Double, Color)] = [
            ("Profundo", sleep.deep, .indigo), ("REM", sleep.rem, .cyan),
            ("Básico", sleep.core, .blue), ("Despierto", sleep.awake, .orange),
        ]
        let total = max(parts.map(\.1).reduce(0, +), 1)
        VStack(alignment: .leading, spacing: 6) {
            GeometryReader { geo in
                HStack(spacing: 2) {
                    ForEach(parts, id: \.0) { part in
                        RoundedRectangle(cornerRadius: 3).fill(part.2)
                            .frame(width: max(0, geo.size.width * part.1 / total - 2))
                    }
                }
            }
            .frame(height: 10)
            HStack {
                ForEach(parts, id: \.0) { part in
                    Label(hours(part.1), systemImage: "circle.fill")
                        .labelStyle(StageLabel(color: part.2, name: part.0))
                }
            }
        }
    }
}

struct StageLabel: LabelStyle {
    var color: Color
    var name: String
    func makeBody(configuration: Configuration) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 3) {
                Circle().fill(color).frame(width: 6, height: 6)
                Text(name).font(.caption2).foregroundStyle(.secondary)
            }
            configuration.title.font(.caption.weight(.semibold))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

func hours(_ seconds: TimeInterval) -> String {
    let m = Int(seconds / 60)
    return "\(m / 60) h \(m % 60) min"
}

func stressColor(_ v: Int) -> Color {
    switch v {
    case ..<26: .teal
    case ..<51: .green
    case ..<76: .orange
    default: .red
    }
}

import SwiftUI
import HealthCore

/// Colores y textos de cada métrica, iguales en la app y en el widget.
enum Metric: String, CaseIterable, Identifiable {
    case recovery, strain, sleep, stress, energy
    var id: String { rawValue }

    var title: String {
        switch self {
        case .recovery: "Recuperación"
        case .strain: "Esfuerzo"
        case .sleep: "Sueño"
        case .stress: "Estrés"
        case .energy: "Energía"
        }
    }

    var symbol: String {
        switch self {
        case .recovery: "heart.fill"
        case .strain: "flame.fill"
        case .sleep: "bed.double.fill"
        case .stress: "waveform.path.ecg"
        case .energy: "bolt.fill"
        }
    }

    func value(_ day: DayScores?) -> Double? {
        guard let day else { return nil }
        switch self {
        case .recovery: return day.recovery.map(Double.init)
        case .strain: return day.strain
        case .sleep: return day.sleepScore.map(Double.init)
        case .stress: return day.stress.map(Double.init)
        case .energy: return day.batteryNow.map(Double.init)
        }
    }

    var maxValue: Double { self == .strain ? 21 : 100 }

    func text(_ day: DayScores?) -> String {
        guard let v = value(day) else { return "—" }
        switch self {
        case .strain: return dec1(v)
        case .stress: return "\(Int(v))"
        default: return "\(Int(v))%"
        }
    }

    func color(_ day: DayScores?) -> Color {
        switch self {
        case .recovery:
            guard let r = day?.recovery else { return .gray }
            return r >= 67 ? .green : (r >= 34 ? .yellow : .red)
        case .strain: return .blue
        case .sleep: return .indigo
        case .stress: return day?.stress.map(stressColor) ?? .gray
        case .energy:
            guard let b = day?.batteryNow else { return .gray }
            return b >= 50 ? .mint : (b >= 25 ? .yellow : .red)
        }
    }
}

/// Relajado, normal, medio y alto.
func stressColor(_ v: Int) -> Color {
    switch v {
    case ..<26: .teal
    case ..<51: .green
    case ..<76: .orange
    default: .red
    }
}

struct RingView: View {
    var progress: Double
    var color: Color
    var lineWidth: CGFloat = 10

    var body: some View {
        ZStack {
            Circle().stroke(color.opacity(0.2), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: max(0.001, min(progress, 1)))
                .stroke(AngularGradient(colors: [color.opacity(0.7), color], center: .center),
                        style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
    }
}

struct MetricRing: View {
    var metric: Metric
    var day: DayScores?
    var size: CGFloat = 72
    var lineWidth: CGFloat = 9
    var showsTitle = true

    var body: some View {
        VStack(spacing: 6) {
            ZStack {
                RingView(progress: (metric.value(day) ?? 0) / metric.maxValue, color: metric.color(day), lineWidth: lineWidth)
                Text(metric.text(day))
                    .font(.system(size: size * 0.22, weight: .bold, design: .rounded))
                    .minimumScaleFactor(0.6)
            }
            .frame(width: size, height: size)
            if showsTitle {
                Text(metric.title).font(.caption2).foregroundStyle(.secondary)
            }
        }
    }
}

/// Número con un decimal y coma (formato español).
func dec1(_ v: Double) -> String { v.formatted(.number.precision(.fractionLength(1))) }
/// Igual, con signo (+0,3 / −0,2).
func dec1Signed(_ v: Double) -> String { v.formatted(.number.precision(.fractionLength(1)).sign(strategy: .always())) }

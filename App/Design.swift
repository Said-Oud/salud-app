import SwiftUI
import HealthCore

// MARK: - Estilo común

/// Fondo con un degradado suave arriba, teñido del color del día.
struct TintedBackground: View {
    var tint: Color
    var dark = false

    var body: some View {
        ZStack {
            (dark ? Color(red: 0.07, green: 0.06, blue: 0.16) : Color(.systemGroupedBackground))
            LinearGradient(colors: [tint.opacity(dark ? 0.55 : 0.32), tint.opacity(0)],
                           startPoint: .top, endPoint: .center)
        }
        .ignoresSafeArea()
    }
}

/// Tarjeta redondeada, blanca en claro y translúcida en oscuro.
struct Card<Content: View>: View {
    var title: String?
    var symbol: String?
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let title {
                Label(title, systemImage: symbol ?? "circle")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            content
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(CardFill(), in: .rect(cornerRadius: 24))
        .shadow(color: .black.opacity(0.06), radius: 12, y: 4)
    }
}

/// Relleno de tarjeta: blanco en claro, gris translúcido en oscuro (el negro puro no se distingue del fondo).
struct CardFill: ShapeStyle {
    func resolve(in environment: EnvironmentValues) -> Color {
        environment.colorScheme == .dark ? Color.white.opacity(0.09) : Color.white.opacity(0.92)
    }
}

/// Indicador grande en arco de 270°, con el número en el centro.
struct ArcGauge: View {
    var progress: Double
    var color: Color
    var value: String
    var caption: String
    var size: CGFloat = 210

    var body: some View {
        ZStack {
            Circle().trim(from: 0, to: 0.75)
                .stroke(color.opacity(0.15), style: StrokeStyle(lineWidth: size * 0.075, lineCap: .round))
                .rotationEffect(.degrees(135))
            Circle().trim(from: 0, to: 0.75 * max(0.001, min(progress, 1)))
                .stroke(AngularGradient(colors: [color.opacity(0.55), color], center: .center,
                                        startAngle: .degrees(0), endAngle: .degrees(270)),
                        style: StrokeStyle(lineWidth: size * 0.075, lineCap: .round))
                .rotationEffect(.degrees(135))
                .animation(.spring(duration: 0.9), value: progress)
            VStack(spacing: 2) {
                Text(value)
                    .font(.system(size: size * 0.27, weight: .bold, design: .rounded))
                    .contentTransition(.numericText())
                Text(caption)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: size, height: size)
    }
}

/// Fila de métrica: anillo pequeño con icono, título, frase de contexto y valor.
struct MetricRow: View {
    var metric: Metric
    var day: DayScores?
    var subtitle: String
    var subtitleColor: Color = .secondary

    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                RingView(progress: (metric.value(day) ?? 0) / metric.maxValue, color: metric.color(day), lineWidth: 5)
                Image(systemName: metric.symbol)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(metric.color(day))
            }
            .frame(width: 46, height: 46)
            VStack(alignment: .leading, spacing: 2) {
                Text(metric.title).font(.headline)
                Text(subtitle).font(.subheadline).foregroundStyle(subtitleColor).lineLimit(1)
            }
            Spacer()
            Text(metric.text(day))
                .font(.system(.title3, design: .rounded, weight: .bold))
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.tertiary)
        }
        .padding(.vertical, 6)
        .contentShape(.rect)
    }
}

/// Recuadro de dato con valor grande, ideal en rejillas de 2 columnas.
struct StatTile<Accessory: View>: View {
    var title: String
    var value: String
    var unit: String = ""
    var note: String?
    var noteColor: Color = .secondary
    @ViewBuilder var accessory: Accessory

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top) {
                Text(title).font(.subheadline).foregroundStyle(.secondary)
                    .lineLimit(1).minimumScaleFactor(0.75)
                Spacer(minLength: 4)
                accessory
            }
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value).font(.system(.title2, design: .rounded, weight: .bold))
                if !unit.isEmpty { Text(unit).font(.footnote).foregroundStyle(.secondary) }
            }
            if let note {
                Text(note).font(.caption.weight(.medium)).foregroundStyle(noteColor)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(CardFill(), in: .rect(cornerRadius: 20))
        .shadow(color: .black.opacity(0.05), radius: 8, y: 3)
    }
}

extension StatTile where Accessory == EmptyView {
    init(title: String, value: String, unit: String = "", note: String? = nil, noteColor: Color = .secondary) {
        self.init(title: title, value: value, unit: unit, note: note, noteColor: noteColor) { EmptyView() }
    }
}

// MARK: - Textos

enum Copy {
    static func headline(_ recovery: Int?) -> String {
        guard let r = recovery else { return "Aún te estoy conociendo" }
        switch r {
        case 67...: return "Listo para darlo todo"
        case 34..<67: return "Día para ir con calma"
        default: return "Hoy toca recargar"
        }
    }

    static func body(_ recovery: Int?) -> String {
        guard let r = recovery else {
            return "Necesito al menos 5 noches con HRV del reloj para calcular tu recuperación. Mientras tanto, ya puedes ver tu sueño y tu estrés."
        }
        switch r {
        case 67...: return "Tu cuerpo se ha recuperado bien. Buen día para entrenar fuerte o probar algo nuevo."
        case 34..<67: return "Vas recuperado a medias. Muévete, pero sin forzar: un entreno suave o una caminata larga."
        default: return "Tu cuerpo pide descanso. Duerme bien, bebe agua y deja lo intenso para otro día."
        }
    }

    static func targetStrain(_ recovery: Int?) -> String {
        guard let r = recovery else { return "—" }
        switch r {
        case 67...: return "14–18"
        case 34..<67: return "10–14"
        default: return "0–10"
        }
    }

    static func sleepQuality(_ score: Int?) -> String {
        guard let s = score else { return "Sin datos" }
        switch s {
        case 90...: return "Excelente"
        case 75..<90: return "Buena"
        case 55..<75: return "Regular"
        default: return "Mala"
        }
    }
}

func hours(_ seconds: TimeInterval) -> String {
    let m = Int(seconds / 60)
    return m >= 60 ? "\(m / 60) h \(m % 60) min" : "\(m) min"
}

func stressColor(_ v: Int) -> Color {
    switch v {
    case ..<26: .teal
    case ..<51: .green
    case ..<76: .orange
    default: .red
    }
}

/// Diferencia frente a la media, con color según si es buena o mala.
func deltaNote(current: Double?, baseline: Double?, unit: String, higherIsBetter: Bool, decimals: Bool = false) -> (String, Color)? {
    guard let current, let baseline else { return nil }
    let diff = decimals ? ((current - baseline) * 10).rounded() / 10 : (current - baseline).rounded()
    if diff == 0 { return ("Igual que tu media", .secondary) }
    let good = higherIsBetter ? diff > 0 : diff < 0
    let amount = decimals ? String(format: "%.1f", abs(diff)) : "\(Int(abs(diff)))"
    return ("\(diff > 0 ? "▲" : "▼") \(amount) \(unit) vs. tu media", good ? .green : .orange)
}

import SwiftUI
import HealthCore

// MARK: - Temas

/// Aspecto de la app, a elegir en Ajustes.
enum AppTheme: String, CaseIterable, Identifiable {
    case suave, cristal, nocturno, minimal
    var id: String { rawValue }

    var name: String {
        switch self {
        case .suave: "Suave"
        case .cristal: "Liquid Glass"
        case .nocturno: "Nocturno"
        case .minimal: "Minimal"
        }
    }

    var detail: String {
        switch self {
        case .suave: "Tonos pastel y tarjetas blancas, al estilo de Gentler Streak y Bevel."
        case .cristal: "El cristal líquido de Apple: tarjetas y controles translúcidos que dejan pasar el color del fondo."
        case .nocturno: "Negro con colores neón y brillo, al estilo deportivo de Whoop."
        case .minimal: "Limpio y sobrio, como la app Salud de Apple."
        }
    }

    /// Nocturno siempre es oscuro; los demás siguen el ajuste del sistema.
    var colorScheme: ColorScheme? { self == .nocturno ? .dark : nil }
    var cardRadius: CGFloat {
        switch self {
        case .minimal: 14
        case .cristal: 28
        case .suave, .nocturno: 24
        }
    }
    var fontDesign: Font.Design { self == .minimal || self == .cristal ? .default : .rounded }

    static let storageKey = "theme"
    static let glassTintedKey = "glassTinted"
}

private struct ThemeKey: EnvironmentKey {
    static let defaultValue: AppTheme = .suave
}

extension EnvironmentValues {
    var appTheme: AppTheme {
        get { self[ThemeKey.self] }
        set { self[ThemeKey.self] = newValue }
    }

    /// Liquid Glass más opaco, para leer mejor (Ajustes › Cristal).
    @Entry var glassTinted = false
}

// MARK: - Estilo común

/// Fondo con un degradado arriba, teñido del color del día (según el tema).
struct TintedBackground: View {
    @Environment(\.appTheme) var theme
    @Environment(\.colorScheme) var scheme
    var tint: Color
    var dark = false

    var body: some View {
        ZStack {
            switch theme {
            case .suave:
                (dark ? Color(red: 0.07, green: 0.06, blue: 0.16) : Color(.systemGroupedBackground))
                // Cielo de la hora del día detrás del color de la recuperación.
                LinearGradient(colors: [Sky.color().opacity(dark ? 0.25 : 0.3), Sky.color().opacity(0)],
                               startPoint: .topTrailing, endPoint: .center)
                LinearGradient(colors: [tint.opacity(dark ? 0.55 : 0.32), tint.opacity(0)],
                               startPoint: .topLeading, endPoint: .center)
            case .cristal:
                GlassBackdrop(tint: tint, dark: dark || scheme == .dark)
            case .nocturno:
                Color.black
                RadialGradient(colors: [tint.opacity(0.35), tint.opacity(0)], center: .top, startRadius: 0, endRadius: 420)
            case .minimal:
                Color(.systemGroupedBackground)
            }
        }
        .ignoresSafeArea()
    }
}

/// Manchas de color suaves detrás del cristal: sin algo que refractar, Liquid Glass se ve gris y plano.
struct GlassBackdrop: View {
    var tint: Color
    var dark: Bool

    var body: some View {
        let base = dark ? Color(red: 0.04, green: 0.05, blue: 0.1) : Color(red: 0.95, green: 0.96, blue: 0.99)
        let k = dark ? 0.45 : 0.5
        // El amarillo sobre fondo oscuro se vuelve verdoso: se lleva hacia el ámbar.
        let main = base.mix(with: tint == .yellow ? Color.yellow.mix(with: .orange, by: 0.6) : tint, by: k)
        // De noche y en claro, el cielo casi sin color: si es oscuro, iOS pone el título en blanco y no se lee al bajar.
        let sky = base.mix(with: Sky.color(), by: !dark && Sky.isNight() ? 0.22 : k)
        let cool = base.mix(with: .indigo, by: k * 0.6)
        let warm = base.mix(with: .pink, by: k * 0.4)
        MeshGradient(width: 3, height: 3,
                     points: [[0, 0], [0.5, 0], [1, 0], [0, 0.45], [0.6, 0.4], [1, 0.55], [0, 1], [0.5, 1], [1, 1]],
                     colors: [main, sky, sky, cool, main, warm, base, cool, main])
    }
}

/// Superficie de tarjetas, botones y etiquetas: cristal en el tema Liquid Glass y relleno en los demás.
struct Surface<S: Shape>: ViewModifier {
    @Environment(\.appTheme) private var theme
    var shape: S
    /// Color cuando está seleccionado; nil usa el relleno normal de tarjeta.
    var tint: Color?
    /// Responde al dedo (solo para lo que se puede tocar).
    var interactive = false
    @Environment(\.glassTinted) private var tinted

    func body(content: Content) -> some View {
        if theme == .cristal {
            content.glassEffect(glass, in: shape)
        } else {
            content.background(tint.map { AnyShapeStyle($0) } ?? AnyShapeStyle(CardFill()), in: shape)
        }
    }

    private var glass: Glass {
        let g = Glass.regular.tint(tint ?? (tinted ? Color(.systemBackground).opacity(0.6) : nil))
        return interactive ? g.interactive() : g
    }
}

/// Botón ancho principal o secundario: de cristal en Liquid Glass.
struct ActionButtonStyle: ViewModifier {
    @Environment(\.appTheme) private var theme
    var prominent = true

    func body(content: Content) -> some View {
        switch (theme == .cristal, prominent) {
        case (true, true): content.buttonStyle(.glassProminent)
        case (true, false): content.buttonStyle(.glass)
        case (false, true): content.buttonStyle(.borderedProminent)
        case (false, false): content.buttonStyle(.bordered)
        }
    }
}

extension View {
    func surface(_ shape: some Shape, tint: Color? = nil, interactive: Bool = false) -> some View {
        modifier(Surface(shape: shape, tint: tint, interactive: interactive))
    }

    func actionButton(prominent: Bool = true) -> some View {
        modifier(ActionButtonStyle(prominent: prominent))
    }
}

/// Agrupa piezas de cristal cercanas para que se dibujen en una sola pasada. En los demás temas no hace nada.
struct GlassGroup<Content: View>: View {
    @Environment(\.appTheme) private var theme
    @ViewBuilder var content: Content

    var body: some View {
        if theme == .cristal {
            GlassEffectContainer(spacing: 0) { content }
        } else {
            content
        }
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
        .surface(.rect(cornerRadius: theme.cardRadius))
        .overlay {
            if theme == .nocturno {
                RoundedRectangle(cornerRadius: theme.cardRadius).strokeBorder(.white.opacity(0.08))
            }
        }
        .shadow(color: .black.opacity(theme == .suave ? 0.06 : 0), radius: 12, y: 4)
    }

    @Environment(\.appTheme) var theme
}

/// Relleno de tarjeta: blanco en claro, gris translúcido en oscuro (el negro puro no se distingue del fondo).
struct CardFill: ShapeStyle {
    func resolve(in environment: EnvironmentValues) -> Color {
        switch environment.appTheme {
        case .nocturno: return Color(white: 0.085)
        case .minimal: return environment.colorScheme == .dark ? Color(white: 0.11) : .white
        case .suave, .cristal: return environment.colorScheme == .dark ? Color.white.opacity(0.09) : Color.white.opacity(0.92)
        }
    }
}

/// Indicador grande en arco de 270°, con el número en el centro.
struct ArcGauge: View {
    @Environment(\.appTheme) var theme
    var progress: Double
    var color: Color
    var value: String
    var caption: String
    var size: CGFloat = 210
    /// Grosor del arco: fino en Minimal.
    private var stroke: CGFloat { theme == .minimal ? 0.035 : 0.075 }

    var body: some View {
        ZStack {
            if theme == .cristal {
                Color.clear.frame(width: size * 0.8, height: size * 0.8).surface(.circle)
            }
            Circle().trim(from: 0, to: 0.75)
                .stroke(color.opacity(0.15), style: StrokeStyle(lineWidth: size * stroke, lineCap: .round))
                .rotationEffect(.degrees(135))
            Circle().trim(from: 0, to: 0.75 * max(0.001, min(progress, 1)))
                .stroke(AngularGradient(colors: [color.opacity(0.55), color], center: .center,
                                        startAngle: .degrees(0), endAngle: .degrees(270)),
                        style: StrokeStyle(lineWidth: size * stroke, lineCap: theme == .minimal ? .butt : .round))
                .rotationEffect(.degrees(135))
                .shadow(color: theme == .nocturno ? color.opacity(0.8) : .clear, radius: 12)
                .animation(.spring(duration: 0.9), value: progress)
            VStack(spacing: 2) {
                Text(value)
                    .font(.system(size: size * 0.27, weight: theme == .minimal ? .semibold : .bold, design: theme.fontDesign))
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
        .surface(.rect(cornerRadius: 20))
        .shadow(color: .black.opacity(theme == .cristal ? 0 : 0.05), radius: 8, y: 3)
    }

    @Environment(\.appTheme) var theme
}

extension StatTile where Accessory == EmptyView {
    init(title: String, value: String, unit: String = "", note: String? = nil, noteColor: Color = .secondary) {
        self.init(title: title, value: value, unit: unit, note: note, noteColor: noteColor) { EmptyView() }
    }
}

// MARK: - Textos

enum Copy {
    /// Noches con HRV que hacen falta: 5 para conocerte y la de hoy para comparar.
    static let nightsNeeded = 6

    /// Por qué no hay recuperación: aún no has dormido, falta historial o anoche no hubo datos.
    static func headline(_ recovery: Int?, awaitingSleep: Bool = false, nights: Int = 0) -> String {
        guard let r = recovery else {
            if awaitingSleep { return "Hora de descansar" }
            return nights < nightsNeeded ? "Aún te estoy conociendo" : "Sin datos de anoche"
        }
        switch r {
        case 67...: return "Listo para darlo todo"
        case 34..<67: return "Día para ir con calma"
        default: return "Hoy toca recargar"
        }
    }

    static func body(_ recovery: Int?, awaitingSleep: Bool = false, nights: Int = 0) -> String {
        guard let r = recovery else {
            if awaitingSleep { return "Tu recuperación aparecerá cuando te despiertes. Duerme con el reloj puesto." }
            return nights < nightsNeeded
                ? "Necesito \(nightsNeeded) noches con HRV del reloj para calcular tu recuperación. Mientras tanto, ya puedes ver tu sueño y tu estrés."
                : "El reloj no midió tu HRV esta noche. Llévalo al dormir y la recuperación volverá mañana."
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
    guard seconds.isFinite, seconds > 0 else { return "0 min" }
    let m = Int(seconds / 60)
    return m >= 60 ? "\(m / 60) h \(m % 60) min" : "\(m) min"
}

/// "Hoy", "Ayer" o "Lunes, 21 de diciembre".
func dayTitle(_ day: Date) -> String {
    if Calendar.current.isDateInToday(day) { return "Hoy" }
    if Calendar.current.isDateInYesterday(day) { return "Ayer" }
    let s = day.formatted(.dateTime.weekday(.wide).day().month(.wide))
    return s.prefix(1).uppercased() + s.dropFirst()
}

/// Diferencia frente a la media, con color según si es buena o mala.
func deltaNote(current: Double?, baseline: Double?, unit: String, higherIsBetter: Bool, decimals: Bool = false) -> (String, Color)? {
    guard let current, let baseline else { return nil }
    let diff = decimals ? ((current - baseline) * 10).rounded() / 10 : (current - baseline).rounded()
    if diff == 0 { return ("Igual que tu media", .secondary) }
    let good = higherIsBetter ? diff > 0 : diff < 0
    let amount = decimals ? dec1(abs(diff)) : "\(Int(abs(diff)))"
    return ("\(diff > 0 ? "▲" : "▼") \(amount) \(unit) vs. tu media", good ? .green : .orange)
}

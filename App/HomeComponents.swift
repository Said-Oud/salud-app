import SwiftUI
import Charts
import HealthCore

// MARK: - Orbe de recuperación

/// Esfera de luz con el número de recuperación. Late al ritmo del pulso en reposo y sus manchas de color
/// giran despacio. Con "Reducir movimiento" se queda quieta.
struct RecoveryOrb: View {
    @Environment(\.appTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var progress: Double
    var color: Color
    var value: String
    var caption: String
    var restingHR: Double?
    var size: CGFloat = 230

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion)) { context in
            let t = reduceMotion ? 0 : context.date.timeIntervalSinceReferenceDate
            orb(time: t)
        }
        .frame(width: size, height: size)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(caption) \(value)")
    }

    /// Latido: subida rápida y bajada lenta, con un segundo golpe más suave (como un pulso real).
    private func beat(_ t: Double) -> Double {
        let period = 60 / max(40, min(restingHR ?? 60, 100))
        let phase = t.truncatingRemainder(dividingBy: period) / period
        let first = exp(-pow((phase - 0.08) / 0.05, 2))
        let second = 0.45 * exp(-pow((phase - 0.28) / 0.06, 2))
        return first + second
    }

    /// Tono oscuro del propio color. El amarillo con negro se vuelve verdoso: se oscurece hacia ámbar.
    private var scrim: Color {
        color == .yellow ? Color(red: 0.45, green: 0.2, blue: 0) : color.mix(with: .black, by: 0.7)
    }

    private func orb(time t: Double) -> some View {
        let pulse = 1 + 0.025 * beat(t)
        let core = size * 0.74
        let glow = theme == .nocturno ? 0.9 : 0.55
        return ZStack {
            // Halo exterior
            Circle()
                .fill(RadialGradient(colors: [color.opacity(glow * 0.6), color.opacity(0)],
                                     center: .center, startRadius: core * 0.3, endRadius: size * 0.55))
                .scaleEffect(pulse * 1.02)

            // Anillo fino con el progreso
            Circle().stroke(color.opacity(0.15), lineWidth: 3)
            Circle()
                .trim(from: 0, to: max(0.001, min(progress, 1)))
                .stroke(color, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .shadow(color: color.opacity(glow), radius: 6)
                .animation(.spring(duration: 1.2), value: progress)

            // Cuerpo del orbe: tres manchas de luz que giran a distinta velocidad
            ZStack {
                Circle().fill(color.opacity(0.35))
                blob(color, angle: t * 0.35, radius: core * 0.18, size: core * 0.8)
                blob(color.mix(with: .white, by: 0.35), angle: -t * 0.5 + 2, radius: core * 0.22, size: core * 0.6)
                blob(color.mix(with: .blue, by: 0.25), angle: t * 0.27 + 4, radius: core * 0.2, size: core * 0.65)
                // Brillo de cristal arriba a la izquierda
                Ellipse()
                    .fill(LinearGradient(colors: [.white.opacity(0.55), .white.opacity(0)], startPoint: .top, endPoint: .bottom))
                    .frame(width: core * 0.55, height: core * 0.3)
                    .offset(x: -core * 0.12, y: -core * 0.26)
                    .blur(radius: 6)
            }
            .frame(width: core, height: core)
            .clipShape(Circle())
            .overlay(Circle().strokeBorder(.white.opacity(0.35), lineWidth: 1))
            .scaleEffect(pulse)
            .shadow(color: color.opacity(0.45), radius: 24, y: 8)

            // Lente de cristal que refracta las manchas de luz de debajo.
            if theme == .cristal {
                Color.clear.frame(width: core, height: core).glassEffect(.clear, in: .circle)
            }

            // Sombra suave detrás del número: el blanco no se lee sobre el amarillo.
            Circle()
                .fill(RadialGradient(colors: [scrim.opacity(0.62), scrim.opacity(0.45), scrim.opacity(0)],
                                     center: .center, startRadius: 0, endRadius: core * 0.5))
                .frame(width: core, height: core)

            VStack(spacing: 0) {
                Text(value)
                    .font(.system(size: size * 0.22, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.35), radius: 8, y: 2)
                    .contentTransition(.numericText())
                Text(caption)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.4), radius: 4, y: 1)
            }
        }
    }

    private func blob(_ c: Color, angle: Double, radius: CGFloat, size: CGFloat) -> some View {
        Circle()
            .fill(RadialGradient(colors: [c, c.opacity(0)], center: .center, startRadius: 0, endRadius: size / 2))
            .frame(width: size, height: size)
            .offset(x: cos(angle) * radius, y: sin(angle) * radius)
            .blur(radius: 10)
            .blendMode(.plusLighter)
    }
}

/// Etiqueta en cápsula: fondo del mismo color que el texto o, en Liquid Glass, cristal con el icono en color.
struct Pill: ViewModifier {
    @Environment(\.appTheme) private var theme
    @Environment(\.colorScheme) private var scheme
    var color: Color

    func body(content: Content) -> some View {
        if theme == .cristal {
            // Texto en primary: el color sobre cristal claro no da contraste suficiente.
            content.foregroundStyle(.primary).glassEffect(.regular.tint(color.opacity(0.25)), in: .capsule)
        } else {
            // En claro se oscurece el texto: amarillo sobre amarillo pálido no se lee.
            content.background(color.opacity(0.15), in: .capsule)
                .foregroundStyle(scheme == .dark ? color : color.mix(with: .black, by: 0.35))
        }
    }
}

// MARK: - Por qué este número

/// Píldoras con lo que ha movido la recuperación de hoy frente a lo habitual.
struct RecoveryReasons: View {
    var day: DayScores?

    /// Efecto en la recuperación: ayuda, resta o apenas cambia.
    enum Effect { case good, bad, neutral
        var color: Color { switch self { case .good: .green; case .bad: .orange; case .neutral: .secondary } }
    }

    private struct Reason: Identifiable {
        var id: String { text }
        var text: String
        var symbol: String
        var effect: Effect
    }

    /// "+8" / "−3" / "0" con el signo menos tipográfico.
    private func signed(_ v: Int) -> String { v > 0 ? "+\(v)" : (v < 0 ? "−\(-v)" : "0") }

    private var reasons: [Reason] {
        guard let day else { return [] }
        var out: [Reason] = []
        if let hrv = day.hrv, let base = day.hrvBaseline, base > 0 {
            let pct = Int(((hrv / base - 1) * 100).rounded())
            let effect: Effect = abs(pct) < 5 ? .neutral : (pct > 0 ? .good : .bad)
            out.append(Reason(text: "HRV \(signed(pct)) %", symbol: pct == 0 ? "equal" : (pct > 0 ? "arrow.up" : "arrow.down"), effect: effect))
        }
        if let rhr = day.restingHR, let base = day.restingHRBaseline {
            let d = Int((rhr - base).rounded())
            let effect: Effect = abs(d) <= 1 ? .neutral : (d < 0 ? .good : .bad)
            out.append(Reason(text: "Pulso \(signed(d)) lpm", symbol: d == 0 ? "equal" : (d > 0 ? "arrow.up" : "arrow.down"), effect: effect))
        }
        if let s = day.sleepScore {
            out.append(Reason(text: "Sueño \(s)", symbol: "moon.fill", effect: s >= 70 ? .good : (s >= 50 ? .neutral : .bad)))
        }
        if let t = day.wristTempDelta, abs(t) >= 0.4 {
            out.append(Reason(text: "Temp. \(dec1Signed(t)) °C", symbol: "thermometer.medium", effect: .bad))
        }
        return out
    }

    var body: some View {
        if !reasons.isEmpty {
            HStack(spacing: 6) {
                ForEach(reasons) { r in
                    Label(r.text, systemImage: r.symbol)
                        .font(.caption.weight(.semibold))
                        .labelStyle(.titleAndIcon)
                        .lineLimit(1)
                        .padding(.horizontal, 9).padding(.vertical, 5)
                        .modifier(Pill(color: r.effect.color))
                }
            }
            .minimumScaleFactor(0.8)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Motivos: " + reasons.map(\.text).joined(separator: ", "))
        }
    }
}

// MARK: - Aprendiendo tu línea base

/// En lugar de un "—": cuántas noches faltan para tener recuperación.
struct CalibratingCard: View {
    var nights: Int
    var needed = Copy.nightsNeeded

    var body: some View {
        Card {
            HStack(spacing: 12) {
                Image(systemName: "sparkles").font(.title2).foregroundStyle(.purple)
                    .symbolEffect(.pulse)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Aprendiendo tu normalidad").font(.headline)
                    Text("Llevas \(min(nights, needed)) de \(needed) noches con HRV. Duerme con el reloj y la recuperación aparecerá sola.")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
            }
            ProgressView(value: Double(min(nights, needed)), total: Double(needed))
                .tint(.purple)
        }
    }
}

// MARK: - Tu semana

/// Siete anillos pequeños con la recuperación de cada día y la inicial del día debajo.
struct WeekStrip: View {
    var days: [DayScores]

    var body: some View {
        let week = Array(days.suffix(7))
        HStack(spacing: 0) {
            ForEach(week) { d in
                let isToday = Calendar.current.isDateInToday(d.date)
                VStack(spacing: 5) {
                    ZStack {
                        RingView(progress: Double(d.recovery ?? 0) / 100, color: Metric.recovery.color(d), lineWidth: 4)
                        Text(d.recovery.map { "\($0)" } ?? "·")
                            .font(.system(size: 11, weight: .bold, design: .rounded))
                    }
                    .frame(width: 34, height: 34)
                    Text(d.date.formatted(.dateTime.weekday(.narrow)).uppercased())
                        .font(.caption2.weight(isToday ? .bold : .regular))
                        .foregroundStyle(isToday ? .primary : .secondary)
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(d.date.formatted(.dateTime.weekday(.wide))): recuperación \(d.recovery.map { "\($0) %" } ?? "sin datos")")
            }
        }
    }
}

// MARK: - Tarjeta de métrica

/// Tarjeta cuadrada de la cuadrícula de Hoy: icono, valor grande, frase y la gráfica de 14 días.
struct MetricTile: View {
    var metric: Metric
    var day: DayScores?
    var history: [DayScores]
    var subtitle: String

    var body: some View {
        let color = metric.color(day)
        let values = history.suffix(14).map { metric.value($0) }
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: metric.symbol)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(color)
                    .frame(width: 28, height: 28)
                    .background(color.opacity(0.15), in: .circle)
                Text(metric.title).font(.subheadline.weight(.semibold))
                Spacer(minLength: 0)
            }
            Text(metric.text(day))
                .font(.system(.title, design: .rounded, weight: .bold))
                .contentTransition(.numericText())
            Text(subtitle)
                .font(.caption).foregroundStyle(.secondary)
                .lineLimit(2, reservesSpace: true)
            MiniBars(values: values, color: color,
                     maxValue: metric == .stress ? max(50, values.compactMap { $0 }.max() ?? 0) : metric.maxValue)
                .frame(height: 30)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .surface(.rect(cornerRadius: 22), interactive: true)
        .contentShape(.rect(cornerRadius: 22))
    }
}

/// Barras finas de los últimos días; la de hoy, más intensa.
struct MiniBars: View {
    var values: [Double?]
    var color: Color
    var maxValue: Double

    var body: some View {
        GeometryReader { geo in
            let n = max(values.count, 1)
            let gap: CGFloat = 3
            let w = max(2, (geo.size.width - gap * CGFloat(n - 1)) / CGFloat(n))
            HStack(alignment: .bottom, spacing: gap) {
                ForEach(Array(values.enumerated()), id: \.offset) { i, v in
                    let ratio = min(max((v ?? 0) / max(maxValue, 1), 0.06), 1)
                    Capsule()
                        .fill(color.opacity(i == values.count - 1 ? 1 : (v == nil ? 0.12 : 0.35)))
                        .frame(width: w, height: geo.size.height * ratio)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .bottomLeading)
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Cielo según la hora

/// Color del cielo para la hora actual: amanecer, día, atardecer o noche.
enum Sky {
    static func isNight(at date: Date = .now) -> Bool {
        !(6..<21).contains(Calendar.current.component(.hour, from: date))
    }

    static func color(at date: Date = .now) -> Color {
        let h = Calendar.current.component(.hour, from: date)
        switch h {
        case 6..<9: return Color(red: 1.0, green: 0.72, blue: 0.55)    // amanecer
        case 9..<18: return Color(red: 0.55, green: 0.78, blue: 1.0)   // día
        case 18..<21: return Color(red: 0.85, green: 0.5, blue: 0.75)  // atardecer
        default: return Color(red: 0.25, green: 0.3, blue: 0.6)        // noche
        }
    }
}

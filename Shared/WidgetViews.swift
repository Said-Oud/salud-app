#if os(iOS)
import SwiftUI
import Charts
import WidgetKit
import HealthCore

// Vistas de los widgets. Aquí, y no en la extensión, para que la app las enseñe en su galería tal cual son.

/// Todo lo que puede pintar un widget en un momento dado.
struct WidgetSnapshot {
    var date: Date
    var day: DayScores?
    var live: LiveState?
    var week: [DayLite] = []

    static func current(at date: Date = .now) -> WidgetSnapshot {
        WidgetSnapshot(date: date, day: SharedStore.loadCurrentDay(), live: SharedStore.live, week: SharedStore.week)
    }

    func at(_ date: Date) -> WidgetSnapshot {
        var copy = self
        copy.date = date
        // Pasada la medianoche, lo de ayer ya no es "hoy".
        if let d = day, !Calendar.current.isDate(d.date, inSameDayAs: date) { copy.day = nil }
        return copy
    }

    // MARK: Estrés

    var stressNow: Int? { live?.currentStress(at: date) }
    /// El de ahora, el último de hoy o el último tramo de 15 minutos.
    var stress: Int? { stressNow ?? live?.lastKnown(at: date)?.value ?? day?.stressTimeline?.last?.value }
    var stressNote: String {
        guard stress != nil else { return "Sin lecturas aún" }
        if stressNow != nil { return live?.age(at: date) ?? "" }
        if live?.isFresh(at: date) == true {
            if live?.recovering == true { return "Tras entrenar" }
            if live?.moving == true { return "En movimiento" }
        }
        return live?.lastKnown(at: date).map { LiveState.age(of: $0.date, at: date) } ?? "Hoy"
    }
    var stressTint: Color { stress.map(stressColor) ?? .gray }

    // MARK: Energía, sueño y recuperación

    var battery: Int? { day?.batteryNow }
    var energyTint: Color { Metric.energy.color(day) }
    var recoveryTint: Color { Metric.recovery.color(day) }
    var recoveryWord: String {
        guard let r = day?.recovery else { return day?.awaitingSleep == true ? "Toca dormir" : "Sin datos" }
        return r >= 67 ? "A por todas" : (r >= 34 ? "Con calma" : "Recarga")
    }
    var heartRate: Int? { live?.isFresh(at: date) == true ? live?.heartRate.map { Int($0.rounded()) } : nil }
    /// De madrugada, la hora de acostarse recomendada ya es la de la noche en curso.
    var bedtime: String? {
        day?.awaitingSleep == true ? nil : day?.recommendedBedtime.map { $0.formatted(date: .omitted, time: .shortened) }
    }
}

// MARK: - Piezas

/// Fondo con el color del dato, como la pantalla que abre.
struct WidgetBackground: View {
    var tint: Color

    var body: some View {
        // El amarillo sobre negro se vuelve verdoso: se lleva hacia el ámbar.
        let tint = tint == .yellow ? Color.yellow.mix(with: .orange, by: 0.55) : tint
        ZStack {
            Color(.systemBackground)
            LinearGradient(colors: [tint.opacity(0.38), tint.opacity(0.08)], startPoint: .topLeading, endPoint: .bottomTrailing)
        }
    }
}

private struct WidgetTitle: View {
    var text: String
    var symbol: String
    var tint: Color
    var trailing: String?

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: symbol).foregroundStyle(tint).widgetAccentable()
            Text(text)
            Spacer(minLength: 0)
            if let trailing { Text(trailing).fontWeight(.regular).foregroundStyle(.secondary) }
        }
        .font(.caption.weight(.semibold))
        .lineLimit(1)
        .minimumScaleFactor(0.8)
    }
}

/// Medidor abierto por abajo, con el valor dentro.
private struct WidgetGauge: View {
    var progress: Double
    var tint: Color
    var value: String
    var caption: String?
    var size: CGFloat

    var body: some View {
        let line = size * 0.1
        ZStack {
            Circle().trim(from: 0, to: 0.75).stroke(tint.opacity(0.22), style: StrokeStyle(lineWidth: line, lineCap: .round))
                .rotationEffect(.degrees(135))
            Circle().trim(from: 0, to: 0.75 * min(max(progress, 0.01), 1))
                .stroke(tint.gradient, style: StrokeStyle(lineWidth: line, lineCap: .round))
                .rotationEffect(.degrees(135))
                .widgetAccentable()
            VStack(spacing: -1) {
                Text(value).font(.system(size: size * 0.31, weight: .bold, design: .rounded)).minimumScaleFactor(0.6).lineLimit(1)
                if let caption { Text(caption).font(.system(size: size * 0.115, weight: .medium)).foregroundStyle(.secondary).lineLimit(1) }
            }
            .padding(.horizontal, line)
        }
        .padding(line / 2)
        .frame(width: size, height: size)
    }
}

/// Nombre, valor y barra de progreso en una línea.
private struct WidgetRow: View {
    var symbol: String
    var name: String
    var value: String
    var progress: Double
    var tint: Color

    var body: some View {
        VStack(spacing: 3) {
            HStack(spacing: 5) {
                Image(systemName: symbol).font(.caption2.weight(.bold)).foregroundStyle(tint).frame(width: 14)
                Text(name).font(.caption).foregroundStyle(.secondary)
                Spacer(minLength: 4)
                Text(value).font(.system(.caption, design: .rounded, weight: .bold)).monospacedDigit()
            }
            GeometryReader { geo in
                Capsule().fill(tint.opacity(0.2))
                Capsule().fill(tint.gradient).frame(width: max(4, geo.size.width * min(max(progress, 0), 1))).widgetAccentable()
            }
            .frame(height: 4)
        }
        .lineLimit(1)
    }
}

/// Barras de estrés. Con `fullDay`, las 24 horas; si no, solo el tramo que hay.
struct StressBars: View {
    var points: [TimePoint]
    var fullDay = false
    var monochrome = false

    var body: some View {
        if points.isEmpty {
            Text("Sin ratos quietos medidos hoy").font(.caption2).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            let first = Double(points.first?.minute ?? 0) / 60, last = Double(points.last?.minute ?? 0) / 60
            let start = fullDay ? min(6, first.rounded(.down)) : first - 0.25
            let end = fullDay ? 24 : max(last + 0.25, first + 1)
            Chart {
                if fullDay {
                    ForEach([25, 50, 75], id: \.self) { y in
                        RuleMark(y: .value("Nivel", y)).foregroundStyle(.secondary.opacity(0.18)).lineStyle(StrokeStyle(lineWidth: 0.5))
                    }
                }
                ForEach(points) { p in
                    BarMark(x: .value("Hora", Double(p.minute) / 60), y: .value("Estrés", max(p.value, 6)), width: .fixed(3))
                        .foregroundStyle(monochrome ? AnyShapeStyle(.primary) : AnyShapeStyle(stressColor(p.value).gradient))
                        .clipShape(.capsule)
                }
            }
            .chartXScale(domain: start...end)
            .chartYScale(domain: 0...100)
            .chartYAxis(.hidden)
            .chartXAxis {
                AxisMarks(values: fullDay ? [6.0, 12, 18] : [Double]()) { v in
                    AxisValueLabel(anchor: .top) { Text("\(Int(v.as(Double.self) ?? 0)) h").font(.system(size: 9)) }
                }
            }
        }
    }
}

/// Energía desde que te levantas.
private struct EnergyCurve: View {
    var points: [TimePoint]
    var tint: Color

    var body: some View {
        if points.count < 2 {
            Text("Aparecerá cuando te levantes").font(.caption2).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            Chart(points) { p in
                AreaMark(x: .value("Hora", Double(p.minute) / 60), y: .value("Energía", p.value))
                    .foregroundStyle(LinearGradient(colors: [tint.opacity(0.45), tint.opacity(0.03)], startPoint: .top, endPoint: .bottom))
                    .interpolationMethod(.monotone)
                LineMark(x: .value("Hora", Double(p.minute) / 60), y: .value("Energía", p.value))
                    .foregroundStyle(tint).lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
                    .interpolationMethod(.monotone)
            }
            .chartXScale(domain: min(6, Double(points[0].minute) / 60)...24)
            .chartYScale(domain: 0...100)
            .chartYAxis(.hidden)
            .chartXAxis {
                AxisMarks(values: [6.0, 12, 18]) { v in
                    AxisValueLabel(anchor: .top) { Text("\(Int(v.as(Double.self) ?? 0)) h").font(.system(size: 9)) }
                }
            }
        }
    }
}

// MARK: - Resumen (Pulso)

struct SummarySmall: View {
    var data: WidgetSnapshot

    var body: some View {
        VStack(spacing: 4) {
            WidgetTitle(text: "Recuperación", symbol: "heart.fill", tint: data.recoveryTint)
            Spacer(minLength: 0)
            WidgetGauge(progress: Double(data.day?.recovery ?? 0) / 100, tint: data.recoveryTint,
                        value: data.day?.recovery.map { "\($0)%" } ?? "—", caption: nil, size: 84)
            Text(data.recoveryWord).font(.system(.footnote, design: .rounded, weight: .bold)).padding(.top, -10)
            Spacer(minLength: 0)
            HStack {
                Text(data.day?.hrv.map { "HRV \(Int($0))" } ?? "HRV —")
                Spacer()
                Text(data.day?.restingHR.map { "\(Int($0)) lpm" } ?? "— lpm")
            }
            .font(.caption2).foregroundStyle(.secondary)
        }
    }
}

struct SummaryMedium: View {
    var data: WidgetSnapshot

    var body: some View {
        HStack(spacing: 16) {
            VStack(spacing: 0) {
                WidgetGauge(progress: Double(data.day?.recovery ?? 0) / 100, tint: data.recoveryTint,
                            value: data.day?.recovery.map { "\($0)%" } ?? "—", caption: "Recup.", size: 104)
                Text(data.recoveryWord).font(.system(.subheadline, design: .rounded, weight: .bold)).padding(.top, -10)
            }
            VStack(spacing: 9) {
                WidgetRow(symbol: "bed.double.fill", name: "Sueño", value: data.day?.sleep.map { widgetHours($0.asleep) } ?? "—",
                          progress: Double(data.day?.sleepScore ?? 0) / 100, tint: .indigo)
                WidgetRow(symbol: "bolt.fill", name: "Energía", value: data.battery.map { "\($0) %" } ?? "—",
                          progress: Double(data.battery ?? 0) / 100, tint: data.battery == nil ? .gray : data.energyTint)
                WidgetRow(symbol: "waveform.path.ecg", name: "Estrés", value: data.stress.map { "\($0) · \(Stress.label($0))" } ?? "—",
                          progress: Double(data.stress ?? 0) / 100, tint: data.stressTint)
                WidgetRow(symbol: "flame.fill", name: "Esfuerzo", value: data.day?.strain.map { dec1($0) } ?? "—",
                          progress: (data.day?.strain ?? 0) / 21, tint: .blue)
            }
        }
    }
}

struct SummaryLarge: View {
    var data: WidgetSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SummaryMedium(data: data).frame(height: 122)
            Divider()
            VStack(alignment: .leading, spacing: 6) {
                WidgetTitle(text: "Estrés de hoy", symbol: "waveform.path.ecg", tint: data.stressTint,
                            trailing: data.day?.stress.map { "Media \($0)" })
                StressBars(points: data.day?.stressTimeline ?? [], fullDay: true)
            }
            Divider()
            HStack(alignment: .center) {
                WidgetWeek(week: data.week)
                if let bed = data.bedtime {
                    VStack(alignment: .trailing, spacing: 0) {
                        Text("Acuéstate").font(.caption2).foregroundStyle(.secondary)
                        Text(bed).font(.system(.title3, design: .rounded, weight: .bold)).foregroundStyle(.indigo)
                    }
                    .padding(.leading, 12)
                }
            }
        }
    }
}

/// Recuperación de los últimos 7 días.
private struct WidgetWeek: View {
    var week: [DayLite]

    var body: some View {
        HStack(spacing: 0) {
            ForEach(week) { d in
                let color: Color = d.recovery.map { $0 >= 67 ? .green : ($0 >= 34 ? .yellow : .red) } ?? .gray
                VStack(spacing: 3) {
                    ZStack {
                        RingView(progress: Double(d.recovery ?? 0) / 100, color: color, lineWidth: 3)
                        Text(d.recovery.map { "\($0)" } ?? "·").font(.system(size: 9, weight: .bold, design: .rounded))
                    }
                    .frame(width: 25, height: 25)
                    Text(d.date.formatted(.dateTime.weekday(.narrow)).uppercased()).font(.system(size: 9)).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
            }
        }
    }
}

// MARK: - Estrés

struct StressSmall: View {
    var data: WidgetSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            WidgetTitle(text: "Estrés", symbol: "waveform.path.ecg", tint: data.stressTint)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(data.stress.map { "\($0)" } ?? "—")
                    .font(.system(size: 42, weight: .bold, design: .rounded)).foregroundStyle(data.stressTint)
                    .contentTransition(.numericText()).widgetAccentable()
                Text(data.stress.map(Stress.label) ?? "").font(.system(.footnote, design: .rounded, weight: .bold))
            }
            .lineLimit(1).minimumScaleFactor(0.7)
            Text(data.stressNote).font(.caption2).foregroundStyle(.secondary)
            Spacer(minLength: 4)
            StressBars(points: Array((data.day?.stressTimeline ?? []).suffix(24))).frame(height: 36)
        }
    }
}

struct StressMedium: View {
    var data: WidgetSnapshot

    var body: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 1) {
                WidgetTitle(text: "Estrés", symbol: "waveform.path.ecg", tint: data.stressTint)
                Text(data.stress.map { "\($0)" } ?? "—")
                    .font(.system(size: 42, weight: .bold, design: .rounded)).foregroundStyle(data.stressTint)
                    .contentTransition(.numericText()).widgetAccentable()
                Text(data.stress.map(Stress.label) ?? "Sin lecturas").font(.system(.footnote, design: .rounded, weight: .bold))
                Text(data.stressNote).font(.caption2).foregroundStyle(.secondary)
                Spacer(minLength: 0)
                if let url = URL(string: "pulso://respira") {
                    Link(destination: url) {
                        Label("Respirar", systemImage: "wind").font(.caption2.weight(.semibold)).foregroundStyle(.teal)
                            .padding(.horizontal, 8).padding(.vertical, 4)
                            .background(Color.teal.opacity(0.18), in: .capsule)
                    }
                }
            }
            .lineLimit(1).minimumScaleFactor(0.8)
            .frame(width: 92, alignment: .leading)
            VStack(alignment: .leading, spacing: 6) {
                StressBars(points: data.day?.stressTimeline ?? [], fullDay: true)
                if let m = data.day?.stressMinutes, m.count == 4, m.reduce(0, +) > 0 { StressShare(minutes: m) }
            }
        }
    }
}

/// Reparto del día por niveles: una barra y los tiempos debajo.
private struct StressShare: View {
    var minutes: [Int]
    private let colors: [Color] = [.teal, .green, .orange, .red]

    var body: some View {
        let total = Double(max(minutes.reduce(0, +), 1))
        VStack(alignment: .leading, spacing: 4) {
            GeometryReader { geo in
                HStack(spacing: 2) {
                    ForEach(Array(minutes.enumerated()).filter { $0.element > 0 }, id: \.offset) { i, m in
                        Capsule().fill(colors[i]).frame(width: max(3, (geo.size.width - 6) * Double(m) / total))
                    }
                }
            }
            .frame(height: 5)
            HStack(spacing: 8) {
                ForEach(Array(minutes.enumerated()).filter { $0.element > 0 }, id: \.offset) { i, m in
                    HStack(spacing: 3) {
                        Circle().fill(colors[i]).frame(width: 5, height: 5)
                        Text(m < 60 ? "\(m) min" : "\(m / 60) h\(m % 60 == 0 ? "" : " \(m % 60)")")
                    }
                }
            }
            .font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7)
        }
    }
}

// MARK: - Ahora: energía

struct NowSmall: View {
    var data: WidgetSnapshot

    var body: some View {
        VStack(spacing: 4) {
            WidgetTitle(text: "Energía", symbol: "bolt.fill", tint: data.energyTint)
            Spacer(minLength: 0)
            WidgetGauge(progress: Double(data.battery ?? 0) / 100, tint: data.energyTint,
                        value: data.battery.map { "\($0)%" } ?? "—", caption: nil, size: 84)
            Text(data.battery.map { Battery.label($0) } ?? "Sin datos").font(.system(.footnote, design: .rounded, weight: .bold)).padding(.top, -10)
            Spacer(minLength: 0)
            HStack {
                Label(data.stress.map { "\($0)" } ?? "—", systemImage: "waveform.path.ecg").foregroundStyle(data.stressTint)
                Spacer()
                Label(data.heartRate.map { "\($0)" } ?? "—", systemImage: "heart.fill").foregroundStyle(.red)
            }
            .labelStyle(TightLabel())
            .font(.caption2.weight(.semibold))
        }
    }
}

struct NowMedium: View {
    var data: WidgetSnapshot

    var body: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 1) {
                WidgetTitle(text: "Energía", symbol: "bolt.fill", tint: data.energyTint)
                Text(data.battery.map { "\($0)%" } ?? "—")
                    .font(.system(size: 38, weight: .bold, design: .rounded)) // sin color: en amarillo no se lee sobre claro
                    .contentTransition(.numericText()).widgetAccentable()
                Text(data.battery.map { Battery.label($0) } ?? "Sin datos").font(.system(.footnote, design: .rounded, weight: .bold))
                Spacer(minLength: 0)
                Label(data.stress.map { "Estrés \($0)" } ?? "Estrés —", systemImage: "waveform.path.ecg").foregroundStyle(data.stressTint)
                Label(data.heartRate.map { "\($0) lpm" } ?? "— lpm", systemImage: "heart.fill").foregroundStyle(.red)
            }
            .labelStyle(TightLabel())
            .font(.caption2.weight(.semibold))
            .lineLimit(1).minimumScaleFactor(0.8)
            .frame(width: 92, alignment: .leading)
            EnergyCurve(points: data.day?.battery ?? [], tint: data.energyTint)
        }
    }
}

private struct TightLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 3) { configuration.icon; configuration.title }
    }
}

// MARK: - Sueño

struct SleepSmall: View {
    var data: WidgetSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            WidgetTitle(text: "Sueño", symbol: "bed.double.fill", tint: .indigo)
            Text(data.day?.sleep.map { widgetHours($0.asleep) } ?? "—")
                .font(.system(size: 28, weight: .bold, design: .rounded)).lineLimit(1).minimumScaleFactor(0.6)
            Text(data.day?.sleepScore.map { "Nota \($0) de 100" } ?? "Sin datos de anoche").font(.caption2).foregroundStyle(.secondary)
            Spacer(minLength: 4)
            if let s = data.day?.sleep, s.hasStages { SleepShare(sleep: s).frame(height: 7) }
            Spacer(minLength: 4)
            if let bed = data.bedtime {
                Text("Esta noche").font(.caption2).foregroundStyle(.secondary)
                Label("A las \(bed)", systemImage: "moon.stars.fill").labelStyle(TightLabel())
                    .font(.system(.footnote, design: .rounded, weight: .bold)).foregroundStyle(.indigo)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct SleepMedium: View {
    var data: WidgetSnapshot

    var body: some View {
        HStack(spacing: 16) {
            SleepSmall(data: data).frame(width: 118)
            VStack(alignment: .leading, spacing: 7) {
                if let s = data.day?.sleep, s.hasStages {
                    WidgetRow(symbol: "moon.zzz.fill", name: "Profundo", value: widgetHours(s.deep), progress: s.deep / max(s.asleep, 1), tint: .indigo)
                    WidgetRow(symbol: "sparkles", name: "REM", value: widgetHours(s.rem), progress: s.rem / max(s.asleep, 1), tint: .cyan)
                    WidgetRow(symbol: "moon.fill", name: "Ligero", value: widgetHours(s.core), progress: s.core / max(s.asleep, 1), tint: .blue)
                    if let need = data.day?.sleepNeed {
                        WidgetRow(symbol: "target", name: "De lo que necesitas", value: "\(Int(100 * s.asleep / max(need.total, 1))) %",
                                  progress: s.asleep / max(need.total, 1), tint: .green)
                    }
                } else {
                    Text("Duerme con el reloj puesto y aquí verás tus fases.").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }
}

/// Reparto de fases en una sola barra.
private struct SleepShare: View {
    var sleep: SleepSummary

    var body: some View {
        let parts: [(Double, Color)] = [(sleep.deep, .indigo), (sleep.core, .blue), (sleep.rem, .cyan), (sleep.awake, .orange)]
        let total = max(parts.map(\.0).reduce(0, +), 1)
        GeometryReader { geo in
            HStack(spacing: 2) {
                ForEach(Array(parts.enumerated()).filter { $0.element.0 > 0 }, id: \.offset) { _, p in
                    Capsule().fill(p.1).frame(width: max(3, (geo.size.width - 6) * p.0 / total))
                }
            }
        }
    }
}

func widgetHours(_ seconds: TimeInterval) -> String {
    let m = Int((max(seconds, 0) / 60).rounded())
    return m >= 60 ? "\(m / 60) h \(m % 60) min" : "\(m) min"
}
#endif

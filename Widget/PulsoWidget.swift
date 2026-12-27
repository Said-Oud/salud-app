import SwiftUI
import WidgetKit
import HealthCore

@main
struct PulsoWidgetBundle: WidgetBundle {
    var body: some Widget {
        PulsoWidget()
        PulsoAhoraWidget()
        PulsoEstresWidget()
        PulsoSuenoWidget()
    }
}

// MARK: - Datos

struct SnapshotEntry: TimelineEntry {
    let data: WidgetSnapshot
    var date: Date { data.date }
}

struct SnapshotProvider: TimelineProvider {
    func placeholder(in context: Context) -> SnapshotEntry { SnapshotEntry(data: .sample) }

    func getSnapshot(in context: Context, completion: @escaping (SnapshotEntry) -> Void) {
        completion(SnapshotEntry(data: context.isPreview ? .sample : .current()))
    }

    /// La próxima hora de 5 en 5 minutos: así "hace 3 min" avanza solo, sin pedir más actualizaciones a iOS.
    /// La app lo recarga además en cuanto calcula algo nuevo.
    func getTimeline(in context: Context, completion: @escaping (Timeline<SnapshotEntry>) -> Void) {
        let now = WidgetSnapshot.current()
        let entries = stride(from: 0.0, through: 60, by: 5).map { SnapshotEntry(data: now.at(now.date.addingTimeInterval($0 * 60))) }
        completion(Timeline(entries: entries, policy: .atEnd))
    }
}

extension WidgetSnapshot {
    /// Ejemplo para la galería de widgets de iOS.
    static var sample: WidgetSnapshot {
        let start = Calendar.current.startOfDay(for: .now)
        var day = DayScores(date: start, hrv: 54, restingHR: 56, sleepScore: 84, recovery: 72, strain: 11.4, stress: 31)
        day.sleep = SleepSummary(start: start, end: start + 7.6 * 3600, inBed: 7.8 * 3600, asleep: 7.4 * 3600,
                                 deep: 1.2 * 3600, rem: 1.7 * 3600, core: 4.5 * 3600, awake: 0.3 * 3600)
        day.stressTimeline = (30..<78).filter { $0 % 9 != 0 }.map { TimePoint(minute: $0 * 15, value: Int(34 + 26 * sin(Double($0) / 5))) }
        day.stressMinutes = [270, 300, 90, 15]
        day.battery = (30..<78).map { TimePoint(minute: $0 * 15, value: 82 - ($0 - 30)) }
        day.recommendedBedtime = start + 23.25 * 3600
        day.sleepNeed = SleepNeed(base: 8 * 3600, strain: 600, debt: 0, naps: 0)
        let recoveries = [61, 74, 80, 45, 58, 69, 72]
        return WidgetSnapshot(date: .now, day: day, live: LiveState(stress: 28, heartRate: 66, battery: 35, date: .now),
                              week: recoveries.enumerated().map { DayLite(date: start.addingTimeInterval(Double($0.offset - 6) * 86_400), recovery: $0.element) })
    }
}

// MARK: - Resumen

struct PulsoWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "PulsoWidget", provider: SnapshotProvider()) { entry in
            SummaryWidgetView(data: entry.data)
                .containerBackground(for: .widget) { WidgetBackground(tint: entry.data.recoveryTint) }
                .widgetURL(URL(string: "pulso://hoy"))
        }
        .configurationDisplayName("Resumen")
        .description("Recuperación, sueño, energía, estrés y esfuerzo de hoy.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

private struct SummaryWidgetView: View {
    @Environment(\.widgetFamily) private var family
    var data: WidgetSnapshot

    var body: some View {
        switch family {
        case .systemMedium: SummaryMedium(data: data)
        case .systemLarge: SummaryLarge(data: data)
        case .accessoryCircular:
            LockGauge(value: data.day?.recovery, symbol: "heart.fill")
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 1) {
                Text("Recuperación \(data.day?.recovery.map { "\($0) %" } ?? "—")").font(.headline).widgetAccentable()
                Text("Sueño \(data.day?.sleep.map { widgetHours($0.asleep) } ?? "—")")
                Text("Energía \(data.battery.map { "\($0) %" } ?? "—") · Estrés \(data.stress.map { "\($0)" } ?? "—")")
            }
            .font(.caption)
            .frame(maxWidth: .infinity, alignment: .leading)
        case .accessoryInline:
            Label("\(data.day?.recovery.map { "\($0) %" } ?? "—") · \(data.recoveryWord)", systemImage: "heart.fill")
        default: SummarySmall(data: data)
        }
    }
}

// MARK: - Energía

struct PulsoAhoraWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "PulsoAhora", provider: SnapshotProvider()) { entry in
            NowWidgetView(data: entry.data)
                .containerBackground(for: .widget) { WidgetBackground(tint: entry.data.energyTint) }
                .widgetURL(URL(string: "pulso://ahora"))
        }
        .configurationDisplayName("Energía")
        .description("La energía que te queda, con tu estrés y tu pulso.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular])
    }
}

private struct NowWidgetView: View {
    @Environment(\.widgetFamily) private var family
    var data: WidgetSnapshot

    var body: some View {
        switch family {
        case .systemMedium: NowMedium(data: data)
        case .accessoryCircular: LockGauge(value: data.battery, symbol: "bolt.fill")
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 1) {
                Text("Energía \(data.battery.map { "\($0) %" } ?? "—")").font(.headline).widgetAccentable()
                Text("Estrés \(data.stress.map { "\($0) · \(Stress.label($0))" } ?? "—")")
                Text("Pulso \(data.heartRate.map { "\($0) lpm" } ?? "—")")
            }
            .font(.caption)
            .frame(maxWidth: .infinity, alignment: .leading)
        default: NowSmall(data: data)
        }
    }
}

// MARK: - Estrés

struct PulsoEstresWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "PulsoEstres", provider: SnapshotProvider()) { entry in
            StressWidgetView(data: entry.data)
                .containerBackground(for: .widget) { WidgetBackground(tint: entry.data.stressTint) }
                .widgetURL(URL(string: "pulso://estres"))
        }
        .configurationDisplayName("Estrés")
        .description("Tu estrés ahora y a lo largo del día.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

private struct StressWidgetView: View {
    @Environment(\.widgetFamily) private var family
    var data: WidgetSnapshot

    var body: some View {
        switch family {
        case .systemMedium: StressMedium(data: data)
        case .accessoryCircular: LockGauge(value: data.stress, symbol: "waveform.path.ecg")
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 2) {
                Text("Estrés \(data.stress.map { "\($0) · \(Stress.label($0))" } ?? "—")").font(.headline).widgetAccentable()
                StressBars(points: Array((data.day?.stressTimeline ?? []).suffix(28)), monochrome: true).frame(height: 24)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        case .accessoryInline:
            Label("Estrés \(data.stress.map { "\($0) · \(Stress.label($0))" } ?? "—")", systemImage: "waveform.path.ecg")
        default: StressSmall(data: data)
        }
    }
}

// MARK: - Sueño

struct PulsoSuenoWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "PulsoSueno", provider: SnapshotProvider()) { entry in
            SleepWidgetView(data: entry.data)
                .containerBackground(for: .widget) { WidgetBackground(tint: .indigo) }
                .widgetURL(URL(string: "pulso://sueno"))
        }
        .configurationDisplayName("Sueño")
        .description("Cómo has dormido y a qué hora acostarte hoy.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryInline])
    }
}

private struct SleepWidgetView: View {
    @Environment(\.widgetFamily) private var family
    var data: WidgetSnapshot

    var body: some View {
        switch family {
        case .systemMedium: SleepMedium(data: data)
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 1) {
                Text("Has dormido \(data.day?.sleep.map { widgetHours($0.asleep) } ?? "—")").font(.headline).widgetAccentable()
                Text(data.day?.sleepScore.map { "Nota \($0) de 100" } ?? "Sin datos de anoche")
                Text(data.bedtime.map { "Acuéstate a las \($0)" } ?? "")
            }
            .font(.caption)
            .frame(maxWidth: .infinity, alignment: .leading)
        case .accessoryInline:
            Label(data.bedtime.map { "Acuéstate a las \($0)" } ?? "Sueño —", systemImage: "moon.stars.fill")
        default: SleepSmall(data: data)
        }
    }
}

/// Medidor redondo de la pantalla de bloqueo.
private struct LockGauge: View {
    var value: Int?
    var symbol: String

    var body: some View {
        Gauge(value: Double(value ?? 0), in: 0...100) {
            Image(systemName: symbol)
        } currentValueLabel: {
            Text(value.map { "\($0)" } ?? "—")
        }
        .gaugeStyle(.accessoryCircular)
    }
}

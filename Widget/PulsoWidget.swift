import SwiftUI
import WidgetKit
import HealthCore

struct Entry: TimelineEntry {
    let date: Date
    let day: DayScores?
}

struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> Entry {
        Entry(date: .now, day: DayScores(date: .now, hrv: 54, restingHR: 56, sleepScore: 84, recovery: 72, strain: 11.4, stress: 31))
    }

    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : Entry(date: .now, day: SharedStore.loadDays().last))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        let entry = Entry(date: .now, day: SharedStore.loadDays().last)
        completion(Timeline(entries: [entry], policy: .after(.now.addingTimeInterval(30 * 60))))
    }
}

// MARK: - Vistas

struct SmallView: View {
    let day: DayScores?
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Recuperación").font(.caption.weight(.semibold))
                Spacer()
                Image(systemName: "heart.fill").foregroundStyle(Metric.recovery.color(day))
            }
            MetricRing(metric: .recovery, day: day, size: 74, lineWidth: 10, showsTitle: false)
                .frame(maxWidth: .infinity)
            HStack {
                Text(day?.hrv.map { "HRV \(Int($0))" } ?? "HRV —")
                Spacer()
                Text(day?.restingHR.map { "\(Int($0)) lpm" } ?? "—")
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
        }
    }
}

struct MediumView: View {
    let day: DayScores?
    var body: some View {
        HStack {
            ForEach([Metric.recovery, .sleep, .strain, .energy]) { metric in
                MetricRing(metric: metric, day: day, size: 62, lineWidth: 8)
                    .frame(maxWidth: .infinity)
            }
        }
    }
}

struct CircularView: View {
    let day: DayScores?
    var body: some View {
        Gauge(value: Double(day?.recovery ?? 0), in: 0...100) {
            Image(systemName: "heart.fill")
        } currentValueLabel: {
            Text(day?.recovery.map { "\($0)" } ?? "—")
        }
        .gaugeStyle(.accessoryCircular)
    }
}

struct RectangularView: View {
    let day: DayScores?
    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text("Recuperación \(Metric.recovery.text(day))").font(.headline).widgetAccentable()
            Text("Sueño \(Metric.sleep.text(day)) · Esfuerzo \(Metric.strain.text(day))")
            Text("HRV \(day?.hrv.map { "\(Int($0)) ms" } ?? "—") · Estrés \(Metric.stress.text(day))")
        }
        .font(.caption)
    }
}

struct PulsoWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: Entry

    var body: some View {
        switch family {
        case .systemMedium: MediumView(day: entry.day)
        case .accessoryCircular: CircularView(day: entry.day)
        case .accessoryRectangular: RectangularView(day: entry.day)
        case .accessoryInline:
            Text("♥︎ \(Metric.recovery.text(entry.day)) · HRV \(entry.day?.hrv.map { "\(Int($0))" } ?? "—")")
        default: SmallView(day: entry.day)
        }
    }
}

// MARK: - Widget

@main
struct PulsoWidgetBundle: WidgetBundle {
    var body: some Widget {
        PulsoWidget()
        PulsoAhoraWidget()
    }
}

struct PulsoWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "PulsoWidget", provider: Provider()) { entry in
            PulsoWidgetView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
                .widgetURL(URL(string: "pulso://hoy"))
        }
        .configurationDisplayName("Pulso")
        .description("Recuperación, esfuerzo, sueño y estrés de hoy.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

// MARK: - Ahora: energía y estrés en directo

struct LiveEntry: TimelineEntry {
    let date: Date
    let live: LiveState?
    let day: DayScores?
}

struct LiveProvider: TimelineProvider {
    func placeholder(in context: Context) -> LiveEntry {
        LiveEntry(date: .now, live: LiveState(stress: 32, heartRate: 64, battery: 71, date: .now), day: nil)
    }
    func getSnapshot(in context: Context, completion: @escaping (LiveEntry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : current())
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<LiveEntry>) -> Void) {
        completion(Timeline(entries: [current()], policy: .after(.now.addingTimeInterval(15 * 60))))
    }
    private func current() -> LiveEntry {
        LiveEntry(date: .now, live: SharedStore.live, day: SharedStore.loadDays().last)
    }
}

struct LiveView: View {
    @Environment(\.widgetFamily) private var family
    let entry: LiveEntry

    private var battery: Int? { entry.day?.batteryNow ?? entry.live?.battery }
    private var stress: Int? { entry.live?.isFresh == true ? entry.live?.stress : nil }
    private var energyColor: Color { (battery ?? 0) >= 50 ? .mint : ((battery ?? 0) >= 25 ? .yellow : .red) }

    var body: some View {
        switch family {
        case .accessoryCircular:
            Gauge(value: Double(battery ?? 0), in: 0...100) {
                Image(systemName: "bolt.fill")
            } currentValueLabel: {
                Text(battery.map { "\($0)" } ?? "—")
            }
            .gaugeStyle(.accessoryCircular)
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 1) {
                Text("Energía \(battery.map { "\($0) %" } ?? "—")").font(.headline).widgetAccentable()
                Text("Estrés \(stress.map { "\($0) · \(Stress.label($0))" } ?? "—")")
                Text(entry.live.map { "Pulso \($0.heartRate.map { "\(Int($0))" } ?? "—") · \($0.age)" } ?? "Abre Pulso")
            }
            .font(.caption)
        default:
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Ahora").font(.caption.weight(.semibold))
                    Spacer()
                    Text(entry.live?.age ?? "").font(.caption2).foregroundStyle(.secondary)
                }
                HStack(spacing: 10) {
                    ZStack {
                        RingView(progress: Double(battery ?? 0) / 100, color: energyColor, lineWidth: 7)
                        Text(battery.map { "\($0)" } ?? "—").font(.system(.headline, design: .rounded, weight: .bold))
                    }
                    .frame(width: 54, height: 54)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Estrés").font(.caption2).foregroundStyle(.secondary)
                        Text(stress.map { "\($0)" } ?? "—").font(.system(.title2, design: .rounded, weight: .bold))
                            .foregroundStyle(stress.map(Self.color) ?? .secondary)
                        Text(stress.map { Stress.label($0) } ?? "Sin lectura").font(.caption2)
                    }
                }
                Label(entry.live?.heartRate.map { "\(Int($0)) lpm" } ?? "—", systemImage: "heart.fill")
                    .font(.caption2).foregroundStyle(.red)
            }
        }
    }

    static func color(_ v: Int) -> Color {
        switch v {
        case ..<26: .teal
        case ..<51: .green
        case ..<76: .orange
        default: .red
        }
    }
}

struct PulsoAhoraWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "PulsoAhora", provider: LiveProvider()) { entry in
            LiveView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
                .widgetURL(URL(string: "pulso://ahora"))
        }
        .configurationDisplayName("Pulso · Ahora")
        .description("Energía y estrés en directo.")
        .supportedFamilies([.systemSmall, .accessoryCircular, .accessoryRectangular])
    }
}

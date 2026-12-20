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
            ForEach(Metric.allCases) { metric in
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
    var body: some Widget { PulsoWidget() }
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

import SwiftUI
import WidgetKit

struct Entry: TimelineEntry {
    let date: Date
    let snapshot: HealthSnapshot
}

struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> Entry {
        Entry(date: .now, snapshot: HealthSnapshot(hrv: 52, hrvDate: .now, restingHR: 58, updated: .now))
    }

    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
        completion(Entry(date: .now, snapshot: SharedStore.load()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        let entry = Entry(date: .now, snapshot: SharedStore.load())
        completion(Timeline(entries: [entry], policy: .after(.now.addingTimeInterval(30 * 60))))
    }
}

struct PulsoWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: Entry

    private var hrv: String { entry.snapshot.hrv.map { "\(Int($0))" } ?? "—" }
    private var rhr: String { entry.snapshot.restingHR.map { "\(Int($0))" } ?? "—" }

    var body: some View {
        switch family {
        case .accessoryCircular:
            Gauge(value: min(entry.snapshot.hrv ?? 0, 120), in: 0...120) { Text("HRV") } currentValueLabel: { Text(hrv) }
                .gaugeStyle(.accessoryCircular)
        case .accessoryRectangular:
            VStack(alignment: .leading) {
                Text("Pulso").font(.headline)
                Text("HRV \(hrv) ms · \(rhr) lpm")
            }
        default:
            VStack(alignment: .leading, spacing: 6) {
                Label("Pulso", systemImage: "heart.fill").font(.caption).foregroundStyle(.pink)
                Spacer()
                Text("\(hrv) ms").font(.title.bold())
                Text("HRV").font(.caption).foregroundStyle(.secondary)
                Text("\(rhr) lpm en reposo").font(.caption2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

@main
struct PulsoWidgetBundle: WidgetBundle {
    var body: some Widget { PulsoWidget() }
}

struct PulsoWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "PulsoWidget", provider: Provider()) { entry in
            PulsoWidgetView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Pulso")
        .description("HRV y frecuencia en reposo.")
        .supportedFamilies([.systemSmall, .accessoryCircular, .accessoryRectangular])
    }
}

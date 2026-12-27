import SwiftUI
import WidgetKit
import HealthCore
import Charts

struct Entry: TimelineEntry {
    let date: Date
    let day: DayScores?
}

struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> Entry {
        Entry(date: .now, day: DayScores(date: .now, hrv: 54, restingHR: 56, sleepScore: 84, recovery: 72, strain: 11.4, stress: 31))
    }

    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : Entry(date: .now, day: SharedStore.loadCurrentDay()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        let entry = Entry(date: .now, day: SharedStore.loadCurrentDay())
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
        PulsoEstresWidget()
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

/// La próxima hora de 5 en 5 minutos: así "hace 3 min" avanza solo, sin pedir más actualizaciones a iOS.
private var refreshDates: [Date] {
    let now = Date.now
    return stride(from: 0.0, through: 60, by: 5).map { now.addingTimeInterval($0 * 60) }
}

struct LiveProvider: TimelineProvider {
    func placeholder(in context: Context) -> LiveEntry {
        LiveEntry(date: .now, live: LiveState(stress: 32, heartRate: 64, battery: 71, date: .now), day: nil)
    }
    func getSnapshot(in context: Context, completion: @escaping (LiveEntry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : current())
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<LiveEntry>) -> Void) {
        let entry = current()
        completion(Timeline(entries: refreshDates.map { LiveEntry(date: $0, live: entry.live, day: entry.day) }, policy: .atEnd))
    }
    private func current() -> LiveEntry {
        LiveEntry(date: .now, live: SharedStore.live, day: SharedStore.loadCurrentDay())
    }
}

struct LiveView: View {
    @Environment(\.widgetFamily) private var family
    let entry: LiveEntry

    private var fresh: Bool { entry.live?.isFresh(at: entry.date) == true }
    private var battery: Int? { entry.day?.batteryNow ?? (fresh ? entry.live?.battery : nil) }
    /// El de ahora o, si te mueves o el reloj no ha medido, el último de hoy.
    private var stress: Int? { entry.live?.currentStress(at: entry.date) ?? entry.live?.lastKnown(at: entry.date)?.value }
    private var stressNote: String {
        guard let s = stress else { return "Sin lectura" }
        if entry.live?.currentStress(at: entry.date) != nil { return Stress.label(s) }
        if fresh, entry.live?.recovering == true { return "Tras entrenar" }
        if fresh, entry.live?.moving == true { return "En marcha" }
        return entry.live?.lastKnown(at: entry.date).map { LiveState.age(of: $0.date, at: entry.date) } ?? Stress.label(s)
    }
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
                Text(entry.live.map { "Pulso \($0.heartRate.map { "\(Int($0))" } ?? "—") · \($0.age(at: entry.date))" } ?? "Abre Pulso")
            }
            .font(.caption)
        default:
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Ahora").font(.caption.weight(.semibold))
                    Spacer()
                    Text(entry.live?.age(at: entry.date) ?? "").font(.caption2).foregroundStyle(.secondary)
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
                            .foregroundStyle(stress.map(stressColor) ?? .secondary)
                        Text(stressNote).font(.caption2).lineLimit(1).minimumScaleFactor(0.8)
                    }
                }
                Label(entry.live?.heartRate.map { "\(Int($0)) lpm" } ?? "—", systemImage: "heart.fill")
                    .font(.caption2).foregroundStyle(.red)
            }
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

// MARK: - Estrés: ahora y a lo largo del día

struct StressEntry: TimelineEntry {
    let date: Date
    let live: LiveState?
    let points: [TimePoint]
    let minutes: [Int]?
    let average: Int?
}

struct StressProvider: TimelineProvider {
    func placeholder(in context: Context) -> StressEntry {
        let pts = (28..<80).map { TimePoint(minute: $0 * 15, value: Int(35 + 30 * sin(Double($0) / 4))) }
        return StressEntry(date: .now, live: LiveState(stress: 34, heartRate: 66, battery: 70, date: .now),
                           points: pts, minutes: [120, 300, 90, 20], average: 38)
    }
    func getSnapshot(in context: Context, completion: @escaping (StressEntry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : current())
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<StressEntry>) -> Void) {
        // La app la recarga en cuanto calcula un estrés nuevo; esto es solo por si no.
        let entry = current()
        completion(Timeline(entries: refreshDates.map {
            StressEntry(date: $0, live: entry.live, points: entry.points, minutes: entry.minutes, average: entry.average)
        }, policy: .atEnd))
    }
    private func current() -> StressEntry {
        let today = SharedStore.loadCurrentDay()
        return StressEntry(date: .now, live: SharedStore.live,
                           points: today?.stressTimeline ?? [],
                           minutes: today?.stressMinutes,
                           average: today?.stress)
    }
}

struct StressWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: StressEntry

    private var now: Int? { entry.live?.currentStress(at: entry.date) }
    private var last: (value: Int, date: Date)? { entry.live?.lastKnown(at: entry.date) }
    /// Lo último disponible: la lectura en directo, la última de hoy o el último tramo de 15 min.
    private var shown: Int? { now ?? last?.value ?? entry.points.last?.value }
    private var note: String {
        if now != nil { return entry.live?.age(at: entry.date) ?? "" }
        if let last { return LiveState.age(of: last.date, at: entry.date) }
        return entry.average.map { "Media hoy \($0)" } ?? "Abre Pulso"
    }

    var body: some View {
        switch family {
        case .accessoryCircular:
            Gauge(value: Double(shown ?? 0), in: 0...100) {
                Image(systemName: "waveform.path.ecg")
            } currentValueLabel: {
                Text(shown.map { "\($0)" } ?? "—")
            }
            .gaugeStyle(.accessoryCircular)
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 2) {
                Text("Estrés \(shown.map { "\($0) · \(Stress.label($0))" } ?? "—")").font(.headline).widgetAccentable()
                bars(entry.points.suffix(24), monochrome: true).frame(height: 22)
            }
        case .systemMedium:
            HStack(spacing: 14) {
                summary.frame(width: 104, alignment: .leading)
                VStack(alignment: .leading, spacing: 6) {
                    bars(entry.points, monochrome: false, fullDay: true)
                    if let m = entry.minutes, m.count >= 4 {
                        HStack(spacing: 8) {
                            legend(.teal, m[0]); legend(.green, m[1]); legend(.orange, m[2]); legend(.red, m[3])
                        }
                    }
                }
            }
        default:
            VStack(alignment: .leading, spacing: 6) {
                summary
                bars(entry.points.suffix(24), monochrome: false).frame(height: 34)
            }
        }
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 2) {
            Label("Estrés", systemImage: "waveform.path.ecg").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            Text(shown.map { "\($0)" } ?? "—")
                .font(.system(size: 38, weight: .bold, design: .rounded))
                .foregroundStyle(shown.map(stressColor) ?? .secondary)
                .contentTransition(.numericText())
            Text(shown.map { Stress.label($0) } ?? "Sin lectura").font(.caption.weight(.semibold))
            Text(note)
                .font(.caption2).foregroundStyle(.secondary)
        }
    }

    static func short(_ minutes: Int) -> String {
        if minutes < 60 { return "\(minutes)m" }
        let rest = minutes % 60
        return rest == 0 ? "\(minutes / 60)h" : "\(minutes / 60)h\(rest)"
    }

    private func legend(_ color: Color, _ minutes: Int) -> some View {
        HStack(spacing: 3) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(Self.short(minutes))
                .font(.caption2).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private func bars(_ points: some Collection<TimePoint>, monochrome: Bool, fullDay: Bool = false) -> some View {
        if points.isEmpty {
            Text("Sin lecturas en reposo hoy").font(.caption2).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            let list = Array(points)
            let lo = fullDay ? 0 : Double(list.first?.minute ?? 0) / 60 - 0.25
            let hi = fullDay ? 24 : Double(list.last?.minute ?? 0) / 60 + 0.25
            Chart(list) { p in
                BarMark(x: .value("Hora", Double(p.minute) / 60), y: .value("Estrés", max(p.value, 5)), width: .fixed(3))
                    .foregroundStyle(monochrome ? AnyShapeStyle(.primary) : AnyShapeStyle(stressColor(p.value)))
                    .clipShape(.capsule)
            }
            .chartYScale(domain: 0...100)
            .chartXScale(domain: lo...max(hi, lo + 1))
            .chartYAxis(.hidden)
            .chartXAxis {
                AxisMarks(values: fullDay ? [0.0, 6, 12, 18, 24] : [Double]()) { v in
                    AxisValueLabel { Text("\(Int(v.as(Double.self) ?? 0))").font(.system(size: 9)) }
                }
            }
        }
    }
}

struct PulsoEstresWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "PulsoEstres", provider: StressProvider()) { entry in
            StressWidgetView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
                .widgetURL(URL(string: "pulso://estres"))
        }
        .configurationDisplayName("Pulso · Estrés")
        .description("Tu estrés ahora y cada 15 minutos de hoy.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular])
    }
}

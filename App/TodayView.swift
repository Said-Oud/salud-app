import SwiftUI
import Charts
import HealthCore

struct TodayView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.openURL) private var openURL
    @State private var path: [Metric] = LaunchOptions.detail.map { [$0] } ?? []

    private var day: DayScores? { model.today }
    private var tint: Color { Metric.recovery.color(day) == .gray ? .blue : Metric.recovery.color(day) }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    hero
                    if model.needsAuthorization && !model.demoMode {
                        Card {
                            Label("Pulso necesita leer tus datos de Salud", systemImage: "heart.text.square.fill")
                                .font(.headline)
                            Text("HRV, pulso, sueño, pasos y entrenamientos. Los datos no salen de tu iPhone.")
                                .font(.subheadline).foregroundStyle(.secondary)
                            if model.authSheetFailed {
                                Text("La ventana de permisos no se ha abierto. Dalos a mano: en Salud, toca tu foto › Privacidad › Apps › Pulso › Activar todo. Al volver, Pulso se recarga sola.")
                                    .font(.subheadline)
                                Button { openURL(URL(string: "x-apple-health://")!) } label: {
                                    Text("Abrir Salud").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6)
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(.pink)
                            } else {
                                Button { model.requestAuthorization() } label: {
                                    Text("Dar permiso a Salud").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6)
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(.pink)
                            }
                        }
                    }
                    if let status = model.status {
                        Label(status, systemImage: "arrow.triangle.2.circlepath")
                            .font(.footnote).foregroundStyle(.secondary)
                            .symbolEffect(.rotate, isActive: true)
                    } else if let message = model.message {
                        Label(message, systemImage: "info.circle")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    section("Tu día")
                    metricsCard
                    section("Constantes de anoche")
                    vitals
                    section("Estrés de hoy")
                    stressCard
                    Color.clear.frame(height: 1).id("fin")
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 30)
            }
            .task {
                if LaunchOptions.args.contains("-bottom") {
                    try? await Task.sleep(for: .seconds(1))
                    proxy.scrollTo("fin", anchor: .bottom)
                }
            }
            }
            .scrollContentBackground(.hidden)
            .background { TintedBackground(tint: tint) }
            .navigationTitle(day.map { d in
                let s = d.date.formatted(.dateTime.weekday(.wide).day().month(.wide))
                return s.prefix(1).uppercased() + s.dropFirst()
            } ?? "Hoy")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: Metric.self) { MetricDetailView(metric: $0) }
            .refreshable { await model.refresh() }
        }
    }

    // MARK: Cabecera

    private var hero: some View {
        VStack(spacing: 14) {
            NavigationLink(value: Metric.recovery) {
                ArcGauge(progress: Double(day?.recovery ?? 0) / 100,
                         color: tint,
                         value: day?.recovery.map { "\($0)%" } ?? "—",
                         caption: "Recuperación")
            }
            .buttonStyle(.plain)
            .padding(.top, 8)

            VStack(spacing: 6) {
                Text(Copy.headline(day?.recovery))
                    .font(.system(.title, design: .rounded, weight: .bold))
                Text(Copy.body(day?.recovery))
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.center)

            if day?.recovery != nil {
                Label("Esfuerzo recomendado: \(Copy.targetStrain(day?.recovery))", systemImage: "flame.fill")
                    .font(.footnote.weight(.semibold))
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .background(tint.opacity(0.15), in: .capsule)
                    .foregroundStyle(tint)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func section(_ title: String) -> some View {
        Text(title).font(.title3.weight(.bold)).padding(.top, 6)
    }

    // MARK: Métricas

    private var metricsCard: some View {
        Card {
            VStack(spacing: 4) {
                NavigationLink(value: Metric.sleep) {
                    MetricRow(metric: .sleep, day: day,
                              subtitle: day?.sleep.map { "\(hours($0.asleep)) · \(Copy.sleepQuality(day?.sleepScore))" } ?? "Sin datos de anoche")
                }
                Divider().padding(.leading, 60)
                NavigationLink(value: Metric.strain) {
                    MetricRow(metric: .strain, day: day, subtitle: "Objetivo de hoy \(Copy.targetStrain(day?.recovery))")
                }
                Divider().padding(.leading, 60)
                NavigationLink(value: Metric.stress) {
                    MetricRow(metric: .stress, day: day,
                              subtitle: day?.stress.map { Stress.label($0) } ?? "Aún sin lecturas en reposo",
                              subtitleColor: day?.stress.map(stressColor) ?? .secondary)
                }
            }
            .buttonStyle(.plain)
        }
    }

    private var vitals: some View {
        HStack(spacing: 12) {
            let hrvNote = deltaNote(current: day?.hrv, baseline: day?.hrvBaseline, unit: "ms", higherIsBetter: true)
            StatTile(title: "HRV", value: day?.hrv.map { "\(Int($0))" } ?? "—", unit: "ms",
                     note: hrvNote?.0, noteColor: hrvNote?.1 ?? .secondary) {
                Sparkline(values: model.days.suffix(7).map(\.hrv), color: .pink)
            }
            let rhrNote = deltaNote(current: day?.restingHR, baseline: day?.restingHRBaseline, unit: "lpm", higherIsBetter: false)
            StatTile(title: "FC reposo", value: day?.restingHR.map { "\(Int($0))" } ?? "—", unit: "lpm",
                     note: rhrNote?.0, noteColor: rhrNote?.1 ?? .secondary) {
                Sparkline(values: model.days.suffix(7).map(\.restingHR), color: .red)
            }
        }
    }

    private var stressCard: some View {
        NavigationLink(value: Metric.stress) {
            Card {
                if let day, !day.stressByHour.isEmpty {
                    StressBars(hours: day.stressByHour)
                } else {
                    Text("Cuando el reloj registre tu pulso en reposo, aquí verás tu estrés hora a hora.")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
            }
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Gráficos pequeños

struct Sparkline: View {
    var values: [Double?]
    var color: Color

    var body: some View {
        let points = values.enumerated().compactMap { i, v in v.map { (i, $0) } }
        Chart(points, id: \.0) { p in
            LineMark(x: .value("i", p.0), y: .value("v", p.1))
                .interpolationMethod(.catmullRom)
                .foregroundStyle(color)
                .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round))
        }
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .chartYScale(domain: .automatic(includesZero: false))
        .frame(width: 54, height: 24)
    }
}

struct StressBars: View {
    var hours: [HourStress]

    var body: some View {
        Chart(hours) { h in
            BarMark(x: .value("Hora", h.hour), y: .value("Estrés", h.value), width: 8)
                .foregroundStyle(stressColor(h.value).gradient)
                .clipShape(.capsule)
        }
        .chartXScale(domain: -0.5...23.5)
        .chartYScale(domain: 0...100)
        .chartYAxis {
            AxisMarks(values: [25, 50, 75]) { _ in AxisGridLine().foregroundStyle(.quaternary) }
        }
        .chartXAxis {
            AxisMarks(values: [0, 6, 12, 18]) { v in
                AxisValueLabel { Text("\(v.as(Int.self) ?? 0) h").font(.caption2) }
            }
        }
        .frame(height: 130)
    }
}

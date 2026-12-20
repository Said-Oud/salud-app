import SwiftUI
import Charts
import HealthCore

struct MetricDetailView: View {
    var metric: Metric

    var body: some View {
        switch metric {
        case .sleep: SleepDetailView()
        default: GenericDetailView(metric: metric)
        }
    }
}

// MARK: - Recuperación, esfuerzo y estrés

struct GenericDetailView: View {
    @EnvironmentObject private var model: AppModel
    var metric: Metric

    private var day: DayScores? { model.today }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                ArcGauge(progress: (metric.value(day) ?? 0) / metric.maxValue,
                         color: metric.color(day),
                         value: metric.text(day),
                         caption: metric.title,
                         size: 180)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 8)

                if metric == .stress, let day, !day.stressByHour.isEmpty {
                    Card(title: "Hora a hora", symbol: "clock") { StressBars(hours: day.stressByHour) }
                    stressBreakdown(day)
                }
                if metric == .recovery { recoveryInputs }

                Card(title: "Últimos 30 días", symbol: "calendar") {
                    TrendChart(series: Series(metric), days: Array(model.days.suffix(30)))
                }
                Card(title: "Cómo se calcula", symbol: "function") {
                    Text(explanation).font(.footnote).foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 30)
        }
        .background { TintedBackground(tint: metric.color(day) == .gray ? .blue : metric.color(day)) }
        .navigationTitle(metric.title)
        .navigationBarTitleDisplayMode(.inline)
    }

    private var recoveryInputs: some View {
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
            let hrv = deltaNote(current: day?.hrv, baseline: day?.hrvBaseline, unit: "ms", higherIsBetter: true)
            StatTile(title: "HRV", value: day?.hrv.map { "\(Int($0))" } ?? "—", unit: "ms", note: hrv?.0, noteColor: hrv?.1 ?? .secondary)
            let rhr = deltaNote(current: day?.restingHR, baseline: day?.restingHRBaseline, unit: "lpm", higherIsBetter: false)
            StatTile(title: "FC en reposo", value: day?.restingHR.map { "\(Int($0))" } ?? "—", unit: "lpm", note: rhr?.0, noteColor: rhr?.1 ?? .secondary)
            StatTile(title: "Sueño", value: day?.sleepScore.map { "\($0)" } ?? "—", unit: "/100", note: Copy.sleepQuality(day?.sleepScore))
            StatTile(title: "Media de HRV", value: day?.hrvBaseline.map { "\(Int($0))" } ?? "—", unit: "ms", note: "Últimos 60 días")
        }
    }

    private func stressBreakdown(_ day: DayScores) -> some View {
        let counts = [("Relajado", 0..<26, Color.teal), ("Normal", 26..<51, .green), ("Medio", 51..<76, .orange), ("Alto", 76..<101, .red)]
            .map { name, range, color in (name, day.stressByHour.filter { range.contains($0.value) }.count, color) }
        return LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
            ForEach(counts, id: \.0) { c in
                StatTile(title: c.0, value: "\(c.1)", unit: c.1 == 1 ? "hora" : "horas") {
                    Circle().fill(c.2).frame(width: 10, height: 10)
                }
            }
        }
    }

    private var explanation: String {
        switch metric {
        case .recovery:
            "Compara tu HRV de anoche (60 %), tu FC en reposo (25 %) y la nota de sueño (15 %) con tu media de los últimos 60 días. Un día igual a tu media da alrededor del 60 %. Verde a partir del 67 %, rojo por debajo del 34 %."
        case .strain:
            "Carga cardiovascular del día de 0 a 21: los minutos en cada zona de frecuencia cardiaca máxima (según tu edad) cuentan de 1 a 5. Cuanto más alto, más cuesta subir."
        case .stress:
            "Por cada hora en reposo: cuánto sube tu pulso sobre tu FC en reposo y, si hay lectura de HRV, cuánto baja respecto a tu media. Se ignoran las horas con entrenamiento o con más de 300 pasos."
        case .sleep:
            ""
        }
    }
}

// MARK: - Sueño (oscuro)

struct SleepDetailView: View {
    @EnvironmentObject private var model: AppModel

    private var day: DayScores? { model.today }
    private let columns = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Calidad del sueño").font(.subheadline).foregroundStyle(.secondary)
                    Text(Copy.sleepQuality(day?.sleepScore))
                        .font(.system(size: 40, weight: .bold, design: .rounded))
                    Text(summary).font(.callout).foregroundStyle(.secondary)
                }
                .padding(.top, 8)

                if let sleep = day?.sleep {
                    LazyVGrid(columns: columns, spacing: 12) {
                        StatTile(title: "Dormido", value: hours(sleep.asleep),
                                 note: "Necesitas \(String(format: "%.1f", model.profile.sleepNeedHours)) h")
                        StatTile(title: "Eficiencia", value: "\(Int(100 * sleep.asleep / max(sleep.inBed, 1)))", unit: "%",
                                 note: "Tiempo dormido en la cama")
                        StatTile(title: "Te dormiste", value: sleep.start.formatted(date: .omitted, time: .shortened))
                        StatTile(title: "Te despertaste", value: sleep.end.formatted(date: .omitted, time: .shortened))
                    }

                    if sleep.hasStages {
                        Text("Fases").font(.title3.weight(.bold)).padding(.top, 6)
                        LazyVGrid(columns: columns, spacing: 12) {
                            stage("Profundo", sleep.deep, of: sleep.asleep, color: .indigo)
                            stage("REM", sleep.rem, of: sleep.asleep, color: .cyan)
                            stage("Ligero", sleep.core, of: sleep.asleep, color: .blue)
                            stage("Despierto", sleep.awake, of: sleep.asleep + sleep.awake, color: .orange)
                        }
                    }
                }

                Card(title: "Últimos 30 días", symbol: "calendar") {
                    TrendChart(series: .sleep, days: Array(model.days.suffix(30)))
                }
                Card(title: "Cómo se calcula", symbol: "function") {
                    Text("Duración frente a lo que necesitas (50 %), eficiencia (20 %), proporción de sueño profundo y REM (20 %) y regularidad de la hora de acostarte (10 %).")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 30)
        }
        .background { TintedBackground(tint: .indigo, dark: true) }
        .environment(\.colorScheme, .dark)
        .navigationTitle("Sueño")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarColorScheme(.dark, for: .navigationBar)
    }

    private var summary: String {
        guard let sleep = day?.sleep else { return "No hay datos de sueño de anoche." }
        let need = model.profile.sleepNeedHours * 3600
        let diff = sleep.asleep - need
        if diff >= 0 { return "Dormiste lo que necesitabas. Llegaste a tu objetivo con \(hours(diff)) de margen." }
        return "Te faltaron \(hours(-diff)) para llegar a tu objetivo. Intenta acostarte antes esta noche."
    }

    private func stage(_ name: String, _ seconds: TimeInterval, of total: TimeInterval, color: Color) -> some View {
        let share = total > 0 ? seconds / total : 0
        return StatTile(title: name, value: hours(seconds), note: "\(Int(share * 100)) %", noteColor: color) {
            RingView(progress: share, color: color, lineWidth: 4).frame(width: 26, height: 26)
        }
    }
}

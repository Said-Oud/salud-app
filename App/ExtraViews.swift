import SwiftUI
import Charts
import HealthCore

// MARK: - Accesos rápidos y tarjetas de Hoy

struct QuickActions: View {
    @Environment(\.appTheme) private var theme

    var body: some View {
        GlassGroup {
            HStack(spacing: 12) {
                action("Respirar", "wind", .teal, .breathe)
                action("Diario", "book.closed.fill", .purple, .journal)
            }
        }
    }

    private func action(_ title: String, _ symbol: String, _ color: Color, _ route: Route) -> some View {
        NavigationLink(value: route) {
            Label(title, systemImage: symbol)
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .foregroundStyle(color)
                .surface(.capsule, interactive: true)
                .shadow(color: .black.opacity(theme == .cristal ? 0 : 0.05), radius: 8, y: 3)
        }
        .buttonStyle(.plain)
    }
}

struct ActivityCard: View {
    var day: DayScores?

    var body: some View {
        Card(title: "Actividad", symbol: "figure.walk") {
            HStack(alignment: .top) {
                item(day?.steps.map { $0.formatted(.number.precision(.fractionLength(0))) }, "pasos", .green)
                item(day?.activeEnergy.map { "\(Int($0))" }, "kcal activas", .red)
                item(day?.extras?["appleExerciseTime"].map { "\(Int($0))" }, "min ejercicio", .yellow)
                item(day?.extras?["timeInDaylight"].map { "\(Int($0))" }, "min de sol", .orange)
            }
        }
    }

    private func item(_ value: String?, _ label: String, _ color: Color) -> some View {
        VStack(spacing: 2) {
            Text(value ?? "—").font(.system(.title3, design: .rounded, weight: .bold)).foregroundStyle(color)
                .lineLimit(1).minimumScaleFactor(0.7)
            Text(label).font(.caption2).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
    }
}

struct HealthspanCard: View {
    var healthspan: Healthspan?

    var body: some View {
        NavigationLink(value: Route.healthspan) {
            Card {
                if let h = healthspan {
                    HStack(alignment: .center, spacing: 16) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Edad biológica").font(.subheadline).foregroundStyle(.secondary)
                            HStack(alignment: .firstTextBaseline, spacing: 4) {
                                Text(h.age.formatted(.number.precision(.fractionLength(1))))
                                    .font(.system(size: 40, weight: .bold, design: .rounded))
                                Text("años").font(.subheadline).foregroundStyle(.secondary)
                            }
                            Text(differenceText(h.difference))
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(h.difference <= 0 ? .green : .orange)
                        }
                        Spacer()
                        if let pace = h.pace { PaceBadge(pace: pace) }
                    }
                } else {
                    Label("Edad biológica", systemImage: "hourglass").font(.headline)
                    Text("Calibrando: hacen falta 14 días con sueño o pasos para calcularla.")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
            }
        }
        .buttonStyle(.plain)
    }
}

func differenceText(_ d: Double) -> String {
    let years = abs(d).formatted(.number.precision(.fractionLength(1)))
    if abs(d) < 0.25 { return "Igual que tu edad real" }
    return d < 0 ? "\(years) años más joven que tu edad" : "\(years) años mayor que tu edad"
}

struct PaceBadge: View {
    var pace: Double

    var body: some View {
        VStack(spacing: 2) {
            Text("\(pace.formatted(.number.precision(.fractionLength(1))))×")
                .font(.system(.title2, design: .rounded, weight: .bold))
                .foregroundStyle(paceColor(pace))
            Text("ritmo de\nenvejecimiento").font(.caption2).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .padding(10)
        .background(paceColor(pace).opacity(0.12), in: .rect(cornerRadius: 16))
    }
}

func paceColor(_ pace: Double) -> Color { pace < 0.9 ? .green : (pace <= 1.1 ? .yellow : .orange) }

// MARK: - Edad biológica

struct HealthspanView: View {
    @EnvironmentObject private var model: AppModel
    private var h: Healthspan? { model.today?.healthspan }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if let h {
                    VStack(spacing: 6) {
                        Text(h.age.formatted(.number.precision(.fractionLength(1))))
                            .font(.system(size: 72, weight: .bold, design: .rounded))
                        Text("años de edad biológica · tienes \(h.chronological)")
                            .font(.subheadline).foregroundStyle(.secondary)
                        Text(differenceText(h.difference))
                            .font(.headline).foregroundStyle(h.difference <= 0 ? .green : .orange)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 8)

                    if let pace = h.pace {
                        Card(title: "Ritmo de envejecimiento", symbol: "speedometer") {
                            PaceScale(pace: pace)
                            Text(pace < 1 ? "Tu último mes va mejor que tu media: estás envejeciendo más despacio que el calendario."
                                 : "Tu último mes va peor que tu media. Mira abajo qué factores suman años.")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                    }

                    Text("Qué suma y qué resta").font(.title3.weight(.bold)).padding(.top, 4)
                    Card {
                        VStack(spacing: 14) {
                            ForEach(h.factors) { FactorRow(factor: $0) }
                        }
                    }
                    Card(title: "Cómo se calcula", symbol: "function") {
                        Text("Parte de tu edad real y suma o resta años según \(h.days) días de datos: horas y regularidad del sueño, pasos, minutos en zonas de pulso, fuerza, VO2 máx. (frente a la media de tu edad y sexo, estudio HUNT), FC en reposo, HRV y grasa corporal si te pesas con báscula. El ritmo compara tu último mes con todo el periodo: 1× es envejecer al ritmo del calendario. Es una estimación orientativa, no un diagnóstico.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    if model.profile.sex == nil {
                        Label("Indica tu sexo en Ajustes (o en tu ficha de Salud) para afinar la comparación de VO2 máx.",
                              systemImage: "info.circle")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                } else {
                    ContentUnavailableView("Calibrando", systemImage: "hourglass",
                                           description: Text("Hacen falta al menos 14 días con sueño o pasos."))
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 30)
        }
        .background { TintedBackground(tint: .green) }
        .navigationTitle("Edad biológica")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Escala de −1× a 3× con el ritmo marcado.
struct PaceScale: View {
    var pace: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text("\(pace.formatted(.number.precision(.fractionLength(1))))×")
                    .font(.system(.title, design: .rounded, weight: .bold)).foregroundStyle(paceColor(pace))
                Spacer()
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    LinearGradient(colors: [.green, .green, .yellow, .orange, .red], startPoint: .leading, endPoint: .trailing)
                        .frame(height: 8).clipShape(.capsule)
                    Circle().fill(.white).frame(width: 18, height: 18).shadow(radius: 2)
                        .offset(x: geo.size.width * min(max((pace + 1) / 4, 0), 1) - 9)
                }
            }
            .frame(height: 18)
            HStack {
                Text("−1×"); Spacer(); Text("0×"); Spacer(); Text("1×"); Spacer(); Text("2×"); Spacer(); Text("3×")
            }
            .font(.caption2).foregroundStyle(.secondary)
        }
    }
}

struct FactorRow: View {
    var factor: AgeFactor

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label(factor.name, systemImage: factor.symbol).font(.subheadline.weight(.semibold))
                Spacer()
                Text(yearsText).font(.subheadline.weight(.bold).monospacedDigit())
                    .foregroundStyle(factor.years <= 0 ? .green : .orange)
            }
            // Barra divergente: a la izquierda resta años, a la derecha suma.
            GeometryReader { geo in
                let half = geo.size.width / 2
                let w = min(abs(factor.years) / 4, 1) * half
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.secondary.opacity(0.12))
                    Rectangle().fill(Color.secondary.opacity(0.4)).frame(width: 1).offset(x: half)
                    Capsule().fill(factor.years <= 0 ? Color.green : Color.orange)
                        .frame(width: max(w, 3))
                        .offset(x: factor.years <= 0 ? half - max(w, 3) : half)
                }
            }
            .frame(height: 8)
            HStack {
                Text("Tú: \(factor.value.formatted(.number.precision(.fractionLength(factor.decimals)))) \(factor.unit)")
                Spacer()
                Text("Objetivo: \(factor.target)")
            }
            .font(.caption).foregroundStyle(.secondary)
        }
    }

    private var yearsText: String {
        let v = abs(factor.years).formatted(.number.precision(.fractionLength(1)))
        return factor.years <= 0 ? "−\(v) años" : "+\(v) años"
    }
}

// MARK: - Diario

struct JournalTag: Identifiable {
    var name: String
    var symbol: String
    var id: String { name }

    static let all: [JournalTag] = [
        .init(name: "Alcohol", symbol: "wineglass.fill"),
        .init(name: "Cafeína por la tarde", symbol: "cup.and.saucer.fill"),
        .init(name: "Cena tardía", symbol: "fork.knife"),
        .init(name: "Pantallas en la cama", symbol: "iphone"),
        .init(name: "Estrés en el trabajo", symbol: "briefcase.fill"),
        .init(name: "Meditación", symbol: "brain.head.profile"),
        .init(name: "Lectura antes de dormir", symbol: "book.fill"),
        .init(name: "Luz solar por la mañana", symbol: "sun.max.fill"),
        .init(name: "Sauna", symbol: "flame.fill"),
        .init(name: "Ducha fría", symbol: "snowflake"),
        .init(name: "Magnesio", symbol: "pills.fill"),
        .init(name: "Siesta", symbol: "powersleep"),
        .init(name: "Viaje", symbol: "airplane"),
        .init(name: "Enfermo", symbol: "allergens"),
        .init(name: "Mucha agua", symbol: "drop.fill"),
        .init(name: "Sexo", symbol: "heart.fill"),
    ]
}

struct JournalView: View {
    @EnvironmentObject private var model: AppModel
    // Ayer a medianoche (restar 12 h desde hoy y redondear evita líos con el cambio de hora).
    @State private var day = Calendar.current.startOfDay(for: Calendar.current.startOfDay(for: .now).addingTimeInterval(-43_200))

    private var selected: Set<String> { model.journalEntries[Calendar.current.startOfDay(for: day)] ?? [] }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Card {
                    HStack {
                        Button { shift(-1) } label: { Image(systemName: "chevron.left") }
                        Spacer()
                        VStack(spacing: 0) {
                            Text(dayTitle).font(.headline)
                            Text("¿Qué hiciste este día?").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button { shift(1) } label: { Image(systemName: "chevron.right") }
                            .disabled(Calendar.current.isDateInToday(day))
                    }
                    .font(.title3.weight(.semibold))
                    .tint(.purple)
                }

                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                    ForEach(JournalTag.all) { tag in
                        let on = selected.contains(tag.name)
                        Button { model.toggle(tag.name, on: day) } label: {
                            Label(tag.name, systemImage: tag.symbol)
                                .font(.subheadline.weight(.medium))
                                .lineLimit(2).multilineTextAlignment(.leading)
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                .padding(.horizontal, 12).padding(.vertical, 8)
                                .foregroundStyle(on ? .white : .primary)
                                .surface(.rect(cornerRadius: 16), tint: on ? .purple : nil, interactive: true)
                        }
                        .buttonStyle(.plain)
                        // En demo no se edita, pero sin `disabled`: apagaría los textos.
                        .allowsHitTesting(!model.demoMode)
                        .sensoryFeedback(.selection, trigger: on)
                    }
                }

                Text("Cómo te afecta").font(.title3.weight(.bold)).padding(.top, 6)
                let impact = model.journalImpact
                if impact.isEmpty {
                    Card {
                        Text("Apunta tus hábitos unos días. Con al menos 3 días con y 3 sin un hábito, verás cuánto cambia tu recuperación de la mañana siguiente.")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                } else {
                    Card {
                        VStack(spacing: 12) {
                            ForEach(impact) { ImpactRow(impact: $0) }
                        }
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 30)
        }
        .background { TintedBackground(tint: .purple) }
        .navigationTitle("Diario")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var dayTitle: String {
        if Calendar.current.isDateInToday(day) { return "Hoy" }
        if Calendar.current.isDateInYesterday(day) { return "Ayer" }
        let s = day.formatted(.dateTime.weekday(.wide).day().month(.wide))
        return s.prefix(1).uppercased() + s.dropFirst()
    }

    private func shift(_ n: Int) {
        if let d = Calendar.current.date(byAdding: .day, value: n, to: day) { day = d }
    }
}

struct ImpactRow: View {
    var impact: JournalImpact

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: JournalTag.all.first { $0.name == impact.tag }?.symbol ?? "tag")
                .frame(width: 28).foregroundStyle(.purple)
            VStack(alignment: .leading, spacing: 2) {
                Text(impact.tag).font(.subheadline.weight(.semibold))
                Text("\(impact.withCount) días con · \(impact.withoutCount) sin").font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Text("\(impact.recoveryDelta >= 0 ? "+" : "−")\(Int(abs(impact.recoveryDelta).rounded())) %")
                .font(.headline.monospacedDigit())
                .foregroundStyle(impact.recoveryDelta >= 0 ? .green : .red)
        }
    }
}

// MARK: - Respiración guiada

struct BreatheView: View {
    @EnvironmentObject private var model: AppModel

    enum Pattern: String, CaseIterable, Identifiable {
        case coherent = "Coherente", box = "Caja", relax = "4-7-8"
        var id: String { rawValue }
        /// (fase, segundos, escala final del círculo)
        var steps: [(String, Double, Double)] {
            switch self {
            case .coherent: [("Inspira", 5.5, 1), ("Espira", 5.5, 0.45)]
            case .box: [("Inspira", 4, 1), ("Mantén", 4, 1), ("Espira", 4, 0.45), ("Mantén", 4, 0.45)]
            case .relax: [("Inspira", 4, 1), ("Mantén", 7, 1), ("Espira", 8, 0.45)]
            }
        }
        var detail: String {
            switch self {
            case .coherent: "5,5 s dentro y 5,5 fuera. Sube la HRV y calma el pulso."
            case .box: "4 s en cada fase. Para centrarte antes de algo importante."
            case .relax: "Espiración larga. Para dormirte o bajar el estrés rápido."
            }
        }
    }

    @Environment(\.appTheme) private var theme
    @State private var pattern: Pattern = .coherent
    @State private var minutes = 3
    @State private var startedAt: Date?

    var body: some View {
        VStack(spacing: 24) {
            Picker("Técnica", selection: $pattern) {
                ForEach(Pattern.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .disabled(startedAt != nil)
            Text(pattern.detail).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)

            Spacer()
            TimelineView(.animation(paused: startedAt == nil)) { context in
                let state = phase(at: context.date)
                ZStack {
                    Circle().fill(Color.teal.opacity(0.12)).frame(width: 280, height: 280)
                    Circle()
                        .fill(RadialGradient(colors: [.teal.opacity(0.9), .mint.opacity(0.5)], center: .center, startRadius: 10, endRadius: 140))
                        .frame(width: 280, height: 280)
                        .scaleEffect(state.scale)
                    if theme == .cristal {
                        Color.clear.frame(width: 280 * state.scale, height: 280 * state.scale).glassEffect(.clear, in: .circle)
                    }
                    VStack(spacing: 4) {
                        Text(state.label).font(.system(.title, design: .rounded, weight: .bold)).foregroundStyle(.white)
                        if let remaining = state.remaining {
                            Text(remaining).font(.subheadline.monospacedDigit()).foregroundStyle(.white.opacity(0.85))
                        }
                    }
                }
                .sensoryFeedback(.impact(weight: .light), trigger: state.index)
            }
            Spacer()

            if startedAt == nil {
                Stepper("Duración: \(minutes) min", value: $minutes, in: 1...10)
                Button { startedAt = .now } label: {
                    Text("Empezar").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 8)
                }
                .actionButton().tint(.teal)
            } else {
                Button { finish() } label: {
                    Text("Terminar").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 8)
                }
                .actionButton(prominent: false).tint(.teal)
            }
        }
        .padding(20)
        .background { TintedBackground(tint: .teal) }
        // Que la pantalla no se apague a mitad de la sesión.
        .onChange(of: startedAt) { _, started in UIApplication.shared.isIdleTimerDisabled = started != nil }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
        .navigationTitle("Respirar")
        .navigationBarTitleDisplayMode(.inline)
    }

    private struct BreathPhase {
        var label: String
        var scale: Double
        var index: Int
        var remaining: String?
    }

    private func phase(at date: Date) -> BreathPhase {
        guard let startedAt else { return BreathPhase(label: "Listo", scale: 0.6, index: -1, remaining: nil) }
        let elapsed = date.timeIntervalSince(startedAt)
        let total = Double(minutes * 60)
        if elapsed >= total {
            DispatchQueue.main.async { finish() }
            return BreathPhase(label: "Hecho", scale: 0.6, index: -2, remaining: nil)
        }
        let steps = pattern.steps
        let cycle = steps.map(\.1).reduce(0, +)
        guard cycle > 0, let last = steps.last else { return BreathPhase(label: "", scale: 0.6, index: 0, remaining: nil) }
        var t = elapsed.truncatingRemainder(dividingBy: cycle)
        let cycleIndex = Int(elapsed / cycle)
        var previousScale = last.2
        for (i, step) in steps.enumerated() {
            if t < step.1 {
                let progress = t / step.1
                let eased = 0.5 - cos(progress * .pi) / 2
                let scale = previousScale + (step.2 - previousScale) * eased
                let left = Int((total - elapsed).rounded(.up))
                return BreathPhase(label: step.0, scale: scale, index: cycleIndex * steps.count + i,
                             remaining: "\(left / 60):\(String(format: "%02d", left % 60))")
            }
            t -= step.1
            previousScale = step.2
        }
        return BreathPhase(label: "", scale: 0.6, index: 0, remaining: nil)
    }

    private func finish() {
        guard startedAt != nil else { return }
        startedAt = nil
        Task { await model.refreshLive(force: true) }
    }
}

// MARK: - Todos los datos de Salud

struct HealthDataView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("Lo que Pulso lee de Salud además de las puntuaciones. Si algo sale vacío, revisa el permiso en Salud › tu foto › Privacidad › Apps › Pulso.")
                    .font(.footnote).foregroundStyle(.secondary)
                ForEach(HealthExtra.groups, id: \.self) { group in
                    let items = HealthExtra.allCases.filter { $0.group == group }
                    Text(group).font(.title3.weight(.bold))
                    Card {
                        VStack(spacing: 12) {
                            ForEach(items) { item in
                                row(item)
                                if item != items.last { Divider() }
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 30)
        }
        .background { TintedBackground(tint: .blue) }
        .navigationTitle("Datos de Salud")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func row(_ item: HealthExtra) -> some View {
        let history = model.days.suffix(30).map { $0.extras?[item.rawValue] }
        let last = model.days.suffix(7).last { $0.extras?[item.rawValue] != nil }
        let values = history.compactMap { $0 }
        let avg = values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
        return HStack(spacing: 12) {
            Image(systemName: item.symbol).font(.title3).foregroundStyle(item.color).frame(width: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name).font(.subheadline.weight(.semibold))
                Text(avg.map { "Media 30 días: \(item.format($0)) \(item.unitLabel)" } ?? "Sin datos")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if values.count >= 3 { Sparkline(values: history, color: item.color) }
            VStack(alignment: .trailing, spacing: 0) {
                Text(last?.extras?[item.rawValue].map(item.format) ?? "—")
                    .font(.system(.headline, design: .rounded).monospacedDigit())
                Text(item.unitLabel).font(.caption2).foregroundStyle(.secondary)
            }
            .frame(minWidth: 54, alignment: .trailing)
        }
    }
}

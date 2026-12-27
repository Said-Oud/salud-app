import SwiftUI
import HealthCore

/// Los widgets con tus datos de ahora y cómo ponerlos.
struct WidgetGallery: View {
    @EnvironmentObject private var model: AppModel

    private var data: WidgetSnapshot {
        WidgetSnapshot(date: .now, day: model.today, live: model.live, week: model.days.suffix(7).map { DayLite($0) })
    }

    var body: some View {
        let data = data
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Card(title: "Cómo ponerlos", symbol: "hand.tap.fill") {
                    step(1, "Mantén pulsado un hueco de la pantalla de inicio.")
                    step(2, "Toca Editar › Añadir widget y busca Pulso.")
                    step(3, "En la de bloqueo: mantenla pulsada, toca Personalizar y elige Pulso.")
                }
                row(("Resumen", data.recoveryTint, AnyView(SummarySmall(data: data))),
                    ("Estrés", data.stressTint, AnyView(StressSmall(data: data))))
                row(("Energía", data.energyTint, AnyView(NowSmall(data: data))),
                    ("Sueño", .indigo, AnyView(SleepSmall(data: data))))
                tile("Estrés, mediano", tint: data.stressTint, height: 164) { StressMedium(data: data) }
                tile("Energía, mediano", tint: data.energyTint, height: 164) { NowMedium(data: data) }
                tile("Sueño, mediano", tint: .indigo, height: 164) { SleepMedium(data: data) }
                tile("Resumen, mediano", tint: data.recoveryTint, height: 164) { SummaryMedium(data: data) }
                tile("Resumen, grande", tint: data.recoveryTint, height: 376) { SummaryLarge(data: data) }
                Color.clear.frame(height: 1).id("fin")
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 30)
        }
        .defaultScrollAnchor(LaunchOptions.scroll == "fin" ? .bottom : (LaunchOptions.scroll == "medio" ? .center : .top))
        .background { TintedBackground(tint: .blue) }
        .navigationTitle("Widgets")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func step(_ n: Int, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("\(n)").font(.subheadline.weight(.bold)).foregroundStyle(.blue)
            Text(text).font(.subheadline)
        }
    }

    private typealias Item = (title: String, tint: Color, view: AnyView)

    private func row(_ a: Item, _ b: Item) -> some View {
        HStack(spacing: 14) {
            tile(a.title, tint: a.tint, height: 164) { a.view }
            tile(b.title, tint: b.tint, height: 164) { b.view }
        }
    }

    private func tile<Content: View>(_ title: String, tint: Color, height: CGFloat, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(spacing: 6) {
            content()
                .padding(16)
                .frame(maxWidth: .infinity).frame(height: height)
                .background { WidgetBackground(tint: tint) }
                .clipShape(.rect(cornerRadius: 26))
                .shadow(color: .black.opacity(0.1), radius: 8, y: 3)
            Text(title).font(.caption).foregroundStyle(.secondary)
        }
    }
}

extension DayLite {
    init(_ d: DayScores) { self.init(date: d.date, recovery: d.recovery, stress: d.stress) }
}

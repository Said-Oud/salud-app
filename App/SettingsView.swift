import SwiftUI
import HealthCore

struct SettingsView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.appTheme) private var theme
    @AppStorage(AppTheme.glassTintedKey) private var glassTinted = false
    @AppStorage(AppTheme.storageKey) private var themeRaw = AppTheme.suave.rawValue

    @State private var recalculation: Task<Void, Never>?

    /// "0.3.0 (27)": el número entre paréntesis es el de la compilación publicada.
    private static var version: String {
        let info = Bundle.main.infoDictionary
        return "\(info?["CFBundleShortVersionString"] ?? "—") (\(info?["CFBundleVersion"] ?? "—"))"
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
            Form {
                Group {
                    Section {
                        HStack(spacing: 8) {
                            ForEach(AppTheme.allCases) { theme in
                                Button { withAnimation { themeRaw = theme.rawValue } } label: {
                                    ThemePreview(theme: theme, selected: themeRaw == theme.rawValue)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 4)
                        .sensoryFeedback(.selection, trigger: themeRaw)
                        if theme == .cristal {
                            Picker("Cristal", selection: $glassTinted) {
                                Text("Transparente").tag(false)
                                Text("Teñido").tag(true)
                            }
                            .pickerStyle(.segmented)
                        }
                    } header: {
                        Text("Aspecto")
                    } footer: {
                        Text(AppTheme(rawValue: themeRaw)?.detail ?? "")
                    }
                    Section {
                        Stepper("Edad: \(model.profile.age)", value: $model.profile.age, in: 14...90)
                        Picker("Sexo", selection: $model.profile.sex) {
                            Text("Sin indicar").tag(Sex?.none)
                            ForEach(Sex.allCases, id: \.self) { Text($0.name).tag(Sex?.some($0)) }
                        }
                        Stepper("Sueño necesario: \(model.profile.sleepNeedHours, specifier: "%.1f") h",
                                value: $model.profile.sleepNeedHours, in: 5...11, step: 0.5)
                        Button { Task { await model.refresh() } } label: {
                            HStack {
                                Text("Recalcular")
                                Spacer()
                                if model.isLoading { ProgressView() }
                            }
                        }
                        .disabled(model.isLoading)
                    } footer: {
                        Text("Si tienes la fecha de nacimiento y el sexo en tu ficha médica de Salud, Pulso los toma de ahí.")
                    }
                    AlertSettings()
                    Section {
                        NavigationLink { WidgetGallery() } label: { Label("Widgets", systemImage: "square.grid.2x2.fill") }
                    } footer: {
                        Text("Cómo son y cómo ponerlos en la pantalla de inicio y en la de bloqueo.")
                    }
                    Section {
                        Toggle("Modo demo", isOn: $model.demoMode)
                    } footer: {
                        Text("Muestra datos inventados para probar la interfaz.")
                    }
                    Section("Diagnóstico") {
                        LabeledContent("Versión", value: Self.version)
                        LabeledContent("Bundle ID", value: Bundle.main.bundleIdentifier ?? "—")
                        LabeledContent("App Group", value: SharedStore.groupID)
                        LabeledContent("Contenedor compartido", value: SharedStore.containerAvailable ? "sí" : "no")
                        LabeledContent("Salud disponible", value: HealthKitService.isAvailable ? "sí" : "no")
                        LabeledContent("Días calculados", value: "\(model.days.count)")
                        LabeledContent("Días con estrés", value: "\(model.days.filter { $0.stress != nil }.count)")
                        LabeledContent("Guardado", value: SharedStore.savedAt.map { $0.formatted(date: .abbreviated, time: .shortened) } ?? "aún no")
                        if let last = model.today?.date {
                            LabeledContent("Último día", value: last.formatted(date: .abbreviated, time: .omitted))
                        }
                    }
                }
                .listRowBackground(theme == .cristal ? Rectangle().fill(.thinMaterial) : nil)
            }
            .scrollContentBackground(theme == .cristal ? .hidden : .automatic)
            .background { if theme == .cristal { TintedBackground(tint: .blue) } }
            .navigationTitle("Ajustes")
            .task {
                guard LaunchOptions.scroll == "avisos" else { return } // capturas
                try? await Task.sleep(for: .seconds(1))
                proxy.scrollTo(AlertKind.stress.id, anchor: .center)
            }
            // Al cambiar edad, sexo o sueño se recalcula solo, cuando dejas de tocar.
            .onChange(of: model.profile) {
                recalculation?.cancel()
                recalculation = Task {
                    try? await Task.sleep(for: .seconds(1))
                    if !Task.isCancelled { await model.refresh() }
                }
            }
            }
        }
    }
}

/// Miniatura de cada tema: fondo, anillo y dos tarjetas.
struct ThemePreview: View {
    var theme: AppTheme
    var selected: Bool

    var body: some View {
        VStack(spacing: 6) {
            ZStack {
                TintedBackground(tint: .green)
                VStack(spacing: 5) {
                    Circle().trim(from: 0, to: 0.7)
                        .stroke(Color.green, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                        .rotationEffect(.degrees(126))
                        .shadow(color: theme == .nocturno ? .green : .clear, radius: 4)
                        .frame(width: 34, height: 34)
                    ForEach(0..<2, id: \.self) { _ in
                        RoundedRectangle(cornerRadius: theme == .minimal ? 4 : 7)
                            .fill(theme == .cristal ? AnyShapeStyle(Color.white.opacity(0.45)) : AnyShapeStyle(CardFill()))
                            .overlay {
                                if theme == .cristal {
                                    RoundedRectangle(cornerRadius: 7).strokeBorder(.white.opacity(0.9), lineWidth: 1)
                                }
                            }
                            .frame(height: 16)
                    }
                }
                .padding(8)
            }
            .frame(height: 104)
            .clipShape(.rect(cornerRadius: 12))
            .environment(\.appTheme, theme)
            .environment(\.colorScheme, theme == .nocturno ? .dark : .light)
            .overlay {
                RoundedRectangle(cornerRadius: 12).strokeBorder(selected ? Color.accentColor : .secondary.opacity(0.3),
                                                                 lineWidth: selected ? 2.5 : 1)
            }
            Text(theme.name).font(.caption.weight(selected ? .bold : .regular)).lineLimit(1).minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity)
    }
}

import SwiftUI
import HealthCore

struct SettingsView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Stepper("Edad: \(model.profile.age)", value: $model.profile.age, in: 14...90)
                    Picker("Sexo", selection: $model.profile.sex) {
                        Text("Sin indicar").tag(Sex?.none)
                        ForEach(Sex.allCases, id: \.self) { Text($0.name).tag(Sex?.some($0)) }
                    }
                    Stepper("Sueño necesario: \(model.profile.sleepNeedHours, specifier: "%.1f") h",
                            value: $model.profile.sleepNeedHours, in: 5...11, step: 0.5)
                    Button("Recalcular") { Task { await model.refresh() } }
                } footer: {
                    Text("Si tienes la fecha de nacimiento y el sexo en tu ficha médica de Salud, Pulso los toma de ahí.")
                }
                Section {
                    Toggle("Modo demo", isOn: $model.demoMode)
                } footer: {
                    Text("Muestra datos inventados para probar la interfaz.")
                }
                Section("Diagnóstico") {
                    LabeledContent("Bundle ID", value: Bundle.main.bundleIdentifier ?? "—")
                    LabeledContent("App Group", value: SharedStore.groupID)
                    LabeledContent("Contenedor compartido", value: SharedStore.containerAvailable ? "sí" : "no")
                    LabeledContent("Salud disponible", value: HealthKitService.isAvailable ? "sí" : "no")
                    LabeledContent("Días calculados", value: "\(model.days.count)")
                    if let last = model.today?.date {
                        LabeledContent("Último día", value: last.formatted(date: .abbreviated, time: .omitted))
                    }
                }
            }
            .navigationTitle("Ajustes")
        }
    }
}

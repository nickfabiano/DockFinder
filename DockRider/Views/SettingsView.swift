import SwiftUI

struct SettingsView: View {
    @Environment(RideSession.self) private var session
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Stepper(value: binding(\.maxWalkMeters), in: 100...1_500, step: 50) {
                        LabeledContent("Max walk from dock", value: SpokenText.distance(session.preferences.maxWalkMeters))
                    }
                    Stepper(value: binding(\.minOpenDocks), in: 1...5) {
                        LabeledContent("Minimum open docks", value: "\(session.preferences.minOpenDocks)")
                    }
                } header: {
                    Text("Choosing a dock")
                } footer: {
                    Text("The closest open dock to your destination is always picked. Once it's down to its last couple of spots, it's checked every 10 seconds instead of every 30.")
                }

                Section {
                    Stepper(value: binding(\.rerouteImprovementMeters), in: 50...500, step: 25) {
                        LabeledContent("Offer a switch if it saves", value: SpokenText.distance(session.preferences.rerouteImprovementMeters))
                    }
                    Stepper(value: binding(\.listenSeconds), in: 4...15, step: 1) {
                        LabeledContent("Listen for an answer", value: "\(Int(session.preferences.listenSeconds)) sec")
                    }
                } header: {
                    Text("Rerouting")
                } footer: {
                    Text("If your dock fills up you're rerouted unless you say \"no\". If a full dock closer to your destination opens up you're always asked, and only switched if you say \"yes\".")
                }

                Section("Voice") {
                    Picker("Status updates", selection: binding(\.statusIntervalSeconds)) {
                        Text("Off").tag(0.0)
                        Text("Every minute").tag(60.0)
                        Text("Every 2 minutes").tag(120.0)
                        Text("Every 3 minutes").tag(180.0)
                        Text("Every 5 minutes").tag(300.0)
                    }
                    Toggle("Speak turn-by-turn directions", isOn: binding(\.speakDirections))
                }

                Section {
                    Button("Clear recent destinations", role: .destructive) { session.clearRecentPlaces() }
                        .disabled(session.places.recents.isEmpty)
                } header: {
                    Text("Saved places")
                } footer: {
                    Text("Home, Work, favorites and recent destinations stay on this phone. To change or remove Home, Work or a favorite, touch and hold it on the main screen.")
                }

                Section {
                    Button("Reset to defaults") { session.updatePreferences(.default) }
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private func binding<Value>(_ keyPath: WritableKeyPath<DockPreferences, Value>) -> Binding<Value> {
        Binding(
            get: { session.preferences[keyPath: keyPath] },
            set: { newValue in
                var updated = session.preferences
                updated[keyPath: keyPath] = newValue
                session.updatePreferences(updated)
            }
        )
    }
}

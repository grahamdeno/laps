import SwiftUI

/// "When to tap you": the speak-up cue, the quiet nudge and automatic briefs. From 0.5.
struct CueSettingsSheet: View {
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack { CueSettingsForm().toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } } }
    }
}

/// The same, as a page in Settings (0.31).
struct CueSettingsForm: View {
    @State private var onName = SpeakUpCue.onName
    @State private var words = SpeakUpCue.extraWords
    @State private var nudgeOn = SpeakUpCue.nudgeMinutes > 0
    @State private var nudge = max(SpeakUpCue.nudgeMinutes, 8)
    @State private var autoOn = SpeakUpCue.autoBriefMinutes > 0
    @State private var auto = max(SpeakUpCue.autoBriefMinutes, 10)

    private var name: String { AppSettings.userName.split(separator: " ").first.map(String.init) ?? "" }

    var body: some View {
            Form {
                Section {
                    Text("All listening for cues happens on this \(Platform.deviceWord), in the words already heard. Nothing extra goes to Claude.")
                        .font(Theme.callout).foregroundStyle(Theme.inkSecondary)
                }
                Section {
                    Toggle("My name or role is said", isOn: $onName)
                    TextField("Other words, like PM", text: $words)
                } footer: {
                    Text(name.isEmpty ? "Add your name in Settings, What Jonas writes, to listen for it too." : "Listening for \(name) and the words above.")
                }
                Section {
                    Toggle("Quiet nudge", isOn: $nudgeOn)
                    if nudgeOn { Stepper("After \(nudge) minutes without a brief", value: $nudge, in: 3...30) }
                }
                Section {
                    Toggle("Brief me automatically", isOn: $autoOn)
                    if autoOn { Stepper("Every \(auto) minutes", value: $auto, in: 5...30) }
                } footer: {
                    Text("Each automatic brief is a call to Claude on your key.")
                }
            }
            .tint(Theme.switchOn)
            .navigationTitle("When to tap you")
            .inlineTitle()
            .scrollContentBackground(.hidden).screenBackground()
            .onDisappear(perform: save)
    }

    private func save() {
        SpeakUpCue.onName = onName
        SpeakUpCue.extraWords = words
        SpeakUpCue.nudgeMinutes = nudgeOn ? nudge : 0
        SpeakUpCue.autoBriefMinutes = autoOn ? auto : 0
    }
}

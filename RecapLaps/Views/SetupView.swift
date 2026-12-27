import SwiftUI

/// First run, once: welcome, then three single-decision steps (key, reminders, terms), each skippable.
struct SetupView: View {
    @EnvironmentObject private var store: MeetingStore
    let finish: () -> Void
    @State private var step = 0
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    private var wide: Bool { sizeClass == .regular }
    #else
    private let wide = true
    #endif
    @State private var keyField = ""
    @State private var keyError: String?
    @State private var pasted = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if step > 0 {
                Text("STEP \(step) OF 3").sectionLabel().kerning(1)
                    .padding(.bottom, 16)
            }
            switch step {
            case 0: welcome
            case 1: key
            case 2: reminders
            default: terms
            }
        }
        .padding(.horizontal, 18).padding(.vertical, 24)
        .padding(.top, step == 0 ? 10 : 8)
        .frame(maxWidth: step == 0 ? 900 : 560, maxHeight: .infinity, alignment: .topLeading)
        .frame(maxWidth: .infinity)
        .screenBackground()
        .environment(\.colorScheme, .dark)
        .interactiveDismissDisabled()
    }

    // MARK: Steps

    /// A sample meeting before anything is asked for (0.31): what a brief is, seen rather than explained.
    private var welcome: some View {
        VStack(spacing: 16) {
            Text("A sample meeting").font(Theme.Pic.subStrong).foregroundStyle(Theme.ink).padding(.horizontal, 14).padding(.vertical, 6).overlay(Capsule().strokeBorder(Theme.outline, lineWidth: 1.5))
            PicWave().frame(width: wide ? 900 : nil, height: wide ? 230 : 150).frame(maxWidth: wide ? 900 : 330)
            Text("They moved the launch to Friday.").font(wide ? Theme.Pic.bigWide : Theme.Pic.big).tracking(-0.47).tight(1.12).foregroundStyle(Theme.ink).multilineTextAlignment(.center)
            HStack(alignment: .top, spacing: 16) {
                Rectangle().fill(Theme.pink).frame(width: 4)
                VStack(alignment: .leading, spacing: 4) {
                    PicLabel("YOU COULD ASK")
                    Text("Who tells the customer?").font(Theme.Pic.ask).foregroundStyle(Theme.ink)
                }
            }
            .fixedSize()
            if wide {
                Button("Record your own") { step = 1 }.buttonStyle(SmallButtonStyle(primary: true)).padding(.top, 26)
            } else {
                Spacer()
                Button { step = 1 } label: { Text("Record your own").font(Theme.Pic.buttonWide).frame(maxWidth: .infinity) }.buttonStyle(PrimaryButtonStyle())
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: wide ? .center : .top)
    }

    private var key: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Paste your Claude key").font(Theme.Pic.big).foregroundStyle(Theme.ink)
            Text("Briefs are written by Claude with your own key. It's kept in your Keychain. With iCloud Keychain on, your other devices get it too, encrypted by Apple.")
                .font(Theme.body).foregroundStyle(Theme.inkSecondary)
            SecureField("sk-ant-…", text: $keyField)
                .noAutoCaps()
                .autocorrectionDisabled()
                .padding(14)
                .background(RoundedRectangle(cornerRadius: Theme.Radius.control).fill(Theme.surfaceRaised))
                .padding(.top, 12)
                .accessibilityLabel("Claude API key")
            if let keyError { Text(keyError).font(Theme.caption).foregroundStyle(Theme.warning) }
            if Keychain.readAPIKey() != nil {
                Label("Your key is already here.", systemImage: "checkmark.seal").font(Theme.callout).foregroundStyle(Theme.live)
            }
            Text("Get a key at console.anthropic.com.").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
            Spacer()
            primary("Continue") {
                let k = keyField.trimmingCharacters(in: .whitespacesAndNewlines)
                if k.isEmpty { step = 2; return }
                if Keychain.saveAPIKey(k) { keyField = ""; step = 2 } else { keyError = "That key couldn't be saved. Try pasting it again." }
            }
            secondary("Skip for now") { step = 2 }
        }
    }

    private var reminders: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Remind you to record?").font(Theme.Pic.big).foregroundStyle(Theme.ink)
            Text("A few minutes before each meeting on your calendar, a tap starts recording with the meeting's name. When you record, who's invited (first name and last initial) and the invite's agenda go with your briefs; you can turn that off in Settings, Meetings.")
                .font(Theme.body).foregroundStyle(Theme.inkSecondary)
            Spacer()
            primary("Turn on reminders") {
                Task {
                    if await CalendarReminders.shared.requestAccess() {
                        CalendarReminders.isOn = true
                        await CalendarReminders.shared.reschedule()
                    }
                    step = 3
                }
            }
            secondary("Not now") { step = 3 }
        }
    }

    private var terms: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Paste your team's terms").font(Theme.Pic.big).foregroundStyle(Theme.ink)
            Text("One per line, like \u{201C}CAB: Change Advisory Board\u{201D}. Briefs get your acronyms right from the first meeting. People can be added later in Settings.")
                .font(Theme.body).foregroundStyle(Theme.inkSecondary)
            TextEditor(text: $pasted)
                .font(Theme.callout)
                .scrollContentBackground(.hidden)
                .padding(10)
                .frame(minHeight: 140, maxHeight: 240)
                .background(RoundedRectangle(cornerRadius: Theme.Radius.control).fill(Theme.surfaceRaised))
                .accessibilityLabel("Terms, one per line")
            let found = Glossary.parse(pasted)
            if !found.isEmpty {
                Text(found.count == 1 ? "1 term found" : "\(found.count) terms found").font(Theme.caption).foregroundStyle(Theme.live)
            }
            Spacer()
            primary(found.isEmpty ? "Finish" : "Add \(found.count) and finish") {
                store.importTerms(found)
                finish()
            }
            secondary("Skip for now") { finish() }
        }
    }

    // MARK: Buttons

    private func primary(_ title: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(title).font(Theme.Pic.buttonWide).frame(maxWidth: .infinity) }.buttonStyle(PrimaryButtonStyle())
    }

    private func secondary(_ title: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.accentText)
                .frame(maxWidth: .infinity, minHeight: 44)
        }
        .buttonStyle(.plain)
    }
}

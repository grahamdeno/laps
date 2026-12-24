import SwiftUI

/// First run, once: welcome, then three single-decision steps (key, reminders, terms), each skippable.
struct SetupView: View {
    @EnvironmentObject private var store: MeetingStore
    let finish: () -> Void
    @State private var step = 0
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
        .padding(24)
        .padding(.top, step == 0 ? 40 : 8)
        .frame(maxWidth: 560, maxHeight: .infinity, alignment: .topLeading)
        .frame(maxWidth: .infinity)
        .screenBackground()
        .interactiveDismissDisabled()
    }

    // MARK: Steps

    private var welcome: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Understand any meeting, as it happens").font(Theme.title()).foregroundStyle(Theme.ink)
            Text(Platform.isMac
                 ? "Laps hears your call on this Mac. When the talk gets technical, tap Brief me for what it means and how you can add value."
                 : "Put your iPhone by the speakers. When the talk gets technical, tap Brief me for what it means and how you can add value.")
                .font(Theme.body).foregroundStyle(Theme.inkSecondary)
            Spacer()
            Text("Setup takes about a minute. 3 steps.").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                .frame(maxWidth: .infinity)
            primary("Set up") { step = 1 }
        }
    }

    private var key: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Paste your Claude key").font(Theme.title()).foregroundStyle(Theme.ink)
            Text("Briefs are written by Claude with your own key. It's kept in your iCloud Keychain, which Apple encrypts, so your other devices get it too.")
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
                Label("Your key is already here from another device.", systemImage: "checkmark.seal").font(Theme.callout).foregroundStyle(Theme.live)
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
            Text("Remind you to record?").font(Theme.title()).foregroundStyle(Theme.ink)
            Text("A few minutes before each meeting on your calendar, a tap starts recording with the meeting's name. When you record, who's invited (first name and last initial) and the invite's agenda go with your briefs; you can turn that off in Settings, Briefs.")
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
            Text("Paste your team's terms").font(Theme.title()).foregroundStyle(Theme.ink)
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
        Button(action: action) {
            Text(title)
                .font(Theme.lapButton)
                .foregroundStyle(Theme.onAccent)
                .frame(maxWidth: .infinity, minHeight: 64)
                .background(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).fill(Theme.accent))
                    .platinumRail(cornerRadius: Theme.Radius.card)
        }
        .buttonStyle(.plain)
    }

    private func secondary(_ title: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.accentText)
                .frame(maxWidth: .infinity, minHeight: 44)
        }
        .buttonStyle(.plain)
    }
}

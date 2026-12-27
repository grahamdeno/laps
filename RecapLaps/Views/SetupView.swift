import SwiftUI

/// First run, once: welcome, then three single-decision steps (key, reminders, terms), each skippable.
struct SetupView: View {
    @EnvironmentObject private var store: MeetingStore
    let finish: () -> Void
    @State private var step = 0
    @State private var roomy = true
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
        .padding(.horizontal, step == 0 && wide ? 44 : 18).padding(.vertical, step == 0 && !wide ? 12 : 24)
        .padding(.top, step == 0 ? 0 : 8)
        .frame(maxWidth: step == 0 ? 1300 : 560, maxHeight: .infinity, alignment: .topLeading)
        .frame(maxWidth: .infinity)
        .screenBackground()
        .environment(\.colorScheme, .dark)
        .interactiveDismissDisabled()
    }

    // MARK: Steps

    /// A sample meeting before anything is asked for (0.31, approved 2026-12-27): the meeting screen itself, with a real-looking brief drawn by the same
    /// `BriefView`, so what a new person sees is what they get.
    private var welcome: some View {
        HStack(alignment: .top, spacing: 34) {
            if wide, roomy {
                VStack(alignment: .leading, spacing: 12) {
                    PicLabel("SO FAR")
                    PicRow("Copy test failed", "9:09"); PicRow("Legal is waiting", "9:05"); PicRow("Downtime is fine", "9:02")
                }
                .frame(width: 230).accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: wide ? 15 : 13) {
                Text("A sample meeting").font(Theme.Pic.subStrong).foregroundStyle(Theme.ink).padding(.horizontal, 14).padding(.vertical, 6).overlay(Capsule().strokeBorder(Theme.outline, lineWidth: 1.5))
                PicWave().frame(height: wide ? 60 : 54)
                ScrollView { BriefView(data: Self.sample, wide: wide).fixedSize(horizontal: false, vertical: true) }.scrollBounceBehavior(.basedOnSize)
                Button { step = 1 } label: { Text("Record your own").font(Theme.Pic.buttonWide).frame(maxWidth: .infinity) }.buttonStyle(PrimaryButtonStyle())
            }
            .frame(maxWidth: 640)
            if wide {
                VStack(alignment: .leading, spacing: 12) {
                    PicLabel("STILL OPEN")
                    PicRow(title: "Who approves it?", detail: "Marcus can answer") { PicBox() } end: { EmptyView() }
                    PicLabel("YOUR NOTES")
                    Text("Ravi prefers nights").font(Theme.Pic.plain).foregroundStyle(Theme.ink).padding(14).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(Theme.surface))
                }
                .frame(width: roomy ? 250 : 280).accessibilityHidden(true)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onGeometryChange(for: Bool.self) { $0.size.width >= 1012 } action: { roomy = $0 }
    }

    private static let sample = BriefData(
        what: "A cutover is the night everyone moves from the old database to the new one. First they copy all the data and check that every record arrived. If that copy test fails, moving would lose records, so the date waits for a clean copy.",
        stands: "The copy test failed last night. They want January 16 instead of January 9.",
        value: ["Does January 16 work for security?", "What has to be true before we try the copy again?"],
        terms: [.init(term: "Rollback", meaning: "going back to the old database if the night goes wrong."), .init(term: "Downtime", meaning: "how long nobody can log in.")],
        askedOfYou: nil, headline: "Copy test failed", facts: [], why: "", worthAsking: nil)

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

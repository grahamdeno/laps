import SwiftUI

/// First run, once (0.31, product owner 2026-12-27): a sample meeting, then recording at once. The key is asked for at the first Brief me (`KeySheet`),
/// reminders and the team's words on Today after the first meeting (`Starters`).
struct SetupView: View {
    let record: () -> Void
    let look: () -> Void
    @State private var roomy = true
    /// How much of the sample has played (0.33): each thing said, then the brief.
    @State private var played = 0
    @Environment(\.accessibilityReduceMotion) private var still
    private static let heard = [("Ravi", "The copy test failed last night, so I don\u{2019}t trust January 9."), ("Marcus", "Security needs a week\u{2019}s notice for any new date."), ("Ravi", "Then let\u{2019}s say January 16, if the next copy is clean.")]
    private var done: Bool { played > Self.heard.count }
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    private var wide: Bool { sizeClass == .regular }
    #else
    private let wide = true
    #endif

    var body: some View {
        welcome
            .padding(.horizontal, wide ? 44 : 18).padding(.vertical, wide ? 24 : 12)
            .frame(maxWidth: 1300, maxHeight: .infinity, alignment: .topLeading)
            .frame(maxWidth: .infinity)
            .screenBackground()
            .environment(\.colorScheme, .dark)
            .interactiveDismissDisabled()
    }

    /// A sample meeting before anything is asked for (0.31, approved 2026-12-27): the meeting screen itself, with a real-looking brief drawn by the same
    /// `BriefView`, so what a new person sees is what they get.
    private var welcome: some View {
        HStack(alignment: .top, spacing: 34) {
            if wide, roomy, done {
                VStack(alignment: .leading, spacing: 12) {
                    PicLabel("SO FAR")
                    PicRow("Copy test failed", "9:09"); PicRow("Legal is waiting", "9:05"); PicRow("Downtime is fine", "9:02")
                }
                .frame(width: 230).accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: wide ? 15 : 13) {
                Text("A sample meeting").font(Theme.Pic.subStrong).foregroundStyle(Theme.ink).padding(.horizontal, 14).padding(.vertical, 6).overlay(Capsule().strokeBorder(Theme.outline, lineWidth: 1.5))
                PicWave().frame(height: wide ? 60 : 54)
                ScrollView {
                    if done { BriefView(data: Self.sample, wide: wide).fixedSize(horizontal: false, vertical: true).transition(.opacity) } else {
                        VStack(alignment: .leading, spacing: 14) {
                            PicLabel("LISTENING")
                            ForEach(Array(Self.heard.prefix(played).enumerated()), id: \.offset) { _, l in
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(l.0).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
                                    Text(l.1).font(Theme.Pic.say).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
                                }
                                .accessibilityElement(children: .combine).transition(.opacity)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
                .contentShape(Rectangle()).onTapGesture { withAnimation { played = Self.heard.count + 1 } }
                .task { await play() }
                VStack(spacing: 2) {
                    Button(action: record) { Text("Record your own").font(Theme.Pic.buttonWide).frame(maxWidth: .infinity) }.buttonStyle(PrimaryButtonStyle()).accessibilityHint("Starts listening at once")
                    // Nobody has to record to get in.
                    Button("Look around first", action: look).buttonStyle(.plain).font(Theme.Pic.subStrong).foregroundStyle(Theme.inkSecondary).frame(minHeight: 44)
                }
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

    /// Three things said, then what Jonas makes of them. A tap skips ahead; with Reduce Motion or VoiceOver the brief is there at once.
    private func play() async {
        guard !still, !Platform.voiceOverOn, !Demo.isOn else { played = Self.heard.count + 1; return }
        while !done {
            try? await Task.sleep(nanoseconds: played == 0 ? 700_000_000 : 2_300_000_000)
            guard !Task.isCancelled else { return }
            if !done { withAnimation(.easeOut(duration: 0.4)) { played += 1 } }
        }
    }

    private static let sample = BriefData(
        what: "A cutover is the night everyone moves from the old database to the new one. First they copy all the data and check that every record arrived. If that copy test fails, moving would lose records, so the date waits for a clean copy.",
        stands: "The copy test failed last night. They want January 16 instead of January 9.",
        value: ["Does January 16 work for security?", "What has to be true before we try the copy again?"],
        terms: [.init(term: "Rollback", meaning: "going back to the old database if the night goes wrong."), .init(term: "Downtime", meaning: "how long nobody can log in.")],
        askedOfYou: nil, headline: "Copy test failed", facts: [], why: "", worthAsking: nil)
}

/// The AI key, asked for when it's first needed: at Brief me or Ask, while the meeting keeps recording (0.31).
struct KeySheet: View {
    /// What the user had tapped: "brief me" or "ask".
    let then: String
    let added: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var typed = ""
    @State private var how = false
    @State private var problem: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                BigTitle("Add your AI key")
                Text("It writes your briefs. The meeting is still recording.").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
                SecureField("Paste your key", text: $typed).noAutoCaps().autocorrectionDisabled().textFieldStyle(.plain).font(Theme.Pic.plain).padding(.horizontal, 16).frame(minHeight: 54)
                    .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).strokeBorder(Theme.outline, lineWidth: 1.5))
                    .accessibilityLabel("AI key")
                if let problem { Text(problem).font(Theme.Pic.sub).foregroundStyle(Theme.warning) }
                Button(action: save) { Text("Add it and \(then)").font(Theme.Pic.buttonWide).frame(maxWidth: .infinity) }
                    .buttonStyle(PrimaryButtonStyle()).disabled(typed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                HStack {
                    Button("Get a key") { withAnimation { how.toggle() } }.frame(minHeight: 44)
                    Spacer()
                    Button("Not now") { dismiss() }.frame(minHeight: 44)
                }
                .buttonStyle(.plain).font(Theme.Pic.subStrong).foregroundStyle(Theme.inkSecondary)
                if how { Text("Sign up at console.anthropic.com, make a key, and paste it here.").font(Theme.Pic.sub).foregroundStyle(Theme.ink).textSelection(.enabled) }
                // Said before anything is sent, as Apple asks.
                Text("Briefs and answers send the meeting\u{2019}s words to the AI (Claude, made by Anthropic) with your key. The key stays in your Keychain.").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
            }
            .padding(.horizontal, 20).padding(.top, 26).padding(.bottom, 22)
        }
        .screenBackground()
        .environment(\.colorScheme, .dark)
        .presentationDetents([.medium, .large]).presentationDragIndicator(.visible)
    }

    private func save() {
        guard Keychain.saveAPIKey(typed.trimmingCharacters(in: .whitespacesAndNewlines)) else { problem = "That key couldn\u{2019}t be saved. Try pasting it again."; return }
        typed = ""
        dismiss()
        added()
    }
}

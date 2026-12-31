import SwiftUI

// Asking Jonas (0.27, approved 2026-12-26): the question goes to the top, what's being looked at shows under it, the answer appears as it's
// written, and nothing jumps when it's finished. Used by every conversation: Ask, the panel beside a page, and an action's chat.

/// How one answer is coming along. Kept by question while it's under way, so a conversation put down and picked up again still shows it.
@MainActor
final class AskProgress: ObservableObject {
    static private(set) var going: [UUID: AskProgress] = [:]

    @Published private(set) var done: [String] = []
    @Published private(set) var now: String
    @Published private(set) var text = ""
    private var raw = ""
    private var shownAt = Date.distantPast
    private var task: Task<Void, Never>?
    private let id: UUID

    init(_ id: UUID, now: String = "Working out what to look at") {
        self.id = id
        self.now = now
        Self.going[id] = self
    }

    /// Still the one being worked on: not stopped, and not asked again.
    var isGoing: Bool { Self.going[id] === self }

    func work(_ t: Task<Void, Never>) { task = t }

    func finish() { if isGoing { Self.going[id] = nil } }

    func stop() {
        finish()
        task?.cancel()
    }

    func hear(_ more: String) {
        raw += more
        // Many times a second is more than anyone can read, and each one draws the screen again.
        guard Date().timeIntervalSince(shownAt) > 0.15 else { return }
        shownAt = Date()
        if now != "Writing the draft", LiveAnswer.isDrafting(raw) { now = "Writing the draft" }
        let t = LiveAnswer.shown(raw)
        guard t != text, !text.isEmpty || LiveAnswer.isEnough(t) else { return }
        text = t
    }

    /// A round of lookups is over: what was said before it wasn't the answer.
    func looked(_ steps: [String]) {
        raw = ""
        text = ""
        for s in steps where !done.contains(s) { done.append(s) }
        now = "Reading what it found"
    }
}

/// Under the question while the answer is on its way.
struct AskWorking: View {
    @ObservedObject var progress: AskProgress
    /// How tall the wave may be: less in the small sheet on iPhone.
    var wave: CGFloat = 120

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if progress.text.isEmpty {
                JonasWave(mood: .thinking).frame(height: wave)
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(progress.done.suffix(4), id: \.self) { s in
                        Label { Text(s) } icon: { Image(systemName: "checkmark").foregroundStyle(Theme.accentText) }
                            .font(Theme.callout).foregroundStyle(Theme.inkSecondary)
                    }
                    HStack(spacing: 10) {
                        ProgressView().controlSize(.small).tint(Theme.accentText)
                        Text(progress.now + "…").font(Theme.heading()).foregroundStyle(Theme.ink)
                    }
                }
                .accessibilityElement(children: .combine)
            } else {
                LiveAnswerText(progress.text).accessibilityHidden(true)   // read out once it's finished
                HStack(spacing: 10) {
                    ProgressView().controlSize(.small).tint(Theme.accentText)
                    Text(progress.now == "Writing the draft" ? "Writing the draft…" : "Still writing…").font(Theme.callout).foregroundStyle(Theme.inkSecondary)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// What the user asked, in their own bubble.
struct QuestionBubble: View {
    let text: String

    var body: some View {
        let asked = AskQuote.read(text)
        HStack(spacing: 0) {
            Spacer(minLength: 48)
            VStack(alignment: .leading, spacing: 6) {
                if let q = asked.quote {
                    HStack(alignment: .top, spacing: 8) {
                        Capsule().fill(Theme.onAccent.opacity(0.6)).frame(width: 2)
                        Text("\u{201C}\(q.text)\u{201D}").font(Theme.subheadline).foregroundStyle(Theme.onAccent.opacity(0.85)).lineLimit(3)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
                ReadingText(asked.question, .say, color: Theme.onAccent)
            }
                .padding(.horizontal, 18).padding(.vertical, 13)
                .background(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).fill(Theme.accent))
                .platinumRail(cornerRadius: Theme.Radius.card)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("You asked: \(asked.question)" + (asked.quote.map { ", about: \($0.text)" } ?? ""))
        .accessibilityAddTraits(.isHeader)
    }
}

/// An answer, with its lists set out as lists. One text (0.51), so a selection runs across its lines.
struct AnswerText: View {
    private let parts: [ReadingPart]
    init(_ answer: String) { parts = Self.parts(AnswerLines.read(answer)) }

    var body: some View { ReadingDoc(parts).frame(maxWidth: .infinity, alignment: .leading) }

    static func parts(_ lines: [AnswerLines.Line]) -> [ReadingPart] {
        var out: [ReadingPart] = []
        for line in lines {
            switch line {
            case .text(let t): out.append(.init(BriefCard.markdown(t), .howWide, before: 10))
            case .heading(let t): out.append(.init(BriefCard.markdown(t), .heading, before: 14))
            case .item(let mark, let t, let deep): out.append(.init(BriefCard.markdown(t), .howWide, before: 10, mark: mark, indent: deep ? 22 : 0))
            case .quote(let t, let from):
                out.append(.init(AttributedString(t), .quote, before: 14, bar: true))
                if !from.isEmpty { out.append(.init(from, .subheadline, color: Theme.inkSecondary, bar: true)) }
            }
        }
        return out
    }
}

/// An answer while it's being written (0.74). Each finished paragraph stands by itself and isn't drawn again: laying out the whole answer
/// several times a second kept a Mac so busy with a long one that the page couldn't be scrolled until it was done.
struct LiveAnswerText: View {
    private let parts: [ReadingPart]
    init(_ answer: String) { parts = AnswerText.parts(AnswerLines.read(answer)) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(parts.enumerated()), id: \.offset) { n, p in
                Settled(part: p).equatable().padding(.top, n == 0 ? 0 : p.before)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private struct Settled: View, Equatable {
        let part: ReadingPart
        var body: some View { ReadingDoc([part]) }
    }
}

/// Send, or Stop while an answer is coming and nothing new is typed.
struct SendOrStop: View {
    let busy: Bool
    let empty: Bool
    let label: String
    let send: () -> Void
    let stop: () -> Void

    var body: some View {
        if busy, empty {
            Button(action: stop) { face("stop.fill") }
                .buttonStyle(.plain).keyboardShortcut(".", modifiers: .command).accessibilityLabel("Stop")
        } else {
            Button(action: send) { face("arrow.up") }
                .buttonStyle(.plain).keyboardShortcut(.return, modifiers: .command).disabled(empty)
                .accessibilityLabel(busy ? "Ask this next" : label)
        }
    }

    private func face(_ symbol: String) -> some View {
        Image(systemName: symbol).font(Theme.iconLarge).foregroundStyle(Theme.onAccent)
            .frame(width: 48, height: 48).background(Circle().fill(Theme.accent)).platinumRailCircle()
    }
}

/// A question that waits for the answer before it.
struct NextQuestion: Equatable {
    var text: String
    var spoken: Bool

    static func adding(_ text: String, spoken: Bool, to had: NextQuestion?) -> NextQuestion {
        NextQuestion(text: [had?.text, text].compactMap { $0 }.joined(separator: " "), spoken: spoken)
    }
}

struct NextQuestionLine: View {
    let next: NextQuestion
    let drop: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Text("Next: \(next.text)").font(Theme.callout).foregroundStyle(Theme.inkSecondary).lineLimit(2)
            Spacer(minLength: 0)
            Button(action: drop) { Image(systemName: "xmark").font(Theme.caption.weight(.bold)).foregroundStyle(Theme.inkSecondary).frame(width: 44, height: 44).contentShape(Rectangle()) }
                .buttonStyle(.plain).accessibilityLabel("Don't ask this")
        }
        .padding(.leading, 16).padding(.trailing, 8)
        .frame(maxWidth: 760).frame(maxWidth: .infinity)
    }
}

/// The newest question fills the screen from the top, so its answer has room to arrive without anything moving.
struct AskStage: ViewModifier {
    let on: Bool
    let height: CGFloat

    func body(content: Content) -> some View {
        content.frame(maxWidth: .infinity, minHeight: on ? max(0, height - 40) : nil, alignment: .topLeading)
    }
}

/// Over the newest question: the way back up.
struct EarlierButton: View {
    let go: () -> Void
    var body: some View {
        Button(action: go) { Label("Earlier in this conversation", systemImage: "chevron.up").font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.inkSecondary) }
            .buttonStyle(.plain).frame(maxWidth: .infinity, minHeight: 44)
    }
}

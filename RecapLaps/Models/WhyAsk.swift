import Foundation

/// Why a question is worth asking (0.36): what was said that raised it, and what on the project depends on it. Worked out on the device from what's kept; when the
/// records don't show a reason, it says so.
struct WhyAsk: Equatable {
    struct Said: Equatable {
        var meetingID: UUID
        var title: String
        var date: Date
        /// The words around it, when the transcript has them.
        var words: String?
    }
    struct Tie: Equatable, Identifiable {
        var id: UUID
        var words: String
        var detail: String
    }
    /// Written with the question when it was raised.
    var reason: String?
    var said: Said?
    var ties: [Tie] = []

    /// `meetings`: the ones it could have come from.
    static func work(_ q: OpenQuestion, pages: [ProjectStatus], meetings: [Meeting]) -> WhyAsk {
        var out = WhyAsk()
        out.reason = pages.compactMap { $0.gapWhys[MeetingLibrary.key(q.text)] }.first.map(StatusBook.unhandled)
        let list = meetings.sorted { $0.startedAt > $1.startedAt }.prefix(12)
        // A meeting that left the question open says most; else the newest one where the words were said.
        let left = list.filter { m in (m.record?.openQuestions ?? []).contains { GapMatch.similar($0, q.text) } }
        for m in left + list.filter({ m in !left.contains { $0.id == m.id } }) {
            let lines = HeardContext.window(m, heard: q.text, before: 1, after: 1).lines
            let open = left.contains { $0.id == m.id } || (q.unasked && q.meetingID == m.id)
            guard !lines.isEmpty || open else { continue }
            let words = lines.map(\.text).joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
            out.said = Said(meetingID: m.id, title: m.title, date: m.startedAt, words: words.isEmpty ? nil : String(words.prefix(420)))
            break
        }
        for p in pages {
            for i in p.open(.milestone) + p.open(.risk) where i.outOfPlan != true && AskFirst.about(q.text, i.text, p.name) {
                out.ties.append(Tie(id: i.id, words: i.text, detail: (i.kind == .risk ? "A risk on " : "A milestone on ") + p.name))
            }
        }
        out.ties = Array(out.ties.prefix(3))
        return out
    }

    /// What the AI is asked when the user taps Explain it to me.
    static func explain(_ question: String) -> String {
        "Why does this question matter, and what was going on when it came up: \u{201C}\(question)\u{201D} Keep it short: what was said, what depends on the answer, and what I'd do with it."
    }
}

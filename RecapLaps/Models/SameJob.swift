import Foundation

/// The same job heard twice (0.75, drawing 86, approved 2026-12-31): nearly all the same words, no number or ticket that differs, and the same person. Unsure means no.
enum SameJob {
    static func same(_ a: String, _ b: String) -> Bool {
        if MeetingLibrary.key(a) == MeetingLibrary.key(b) { return true }
        let x = GapMatch.words(a), y = GapMatch.words(b)
        guard min(x.count, y.count) >= 4, StoryPrompt.numbers(a) == StoryPrompt.numbers(b) else { return false }
        // "Don't send" isn't "send".
        let no: Set<String> = ["not", "don", "stop", "cancel", "without", "never"]
        guard x.intersection(no) == y.intersection(no) else { return false }
        return Double(x.intersection(y).count) / Double(x.union(y).count) >= 0.75
    }

    /// "Did the vendor list go to Priya?" asks only whether "Send Priya the vendor list" is done. A question that wants more (who, when, why) stays.
    static func asksIfDone(_ question: String, _ job: String) -> Bool {
        guard let w = question.lowercased().split(whereSeparator: { !$0.isLetter }).first, ["did", "has", "have", "is", "was", "were"].contains(String(w)), !question.lowercased().contains(" or ") else { return false }
        let q = GapMatch.words(question).subtracting(["did", "has", "have", "was", "were", "been", "done", "yet", "finished", "sent"]), j = GapMatch.words(job)
        return q.count >= 3 && q.isSubset(of: j) && StoryPrompt.numbers(question) == StoryPrompt.numbers(job)
    }

    static func owner(_ a: ActionItem) -> String { a.mine == true ? "me" : KnowHow.plain(a.owner ?? "") }
    static func isOpen(_ a: ActionItem) -> Bool { !a.done && !a.isDismissed && !a.isMaybe }

    /// Other open copies of one action: whoever has it is the same, and so is the project when both say one.
    static func copies(of a: ActionItem, in meetings: [Meeting]) -> [(meeting: UUID, action: ActionItem)] {
        let who = owner(a)
        guard !who.isEmpty else { return [] }
        return meetings.filter { !$0.isDeleted }.flatMap { m in
            (m.actions ?? []).filter { b in b.id != a.id && isOpen(b) && owner(b) == who && same(a.text, b.text) && (a.project == nil || b.project == nil || a.project == b.project) }.map { (m.id, $0) }
        }
    }
}

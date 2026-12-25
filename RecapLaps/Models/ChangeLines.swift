import Foundation

/// One project's waiting changes, set out so a long list can be cleared without missing what matters (0.9.9): the
/// same point from two meetings is one line, and status, decisions, dates and serious risks come before the rest.
/// Nothing is left out: the smaller ones are folded with their count. Worked out on the device; nothing is stored.
struct ChangeLines: Equatable {
    struct Line: Identifiable, Equatable {
        /// The newest wording.
        var main: ProjectStatus.Proposal
        /// The same point in other meetings' words.
        var also: [ProjectStatus.Proposal] = []
        var id: UUID { main.id }
        var all: [ProjectStatus.Proposal] { [main] + also }
        /// A risk that's still one, so it can be moved to the project it belongs to (0.10).
        var isOpenRisk: Bool { main.kind == .risk && main.action != .close && main.itemID != nil }
    }

    var first: [Line] = []
    var smaller: [Line] = []

    var count: Int { first.count + smaller.count }
    /// Folding fewer than this would cost a tap and save nothing.
    static let foldFrom = 4
    /// Likelihood times impact, each 1 to 3: at least likely with medium impact, or possible with high.
    static let serious = 6

    /// Risks among the folded lines that nobody has scored, so the fold can say so: they may matter.
    var unscored = 0

    /// `keepFolded`: the lines that mattered were just answered, so the rest stay folded rather than moving up under the
    /// same button.
    init(_ changes: [ProjectStatus.Proposal], on page: ProjectStatus?, keepFolded: Bool = false) {
        let lines = Self.merged(changes, on: page)
        let matters = lines.filter { l in l.all.contains { Self.matters($0, on: page) } }
        let rest = lines.filter { l in !l.all.contains { Self.matters($0, on: page) } }
        if !keepFolded, matters.isEmpty || rest.count < Self.foldFrom {
            first = matters + rest
        } else {
            first = matters
            smaller = rest
            unscored = rest.filter { l in
                l.main.kind == .risk && l.main.action != .close
                    && !l.all.contains { p in page?.items.contains { $0.id == p.itemID && $0.likelihood != nil && $0.impact != nil } ?? false }
            }.count
        }
    }

    /// "24 more changes, 5 of them risks without a score".
    var foldWords: String {
        let n = smaller.count
        let more = first.isEmpty ? (n == 1 ? "1 change left" : "\(n) changes left") : (n == 1 ? "1 more change" : "\(n) more changes")
        guard unscored > 0 else { return more }
        if n == 1 { return more + ", a risk without a score" }
        return more + (unscored == 1 ? ", 1 of them a risk without a score" : ", \(unscored) of them risks without a score")
    }

    private static func matters(_ p: ProjectStatus.Proposal, on page: ProjectStatus?) -> Bool {
        if p.action == .status { return true }
        switch p.kind {
        case .decision, .milestone: return true
        case .risk:
            guard let r = page?.items.first(where: { $0.id == p.itemID }) else { return false }
            return (r.likelihood ?? 0) * (r.impact ?? 0) >= serious
        case .ask, nil: return false
        }
    }

    /// New lines of the same kind that say the same thing become one, newest wording first. Only lines still as they
    /// arrived: one changed since isn't the same line any more.
    private static func merged(_ changes: [ProjectStatus.Proposal], on page: ProjectStatus?) -> [Line] {
        let items = Dictionary((page?.items ?? []).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var lines: [Line] = []
        for p in changes {
            func untouched(_ q: ProjectStatus.Proposal) -> Bool {
                guard q.action == .add, let i = q.itemID.flatMap({ items[$0] }) else { return false }
                return !i.closed && !i.confirmed && i.text == q.text && i.jiraKey == nil && i.roamSuggested != false
            }
            if untouched(p), let at = lines.firstIndex(where: { l in
                untouched(l.main) && l.main.kind == p.kind && !l.all.contains { $0.meetingID == p.meetingID }
                    && l.all.allSatisfy { sameThing($0.text, p.text) }
            }) {
                let was = lines[at]
                lines[at] = p.date > was.main.date ? Line(main: p, also: was.all) : Line(main: was.main, also: was.also + [p])
            } else {
                lines.append(Line(main: p))
            }
        }
        return lines
    }

    /// One line's words all appear in the other, in the same order, with nearly nothing added. A swapped word (another
    /// person, team, number, date or outcome) keeps them apart, and so do an added date, number, "not", "until" or "if".
    static func sameThing(_ a: String, _ b: String) -> Bool {
        if MeetingLibrary.key(a) == MeetingLibrary.key(b) { return true }
        // "a" only in lower case: "Team A" isn't "Team B".
        let filler: Set<String> = ["a", "an", "the", "The", "An", "is", "are", "be", "to", "of", "that"]
        func words(_ s: String) -> [String] {
            s.replacingOccurrences(of: "\u{2019}", with: "'").split { !$0.isLetter && !$0.isNumber && $0 != "'" }
                .map(String.init).filter { !filler.contains($0) }.map { $0.lowercased() }
        }
        let x = words(a), y = words(b)
        let few = x.count <= y.count ? x : y, many = x.count <= y.count ? y : x
        guard few.count >= 3, Double(few.count) / Double(many.count) >= 0.7 else { return false }
        var added: [String] = []
        var at = 0
        for w in many {
            if at < few.count, few[at] == w { at += 1 } else { added.append(w) }
        }
        return at == few.count && !added.contains { turns.contains($0) || $0.hasSuffix("n't") || $0.contains(where: \.isNumber) }
    }

    /// Words that change what a line says when only one of the two has them.
    private static let turns: Set<String> = [
        "no", "not", "never", "without", "until", "before", "after", "cannot", "if", "unless", "pending", "only", "except",
        "today", "tomorrow", "yesterday", "tonight", "next", "this", "last", "week", "month", "quarter", "year",
        "monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday", "mon", "tue", "tues", "wed", "thu", "thur", "thurs",
        "fri", "sat", "sun", "january", "february", "march", "april", "may", "june", "july", "august", "september", "october", "november",
        "december", "jan", "feb", "mar", "apr", "jun", "jul", "aug", "sep", "sept", "oct", "nov", "dec",
    ]
}

extension StatusBook {
    /// Looks right on a line heard in two meetings' words: the newest wording stays, with both meetings behind it.
    static func confirm(_ line: ChangeLines.Line, in status: ProjectStatus) -> ProjectStatus {
        var s = confirm(line.main.id, in: status)
        guard let keep = line.main.itemID, !line.also.isEmpty else { return s }
        for p in line.also {
            guard let id = p.itemID, id != keep, let other = s.items.first(where: { $0.id == id }),
                  let k = s.items.firstIndex(where: { $0.id == keep }) else { continue }
            s.items[k].sources += other.sources.filter { !s.items[k].sources.contains($0) }
            s.items[k].sources.sort { $0.date < $1.date }   // the last one is shown as the latest
            s.items[k].heardCount += other.heardCount
            if s.items[k].roam == nil { s.items[k].roam = other.roam }
            if s.items[k].roamOwner == nil { s.items[k].roamOwner = other.roamOwner }
            if s.items[k].likelihood == nil { s.items[k].likelihood = other.likelihood }
            if s.items[k].impact == nil { s.items[k].impact = other.impact }
            if s.items[k].roamSuggested == nil { s.items[k].roamSuggested = other.roamSuggested }
            if s.items[k].outOfPlan == nil { s.items[k].outOfPlan = other.outOfPlan }
            s.proposals.removeAll { $0.itemID == id }
            s.items.removeAll { $0.id == id }
        }
        return s
    }

    /// Not right on such a line: every wording of it goes.
    static func reject(_ line: ChangeLines.Line, in status: ProjectStatus) -> ProjectStatus {
        line.all.reduce(status) { reject($1.id, in: $0) }
    }
}

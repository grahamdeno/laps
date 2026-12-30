import Foundation

// The decision log (0.55, drawing 47, approved 2026-12-29): what a series or a project decided, by kind, with who and why, and what replaced what. A decision's words stay where they were, in its
// meeting's record; what's known about it is kept beside them in the same meeting (`Meeting.decided`), so it syncs, and goes, with the meeting.

enum DecisionKind: String, Codable, CaseIterable, Identifiable {
    case built, tools, security, scope, dates, done, owner, work, small
    /// The user said it isn't a decision.
    case not
    var id: String { rawValue }
    init(from d: Decoder) throws { self = DecisionKind(rawValue: (try? d.singleValueContainer().decode(String.self)) ?? "") ?? .small }

    static let shown: [DecisionKind] = [.built, .tools, .security, .scope, .dates, .done, .owner, .work]
    var title: String {
        switch self {
        case .built: return "How it\u{2019}s built"
        case .tools: return "Tools and licenses"
        case .security: return "Security and approvals"
        case .scope: return "Priority and scope"
        case .dates: return "Dates and releases"
        case .done: return "What counts as done"
        case .owner: return "Who owns it"
        case .work: return "How we work"
        case .small: return "Small calls"
        case .not: return "Not decisions"
        }
    }
    var short: String { switch self { case .built: return "Built"; case .tools: return "Tools"; case .security: return "Security"; case .scope: return "Scope"; case .dates: return "Dates"; case .done: return "Done"; case .owner: return "Owners"; case .work: return "How we work"; default: return title } }
    /// For the AI.
    var meaning: String {
        switch self {
        case .built: return "how the system is designed, set up, connected or deployed"
        case .tools: return "which tool, product, vendor or license is used, kept or dropped"
        case .security: return "security rules, what needs approval, what an approval covers, who has to clear it"
        case .scope: return "what comes first, what waits, what is in or out"
        case .dates: return "a date, a freeze, a release or a deadline that was set or moved"
        case .done: return "what proof, test or level is enough to call something finished"
        case .owner: return "who leads, owns or is the contact for lasting work"
        case .work: return "how the team plans, meets, tracks or communicates, from now on"
        case .small: return "a one-time call that won't matter in a month: a slide, a room, one meeting, one errand"
        case .not: return ""
        }
    }
}

/// What's known about one decision in a meeting's record, found by its words.
struct DecisionNote: Codable, Equatable {
    struct Ref: Codable, Equatable, Hashable { var meeting: UUID; var key: String }
    var key: String
    var kind: DecisionKind?
    var who: String?
    var why: String?
    /// The later one that took its place, or changed part of it.
    var replacedBy: Ref?
    /// What changed, when it still stands for the rest: "test changes need none".
    var changed: String?
    /// A later one that may not fit with it, for the user to say.
    var ask: Ref?
    /// The user chose the kind or said it stands: the AI never changes that.
    var byUser: Bool?
}

extension Meeting {
    func note(of decision: String) -> DecisionNote? { let k = MeetingLibrary.key(decision); return decided?.first { $0.key == k } }
    mutating func note(_ decision: String, _ change: (inout DecisionNote) -> Void) {
        let k = MeetingLibrary.key(decision)
        var list = decided ?? [], n = list.first { $0.key == k } ?? DecisionNote(key: k)
        change(&n)
        if let i = list.firstIndex(where: { $0.key == k }) { list[i] = n } else { list.append(n) }
        decided = list
    }
    /// In the record, and nobody has said what kind it is.
    var unsortedDecisions: [String] { (record?.decisions ?? []).filter { note(of: $0)?.kind == nil } }
}

/// A decision as the log shows it.
struct LoggedDecision: Identifiable, Equatable {
    struct Other: Equatable { var text: String; var who: String; var date: Date }
    var ref: DecisionNote.Ref
    var id: DecisionNote.Ref { ref }
    var text: String
    /// As the record has it.
    var original: String
    var who: String
    var why: String
    var date: Date
    var meeting: String
    var kind: DecisionKind?
    var replacedBy: Other?
    var replaced: [Other] = []
    var changed = ""
    /// The user said it's no longer true.
    var isOver = false
    var ask: DecisionNote.Ref?

    var stands: Bool { replacedBy == nil && !isOver }
}

enum DecisionLog {
    /// "Ravi S. and Dana: the copy runs first" keeps who apart from what.
    static func split(_ text: String) -> (who: String, what: String) {
        guard let r = text.range(of: #"^[A-Z][\p{L}.'\x{2019}-]*(?: [A-Z][\p{L}.'\x{2019}-]*){0,2}(?:(?:,| and|, and) [A-Z][\p{L}.'\x{2019}-]*(?: [A-Z][\p{L}.'\x{2019}-]*){0,2}){0,2}: (?=\S)"#, options: .regularExpression) else { return ("", text) }
        let who = String(text[r]).trimmingCharacters(in: CharacterSet(charactersIn: ": ")), rest = String(text[r.upperBound...])
        // "Slide wording: …" names a thing, not a person: people here have an initial, or are joined by "and".
        guard who.contains(".") || who.contains(" and "), !rest.isEmpty else { return ("", text) }
        return (who, rest.prefix(1).uppercased() + rest.dropFirst())
    }

    /// Newest first, each once. Something true for one day only is left out once the day is over.
    static func entries(_ meetings: [Meeting], now: Date = Date()) -> [LoggedDecision] {
        var seen = Set<String>(), out: [LoggedDecision] = []
        let by = Dictionary(meetings.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        func other(_ r: DecisionNote.Ref) -> LoggedDecision.Other? {
            guard let m = by[r.meeting], let d = (m.record?.decisions ?? []).first(where: { MeetingLibrary.key($0) == r.key }) else { return nil }
            let s = split(OneDay.dated(d, said: m.startedAt, now: now))
            return .init(text: s.what, who: m.note(of: d)?.who ?? s.who, date: m.startedAt)
        }
        for m in meetings.sorted(by: { $0.startedAt > $1.startedAt }) {
            let gone = Set((m.answeredOpen ?? []).map(MeetingLibrary.key))
            for d in m.record?.decisions ?? [] where !OneDay.isOver(d, said: m.startedAt, now: now) && seen.insert(MeetingLibrary.key(d)).inserted {
                let n = m.note(of: d), k = MeetingLibrary.key(d)
                var s = split(OneDay.dated(d, said: m.startedAt, now: now))
                // "Rowan: …" when who decided is Rowan.
                if let w = n?.who, s.who.isEmpty, s.what.hasPrefix(w + ": ") { s.what = String(s.what.dropFirst(w.count + 2)); s.what = s.what.prefix(1).uppercased() + s.what.dropFirst() }
                out.append(.init(ref: .init(meeting: m.id, key: k), text: s.what, original: d, who: n?.who ?? s.who, why: n?.why ?? "", date: m.startedAt, meeting: m.title, kind: n?.kind,
                                 // One whose replacement is gone stands again.
                                 replacedBy: n?.replacedBy.flatMap(other), changed: n?.changed ?? "", isOver: gone.contains(k), ask: n?.ask))
            }
        }
        // Each points back at what it took the place of.
        for i in out.indices { let r = out[i].ref; out[i].replaced = meetings.flatMap { m in (m.decided ?? []).filter { $0.replacedBy == r }.compactMap { other(.init(meeting: m.id, key: $0.key)) } } }
        return out
    }

    /// To paste for a change board or a review: only what stands, by kind.
    static func text(_ list: [LoggedDecision], name: String, kind: DecisionKind? = nil) -> String {
        var out = "\(name) decision log" + (kind.map { ", \($0.title.lowercased())" } ?? "") + "\n"
        for k in kind.map({ [$0] }) ?? DecisionKind.shown {
            let of = list.filter { $0.kind == k && $0.stands }
            guard !of.isEmpty else { continue }
            if kind == nil { out += "\n\(k.title)\n" }
            for d in of { out += "- " + MeetingBrief.ended(d.text) + " " + line(d) + "\n" }
        }
        return out
    }

    /// "Ravi, December 21. The first run failed."
    static func line(_ d: LoggedDecision) -> String {
        [([d.who, day(d.date)].filter { !$0.isEmpty }.joined(separator: ", ")) + (d.why.isEmpty ? "" : "."), d.why.isEmpty ? "" : MeetingBrief.ended(d.why)].filter { !$0.isEmpty }.joined(separator: " ")
    }
    static func day(_ d: Date) -> String { Calendar.current.isDate(d, equalTo: Date(), toGranularity: .year) ? d.formatted(.dateTime.month(.wide).day()) : d.formatted(.dateTime.month(.wide).day().year()) }
}

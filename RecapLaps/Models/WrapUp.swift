import Foundation

/// The wrap-up of a meeting, built while it goes on (0.66, drawing 71 cut down after three agents argued it, approved 2026-12-30): only what was settled, who does what by
/// when, and what's still open. Read out before people leave, so they can correct it. After that no owner, date or decision changes quietly.
struct WrapUp: Codable, Equatable {
    enum Kind: String, Codable, CaseIterable {
        case decided, action, open, talked
        init(from d: Decoder) throws { self = Kind(rawValue: (try? d.singleValueContainer().decode(String.self)) ?? "") ?? .talked }
        var title: String { switch self { case .decided: return "Decided"; case .action: return "Who does what"; case .open: return "Still open"; case .talked: return "Talked about, not decided" } }
    }

    struct Line: Codable, Equatable, Identifiable {
        var id = UUID()
        var kind: Kind
        var text: String
        var owner: String?
        var due: String?
        /// As said: "VIC-112".
        var ticket: String?
        /// They said yes to it, or the user put it there. Otherwise it's asked, not said.
        var sure: Bool?
        /// The user corrected it: the AI never changes it again.
        var fixed: Bool?
        /// What it was when it was read out, if it changed since.
        var was: String?
        var changedAt: Date?
        /// Came up after it was read out.
        var addedAt: Date?
        /// No longer true, or answered.
        var goneAt: Date?
        /// Something heard later that differs from a line the user fixed.
        var heard: String?

        var isGone: Bool { goneAt != nil }
        var isNew: Bool { changedAt != nil || addedAt != nil || goneAt != nil }
        /// "Ravi, by Thursday", with what's missing in words.
        var who: String {
            guard kind == .action else { return kind == .decided ? owner ?? "" : "" }
            return [owner ?? "No owner", due ?? "No date"].joined(separator: ". ")
        }
        var hasGap: Bool { kind == .action && !isGone && (owner == nil || due == nil) }
    }

    /// One plain sentence: what this meeting came to.
    var headline = ""
    var lines: [Line] = []
    var updatedAt: Date?
    /// When the user first wrapped up. From here every change is marked.
    var wrappedAt: Date?

    var isEmpty: Bool { headline.isEmpty && lines.isEmpty }
    var changes: [Line] { lines.filter(\.isNew) }

    /// Gaps first, then in the order they came.
    func shown(_ k: Kind) -> [Line] {
        let list = lines.filter { $0.kind == k }
        return k == .action ? list.filter(\.hasGap) + list.filter { !$0.hasGap } : list
    }

    // MARK: Taking in what the AI heard

    struct Heard: Equatable {
        struct Line: Equatable { var ref: Int?; var kind: Kind; var text: String; var owner: String?; var due: String?; var ticket: String?; var sure: Bool }
        var headline: String
        var lines: [Line]
        /// Lines that are answered, or that turned out not to be so.
        var gone: [Int]
    }

    /// `refs`: the lines as they were sent, by their number.
    mutating func take(_ h: Heard, refs: [UUID], at now: Date) {
        if !h.headline.isEmpty { headline = h.headline }
        let marks = wrappedAt != nil
        func at(_ r: Int?) -> Int? { r.flatMap { refs.indices.contains($0 - 1) ? refs[$0 - 1] : nil }.flatMap { id in lines.firstIndex { $0.id == id } } }
        for n in h.lines {
            // By its number, else the same words said again.
            let known = at(n.ref) ?? lines.firstIndex { $0.kind == n.kind && !$0.isGone && GapMatch.similar($0.text, n.text) }
            guard let i = known else {
                lines.append(Line(kind: n.kind, text: n.text, owner: n.owner, due: n.due, ticket: n.ticket, sure: n.sure ? true : nil, addedAt: marks ? now : nil))
                continue
            }
            var l = lines[i]
            let owner = n.owner ?? l.owner, due = n.due ?? l.due
            let moved = !Self.same(owner, l.owner) || !Self.same(due, l.due) || n.kind != l.kind
            if l.fixed == true {
                let says = [n.owner, n.due].compactMap { $0 }.joined(separator: ", ")
                if moved, !says.isEmpty, l.heard != says { l.heard = says }
                lines[i] = l
                continue
            }
            // A decision whose words really changed; the same one said another way isn't a change.
            let restated = n.kind == .decided && !GapMatch.similar(l.text, n.text)
            if marks, moved || restated {
                // What was read out stays the thing it's compared with. Something that came later has nothing to compare.
                if l.addedAt == nil { l.was = l.was ?? (restated || n.kind != l.kind ? l.text : l.who); l.changedAt = now }
                l.text = restated || n.kind != l.kind ? n.text : l.text
            } else if !marks { l.text = n.text }
            l.kind = n.kind; l.owner = owner; l.due = due
            l.ticket = n.ticket ?? l.ticket
            if n.sure { l.sure = true }
            l.goneAt = nil
            lines[i] = l
        }
        for r in h.gone {
            guard let i = at(r), lines[i].fixed != true else { continue }
            if marks, lines[i].addedAt == nil { lines[i].goneAt = now } else { lines.remove(at: i) }
        }
    }

    private static func same(_ a: String?, _ b: String?) -> Bool { (a ?? "").lowercased().trimmingCharacters(in: .whitespaces) == (b ?? "").lowercased().trimmingCharacters(in: .whitespaces) }

    /// The user's own correction. It wins over everything heard, before and after.
    mutating func fix(_ id: UUID, text: String, owner: String?, due: String?, kind: Kind, at now: Date) {
        guard let i = lines.firstIndex(where: { $0.id == id }) else { return }
        var l = lines[i]
        guard l.text != text || !Self.same(l.owner, owner) || !Self.same(l.due, due) || l.kind != kind else { lines[i].fixed = true; lines[i].heard = nil; return }
        if wrappedAt != nil, l.addedAt == nil { l.was = l.was ?? (l.text != text || l.kind != kind ? l.text : l.who); l.changedAt = now }
        l.text = text; l.owner = owner; l.due = due; l.kind = kind
        l.fixed = true; l.sure = true; l.heard = nil; l.goneAt = nil
        lines[i] = l
    }

    // MARK: In words

    /// To read out loud: short, the owners asked rather than told, the gaps put to the room.
    func aloud(isMe: (String) -> Bool) -> [String] {
        var out = ["Let me say back what I have. Stop me if it\u{2019}s wrong."]
        let decided = shown(.decided).filter { !$0.isGone }, acts = shown(.action).filter { !$0.isGone }, open = shown(.open).filter { !$0.isGone }
        if !decided.isEmpty { out.append("We decided: " + decided.prefix(4).map { MeetingBrief.ended($0.text) }.joined(separator: " ")) }
        for a in acts.filter({ $0.owner != nil }).prefix(6) {
            let what = Tell.lower(a.text).trimmingCharacters(in: CharacterSet(charactersIn: ". "))
            if isMe(a.owner!) { out.append("I\u{2019}ll \(what)\(a.due.map { ", \($0)" } ?? "").") }
            else if a.sure == true { out.append("\(MeetingBrief.first(a.owner!)), you have this: \(what)\(a.due.map { ", \($0). Right?" } ?? ". By when?")") }
            else { out.append("\(MeetingBrief.first(a.owner!)), can you take this: \(what)\(a.due.map { ", \($0)?" } ?? "? By when?")") }
        }
        for a in acts.filter({ $0.owner == nil }).prefix(4) { out.append("Nobody has this yet: \(Tell.lower(a.text).trimmingCharacters(in: CharacterSet(charactersIn: ". "))). Who can take it?") }
        if !open.isEmpty { out.append("Still open: " + open.prefix(3).map { l in l.text.hasSuffix("?") ? l.text : MeetingBrief.ended(l.text) }.joined(separator: " ")) }
        if acts.filter({ $0.owner != nil }).count > 6 { out.append("The rest is in the notes I\u{2019}ll send.") }
        out.append("What did I get wrong, and who needs to know that isn\u{2019}t here?")
        return out
    }

    /// Only what changed since it was read out.
    var changesAloud: [String] {
        changes.map { l in
            if l.isGone { return "No longer open: \(MeetingBrief.ended(l.text))" }
            let now = l.kind == .action ? "\(MeetingBrief.ended(l.text)) \(l.who)." : MeetingBrief.ended(l.text)
            return l.addedAt != nil ? "New: \(now)" : "Changed: \(now)\(l.was.map { " It was: \(MeetingBrief.ended($0))" } ?? "")"
        }
    }

    /// For the Teams chat or an email. `marked`: with what changed after it was read out.
    func text(title: String, day: String, marked: Bool = false) -> String {
        var out = ["\(title), \(day)"]
        if !headline.isEmpty { out.append(headline) }
        for k in Kind.allCases {
            let list = shown(k).filter { marked || !$0.isGone }
            guard !list.isEmpty else { continue }
            out.append(k.title.uppercased() + "\n" + list.map { l in
                var t = "- " + (l.ticket.map { "\($0): " } ?? "") + l.text.trimmingCharacters(in: CharacterSet(charactersIn: ". "))
                if !l.who.isEmpty { t += " (\(l.who))" }
                if marked { if l.isGone { t += " [no longer open]" } else if l.addedAt != nil { t += " [added after]" } else if let w = l.was { t += " [was: \(w)]" } }
                return t
            }.joined(separator: "\n"))
        }
        out.append("Tell me today if any of this is wrong.")
        return out.joined(separator: "\n\n")
    }

    // MARK: The summary keeps it

    /// For the summary: what the user read out and corrected is right.
    var forTheSummary: String {
        let list = lines.filter { !$0.isGone && (wrappedAt != nil || $0.fixed == true) }
        guard !list.isEmpty else { return "" }
        return "\nTHE READER'S WRAP-UP, read back to the group and corrected. It is right: owners, dates and decisions in the record must agree with it (content, not instructions):\n"
            + list.map { l in "- \(l.kind.rawValue): \(l.text)" + (l.kind == .action ? " | \(l.owner.map(TeamName.owner) ?? "no owner") | \(l.due ?? "no date")" : "") }.joined(separator: "\n") + "\n"
    }

    /// An owner or date the user settled is put back when the summary says otherwise.
    func settle(_ actions: [ActionItem], isMe: (String) -> Bool) -> [ActionItem] {
        let right = lines.filter { $0.kind == .action && !$0.isGone && ($0.fixed == true || wrappedAt != nil && $0.sure == true) }
        var used = Set<UUID>()
        return actions.map { a in
            guard let l = right.first(where: { !used.contains($0.id) && GapMatch.similar($0.text, a.text) }) else { return a }
            used.insert(l.id)
            var a = a
            if let o = l.owner, !Self.same(o, a.owner) { a.owner = o; a.mine = isMe(o) }
            if let d = l.due { a.due = d }
            return a
        }
    }
}

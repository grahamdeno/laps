import Foundation

// An action, talked through (0.50, drawing 38 approved 2026-12-29). For each action Jonas keeps one sheet: what's known, what's only assumed, what nobody knows yet and who could say, the dates, what done looks like, and what should
// change in Jira. Talking about it, and what people answer, fill it in. Kept in jobs.json; every change to it can be undone.

struct TalkSheet: Codable, Equatable, Identifiable {
    struct Line: Codable, Equatable, Identifiable {
        var id = UUID()
        var text = ""
        /// Where it comes from: who and when.
        var from = ""
    }
    /// Something assumed or not known.
    struct Open: Codable, Equatable, Identifiable {
        var id = UUID()
        var text = ""
        /// Why it matters, or what's assumed meanwhile.
        var why = ""
        /// Who could say. Empty: nobody in particular.
        var who = ""
        var assumed = false
        /// The meeting it's to be asked in (`MeetingBrief.id`), or when it was sent to them.
        var askIn: String?
        var askedAt: Date?
    }
    struct Day: Codable, Equatable, Identifiable { var id = UUID(); var date = ""; var text = ""; var note = "" }
    struct Said: Codable, Equatable, Identifiable {
        var id = UUID()
        /// The user's words. Empty when Jonas opens.
        var you = ""
        var jonas = ""
        /// The question it ends with, and short answers to tap.
        var ask = ""
        var answers: [String] = []
        /// What went into the sheet because of it.
        var added: [String] = []
        var at = Date()
    }

    /// The action's.
    var id: UUID
    var meetingID: UUID
    var project = ""
    var title = ""
    var known: [Line] = []
    var open: [Open] = []
    var days: [Day] = []
    var doneWhen: [String] = []
    var edits: [JiraFix.Edit] = []
    var talk: [Said] = []
    /// Every meeting it rests on.
    var meetings: [UUID] = []
    var changedAt = Date()

    var assumed: [Open] { self.open.filter(\.assumed) }
    var missing: [Open] { self.open.filter { !$0.assumed } }

    /// "2 things known, 1 to check, 2 missing".
    var words: String {
        var out = [known.count == 1 ? "1 thing known" : "\(known.count) things known"]
        if !assumed.isEmpty { out.append("\(assumed.count) to check") }
        if !missing.isEmpty { out.append("\(missing.count) missing") }
        return out.joined(separator: ", ")
    }

    /// An answer: it's known now, and the question is gone.
    mutating func answer(_ id: UUID, _ text: String, from: String) {
        open.removeAll { $0.id == id }
        guard !known.contains(where: { MeetingLibrary.key($0.text) == MeetingLibrary.key(text) }) else { return }
        known.append(Line(text: text, from: from))
    }

    /// The one line a question is about: the same words, else the only one that reads like it. Two that do: neither, so no answer goes to the wrong one.
    static func one<T>(_ list: [T], like q: String, _ text: (T) -> String) -> T? {
        if let x = list.first(where: { MeetingLibrary.key(text($0)) == MeetingLibrary.key(q) }) { return x }
        let near = list.filter { GapMatch.similar(text($0), q) }
        return near.count == 1 ? near[0] : nil
    }
    func waiting(for q: String) -> Open? { Self.one(self.open, like: q) { $0.text } }

    /// Whether anything on it changed, besides the talk.
    func differs(from b: TalkSheet) -> Bool { known != b.known || self.open != b.open || days != b.days || doneWhen != b.doneWhen || edits != b.edits }

    /// What changed from `old` to `new`, made on this copy, which may have moved on meanwhile.
    func taking(_ new: TalkSheet, from old: TalkSheet) -> TalkSheet { without(old, was: new) }

    /// What a new version says that the one before didn't, in its own words.
    func added(since was: TalkSheet) -> [String] {
        func new(_ a: [String], _ b: [String]) -> [String] {
            let had = Set(b.map { MeetingLibrary.key($0) })
            return a.filter { !had.contains(MeetingLibrary.key($0)) }
        }
        var out: [String] = new(known.map(\.text), was.known.map(\.text))
        for t in new(doneWhen, was.doneWhen) { out.append("Done when: " + t) }
        for t in new(self.open.map(\.text), was.open.map(\.text)) { out.append("To find out: " + t) }
        for d in days where !was.days.contains(where: { $0.date == d.date && MeetingLibrary.key($0.text) == MeetingLibrary.key(d.text) }) {
            let day = JiraBook.day(d.date).map { JiraReview.day($0) } ?? d.date
            out.append("\(d.text), \(day)")
        }
        for e in edits where !was.edits.contains(where: { $0.key == e.key && $0.field == e.field && $0.to == e.to }) {
            let what = NowNew.title(e.act == "link" ? "Issue link" : e.field).lowercased()
            out.append("For Jira: \(what)")
        }
        return out
    }

    /// Takes back what `made` changed from `was`, and nothing that came after it.
    func without(_ made: TalkSheet, was: TalkSheet) -> TalkSheet {
        func back<T: Equatable>(_ now: [T], _ new: [T], _ old: [T], same: (T, T) -> Bool) -> [T] {
            var out = now.compactMap { x -> T? in
                guard let n = new.first(where: { same($0, x) }) else { return x }
                guard let o = old.first(where: { same($0, x) }) else { return nil }
                // Changed again since: that stays.
                return x == n ? o : x
            }
            for o in old where !new.contains(where: { same($0, o) }) && !out.contains(where: { same($0, o) }) { out.append(o) }
            return out
        }
        var s = self
        s.known = back(known, made.known, was.known) { $0.id == $1.id }
        s.open = back(open, made.open, was.open) { $0.id == $1.id }
        s.days = back(days, made.days, was.days) { $0.id == $1.id }.sorted { $0.date < $1.date }
        s.doneWhen = back(doneWhen, made.doneWhen, was.doneWhen) { $0 == $1 }
        s.edits = back(edits, made.edits, was.edits) { $0 == $1 }
        if let l = made.talk.last, !was.talk.contains(where: { $0.id == l.id }), let i = s.talk.firstIndex(where: { $0.id == l.id }) { s.talk[i].added = [] }
        s.changedAt = Date()
        return s
    }

    /// For the AI, and for whoever reads it as text.
    func text(names: (String) -> String = { $0 }) -> String {
        func part(_ t: String, _ l: [String]) -> String { l.isEmpty ? "" : "\(t):\n" + l.map { "- \($0)" }.joined(separator: "\n") + "\n" }
        var s = part("KNOWN", known.map { $0.text + ($0.from.isEmpty ? "" : " (\($0.from))") })
        s += part("ASSUMED, NOT CHECKED", assumed.map { $0.text + ($0.who.isEmpty ? "" : " | \(names($0.who)) could say") })
        s += part("NOT KNOWN", missing.map { $0.text + ($0.who.isEmpty ? "" : " | \(names($0.who)) could say") })
        s += part("DATES", days.map { "\($0.date) \($0.text)" + ($0.note.isEmpty ? "" : " (\($0.note))") })
        s += part("DONE WHEN", doneWhen)
        s += part("FOR JIRA, NOT DONE YET", edits.map { "\($0.key) \($0.field) to \($0.to.replacingOccurrences(of: "\n", with: " / "))" })
        return s
    }

    /// Two devices' sheets for one action: the newer one, with what only the other has been told.
    static func both(_ a: TalkSheet, _ b: TalkSheet, base: TalkSheet? = nil) -> TalkSheet {
        var k = a.changedAt >= b.changedAt ? a : b
        let o = a.changedAt >= b.changedAt ? b : a
        if let base {
            // Both sides' changes since they last agreed.
            var out = k.taking(o, from: base)
            let had = Set(k.talk.map(\.id))
            out.talk = Array((k.talk + o.talk.filter { !had.contains($0.id) }).sorted { $0.at < $1.at }.suffix(40))
            out.meetings = k.meetings + o.meetings.filter { !k.meetings.contains($0) }
            out.changedAt = k.changedAt
            return out
        }
        let had = Set(k.known.map { MeetingLibrary.key($0.text) }), talked = Set(k.talk.map(\.id))
        let extra = o.talk.filter { !talked.contains($0.id) }
        // Only when the other device really talked too: a line the user took out isn't brought back.
        guard !extra.isEmpty else { return k }
        k.known += o.known.filter { !had.contains(MeetingLibrary.key($0.text)) }
        k.talk = (k.talk + extra).sorted { $0.at < $1.at }
        return k
    }
}

// Read field by field, so an odd one never loses the rest.
private extension KeyedDecodingContainer {
    func get<T: Decodable>(_ k: Key, _ or: T) -> T { (try? decodeIfPresent(T.self, forKey: k)) ?? or }
    func maybe<T: Decodable>(_ k: Key) -> T? { (try? decodeIfPresent(T.self, forKey: k)) ?? nil }
    func list<T: Decodable>(_ k: Key) -> [T] { ((try? decodeIfPresent([Lossy<T>].self, forKey: k)) ?? []).compactMap(\.value) }
}
extension TalkSheet.Line {
    init(from d: Decoder) throws { let c = try d.container(keyedBy: CodingKeys.self); self.init(id: c.get(.id, UUID()), text: c.get(.text, ""), from: c.get(.from, "")) }
}
extension TalkSheet.Open {
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        self.init(id: c.get(.id, UUID()), text: c.get(.text, ""), why: c.get(.why, ""), who: c.get(.who, ""), assumed: c.get(.assumed, false), askIn: c.maybe(.askIn), askedAt: c.maybe(.askedAt))
    }
}
extension TalkSheet.Day {
    init(from d: Decoder) throws { let c = try d.container(keyedBy: CodingKeys.self); self.init(id: c.get(.id, UUID()), date: c.get(.date, ""), text: c.get(.text, ""), note: c.get(.note, "")) }
}
extension TalkSheet.Said {
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        self.init(id: c.get(.id, UUID()), you: c.get(.you, ""), jonas: c.get(.jonas, ""), ask: c.get(.ask, ""), answers: c.get(.answers, []), added: c.get(.added, []), at: c.get(.at, Date()))
    }
}
extension TalkSheet {
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        self.init(id: try c.decode(UUID.self, forKey: .id), meetingID: try c.decode(UUID.self, forKey: .meetingID), project: c.get(.project, ""), title: c.get(.title, ""), known: c.list(.known), open: c.list(.open), days: c.list(.days),
                  doneWhen: c.get(.doneWhen, []), edits: c.list(.edits), talk: c.list(.talk), meetings: c.get(.meetings, []), changedAt: c.get(.changedAt, .distantPast))
    }
}

import Foundation

// One thread per thing (0.70, drawings 76, 77 and 78, approved 2026-12-30 with what they save). An action, a line on a project's page, a question and a Jira ticket about the same work belong together.
// This file says which, how they're linked, how each date is known, and what the user still owes Jira. It's a file of its own (threads.json) that points at the others: nothing in them changes,
// so an earlier version of the app reads everything it always did. Pure, so it can be tested.

/// One thing a thread can hold, by where it's kept.
struct ThingRef: Codable, Hashable {
    /// Kept as words: a kind a later version adds is carried along, never dropped.
    var kind: String
    var id: String

    static func action(_ id: UUID) -> ThingRef { ThingRef(kind: "action", id: id.uuidString) }
    /// A milestone, risk, decision, ask or next step on a project's page.
    static func line(_ id: UUID) -> ThingRef { ThingRef(kind: "line", id: id.uuidString) }
    static func question(_ text: String, project: String) -> ThingRef { ThingRef(kind: "question", id: ProjectStatus.key(project) + "|" + text.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)) }
    /// A ticket, or one only proposed so far ("NEW-3").
    static func jira(_ key: String) -> ThingRef { ThingRef(kind: "jira", id: key.uppercased()) }

    var isJira: Bool { kind == "jira" }
    var name: String { kind + ":" + id }
}

/// Where something was heard. Nil parts: nobody said, and the app says so.
struct SaidBy: Codable, Equatable {
    var words: String?
    var who: String?
    var meetingID: UUID?
    var meetingTitle: String?
    var at: Date
}

struct WorkThread: Codable, Equatable, Identifiable {
    var id = UUID()
    var things: [ThingRef]
    var updatedAt: Date
}

/// How two things hang together. Read both ways: "blocks" from one side is "waits on" from the other.
struct ThingLink: Codable, Equatable, Identifiable {
    enum Kind: String, Codable, CaseIterable {
        case blocks, parent, relates, answers
        func words(from: Bool) -> String {
            switch self {
            case .blocks: return from ? "Blocks" : "Waits on"
            case .parent: return from ? "Parent of" : "Part of"
            case .relates: return "Relates to"
            case .answers: return from ? "Answers" : "Answered by"
            }
        }
        /// Jira's many names for a link, as one of the four. `forward`: the ticket that has the link is the `from` side. Nil: only for scheduling, so it's left out.
        static func jira(_ relation: String) -> (kind: Kind, forward: Bool)? {
            let r = relation.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
            switch r {
            case "blocks", "constrains", "enables", "precedes", "has to be done before", "is depended on by", "is a dependency for": return (.blocks, true)
            case "is blocked by", "depends on", "is constrained by", "is enabled by", "follows", "has to be done after", "is preceded by": return (.blocks, false)
            case "is parent of", "parent of", "split to", "is split to": return (.parent, true)
            case "is child of", "child of", "split from", "is split from": return (.parent, false)
            default:
                if r.contains("started together") || r.contains("finished together") || r.contains("earliest") { return nil }
                return (.relates, true)
            }
        }
    }
    enum State: String, Codable { case suggested, confirmed, refused }

    var id = UUID()
    var from: ThingRef
    var to: ThingRef
    var kind: Kind
    var state: State
    /// Only for `blocks`: the work can start but not finish.
    var onlyFinish: Bool?
    var said: SaidBy?
    /// Came in with Jira's own links, which count as confirmed.
    var fromJira: Bool?
    var updatedAt: Date

    /// Two that relate have no direction.
    var key: String { kind == .relates ? kind.rawValue + "|" + [from.name, to.name].sorted().joined(separator: "|") : kind.rawValue + "|" + from.name + "|" + to.name }
}

/// How a date is known.
struct KnownDate: Codable, Equatable, Identifiable {
    enum How: String, Codable {
        /// Somebody gave the day.
        case said
        /// Worked out from words like "next week".
        case workedOut
        case setByUser
        case jira
    }
    struct Was: Codable, Equatable { var day: Date?; var how: How; var said: SaidBy?; var until: Date }

    var thing: ThingRef
    var day: Date?
    var how: How
    var said: SaidBy?
    /// The ticket it follows on every import.
    var follows: String?
    /// The ticket's date was taken away in Jira, and the user hasn't said whether this one still holds.
    var goneFromJira: Date?
    var before: [Was] = []
    var updatedAt: Date
    var id: String { thing.name }

    /// Only a real date can be late. A worked-out one is asked about.
    func isLate(_ now: Date, calendar: Calendar = .current) -> Bool { how != .workedOut && goneFromJira == nil && day.map { calendar.startOfDay(for: $0) < calendar.startOfDay(for: now) } == true }

    var words: String {
        switch how {
        case .said: return said?.who.map { "\($0) said it" } ?? "Said in a meeting"
        case .workedOut: return said?.words.map { "Worked out from \u{201C}\($0)\u{201D}" } ?? "Worked out"
        case .setByUser: return "Set by you"
        case .jira: return "From Jira"
        }
    }
}

/// Something the user owes Jira: a field to change, and whether an import has shown it.
struct JiraOwed: Codable, Equatable, Identifiable {
    enum State: String, Codable { case owed, landed, dropped }
    var id = UUID()
    var ticket: String
    var field: String
    var was: String
    var now: String
    var why: String
    /// The action it was asked for in, so the action comes back when the change never showed up.
    var action: ThingRef?
    var askedAt: Date
    /// The last import that was looked at for it.
    var checkedAt: Date?
    /// The user said it's done although the import doesn't show it: looked at once more, then left alone.
    var userSaysDone: Date?
    var state: State = .owed
    var updatedAt: Date
}

struct ThreadBook: Codable, Equatable {
    var threads: [WorkThread] = []
    var links: [ThingLink] = []
    var dates: [KnownDate] = []
    var owed: [JiraOwed] = []
    /// Pairs the user said aren't the same.
    var apart: [[String]] = []
    /// The short code on each ticket ("J-0142"): ticket to code.
    var codes: [String: String] = [:]
    var updatedAt: Date = .distantPast

    var isEmpty: Bool { threads.isEmpty && links.isEmpty && dates.isEmpty && owed.isEmpty && apart.isEmpty && codes.isEmpty }
    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func list<T: Decodable>(_ k: CodingKeys, _: T.Type) -> [T] { ((try? c.decodeIfPresent([Lossy<T>].self, forKey: k)) ?? []).compactMap(\.value) }
        threads = list(.threads, WorkThread.self)
        links = list(.links, ThingLink.self)
        dates = list(.dates, KnownDate.self)
        owed = list(.owed, JiraOwed.self)
        apart = (try? c.decodeIfPresent([[String]].self, forKey: .apart)) ?? []
        codes = (try? c.decodeIfPresent([String: String].self, forKey: .codes)) ?? [:]
        updatedAt = (try? c.decodeIfPresent(Date.self, forKey: .updatedAt)) ?? .distantPast
    }

    // MARK: Which things belong together

    func thread(of r: ThingRef) -> WorkThread? { threads.first { $0.things.contains(r) } }
    func together(with r: ThingRef) -> [ThingRef] { (thread(of: r)?.things ?? []).filter { $0 != r } }
    private static func pair(_ a: ThingRef, _ b: ThingRef) -> [String] { [a.name, b.name].sorted() }
    func saidApart(_ a: ThingRef, _ b: ThingRef) -> Bool { apart.contains(Self.pair(a, b)) }

    /// Puts two things on one thread, with everything already on either. A yes from the user takes back an earlier "not the same".
    mutating func join(_ a: ThingRef, _ b: ThingRef, at now: Date) {
        guard a != b else { return }
        apart.removeAll { $0 == Self.pair(a, b) }
        let i = threads.firstIndex { $0.things.contains(a) }, j = threads.firstIndex { $0.things.contains(b) }
        switch (i, j) {
        case (nil, nil): threads.append(WorkThread(things: [a, b], updatedAt: now))
        case (let i?, nil): threads[i].things.append(b); threads[i].updatedAt = now
        case (nil, let j?): threads[j].things.append(a); threads[j].updatedAt = now
        case (let i?, let j?):
            guard i != j else { return }
            threads[i].things += threads[j].things.filter { !threads[i].things.contains($0) }
            threads[i].updatedAt = now
            threads.remove(at: j)
        }
        updatedAt = now
    }

    /// The user said these two aren't the same work.
    mutating func setApart(_ a: ThingRef, _ b: ThingRef, at now: Date) {
        guard a != b, !saidApart(a, b) else { return }
        apart.append(Self.pair(a, b))
        updatedAt = now
    }

    /// Takes one thing off its thread and remembers it isn't the same as the rest.
    mutating func takeOff(_ r: ThingRef, at now: Date) {
        guard let i = threads.firstIndex(where: { $0.things.contains(r) }) else { return }
        for o in threads[i].things where o != r && !saidApart(r, o) { apart.append(Self.pair(r, o)) }
        threads[i].things.removeAll { $0 == r }
        threads[i].updatedAt = now
        if threads[i].things.count < 2 { threads.remove(at: i) }
        updatedAt = now
    }

    // MARK: Links

    func links(of r: ThingRef) -> [ThingLink] { links.filter { $0.state != .refused && ($0.from == r || $0.to == r) } }

    /// Adds a link, or makes a known one firmer. One the user refused doesn't come back by itself.
    mutating func link(_ from: ThingRef, _ to: ThingRef, _ kind: ThingLink.Kind, state: ThingLink.State, onlyFinish: Bool? = nil, said: SaidBy? = nil, fromJira: Bool? = nil, byUser: Bool = false, at now: Date) {
        guard from != to else { return }
        let new = ThingLink(from: from, to: to, kind: kind, state: state, onlyFinish: onlyFinish, said: said, fromJira: fromJira, updatedAt: now)
        guard let i = links.firstIndex(where: { $0.key == new.key }) else { links.append(new); updatedAt = now; return }
        var l = links[i]
        if l.state == .refused, !byUser, fromJira != true { return }
        if state == .confirmed || byUser { l.state = state }
        if let onlyFinish { l.onlyFinish = onlyFinish }
        if l.said == nil { l.said = said }
        if fromJira == true { l.fromJira = true }
        guard l != links[i] else { return }
        l.updatedAt = now
        links[i] = l
        updatedAt = now
    }

    mutating func answer(_ id: UUID, _ state: ThingLink.State, at now: Date) {
        guard let i = links.firstIndex(where: { $0.id == id }) else { return }
        links[i].state = state
        links[i].updatedAt = now
        updatedAt = now
    }

    /// Everything on the same thread counts as one thing when asking what waits on what.
    private func same(_ r: ThingRef) -> Set<ThingRef> { Set(thread(of: r)?.things ?? [r]).union([r]) }

    /// What this waits on, straight away. Only links somebody confirmed.
    func waitsOn(_ r: ThingRef) -> [ThingRef] {
        let me = same(r)
        return links.filter { $0.kind == .blocks && $0.state == .confirmed && me.contains($0.to) && !me.contains($0.from) }.map(\.from)
    }
    /// What waits on this, straight away.
    func waiting(for r: ThingRef) -> [ThingRef] {
        let me = same(r)
        return links.filter { $0.kind == .blocks && $0.state == .confirmed && me.contains($0.from) && !me.contains($0.to) }.map(\.to)
    }
    /// Everything that waits on this, however far along, nearest first. A loop is walked once.
    func allWaiting(for r: ThingRef) -> [ThingRef] {
        var out: [ThingRef] = [], seen = same(r), next = waiting(for: r)
        while !next.isEmpty {
            let n = next.removeFirst()
            guard !seen.contains(n) else { continue }
            seen.formUnion(same(n))
            out.append(n)
            next += waiting(for: n)
        }
        return out
    }
    /// Two things that each wait on the other, for a question. Never followed.
    func isLoop(_ r: ThingRef) -> Bool {
        let me = same(r)
        var seen: Set<ThingRef> = [], next = waiting(for: r)
        while let n = next.popLast() {
            if me.contains(n) { return true }
            guard seen.insert(n).inserted else { continue }
            next += waiting(for: n)
        }
        return false
    }

    // MARK: Dates

    func date(of r: ThingRef) -> KnownDate? { dates.first { $0.thing == r } }

    /// A new date, keeping the one it replaces. One the user set is never replaced by anything but the user.
    @discardableResult
    mutating func setDate(_ r: ThingRef, _ day: Date?, how: KnownDate.How, said: SaidBy? = nil, follows: String? = nil, at now: Date) -> Bool {
        guard let i = dates.firstIndex(where: { $0.thing == r }) else {
            dates.append(KnownDate(thing: r, day: day, how: how, said: said, follows: follows, updatedAt: now))
            updatedAt = now
            return true
        }
        var d = dates[i]
        if d.how == .setByUser, how != .setByUser { return false }
        guard d.day != day || d.how != how || d.follows != follows || d.goneFromJira != nil else { return true }
        if d.day != day || d.how != how { d.before = Array((d.before + [.init(day: d.day, how: d.how, said: d.said, until: now)]).suffix(30)) }
        d.day = day
        d.how = how
        d.said = said
        d.follows = follows
        d.goneFromJira = nil
        d.updatedAt = now
        dates[i] = d
        updatedAt = now
        return true
    }

    // MARK: The lowest ticket, and its code

    /// A thing links to the lowest ticket that covers it; the levels above are read from Jira. Takes out any ticket that's above another in the list.
    static func lowest(_ keys: [String], parents: [String: String]) -> [String] {
        var above: Set<String> = []
        for k in keys {
            var at = parents[k], steps = 0
            while let p = at, steps < 12 { above.insert(p); at = parents[p]; steps += 1 }
        }
        var seen: Set<String> = []
        return keys.filter { !above.contains($0) && seen.insert($0).inserted }
    }

    /// The code for a ticket, made the first time it's asked for. A proposal keeps its code when it gets its real key.
    mutating func code(for ticket: String, at now: Date) -> String {
        let k = ticket.uppercased()
        if let c = codes[k] { return c }
        let top = codes.values.compactMap { Int($0.dropFirst(2)) }.max() ?? 0
        let c = "J-" + String(format: "%04d", top + 1)
        codes[k] = c
        updatedAt = now
        return c
    }

    /// A proposal turned up in an import under its real key: everything that pointed at it moves along.
    mutating func landed(_ proposal: String, as key: String, at now: Date) {
        let a = ThingRef.jira(proposal), b = ThingRef.jira(key)
        guard a != b else { return }
        func moved(_ r: ThingRef) -> ThingRef { r == a ? b : r }
        for i in threads.indices where threads[i].things.contains(a) {
            var seen: Set<ThingRef> = []
            threads[i].things = threads[i].things.map(moved).filter { seen.insert($0).inserted }
            threads[i].updatedAt = now
        }
        for i in links.indices where links[i].from == a || links[i].to == a { links[i].from = moved(links[i].from); links[i].to = moved(links[i].to); links[i].updatedAt = now }
        for i in dates.indices {
            if dates[i].thing == a { dates[i].thing = b; dates[i].updatedAt = now }
            if dates[i].follows?.uppercased() == a.id { dates[i].follows = b.id; dates[i].updatedAt = now }
        }
        for i in owed.indices where owed[i].ticket.uppercased() == a.id { owed[i].ticket = b.id; owed[i].updatedAt = now }
        apart = apart.map { $0.map { $0 == a.name ? b.name : $0 }.sorted() }
        if let c = codes.removeValue(forKey: a.id), codes[b.id] == nil { codes[b.id] = c }
        self = tidied(at: now)
        updatedAt = now
    }

    // MARK: Two devices

    /// Each thread, link, date and change on its own, so nothing done on either device is lost.
    static func merge(mine: ThreadBook, theirs: ThreadBook, base: ThreadBook?) -> ThreadBook {
        let mineFirst = mine.updatedAt >= theirs.updatedAt
        var out = ThreadBook()
        out.threads = SyncMerge.list(mine.threads, theirs.threads, base?.threads, preferMine: mineFirst, key: { $0.id }, both: { m, t, b in
            var x = m.updatedAt >= t.updatedAt ? m : t
            x.things = SyncMerge.list(m.things, t.things, b?.things, preferMine: mineFirst, key: { $0 }, both: { r, _, _ in r })
            return x
        })
        out.links = SyncMerge.list(mine.links, theirs.links, base?.links, preferMine: mineFirst, key: { $0.key }, both: { m, t, _ in m.updatedAt >= t.updatedAt ? m : t })
        out.dates = SyncMerge.list(mine.dates, theirs.dates, base?.dates, preferMine: mineFirst, key: { $0.id }, both: { m, t, _ in
            // The user's own date wins over one an import brought on the other device.
            if (m.how == .setByUser) != (t.how == .setByUser) { return m.how == .setByUser ? m : t }
            return m.updatedAt >= t.updatedAt ? m : t
        })
        out.owed = SyncMerge.list(mine.owed, theirs.owed, base?.owed, preferMine: mineFirst, key: { $0.id }, both: { m, t, _ in m.updatedAt >= t.updatedAt ? m : t })
        out.apart = SyncMerge.list(mine.apart, theirs.apart, base?.apart, preferMine: mineFirst, key: { $0 }, both: { m, _, _ in m })
        // The same number given to two tickets on two devices: the later copy's gets a new one.
        let first = mineFirst ? theirs : mine, second = mineFirst ? mine : theirs
        out.codes = first.codes
        for (k, c) in second.codes.sorted(by: { $0.key < $1.key }) where out.codes[k] == nil {
            if out.codes.values.contains(c) {
                let top = (Array(out.codes.values) + Array(second.codes.values)).compactMap { Int($0.dropFirst(2)) }.max() ?? 0
                out.codes[k] = "J-" + String(format: "%04d", top + 1)
            } else { out.codes[k] = c }
        }
        out.updatedAt = max(mine.updatedAt, theirs.updatedAt)
        return out.tidied(at: out.updatedAt)
    }

    /// Undoes one change: whatever it touched goes back, unless something later touched it again.
    func takingOut(from before: ThreadBook, to after: ThreadBook) -> ThreadBook {
        func back<E: Equatable, K: Hashable>(_ now: [E], _ was: [E], _ then: [E], _ key: (E) -> K) -> [E] {
            let w = Dictionary(was.map { (key($0), $0) }, uniquingKeysWith: { a, _ in a }), t = Dictionary(then.map { (key($0), $0) }, uniquingKeysWith: { a, _ in a })
            let here = Set(now.map(key))
            var out = now.compactMap { e -> E? in
                let k = key(e)
                guard t[k] == e, w[k] != e else { return e }
                return w[k]
            }
            out += was.filter { t[key($0)] == nil && !here.contains(key($0)) }
            return out
        }
        var b = self
        b.threads = back(threads, before.threads, after.threads) { $0.id }
        b.links = back(links, before.links, after.links) { $0.id }
        b.dates = back(dates, before.dates, after.dates) { $0.id }
        b.owed = back(owed, before.owed, after.owed) { $0.id }
        b.apart = back(apart, before.apart, after.apart) { $0 }
        // A code stays: it may already be in Jira.
        return b
    }

    /// A thing is on one thread: two threads that came to share one are joined, and a thread of one is gone.
    func tidied(at now: Date) -> ThreadBook {
        var b = self
        var i = 0
        while i < b.threads.count {
            var j = i + 1
            while j < b.threads.count {
                if Set(b.threads[i].things).isDisjoint(with: b.threads[j].things) { j += 1; continue }
                b.threads[i].things += b.threads[j].things.filter { !b.threads[i].things.contains($0) }
                b.threads.remove(at: j)
                j = i + 1
            }
            i += 1
        }
        b.threads.removeAll { $0.things.count < 2 }
        var keys: Set<String> = []
        b.links = b.links.filter { $0.from != $0.to && keys.insert($0.key).inserted }
        return b
    }
}

import Foundation

// What a Jira import does to the threads (0.70, drawings 77 and 78): dates that follow their ticket move, changes the user owed Jira are looked for, and everything that doesn't fit is a question.
// It only works out what's new. Nothing is changed until the user approves, except Jira's own links, which are Jira's to say.

struct ImportNews: Equatable, Identifiable {
    enum What: Equatable {
        /// The ticket's date moved, and this follows it.
        case moved(from: Date?, to: Date)
        /// The user set a date and Jira says another. Theirs stays until they say.
        case differs(mine: Date, jira: Date)
        /// Jira gives no date any more.
        case dateGone(was: Date)
        /// Finished in Jira, open here.
        case finishedThere
        /// Finished here, open in Jira.
        case openThere
        /// Not in this export. Never counted as finished.
        case missing
        /// Due after the ticket it's part of.
        case afterParent(parent: String, mine: Date, parents: Date)
        /// A change the user owed Jira is in.
        case landed(JiraOwed)
        /// Marked done, but the export, made later, doesn't show it.
        case notThere(JiraOwed)
    }
    var thing: ThingRef
    var ticket: String
    var what: What
    /// What waits on it, so a move shows everything it touches.
    var waiting: [ThingRef] = []
    var id: String {
        let kind: String
        switch what {
        case .moved: kind = "moved"
        case .differs: kind = "differs"
        case .dateGone: kind = "gone"
        case .finishedThere: kind = "finished"
        case .openThere: kind = "open"
        case .missing: kind = "missing"
        case .afterParent: kind = "after"
        case .landed(let o): kind = "landed" + o.id.uuidString
        case .notThere(let o): kind = "not" + o.id.uuidString
        }
        return kind + "|" + thing.name + "|" + ticket
    }
}

enum ThreadImport {
    /// An export made before the last one is said so before anything changes.
    static func isOlder(_ madeAt: Date?, than last: Date?) -> Bool {
        guard let madeAt, let last else { return false }
        return madeAt < last
    }

    static func parents(_ items: [JiraItem]) -> [String: String] {
        Dictionary(items.compactMap { i in i.parent.map { (i.key.uppercased(), $0.uppercased()) } }, uniquingKeysWith: { a, _ in a })
    }

    /// Jira's own links, as the four kinds and already confirmed. One Jira doesn't have any more is taken out; one the user also said stays theirs.
    static func links(_ book: ThreadBook, from items: [JiraItem], at now: Date) -> ThreadBook {
        var b = book
        var found: Set<String> = []
        let here = Set(items.map { $0.key.uppercased() })
        func add(_ a: ThingRef, _ z: ThingRef, _ k: ThingLink.Kind) {
            guard a != z else { return }
            found.insert(ThingLink(from: a, to: z, kind: k, state: .confirmed, updatedAt: now).key)
            b.link(a, z, k, state: .confirmed, fromJira: true, at: now)
        }
        for i in items where !i.proposed {
            let me = ThingRef.jira(i.key)
            for l in i.links {
                guard let k = ThingLink.Kind.jira(l.relation) else { continue }
                let other = ThingRef.jira(l.key)
                if k.forward { add(me, other, k.kind) } else { add(other, me, k.kind) }
            }
            if let p = i.parent { add(.jira(p), me, .parent) }
        }
        // Only where both ends could have been seen: a ticket left out of the export says nothing about its links.
        b.links.removeAll { l in l.fromJira == true && l.said == nil && !found.contains(l.key) && l.from.isJira && l.to.isJira && here.contains(l.from.id) && here.contains(l.to.id) }
        if b.links != book.links { b.updatedAt = now }
        return b
    }

    /// The ticket a thing's date comes from: the one due last among the lowest tickets on its thread.
    static func ticket(for r: ThingRef, in book: ThreadBook, _ items: [String: JiraItem], parents: [String: String]) -> (key: String, all: [String])? {
        let keys = ThreadBook.lowest(book.together(with: r).filter(\.isJira).map(\.id), parents: parents)
        guard !keys.isEmpty else { return nil }
        let dated = keys.filter { items[$0]?.targetEnd != nil }.max { (items[$0]?.targetEnd ?? .distantPast, $1) < (items[$1]?.targetEnd ?? .distantPast, $0) }
        return (dated ?? keys[0], keys)
    }

    /// Everything an import says about the threads. `isDone`: whether a thing is finished here; nil when that means nothing for it.
    static func news(_ book: ThreadBook, items list: [JiraItem], exportedAt: Date, isDone: (ThingRef) -> Bool?, calendar: Calendar = .current) -> [ImportNews] {
        let items = Dictionary(list.map { ($0.key.uppercased(), $0) }, uniquingKeysWith: { a, _ in a }), up = parents(list)
        // Only projects this export holds can have a ticket missing from it.
        let projects = Set(list.filter { !$0.proposed }.map { $0.project.uppercased() })
        func sameDay(_ a: Date, _ b: Date) -> Bool { calendar.isDate(a, inSameDayAs: b) }
        var out: [ImportNews] = []

        for d in book.dates {
            guard let t = d.follows?.uppercased() ?? ticket(for: d.thing, in: book, items, parents: up)?.key else { continue }
            // The thread may hold several tickets: the last one to finish says when.
            let key = ticket(for: d.thing, in: book, items, parents: up)?.key ?? t
            guard let it = items[key] else { continue }
            if let end = it.targetEnd {
                if let mine = d.day, sameDay(mine, end), d.goneFromJira == nil { continue }
                if d.how == .setByUser {
                    // Already owed to Jira: that says it, so it isn't asked twice.
                    let owed = book.owed.contains { $0.ticket.uppercased() == key && $0.field.lowercased() == "target end" && $0.state == .owed }
                    if let mine = d.day, !owed { out.append(.init(thing: d.thing, ticket: key, what: .differs(mine: mine, jira: end))) }
                } else if d.follows != nil {
                    out.append(.init(thing: d.thing, ticket: key, what: .moved(from: d.day, to: end), waiting: book.allWaiting(for: d.thing)))
                }
            } else if d.how == .jira, d.goneFromJira == nil, let was = d.day {
                out.append(.init(thing: d.thing, ticket: key, what: .dateGone(was: was)))
            }
        }

        for t in book.threads {
            let keys = ThreadBook.lowest(t.things.filter(\.isJira).map(\.id), parents: up)
            for k in keys where items[k] == nil && !k.hasPrefix("NEW-") && projects.contains(String(k.split(separator: "-").first ?? "")) {
                if let r = t.things.first(where: { !$0.isJira }) { out.append(.init(thing: r, ticket: k, what: .missing)) }
            }
            let known = keys.compactMap { items[$0] }
            guard !known.isEmpty, known.count == keys.count else { continue }
            let allDone = known.allSatisfy(\.isDone)
            for r in t.things where !r.isJira {
                guard let done = isDone(r) else { continue }
                // One of several tickets finishing says nothing about the whole; a finished ticket may cover only part of this, so it's asked.
                if allDone, !done { out.append(.init(thing: r, ticket: known[0].key, what: .finishedThere, waiting: book.allWaiting(for: r))) }
                if done, let open = known.first(where: { !$0.isDone }), r.kind != "action" { out.append(.init(thing: r, ticket: open.key, what: .openThere)) }
            }
        }

        for i in list where !i.proposed && !i.isDone {
            guard let end = i.targetEnd, let p = i.parent?.uppercased(), let above = items[p]?.targetEnd, calendar.startOfDay(for: end) > calendar.startOfDay(for: above) else { continue }
            let r = ThingRef.jira(i.key)
            // Only for work the user is keeping track of; a whole backlog of these is noise.
            guard book.thread(of: r) != nil || book.thread(of: .jira(p)) != nil else { continue }
            out.append(.init(thing: r, ticket: i.key.uppercased(), what: .afterParent(parent: p, mine: end, parents: above)))
        }

        for o in book.owed where o.state == .owed {
            guard let it = items[o.ticket.uppercased()] else { continue }
            if shows(it, o, calendar: calendar) { out.append(.init(thing: o.action ?? .jira(o.ticket), ticket: o.ticket.uppercased(), what: .landed(o))); continue }
            // Brought back only when the export was made after it was marked done, and once more at most after "It is done".
            guard let a = o.action, isDone(a) == true, exportedAt > o.askedAt else { continue }
            if let said = o.userSaysDone, let checked = o.checkedAt, checked > said { continue }
            out.append(.init(thing: a, ticket: o.ticket.uppercased(), what: .notThere(o)))
        }
        var seen: Set<String> = []
        return out.filter { seen.insert($0.id).inserted }
    }

    /// Whether a ticket now says what the user asked for.
    static func shows(_ it: JiraItem, _ o: JiraOwed, calendar: Calendar = .current) -> Bool {
        func same(_ a: String?, _ b: String) -> Bool { (a ?? "").lowercased().split(whereSeparator: \.isWhitespace) == b.lowercased().split(whereSeparator: \.isWhitespace) }
        switch o.field.lowercased() {
        case "target end": return it.targetEnd.map { day($0, calendar) == o.now } ?? o.now.isEmpty
        case "target start": return it.targetStart.map { day($0, calendar) == o.now } ?? o.now.isEmpty
        case "status": return same(it.status, o.now)
        case "assignee": return same(it.assignee, o.now)
        case "summary": return same(it.summary, o.now)
        case "parent": return same(it.parent, o.now)
        case "priority": return same(it.priority, o.now)
        case "sprint": return same(it.sprint, o.now)
        default: return false
        }
    }
    /// A day as it's kept in what's owed: 2027-01-09.
    static func day(_ d: Date, _ calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// The user approved these. Everything they said yes to at once is one change, so one Undo takes it back.
    static func approve(_ news: [ImportNews], in book: ThreadBook, at now: Date) -> ThreadBook {
        var b = book
        for n in news {
            switch n.what {
            case .moved(_, let to): b.setDate(n.thing, to, how: .jira, follows: n.ticket, at: now)
            case .landed(let o): if let i = b.owed.firstIndex(where: { $0.id == o.id }) { b.owed[i].state = .landed; b.owed[i].checkedAt = now; b.owed[i].updatedAt = now; b.updatedAt = now }
            default: break
            }
        }
        return b
    }

    /// Every change still owed was looked at in this import.
    static func looked(_ book: ThreadBook, exportedAt: Date) -> ThreadBook {
        var b = book
        for i in b.owed.indices where b.owed[i].state == .owed { b.owed[i].checkedAt = exportedAt }
        return b
    }

    /// The user keeps their own date, so Jira is the one to change.
    static func keepMine(_ n: ImportNews, in book: ThreadBook, why: String, at now: Date, calendar: Calendar = .current) -> ThreadBook {
        guard case .differs(let mine, let jira) = n.what else { return book }
        var b = book
        b.owed.append(JiraOwed(ticket: n.ticket, field: "Target end", was: day(jira, calendar), now: day(mine, calendar), why: why, action: nil, askedAt: now, updatedAt: now))
        b.updatedAt = now
        return b
    }

    /// The user takes Jira's date, and from now on it follows.
    static func takeJiras(_ n: ImportNews, in book: ThreadBook, at now: Date) -> ThreadBook {
        guard case .differs(_, let jira) = n.what else { return book }
        var b = book
        // Letting go of their own date is the user's doing, so it's allowed here.
        if let i = b.dates.firstIndex(where: { $0.thing == n.thing }) {
            b.dates[i].before.append(.init(day: b.dates[i].day, how: b.dates[i].how, said: b.dates[i].said, until: now))
            b.dates[i].day = jira
            b.dates[i].how = .jira
            b.dates[i].said = nil
            b.dates[i].follows = n.ticket
            b.dates[i].goneFromJira = nil
            b.dates[i].updatedAt = now
            b.updatedAt = now
        }
        return b
    }
}

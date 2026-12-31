import Foundation

/// Whose work shows in Work: everyone's, the user's, nobody's, one person's, and one functional area's or all.
struct WorkFilter: Equatable {
    enum Who: Hashable { case everyone, me, noOne, person(String) }
    var who: Who = .everyone
    /// A functional area's id.
    var area: String?

    static let all = WorkFilter()

    func includes(_ item: ActionItem, area itemArea: String?) -> Bool {
        if let area, itemArea != area { return false }
        return matches(owner: item.owner, mine: item.mine == true)
    }

    func matches(owner: String?, mine: Bool) -> Bool {
        let name = Self.plain(owner)
        switch who {
        case .everyone: return true
        case .me: return mine
        case .noOne: return !mine && name.isEmpty
        case .person(let p): return !mine && name == Self.plain(p)
        }
    }

    static func plain(_ owner: String?) -> String {
        KnowHow.plain((owner ?? "").trimmingCharacters(in: .whitespacesAndNewlines))
    }

    /// Everyone who owns something, most first. The same person under two spellings of one name counts once.
    static func people(_ owners: [(name: String?, mine: Bool)], known: [Person] = []) -> [(name: String, count: Int)] {
        var out: [String: (name: String, count: Int)] = [:]
        for o in owners where !o.mine {
            let k = plain(o.name)
            guard !k.isEmpty, k != "you" else { continue }
            out[k] = (out[k]?.name ?? o.name!.trimmingCharacters(in: .whitespacesAndNewlines), (out[k]?.count ?? 0) + 1)
        }
        return out.values.sorted { $0.count != $1.count ? $0.count > $1.count : $0.name < $1.name }
    }
}

/// A project's line: the meetings that got it here, now, and the dates ahead. Worked out from what's stored.
struct ProjectLine: Equatable {
    struct Past: Identifiable, Equatable { var id: UUID; var title: String; var date: Date }
    struct Ahead: Identifiable, Equatable {
        var id: String
        var text: String
        var date: Date
        var late: Bool
        var itemID: UUID?
        var key: String?
    }
    var past: [Past] = []
    var ahead: [Ahead] = []

    static func build(_ page: ProjectStatus?, meetings: [Meeting], jira: [JiraItem], now: Date = Date(), calendar: Calendar = .current,
                      most: Int = 3) -> ProjectLine {
        var out = ProjectLine()
        out.past = meetings.filter { $0.startedAt <= now }.sorted { $0.startedAt < $1.startedAt }.suffix(4)
            .map { Past(id: $0.id, title: $0.title, date: $0.startedAt) }
        let today = calendar.startOfDay(for: now)
        var linked = Set<String>()
        for r in MilestoneOrder.rows((page?.open(.milestone) ?? []).filter { $0.outOfPlan != true }, calendar: calendar) {
            guard let due = r.due else { continue }
            let link = JiraMilestones.link(r.item, among: jira)?.item
            if let k = link?.key { linked.insert(k) }
            out.ahead.append(Ahead(id: r.item.id.uuidString, text: title(r.item.text), date: due, late: calendar.startOfDay(for: due) < today, itemID: r.item.id, key: link?.key))
        }
        // Dates only Jira knows fill what's left: ones coming up, not a backlog of old ones.
        for j in jira where !j.isDone && !linked.contains(j.key) && (j.isEpic || j.type.lowercased() == "milestone") {
            guard let end = j.targetEnd, end >= today, end < today.addingTimeInterval(92 * 86_400) else { continue }
            out.ahead.append(Ahead(id: j.key, text: j.summary, date: end, late: false, itemID: nil, key: j.key))
        }
        out.ahead.sort { $0.date != $1.date ? $0.date < $1.date : $0.itemID != nil && $1.itemID == nil }
        // The newest late one, then what's next: old dates nobody closed must not push the next one off.
        let late = out.ahead.filter(\.late), next = out.ahead.filter { !$0.late }
        out.ahead = Array((late.suffix(next.isEmpty ? most : 1) + next).prefix(most))
        return out
    }

    /// The milestone's words without the date they end with, which the line shows by itself.
    static func title(_ text: String) -> String {
        var t = text
        if let semi = t.lastIndex(of: ";") { t = String(t[..<semi]) }
        else if let d = MilestoneOrder.writtenDate(t), let r = t.range(of: d, options: .backwards), t[r.upperBound...].allSatisfy({ !$0.isLetter }) { t = String(t[..<r.lowerBound]) }
        t = t.trimmingCharacters(in: CharacterSet(charactersIn: " ,;:.-("))
        // "before onboarding, around January 4" leaves its last word hanging once the day is gone (0.64).
        while t != text, let tail = [" on", " by", " to", " for", " at", " around", " about", " before", " until", " from", " in", " due", " of"].first(where: { t.lowercased().hasSuffix($0) }) {
            t = String(t.dropLast(tail.count)).trimmingCharacters(in: CharacterSet(charactersIn: " ,;:.-("))
        }
        return t.isEmpty ? text : t
    }
}

/// When each action was marked done on this device, so the evening update can say what got done today. Kept two weeks, here only.
enum DoneLog {
    private static let key = "doneLog"
    static func set(_ id: UUID, _ done: Bool, now: Date = Date()) {
        guard !Demo.isOn else { return }
        var d = all.filter { now.timeIntervalSince1970 - $0.value < 14 * 86_400 }
        d[id.uuidString] = done ? now.timeIntervalSince1970 : nil
        UserDefaults.standard.set(d, forKey: key)
    }
    static var all: [String: Double] { (UserDefaults.standard.dictionary(forKey: key) as? [String: Double]) ?? [:] }
    static func since(_ date: Date) -> Set<UUID> {
        Set(all.filter { $0.value >= date.timeIntervalSince1970 }.keys.compactMap(UUID.init(uuidString:)))
    }
}

/// The morning, evening and weekly updates (0.12; by team from 0.15): what was done, what's being done, what's in the way and what that
/// makes possible, by project, by team or by person. Written on the device from what's stored. It never says nothing was done, only that nothing was heard.
enum DailyUpdate {
    enum Kind: String, CaseIterable, Identifiable {
        case morning = "Morning", evening = "Evening", weekly = "Weekly", twoWeeks = "2 weeks", leadership = "Leaders", oneLine = "One line"
        var id: String { rawValue }
        var isDaily: Bool { self == .morning || self == .evening }
        /// Can be looked at by project, by team or by person.
        var hasViews: Bool { isDaily || self == .weekly || self == .twoWeeks }
        var format: StatusReport.Format { self == .leadership ? .leadership : self == .oneLine ? .oneLine : .weekly }
    }

    struct Action: Equatable {
        var text: String
        var owner: String
        var due: Date?
        var done: Bool
        var projects: [String]
        /// Everyone whose work it is, when that's more or other than `owner` says.
        var people: [String] = []
        /// Given to a whole team or group.
        var group: String? = nil
        /// The functional area's name.
        var team: String? = nil
        /// The day it was finished, when that's known (0.39).
        var doneAt: Date? = nil
        var who: [String] { !people.isEmpty ? people : group != nil || owner.isEmpty ? [] : [owner] }
        func has(_ person: String) -> Bool { who.contains { OwnerNames.key($0) == OwnerNames.key(person) } }
        func isTeam(_ id: String?) -> Bool { id == nil || team.map(Subject.key) == id }
    }

    enum View: String, CaseIterable, Identifiable {
        case project = "Project", team = "Team", person = "Person"
        var id: String { rawValue }
    }

    struct Part: Equatable, Identifiable {
        var name: String
        var rows: [Row]
        /// A project's status, a team's people, or a person's team.
        var under = ""
        var id: String { name }
        /// Lines nobody has confirmed yet, marked where they stand.
        var unconfirmed: Int { rows.filter { !$0.confirmed }.count }
    }
    struct Row: Equatable, Identifiable {
        enum Head: String, CaseIterable { case done = "Done", now = "Now", blocked = "In the way", next = "Makes possible", later = "Coming up", undated = "Open, no date" }
        var head: Head
        var text: String
        var confirmed = true
        /// Whose it is, which project and when.
        var note = ""
        var id: String { head.rawValue + text + note }
    }

    /// The start of the stretch it covers: since the last workday's start in the morning, today in the evening.
    static func start(_ kind: Kind, now: Date, calendar: Calendar = .current) -> Date {
        let today = calendar.startOfDay(for: now)
        if kind == .twoWeeks { return calendar.date(byAdding: .day, value: -14, to: today) ?? today }
        if kind == .weekly { return calendar.date(byAdding: .day, value: -7, to: today) ?? today }
        guard kind == .morning else { return today }
        var d = calendar.date(byAdding: .day, value: -1, to: today) ?? today
        while calendar.isDateInWeekend(d) { d = calendar.date(byAdding: .day, value: -1, to: d) ?? today }
        return d
    }

    /// `team`: only that team's work (the area's id).
    static func byProject(_ kind: Kind, pages: [ProjectStatus], actions: [Action], team: String? = nil, now: Date = Date(), calendar: Calendar = .current) -> [Part] {
        let from = start(kind, now: now, calendar: calendar)
        return pages.map { page in
            var s = page
            s.items.removeAll { $0.outOfPlan == true || (team != nil && $0.area.map(Subject.key) != team) }
            let own = actions.filter { a in a.isTeam(team) && a.projects.contains { page.matches($0) } }
            var rows = work(own, now: now, calendar: calendar) { names($0) }
            var more: [Row] = []
            // A status that moved is news, even when nothing else was said (0.29).
            let was = page.previousLevel.flatMap { $0 == .unknown || $0 == page.level ? nil : $0 }
            if team == nil, let at = page.levelChangedAt, at >= from, at <= now, page.level != .unknown, was != nil || page.level != .onTrack {
                more.append(Row(head: page.level == .onTrack ? .done : .blocked, text: "Now \(page.level.words.lowercased())"
                                + (was.map { ", was \($0.words.lowercased())" } ?? "")))
            }
            for i in s.items where i.updatedAt >= from && i.asideAt == nil {
                if i.closed, i.kind != .decision { more.append(Row(head: .done, text: i.kind == .risk ? "No longer a risk: \(i.text)" : i.text, confirmed: i.isFirm)) }
                else if !i.closed, i.kind == .decision { more.append(Row(head: .done, text: "Decided: \(i.text)", confirmed: i.isFirm)) }
            }
            if let m = MilestoneOrder.rows(s.open(.milestone), calendar: calendar).first(where: { ($0.due ?? .distantFuture) >= calendar.startOfDay(for: now) }) {
                more.append(Row(head: .next, text: m.item.text, confirmed: m.item.isFirm))
            }
            let serious = s.open(.risk).filter { ($0.likelihood ?? 0) * ($0.impact ?? 0) >= ChangeLines.serious && $0.column != .accepted }
            more += serious.prefix(2).map { Row(head: .blocked, text: $0.text, confirmed: $0.isFirm, note: $0.roamOwner ?? "nobody owns it") }
            rows += more
            // On track for the first time is quiet news, but it isn't "nothing heard".
            if rows.isEmpty, team == nil, page.level == .onTrack, let at = page.levelChangedAt, at >= from, at <= now { rows = [Row(head: .done, text: "Now on track")] }
            return Part(name: page.name, rows: rows, under: page.level == .unknown ? "" : page.level.words)
        }
        .filter { team == nil || !$0.rows.isEmpty }
    }

    /// Every team with work, in the user's order; work no team has comes last, so nothing disappears.
    static func byTeam(_ actions: [Action], teams: [FunctionalArea], now: Date = Date(), calendar: Calendar = .current) -> [Part] {
        var order = teams.map { (id: $0.id, name: $0.name) }
        for a in actions { if let t = a.team, !order.contains(where: { $0.id == Subject.key(t) }) { order.append((Subject.key(t), t)) } }
        var out = order.map { t -> Part in
            let own = actions.filter { $0.team.map(Subject.key) == t.id }
            var who: [String] = []
            for n in own.flatMap(\.who) where !who.contains(where: { OwnerNames.key($0) == OwnerNames.key(n) }) { who.append(n) }
            var under: String = who.prefix(5).map { first($0) }.joined(separator: ", ")
            if who.count > 5 { under += " and \(who.count - 5) more" }
            return Part(name: t.name, rows: work(own, now: now, calendar: calendar) { join([$0.projects.first, names($0)]) }, under: under)
        }
        let rest = actions.filter { $0.team == nil }
        out.append(Part(name: noTeam, rows: work(rest, now: now, calendar: calendar) { join([$0.projects.first, names($0)]) }))
        return out.filter { !$0.rows.isEmpty }
    }

    /// `home`: the teams someone is in, by name. With `team`, only that team's people, all their work; someone in no team shows with
    /// the work they have in it. What was given to a whole team is its own entry.
    static func byPerson(_ kind: Kind, actions: [Action], me: String = "You", team: String? = nil, home: (String) -> [String] = { _ in [] },
                         now: Date = Date(), calendar: Calendar = .current) -> [Part] {
        var order: [String] = []
        for n in actions.flatMap(\.who) where !order.contains(where: { OwnerNames.key($0) == OwnerNames.key(n) }) { order.append(n) }
        var out: [Part] = order.compactMap { who in
            let homes = home(who)
            var own = actions.filter { $0.has(who) }
            if let team, !homes.contains(where: { Subject.key($0) == team }) {
                guard homes.isEmpty else { return nil }
                own = own.filter { $0.isTeam(team) }
            }
            return Part(name: who, rows: work(own, now: now, calendar: calendar) { a in
                let others = a.who.filter { OwnerNames.key($0) != OwnerNames.key(who) }.map(first)
                let away = a.team.flatMap { t in homes.isEmpty || homes.contains { Subject.key($0) == Subject.key(t) } ? nil : "helping \(t)" }
                return join([a.projects.first, others.isEmpty ? nil : "with " + NextStep.list(others), away])
            }, under: homes.joined(separator: ", "))
        }
        .sorted { a, b in (a.name == me) != (b.name == me) ? a.name == me : a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending }
        var groups: [String] = []
        for a in actions where a.isTeam(team) { if let g = a.group, a.who.isEmpty, !groups.contains(where: { $0.caseInsensitiveCompare(g) == .orderedSame }) { groups.append(g) } }
        for g in groups.sorted() {
            out.append(Part(name: g, rows: work(actions.filter { $0.isTeam(team) && $0.who.isEmpty && $0.group?.caseInsensitiveCompare(g) == .orderedSame }, now: now, calendar: calendar) { $0.projects.first ?? "" }, under: "Given to the group"))
        }
        out.append(Part(name: "Nobody yet", rows: work(actions.filter { $0.isTeam(team) && $0.who.isEmpty && $0.group == nil }, now: now, calendar: calendar) { $0.projects.first ?? "" }))
        return out.filter { !$0.rows.isEmpty }
    }

    static let noTeam = "No team yet"
    private static func first(_ n: String) -> String { n.contains("(") ? n : n.split(separator: " ").first.map(String.init) ?? n }
    private static func names(_ a: Action) -> String { a.who.isEmpty ? a.group ?? "no owner heard yet" : NextStep.list(a.who) }
    private static func join(_ s: [String?]) -> String { s.compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ") }

    /// Some work, sorted by when. Now is only what's due in the next days; what has no date says so and isn't claimed to be under way.
    private static func work(_ list: [Action], now: Date, calendar: Calendar, note: (Action) -> String) -> [Row] {
        let day = Date.FormatStyle.dateTime.month(.abbreviated).day()
        func row(_ a: Action, _ head: Row.Head) -> Row {
            var when: String?
            if let d = a.due, !a.done {
                if head == .blocked {
                    let n = max(1, calendar.dateComponents([.day], from: calendar.startOfDay(for: d), to: calendar.startOfDay(for: now)).day ?? 1)
                    when = n == 1 ? "1 day late" : "\(n) days late"
                } else { when = d.formatted(day) }
            }
            return Row(head: head, text: a.text, note: join([note(a), when]))
        }
        func some(_ l: [Action], _ head: Row.Head, _ most: Int) -> [Row] {
            l.prefix(most).map { row($0, head) } + (l.count > most ? [Row(head: head, text: "\(l.count - most) more")] : [])
        }
        let open = list.filter { !$0.done }
        func at(_ which: (ActionDue.Bucket) -> Bool) -> [Action] { open.filter { which(ActionDue.bucket($0.due, now: now, calendar: calendar)) } }
        var out: [Row] = list.filter(\.done).map { row($0, .done) }
        out += some(at { $0 != .overdue && $0 <= .thisWeek }, .now, 6)
        out += some(at { $0 == .overdue }, .blocked, 5)
        out += some(at { $0 == ActionDue.Bucket.later }, .later, 3)
        out += some(at { $0 == ActionDue.Bucket.none }, .undated, 3)
        return out
    }

    static func text(_ kind: Kind, parts: [Part], filter: String? = nil, now: Date = Date()) -> String {
        var out = "\(kind == .twoWeeks ? "Two-week" : kind.rawValue) update\(filter.map { ", \($0)" } ?? ""), \(now.formatted(.dateTime.weekday(.wide).month(.wide).day()))\n"
        for p in parts {
            out += "\n\(p.name)\(p.under.isEmpty ? "" : " (\(p.under))")\n"
            if p.rows.isEmpty { out += "- Nothing heard\n"; continue }
            for h in Row.Head.allCases {
                let rows = p.rows.filter { $0.head == h }
                guard !rows.isEmpty else { continue }
                out += "\(h.rawValue):\n"
                for r in rows {
                    out += "- \(r.text)"
                    if !r.note.isEmpty { out += " (\(r.note))" }
                    out += r.confirmed ? "\n" : " (not confirmed)\n"
                }
            }
        }
        return out
    }
}

/// A new action's owner, date, project and area, read from the words the user typed (on the device). Nothing is guessed: a name counts
/// only when it's in the people list, an owner, or the organization.
struct NewActionDraft: Equatable {
    var owner: String?
    var due: String?
    var project: String?

    static func read(_ text: String, people: [String], projects: [ProjectStatus]) -> NewActionDraft {
        var d = NewActionDraft()
        let words = text.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber && $0 != "'" }).map(String.init)
        // The first person named, by full name or by a first name only one person has.
        var best: (at: Int, name: String)?
        for name in people {
            let parts = KnowHow.plain(name).split(separator: " ").map(String.init)
            guard let first = parts.first, first.count > 1, let at = words.firstIndex(of: first) else { continue }
            let full = parts.count > 1 && at + 1 < words.count && words[at + 1] == parts[1]
            let shared = people.filter { KnowHow.plain($0).split(separator: " ").first.map(String.init) == first }.count > 1
            guard full || !shared else { continue }
            if best == nil || at < best!.at { best = (at, name) }
        }
        d.owner = best?.name
        d.project = projects.first { p in ([p.name] + p.aliases).contains { Subject.names($0, in: text) } }?.name
        let lower = " " + words.joined(separator: " ") + " "
        if let written = MilestoneOrder.writtenDate(text) { d.due = written }
        else {
            d.due = ["today", "tomorrow", "next week", "monday", "tuesday", "wednesday", "thursday", "friday"].first { lower.contains(" \($0) ") }.map { $0.prefix(1).uppercased() + $0.dropFirst() }
        }
        return d
    }

    /// A short, plain message to start from. The user reads and changes it before anything opens.
    static func message(_ text: String, to owner: String?, due: String?) -> String {
        let first = owner.map { MeetingBrief.first($0) }
        var ask = text.trimmingCharacters(in: CharacterSet(charactersIn: " .\n"))
        ask = ask.prefix(1).lowercased() + ask.dropFirst()
        let lower = ask.lowercased()
        // "Ask Dana to confirm the date" reads as an order about Dana, so to Dana it's the part after "to".
        if let f = first?.lowercased() {
            for lead in ["ask \(f) to ", "get \(f) to ", "remind \(f) to ", "have \(f) "] where lower.hasPrefix(lead) { ask = String(ask.dropFirst(lead.count)) }
        }
        let when = due.flatMap { ask.lowercased().contains($0.lowercased()) ? nil : " by \($0)" } ?? ""
        return "Hi\(first.map { " \($0)" } ?? ""),\n\nCould you \(ask)\(when)? If anything is in the way, let me know and I can help.\n\nThank you"
    }
}

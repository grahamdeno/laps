import Foundation

// End of sprint reports (0.46, drawing 30 approved 2026-12-28). The app keeps each sprint's list of tickets from its first day, because an export only says how things are now. From that, the
// export at the end and the meetings between them, it drafts one report for each project. Kept in jobs.json; the drafts stay on this device.

/// A ticket as it was on one day.
struct SprintTicket: Codable, Equatable, Identifiable {
    var key: String
    var summary: String
    var project: String
    var status: String
    var done: Bool
    var assignee: String?
    var parent: String?
    var id: String { key }

    init(_ i: JiraItem) { key = i.key; summary = i.summary; project = i.project; status = i.status; done = i.isDone; assignee = i.assignee; parent = i.parent }
    init(key: String, summary: String, project: String, status: String = "To Do", done: Bool = false) { self.key = key; self.summary = summary; self.project = project; self.status = status; self.done = done }
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        key = try c.decode(String.self, forKey: .key)
        summary = (try? c.decodeIfPresent(String.self, forKey: .summary)) ?? key
        project = (try? c.decodeIfPresent(String.self, forKey: .project)) ?? String(key.split(separator: "-").first ?? "")
        status = (try? c.decodeIfPresent(String.self, forKey: .status)) ?? ""
        done = (try? c.decodeIfPresent(Bool.self, forKey: .done)) ?? false
        assignee = try? c.decodeIfPresent(String.self, forKey: .assignee)
        parent = try? c.decodeIfPresent(String.self, forKey: .parent)
    }
}

/// One sprint: what was in it when it began, and how that ended.
struct SprintList: Codable, Equatable, Identifiable {
    /// Its first day, "2027-01-04", so two devices keep the same one.
    var id: String
    var name: String
    /// What Jira calls it. Each project may have its own name for the same sprint.
    var names: [String]
    var start: Date
    /// The last day.
    var end: Date
    var keptAt: Date
    /// Nil when no list was kept on its first days: then nothing says what was planned.
    var planned: [SprintTicket]?
    /// The same tickets and any added, as they were when the sprint was closed here.
    var closing: [SprintTicket]?
    var closedAt: Date?
    var changedAt: Date

    init(name: String, names: [String], start: Date, end: Date, planned: [SprintTicket]?, now: Date = Date()) {
        id = SprintCalendar.id(start); self.name = name; self.names = names; self.start = start; self.end = end; self.planned = planned; keptAt = now; changedAt = now
    }
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        start = try c.decode(Date.self, forKey: .start)
        end = try c.decode(Date.self, forKey: .end)
        name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? "Sprint"
        names = (try? c.decodeIfPresent([String].self, forKey: .names)) ?? []
        planned = (try? c.decodeIfPresent([Lossy<SprintTicket>].self, forKey: .planned))?.compactMap(\.value)
        closing = (try? c.decodeIfPresent([Lossy<SprintTicket>].self, forKey: .closing))?.compactMap(\.value)
        closedAt = try? c.decodeIfPresent(Date.self, forKey: .closedAt)
        keptAt = (try? c.decodeIfPresent(Date.self, forKey: .keptAt)) ?? start
        changedAt = (try? c.decodeIfPresent(Date.self, forKey: .changedAt)) ?? .distantPast
    }

    /// Two devices: a list or an ending either one has is kept.
    static func both(_ a: SprintList, _ b: SprintList) -> SprintList {
        var out = a.changedAt >= b.changedAt ? a : b
        let other = a.changedAt >= b.changedAt ? b : a
        if out.planned == nil { out.planned = other.planned }
        if out.closing == nil { out.closing = other.closing; out.closedAt = other.closedAt }
        return out
    }

    struct Counts: Equatable {
        var planned: [SprintTicket] = [], finished: [SprintTicket] = [], carried: [SprintTicket] = [], added: [SprintTicket] = []
        /// Whether a list was kept, so "planned" means something.
        var known = true
        var addedDone: [SprintTicket] { added.filter(\.done) }
        var isEmpty: Bool { planned.isEmpty && added.isEmpty }
    }

    /// One Jira project's numbers. `now`: its tickets today, used until the sprint is closed here.
    func counts(_ project: String, now: [SprintTicket]) -> Counts {
        let last = (closing ?? now).filter { $0.project == project }
        guard let planned else {
            var c = Counts()
            c.known = false
            c.finished = last.filter(\.done)
            c.carried = last.filter { !$0.done }
            c.planned = last
            return c
        }
        let first = planned.filter { $0.project == project }, keys = Set(first.map(\.key))
        // One that's no longer in the export was moved or deleted: it wasn't finished here.
        let ended = first.map { t in last.first { $0.key == t.key } ?? t }
        var c = Counts()
        c.planned = first
        c.finished = ended.filter(\.done)
        c.carried = ended.filter { !$0.done }
        c.added = last.filter { !keys.contains($0.key) }
        return c
    }
}

/// How the user's sprints fall, and what a report says. Set once, for every project.
struct SprintSetup: Codable, Equatable {
    enum Part: String, Codable, CaseIterable, Identifiable {
        case goal, numbers, new, carried, decided, next, review, who
        var id: String { rawValue }
        var title: String {
            switch self {
            case .goal: return "The goal, and if it was met"
            case .numbers: return "Planned and done"
            case .new: return "What\u{2019}s new for users"
            case .carried: return "Carried over, and why"
            case .decided: return "Decided, and what could stop us"
            case .next: return "Next sprint"
            case .review: return "What people said at the review"
            case .who: return "Who did what"
            }
        }
    }
    /// A section, the app's or the user's own words.
    struct Section: Codable, Equatable, Identifiable {
        var id: String
        var title: String
        var on: Bool
        var part: Part? { Part(rawValue: id) }
    }
    /// The first day of any sprint.
    var firstDay: Date?
    var weeks = 3
    var sections: [Section] = Part.allCases.map { Section(id: $0.rawValue, title: $0.title, on: $0 != .review && $0 != .who) }
    /// Short, plain and without ticket numbers.
    var forLeaders = true
    var changedAt: Date = .distantPast

    init() {}
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        firstDay = try? c.decodeIfPresent(Date.self, forKey: .firstDay)
        weeks = min(8, max(1, (try? c.decodeIfPresent(Int.self, forKey: .weeks)) ?? 3))
        forLeaders = (try? c.decodeIfPresent(Bool.self, forKey: .forLeaders)) ?? true
        changedAt = (try? c.decodeIfPresent(Date.self, forKey: .changedAt)) ?? .distantPast
        if let l = (try? c.decodeIfPresent([Lossy<Section>].self, forKey: .sections))?.compactMap(\.value), !l.isEmpty { sections = l }
        for p in Part.allCases where !sections.contains(where: { $0.id == p.rawValue }) { sections.append(Section(id: p.rawValue, title: p.title, on: false)) }
    }
    var on: [Section] { sections.filter(\.on) }
}

enum SprintCalendar {
    static func id(_ d: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// The sprint a day falls in: its first day, and its last working day. Nil until the user says when one starts.
    static func sprint(_ s: SprintSetup, on day: Date, calendar: Calendar = .current) -> (start: Date, end: Date)? {
        guard let f = s.firstDay else { return nil }
        let first = calendar.startOfDay(for: f), today = calendar.startOfDay(for: day), length = s.weeks * 7
        let days = calendar.dateComponents([.day], from: first, to: today).day ?? 0
        let n = Int((Double(days) / Double(length)).rounded(.down))
        guard let start = calendar.date(byAdding: .day, value: n * length, to: first), var end = calendar.date(byAdding: .day, value: length - 1, to: start) else { return nil }
        while calendar.isDateInWeekend(end), end > start { end = calendar.date(byAdding: .day, value: -1, to: end) ?? start }
        return (start, end)
    }

    static func number(_ name: String) -> Int? { name.split { !$0.isNumber }.last.flatMap { Int($0) } }

    /// "Sprint 4", from what each project calls it.
    static func name(_ names: [String]) -> String {
        if names.count == 1 { return names[0] }
        return names.first.flatMap(number).map { "Sprint \($0)" } ?? "This sprint"
    }

    /// The names Jira has for the sprint going on now: the one after the last one kept, else the one with the most work under way, else the earliest.
    static func guess(_ items: [JiraItem], after last: SprintList?) -> [String] {
        let real = items.filter { !$0.proposed && $0.isWork }
        let open = real.filter { !$0.isDone }
        let numbers = Set(open.compactMap { $0.sprint.flatMap(number) }).sorted()
        guard !numbers.isEmpty else { return Array(Set(open.compactMap(\.sprint))).sorted().prefix(1).map { $0 } }
        var pick = numbers[0]
        if let was = last?.names.first.flatMap(number), let next = numbers.first(where: { $0 > was }) { pick = next } else {
            var busy: [Int: Int] = [:]
            for i in open where !JiraMilestones.notStarted(i) { if let n = i.sprint.flatMap(number) { busy[n, default: 0] += 1 } }
            if let top = busy.max(by: { ($0.value, $1.key) < ($1.value, $0.key) }) { pick = top.key }
        }
        return Array(Set(real.compactMap(\.sprint).filter { number($0) == pick })).sorted()
    }

    static func tickets(_ items: [JiraItem], names: [String]) -> [SprintTicket] {
        let n = Set(names)
        return items.filter { !$0.proposed && $0.isWork && $0.sprint.map(n.contains) ?? false }.map(SprintTicket.init)
    }

    /// Days when Today asks to keep the starting list: the first week, less for a short sprint.
    static func isStarting(_ start: Date, now: Date, calendar: Calendar = .current) -> Bool {
        let d = calendar.dateComponents([.day], from: start, to: calendar.startOfDay(for: now)).day ?? 99
        return (0...4).contains(d)
    }
    /// From its last day until 9 days after.
    static func isEnding(_ end: Date, now: Date, calendar: Calendar = .current) -> Bool {
        let d = calendar.dateComponents([.day], from: calendar.startOfDay(for: end), to: calendar.startOfDay(for: now)).day ?? 99
        return (0...9).contains(d)
    }
}

/// One project's report, as drafted. Kept on this device.
struct SprintReport: Codable, Equatable, Identifiable {
    enum Met: String, Codable { case met, mostly, not, unknown
        init(from d: Decoder) throws { self = Met(rawValue: (try? d.singleValueContainer().decode(String.self)) ?? "") ?? .unknown }
        var words: String { switch self { case .met: return "Met"; case .mostly: return "Mostly met"; case .not: return "Not met"; case .unknown: return "Can\u{2019}t say yet" } }
    }
    struct Line: Codable, Equatable, Identifiable { var id = UUID(); var text: String; var note: String = ""; /// The user's own words: kept when the rest is written again.
        var mine = false }
    struct Section: Codable, Equatable, Identifiable { var id: String; var title: String; var lines: [Line] }
    struct Answer: Codable, Equatable, Hashable { var label: String; var line: String }
    struct Question: Codable, Equatable, Identifiable { var id = UUID(); var text: String; var why: String; var answers: [Answer] }

    var sprint: String
    var project: String
    var goal = ""
    var serves = ""
    var met: Met = .unknown
    var metWhy = ""
    var sections: [Section] = []
    var questions: [Question] = []
    var madeAt = Date()
    var id: String { sprint + "|" + project }

    static func numbers(_ c: SprintList.Counts) -> [(n: Int, words: String)] {
        if !c.known { return [(c.finished.count, "finished"), (c.carried.count, "still open")] }
        var out = [(c.planned.count, "planned"), (c.finished.count, "of those finished"), (c.carried.count, "carried over")]
        if !c.added.isEmpty { out.append((c.added.count, c.addedDone.count == c.added.count ? (c.added.count == 1 ? "added, and done" : "added, all done") : "added, \(c.addedDone.count) done")) }
        return out
    }
    /// "Mostly met. 9 of 12 done".
    func line(_ c: SprintList.Counts) -> String { met.words + ". " + (c.known ? "\(c.finished.count) of \(c.planned.count) done" : "\(c.finished.count) finished") }

    /// Every section in the user's order, as plain parts, for the text and the Word file.
    func parts(_ setup: SprintSetup, _ c: SprintList.Counts) -> [(head: String, lines: [String])] {
        setup.on.compactMap { s in
            switch s.part {
            case .goal?:
                let l = [goal.isEmpty ? "No goal was found" : goal + (serves.isEmpty ? "" : " (\(serves))"), met.words + (metWhy.isEmpty ? "" : ". " + metWhy)]
                return (s.title, l)
            case .numbers?: return (s.title, [Self.numbers(c).map { "\($0.n) \($0.words)" }.joined(separator: ", ")])
            default:
                let l = sections.first { $0.id == s.id }?.lines ?? []
                return (s.title, l.isEmpty ? ["Nothing heard"] : l.map { $0.text + ($0.note.isEmpty ? "" : " (\($0.note))") })
            }
        }
    }
    func text(_ setup: SprintSetup, _ c: SprintList.Counts, sprint: SprintList) -> String {
        "\(project), \(sprint.name)\n\(SprintReport.days(sprint))\n" + parts(setup, c).map { "\n\($0.head)\n" + $0.lines.map { "- \($0)" }.joined(separator: "\n") + "\n" }.joined()
    }
    static func days(_ s: SprintList) -> String {
        func d(_ x: Date) -> String { x.formatted(.dateTime.month(.abbreviated).day()) }
        return "\(d(s.start)) to \(d(s.end))"
    }

    /// The user's own lines stay when the rest is written again.
    mutating func keepMine(from old: SprintReport) {
        for s in old.sections {
            let mine = s.lines.filter(\.mine)
            guard !mine.isEmpty else { continue }
            if let i = sections.firstIndex(where: { $0.id == s.id }) {
                let own = Set(mine.map { $0.text.lowercased() })
                sections[i].lines = mine + sections[i].lines.filter { !own.contains($0.text.lowercased()) }
            } else { sections.append(Section(id: s.id, title: s.title, lines: mine)) }
        }
    }
}

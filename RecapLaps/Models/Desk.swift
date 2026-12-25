import Foundation

/// The iPad and Mac desk (0.8.5): what meetings produced that still needs a decision (Inbox), what to bring to the
/// next meeting (Prep), and what moved (Today). Derived from what's stored; nothing is sent anywhere.
enum Inbox {
    enum Entry: Identifiable, Equatable {
        case action(meetingID: UUID, item: ActionItem)
        case status(project: String, proposal: ProjectStatus.Proposal)
        case term(GlossaryTerm)
        /// A Jira item whose date needs a question (0.9.5).
        case jira(JiraNudge)
        /// Everything waiting on one project, decided together or line by line (0.9.8).
        case project(name: String, changes: [ProjectStatus.Proposal])

        var id: String {
            switch self {
            case .action(_, let a): return "a-" + a.id.uuidString
            case .status(_, let p): return "s-" + p.id.uuidString
            case .term(let t): return "t-" + t.id
            case .jira(let n): return "j-" + n.id
            case .project(let p, _): return "p-" + p
            }
        }

        var kindWords: String {
            switch self {
            case .action(_, let a): return a.isMaybe ? "MAYBE" : "ACTION"
            case .status: return "STATUS"
            case .term: return "TERM"
            case .jira: return "JIRA"
            case .project: return "PROJECT"
            }
        }

        var text: String {
            switch self {
            case .action(_, let a): return a.text
            case .status(let p, let prop): return "\(p): \(prop.text)"
            case .term(let t): return "\(t.term): \(t.meaning)"
            case .jira(let n): return "\(n.key) \(n.summary): \(n.problem)"
            case .project(let p, _): return p
            }
        }
    }

    struct Group: Identifiable, Equatable {
        var id: String
        var title: String
        var date: Date?
        var entries: [Entry]
    }

    /// Actions and Maybe items from the last two weeks not yet decided, every status change waiting to be
    /// confirmed, and every term Claude added that nobody has checked. Grouped by meeting, newest first; terms last.
    static func groups(meetings: [Meeting], projects: [ProjectStatus], glossary: [GlossaryTerm], decided: Set<UUID>,
                       jira: [JiraNudge] = [], now: Date = Date(), days: Double = 14) -> [Group] {
        let since = now.addingTimeInterval(-days * 24 * 3600)
        var byMeeting: [UUID: [Entry]] = [:]
        var titles: [UUID: (String, Date)] = [:]
        for m in meetings where m.startedAt >= since {
            titles[m.id] = (m.title, m.startedAt)
            for a in m.actions ?? [] where !a.done && !a.isDismissed && !decided.contains(a.id) {
                byMeeting[m.id, default: []].append(.action(meetingID: m.id, item: a))
            }
        }
        for p in projects {
            for prop in p.proposals {
                byMeeting[prop.meetingID, default: []].append(.status(project: p.name, proposal: prop))
                if titles[prop.meetingID] == nil { titles[prop.meetingID] = (prop.meetingTitle, prop.date) }
            }
        }
        var out: [Group] = byMeeting.compactMap { id, entries in
            guard !entries.isEmpty else { return nil }
            let t: (String, Date?) = titles[id].map { ($0.0, Optional($0.1)) } ?? ("A meeting", nil)
            // Actions first, then Maybe, then status changes.
            let sorted = entries.sorted { order($0) < order($1) }
            return Group(id: id.uuidString, title: t.0, date: t.1, entries: sorted)
        }
        out.sort { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }
        // Jira last: it changes with an import, not with a meeting (0.9.5).
        if !jira.isEmpty { out.append(Group(id: "jira", title: "Jira", date: nil, entries: jira.map(Entry.jira))) }
        // Claude's terms are trusted by default and no longer wait in the Inbox (0.9.1); the few
        // worth a look are in Settings, Glossary, To check.
        return out
    }

    private static func order(_ e: Entry) -> Int {
        switch e {
        case .action(_, let a): return a.isMaybe ? 1 : 0
        case .status: return 2
        case .term: return 3
        case .jira: return 4
        case .project: return 5
        }
    }

    /// How the Inbox is laid out (0.9.8): the user's own actions, then one line per project, then every Maybe, then what
    /// can wait. Nothing is left out; a folded section says how many it holds.
    struct Section: Identifiable, Equatable {
        enum Kind: String { case yours, projects, maybe, unowned, others, jira }
        var kind: Kind
        /// Maybe keeps its meetings; the others are one list, so their group has no title.
        var groups: [Group]
        var id: String { kind.rawValue }
        var entries: [Entry] { groups.flatMap(\.entries) }
        var foldable: Bool { kind == .unowned || kind == .others || kind == .jira }

        var title: String {
            switch kind {
            case .yours: return "Yours"
            case .projects: return "Project changes"
            case .maybe: return "Maybe"
            case .unowned: return "Nobody named"
            case .others: return "Other people's actions"
            case .jira: return "Jira dates to check"
            }
        }
    }

    static func sections(_ groups: [Group]) -> [Section] {
        var yours: [Entry] = [], unowned: [Entry] = [], others: [Entry] = [], jira: [Entry] = []
        var maybe: [Group] = []
        var order: [String] = []
        var changes: [String: [ProjectStatus.Proposal]] = [:]
        for g in groups {
            var ideas: [Entry] = []
            for e in g.entries {
                switch e {
                case .action(_, let a):
                    if a.isMaybe { ideas.append(e) }
                    else if a.mine == true { yours.append(e) }
                    else if (a.owner ?? "").trimmingCharacters(in: .whitespaces).isEmpty { unowned.append(e) }
                    else { others.append(e) }
                case .status(let p, let prop):
                    if changes[p] == nil { order.append(p) }
                    changes[p, default: []].append(prop)
                case .jira: jira.append(e)
                case .term, .project: break
                }
            }
            if !ideas.isEmpty { maybe.append(Group(id: g.id, title: g.title, date: g.date, entries: ideas)) }
        }
        func one(_ k: Section.Kind, _ es: [Entry]) -> Section {
            Section(kind: k, groups: es.isEmpty ? [] : [Group(id: k.rawValue, title: "", date: nil, entries: es)])
        }
        // A project whose status changed comes first: that's the news.
        let moved = order.filter { p in changes[p]!.contains { $0.action == .status } }
        let projects = (moved + order.filter { !moved.contains($0) }).map { Entry.project(name: $0, changes: statusFirst(changes[$0]!)) }
        return [one(.yours, yours), one(.projects, projects), Section(kind: .maybe, groups: maybe),
                one(.unowned, unowned), one(.others, others), one(.jira, jira)].filter { !$0.groups.isEmpty }
    }

    private static func statusFirst(_ ps: [ProjectStatus.Proposal]) -> [ProjectStatus.Proposal] {
        ps.filter { $0.action == .status } + ps.filter { $0.action != .status }
    }

    /// The number beside Inbox: the user's own actions and the projects with changes. Not the ideas or other people's.
    static func needYou(_ sections: [Section]) -> Int {
        sections.filter { $0.kind == .yours || $0.kind == .projects }.reduce(0) { $0 + $1.entries.count }
    }

    /// "On track → At risk, and 5 more".
    static func changeLine(_ ps: [ProjectStatus.Proposal]) -> String {
        guard let first = ps.first else { return "" }
        return ps.count == 1 ? first.text : "\(first.text), and \(ps.count - 1) more"
    }

    static func count(_ groups: [Group]) -> Int { groups.reduce(0) { $0 + $1.entries.count } }
}

/// What to walk into a meeting with: last time, questions to ask, what's open with these people, terms.
struct PrepSheet: Equatable {
    struct Ask: Equatable, Hashable {
        var text: String
        var why: String
        var project: String?
        /// Other projects asking the same question (0.9.3: shown once, answered for all).
        var also: [String] = []
        /// The meeting an unasked question came from.
        var meetingID: UUID? = nil
        var projects: [String] { (project.map { [$0] } ?? []) + also }
    }
    var last: Meeting?
    var projects: [String]
    var open: [(meetingID: UUID, item: ActionItem)]
    var asks: [Ask]
    var terms: [GlossaryTerm]

    static func == (a: PrepSheet, b: PrepSheet) -> Bool {
        a.last?.id == b.last?.id && a.projects == b.projects && a.open.map(\.item.id) == b.open.map(\.item.id)
            && a.asks == b.asks && a.terms == b.terms
    }

    static func build(title: String, attendees: [String], meetings: [Meeting], projects pages: [ProjectStatus],
                      glossary: [GlossaryTerm]) -> PrepSheet {
        let key = MeetingLibrary.key(title)
        let series = meetings.filter { MeetingLibrary.key($0.title) == key }.sorted { $0.startedAt > $1.startedAt }
        let last = series.first
        // Projects: from the series' summaries, or a project named in the title.
        var projects: [String] = []
        for m in series.prefix(3) {
            for p in MeetingLibrary.projects(of: m) where !projects.contains(where: { MeetingLibrary.key($0) == MeetingLibrary.key(p) }) {
                projects.append(p)
            }
        }
        if projects.isEmpty {
            let words = Set(key.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init))
            projects = pages.map(\.name).filter { words.contains(MeetingLibrary.key($0)) }
        }
        let projectKeys = Set(projects.map(MeetingLibrary.key))
        let firstNames = attendees.compactMap { $0.split(separator: " ").first.map { $0.lowercased() } }.filter { $0.count > 2 }
        let seriesIDs = Set(series.map(\.id))
        var open: [(meetingID: UUID, item: ActionItem)] = []
        for m in meetings.sorted(by: { $0.startedAt > $1.startedAt }) {
            let inProject = MeetingLibrary.projects(of: m).contains { projectKeys.contains(MeetingLibrary.key($0)) }
            for a in m.actions ?? [] where !a.done && !a.isDismissed && !a.isMaybe {
                let text = (a.text + " " + (a.owner ?? "")).lowercased()
                let withThem = firstNames.contains { name in text.split(whereSeparator: { !$0.isLetter }).contains { $0 == name } }
                if seriesIDs.contains(m.id) || inProject || withThem { open.append((m.id, a)) }
            }
        }
        var asks: [Ask] = []
        for p in pages where projectKeys.contains(MeetingLibrary.key(p.name)) {
            for g in p.openGaps {
                // The same question from another project is shown once, with both names (0.9.3).
                if let i = asks.firstIndex(where: { GapMatch.similar($0.text, g) }) {
                    if !asks[i].projects.contains(p.name) { asks[i].also.append(p.name) }
                    asks[i].why = asks[i].projects.joined(separator: " and ") + " reports can't say yet"
                } else {
                    asks.append(Ask(text: g, why: "\(p.name) report can't say yet", project: p.name))
                }
            }
        }
        if let last {
            for q in MeetingTopics.unasked(last) where !asks.contains(where: { MeetingTopics.key($0.text) == MeetingTopics.key(q) }) {
                asks.append(Ask(text: q, why: "Not asked last time", project: projects.first, meetingID: last.id))
            }
        }
        let hay = ((last?.summary ?? "") + " " + series.prefix(3).map(\.title).joined(separator: " ")).lowercased()
        let terms = glossary.filter { t in
            let k = t.term.lowercased()
            return k.count > 1 && hay.range(of: "\\b\(NSRegularExpression.escapedPattern(for: k))\\b", options: .regularExpression) != nil
        }
        return PrepSheet(last: last, projects: projects, open: Array(open.prefix(8)), asks: Array(asks.prefix(6)),
                         terms: Array(terms.prefix(8)))
    }
}

/// What moved since yesterday, for Today.
enum DeskToday {
    struct Change: Identifiable, Equatable {
        enum Kind: Equatable { case status(ProjectStatus.Level), overdue, gap, decided }
        var id: String
        var kind: Kind
        var title: String
        var detail: String
        var project: String?
    }

    static func changes(projects: [ProjectStatus], meetings: [Meeting], now: Date = Date()) -> [Change] {
        let since = now.addingTimeInterval(-36 * 3600)
        var out: [Change] = []
        for p in projects {
            if let at = p.levelChangedAt, at >= since, p.level != .unknown {
                let was = p.previousLevel.map { $0 == .unknown ? "" : " (was \($0.words))" } ?? ""
                out.append(Change(id: "s-\(p.id)", kind: .status(p.level), title: "\(p.name) is \(p.level.words.lowercased())\(was)",
                                  detail: p.note.isEmpty ? "Changed \(at.formatted(.relative(presentation: .named)))" : StatusReport.firstSentence(p.note),
                                  project: p.name))
            }
            for d in p.items where d.kind == .decision && d.updatedAt >= since && !d.closed {
                out.append(Change(id: "d-\(d.id)", kind: .decided, title: "\(p.name): \(d.text)", detail: "Decided", project: p.name))
            }
        }
        let overdue = meetings.flatMap { m in (m.actions ?? []).filter { a in
            a.mine == true && !a.done && !a.isDismissed && !a.isMaybe
                && ActionDue.bucket(ActionDue.date(from: a.due, meetingDate: m.startedAt), now: now) == .overdue
        } }
        if !overdue.isEmpty {
            out.append(Change(id: "overdue", kind: .overdue,
                              title: overdue.count == 1 ? "1 of yours is overdue" : "\(overdue.count) of yours are overdue",
                              detail: overdue.prefix(2).map(\.text).joined(separator: " · "), project: nil))
        }
        for p in projects where !p.openGaps.isEmpty {
            out.append(Change(id: "g-\(p.id)", kind: .gap, title: "\(p.name) report can't say: \(p.openGaps[0])",
                              detail: p.openGaps.count > 1 ? "and \(p.openGaps.count - 1) more" : "Ask at the next \(p.name) meeting",
                              project: p.name))
        }
        return out
    }
}

/// Two questions that ask the same thing (most of their words shared), so they're shown once (0.9.3).
enum GapMatch {
    static func words(_ s: String) -> Set<String> {
        let stop: Set<String> = ["the", "and", "who", "what", "when", "will", "does", "from", "with", "that", "this", "are", "for", "now", "how", "why"]
        return Set(s.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init).filter { $0.count > 2 && !stop.contains($0) })
    }

    static func similar(_ a: String, _ b: String) -> Bool {
        if MeetingLibrary.key(a) == MeetingLibrary.key(b) { return true }
        let x = words(a), y = words(b)
        guard x.count >= 2, y.count >= 2 else { return false }
        return Double(x.intersection(y).count) / Double(min(x.count, y.count)) >= 0.6
    }
}

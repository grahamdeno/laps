import Foundation

/// What meetings produced that still needs a decision (0.8.5; laid out this way from 0.9.8): the user's own actions,
/// one line per project with changes, every Maybe idea by meeting, then what can wait. Derived from what's stored;
/// nothing is sent anywhere, and nothing is left out: a folded section says how many it holds.
enum Inbox {
    enum Entry: Identifiable, Equatable {
        case action(meetingID: UUID, item: ActionItem)
        /// Everything waiting on one project, decided together or line by line.
        case project(name: String, changes: [ProjectStatus.Proposal])
        /// A Jira item whose date needs a question (0.9.5).
        case jira(JiraNudge)

        var id: String {
            switch self {
            case .action(_, let a): return "a-" + a.id.uuidString
            case .project(let name, _): return "p-" + name
            case .jira(let n): return "j-" + n.id
            }
        }

        var text: String {
            switch self {
            case .action(_, let a): return a.text
            case .project(let name, _): return name
            case .jira(let n): return "\(n.key) \(n.summary)"
            }
        }
    }

    /// Entries under one heading. Only Maybe has headings: its meetings.
    struct Group: Identifiable, Equatable {
        var id: String
        var title = ""
        var date: Date?
        var entries: [Entry]
    }

    struct Section: Identifiable, Equatable {
        enum Kind: String { case yours, underway, projects, maybe, unowned, others, jira }
        var kind: Kind
        var groups: [Group]

        var id: String { kind.rawValue }
        var entries: [Entry] { groups.flatMap(\.entries) }
        /// Folded until the user opens it. Maybe stays in sight until the product owner decides (2026-12-31).
        var foldable: Bool { kind == .unowned || kind == .others || kind == .jira }

        var title: String {
            switch kind {
            case .yours: return "Yours"
            case .underway: return "Under way"
            case .projects: return "Project changes"
            case .maybe: return "Maybe"
            case .unowned: return "Nobody named"
            case .others: return "Other people's actions"
            case .jira: return "Jira dates to check"
            }
        }
    }

    /// Actions and Maybe ideas from the last two weeks not yet decided, newest meeting first; every project change
    /// waiting to be confirmed; and Jira's questions, which change with an import, not with a meeting.
    static func sections(meetings: [Meeting], projects: [ProjectStatus], decided: Set<UUID>, jira: [JiraNudge] = [],
                         handoffs: [Handoff] = [],
                         now: Date = Date(), days: Double = 14) -> [Section] {
        let since = now.addingTimeInterval(-days * 24 * 3600)
        var yours: [Entry] = [], unowned: [Entry] = [], others: [Entry] = []
        var maybe: [Group] = []
        // Handed off by email: in sight until it's done, whatever its meeting's date (0.10).
        let handed = Set(handoffs.map(\.id))
        for m in meetings.filter({ $0.startedAt >= since }).sorted(by: { $0.startedAt > $1.startedAt }) {
            var ideas: [Entry] = []
            for a in m.actions ?? [] where !a.done && !a.isDismissed && !decided.contains(a.id) && !handed.contains(a.id) {
                let e = Entry.action(meetingID: m.id, item: a)
                if a.isMaybe { ideas.append(e) }
                else if a.mine == true { yours.append(e) }
                else if (a.owner ?? "").trimmingCharacters(in: .whitespaces).isEmpty { unowned.append(e) }
                else { others.append(e) }
            }
            if !ideas.isEmpty { maybe.append(Group(id: m.id.uuidString, title: m.title, date: m.startedAt, entries: ideas)) }
        }
        func one(_ kind: Section.Kind, _ entries: [Entry]) -> Section {
            Section(kind: kind, groups: entries.isEmpty ? [] : [Group(id: kind.rawValue, entries: entries)])
        }
        let underway: [Entry] = handoffs.map { Entry.action(meetingID: $0.meetingID, item: $0.item) }
        return [one(.yours, yours), one(.underway, underway), one(.projects, projectEntries(projects)), Section(kind: .maybe, groups: maybe),
                one(.unowned, unowned), one(.others, others), one(.jira, jira.map(Entry.jira))].filter { !$0.groups.isEmpty }
    }

    /// Projects whose status moved come first, then the newest change; a status move leads its project's lines.
    private static func projectEntries(_ projects: [ProjectStatus]) -> [Entry] {
        func moved(_ p: ProjectStatus) -> Bool { p.proposals.contains { $0.action == .status } }
        func newest(_ p: ProjectStatus) -> Date { p.proposals.map(\.date).max() ?? .distantPast }
        return projects.filter { !$0.proposals.isEmpty }
            .sorted { a, b in
                if moved(a) != moved(b) { return moved(a) }
                return newest(a) != newest(b) ? newest(a) > newest(b) : a.name < b.name
            }
            .map { p in
                .project(name: p.name, changes: p.proposals.filter { $0.action == .status } + p.proposals.filter { $0.action != .status })
            }
    }

    /// The number beside Inbox: the user's own actions and the projects with changes, not ideas or other people's.
    static func needYou(_ sections: [Section]) -> Int {
        sections.filter { $0.kind == .yours || $0.kind == .projects }.reduce(0) { $0 + $1.entries.count }
    }

    /// "1 needs you", "4 need you".
    static func needWords(_ n: Int) -> String { n == 1 ? "1 needs you" : "\(n) need you" }

    /// "On track → At risk, and 5 more".
    static func changeLine(_ lines: ChangeLines) -> String {
        guard let text = (lines.first + lines.smaller).first?.main.text else { return "" }
        guard lines.count > 1 else { return text }
        return "\(text.hasSuffix(".") ? String(text.dropLast()) : text), and \(lines.count - 1) more"
    }
}

extension MeetingStore {
    var inbox: [Inbox.Section] {
        once("inbox\(Self.tellsHoldups)") { followed(Inbox.sections(meetings: keptMeetings, projects: projects, decided: Set(ranking.decided), jira: jiraNudges, handoffs: handoffs)) }
    }

    /// Without what the user doesn't follow (0.37). It stays undecided, so following a project again brings it back.
    private func followed(_ all: [Inbox.Section]) -> [Inbox.Section] {
        guard follow.isOn else { return all }
        return all.map { s in
            var s = s
            for i in s.groups.indices {
                s.groups[i].entries.removeAll { e in
                    switch e {
                    case .action(let m, let a): return s.kind != .underway && meeting(m).map { !follows(a, in: $0) } == true
                    case .project(let name, _): return follow.level(name) == .nothing
                    case .jira: return false
                    }
                }
            }
            s.groups.removeAll { $0.entries.isEmpty }
            return s
        }.filter { !$0.groups.isEmpty }
    }
}

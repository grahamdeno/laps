import Foundation

// Work for a whole team, not one project (0.44, drawing and saved data approved 2026-12-28). It's kept where a project's name goes: an action's, or a meeting's,
// `project` holds the team's name, and the team's own page holds its risks, dates and questions. No new field in any file.

enum WholeTeam {
    /// The team a meeting looks like it's for: named in its title, else the one most of the people on the invite are in.
    static func guess(title: String, attendees: [String], areas: [FunctionalArea]) -> FunctionalArea? {
        let words = Subject.Words(title)
        if let a = areas.filter({ words.name($0.id) }).max(by: { $0.id.count < $1.id.count }) { return a }
        let there = Set(attendees.map(KnowHow.plain))
        let n = areas.map { a in (area: a, count: Set(a.everyone.map(KnowHow.plain)).intersection(there).count) }.sorted { $0.count > $1.count }
        guard let first = n.first, first.count >= 3, n.count < 2 || first.count > n[1].count else { return nil }
        return first.area
    }

    /// A meeting that's usually about a team's work as a whole, by its name.
    static func soundsLikeIt(_ title: String) -> Bool {
        title.range(of: #"(?i)\b(sprint|planning|stand-?up|daily|retro(spective)?|refinement|grooming|backlog|team (sync|meeting)|all.?hands)\b"#, options: .regularExpression) != nil
    }

    /// Where one line of a team's meeting goes: the project the AI put it on or its own words name, else the team.
    static func place(_ text: String, said: String?, projects: [ProjectStatus], team: String) -> String {
        if let s = said, let p = projects.first(where: { $0.matches(s) }) { return p.name }
        if said != nil { return team }
        return projects.first { p in ([p.name] + p.aliases).contains { Subject.names($0, in: text) } }?.name ?? team
    }

    /// Added to the summary call when the meeting is a team's.
    static func summaryRule(_ team: String) -> String {
        """

        THIS MEETING IS FOR A WHOLE TEAM: \(team) (the reader said so). It can cover many projects.
        Under PROJECTS list \(team) first, then every project that work was agreed or decided for, at most 6, one per line.
        For each line under ACTIONS and MAYBE add a sixth field after the functional area: the one project from PAST PROJECTS the work is for, spelled exactly as listed, \
        or "team" when it is for the team itself (its sprint, its people, how it works) or for no single project.

        """
    }

    /// Added to the status call for a team's own page.
    static func statusRule(_ team: String, projects: [String]) -> String {
        """

        THIS PAGE IS A TEAM, NOT A PROJECT: \(team). Keep only what is for the team as a whole: its sprints, its people, how it works, and dates, risks, decisions and questions \
        that belong to no single project. Anything about one project (\(projects.prefix(20).joined(separator: ", "))) is kept on that project's page, so leave it out here. \
        "status" is "unknown" unless the record says how the team itself stands.

        """
    }
}

@MainActor
extension MeetingStore {
    /// The team a name is, if it's one of the user's.
    func wholeTeam(_ name: String?) -> FunctionalArea? { knowHow.area(named: name) }

    private func seriesKey(_ m: Meeting) -> String { MeetingLibrary.key(MeetingLibrary.seriesName(m) ?? m.title) }
    private func notTeamKey(_ m: Meeting) -> String { "never:teamseries:" + seriesKey(m) }

    /// The team this meeting is for: the user said so, here or the last time it met.
    func team(for m: Meeting) -> FunctionalArea? {
        if let p = m.project, !p.isEmpty { return wholeTeam(p) }
        guard !learned.isSettled(notTeamKey(m)), MeetingLibrary.seriesName(m) != nil else { return nil }
        let k = seriesKey(m)
        let last = keptMeetings.filter { $0.id != m.id && $0.project != nil && !$0.isOwn && seriesKey($0) == k }.max { $0.startedAt < $1.startedAt }
        return last.flatMap { wholeTeam($0.project) }
    }

    /// One question on the meeting's page, asked once for a series.
    func teamQuestion(_ m: Meeting) -> FunctionalArea? {
        guard m.summary != nil, !m.isDeleted, !m.isOwn, m.project == nil, !knowHow.areas.isEmpty, !learned.isSettled(notTeamKey(m)) else { return nil }
        guard MeetingLibrary.projects(of: m).count > 1 || WholeTeam.soundsLikeIt(m.title) else { return nil }
        return WholeTeam.guess(title: m.title, attendees: m.attendees ?? [], areas: knowHow.areas)
    }

    func notWholeTeam(_ m: Meeting) { settleOrder(notTeamKey(m), label: "\(MeetingLibrary.seriesName(m) ?? m.title) is about projects") }

    /// A team's own page, made when something is first put on it.
    func makeTeamPage(_ name: String?) {
        guard projectsReady, let a = wholeTeam(name), project(named: a.name) == nil else { return }
        saveProject(ProjectStatus(name: a.name, updatedAt: Date()))
    }

    /// The meeting is for the whole team: what names a project goes to that project, the rest to the team. One Undo.
    func setWholeTeam(_ id: UUID, _ name: String) {
        guard var m = meeting(id), let a = wholeTeam(name) else { return }
        makeTeamPage(a.name)
        let was = m
        m.project = a.name
        let pages = products
        m.actions = m.actions?.map { x in
            guard x.project == nil else { return x }
            var y = x
            y.project = WholeTeam.place(x.text, said: nil, projects: pages, team: a.name)
            return y
        }
        let now = m
        save(m)
        UndoCenter.shared.record("\(m.title) is for \(a.name)") { [weak self] in
            guard let self, var back = self.meeting(id) else { return }
            if back.project == now.project { back.project = was.project }
            for i in (back.actions ?? []).indices {
                guard let x = back.actions?[i], let before = was.actions?.first(where: { $0.id == x.id }), let after = now.actions?.first(where: { $0.id == x.id }), x.project == after.project else { continue }
                back.actions?[i].project = before.project
            }
            self.save(back)
        }
        Task { await StatusUpdater.update(meetingID: id, store: self) }
    }

    /// Before its summary is written, a meeting takes the team its series is for.
    func takeSeriesTeam(_ id: UUID) {
        guard var m = meeting(id), m.project == nil, let a = team(for: m) else { return }
        makeTeamPage(a.name)
        m.project = a.name
        save(m)
    }

    /// Open work for the team itself, and its work on projects, by the user's project order and then by date.
    func teamWork(_ a: FunctionalArea) -> (own: [(meeting: Meeting, item: ActionItem)], projects: [(name: String, items: [(meeting: Meeting, item: ActionItem)])]) {
        let open = keptMeetings.flatMap { m in (m.actions ?? []).filter { !$0.done && !$0.isDismissed && !$0.isMaybe }.map { (meeting: m, item: $0) } }
        func date(_ x: (meeting: Meeting, item: ActionItem)) -> Date { ActionDue.date(from: x.item.due, meetingDate: x.meeting.startedAt) ?? .distantFuture }
        let own = open.filter { $0.item.counts(toward: a.name, in: $0.meeting) }.sorted { date($0) < date($1) }
        let mine = Set(own.map(\.item.id))
        var groups: [String: [(meeting: Meeting, item: ActionItem)]] = [:]
        for x in open where !mine.contains(x.item.id) && knowHow.area(for: x.item.text, tagged: x.item.area)?.id == a.id {
            groups[x.item.projects(in: x.meeting).first.flatMap { project(named: $0)?.name } ?? "", default: []].append(x)
        }
        let order = productsInOrder.map(\.name)
        var names: [String] = order.filter { groups[$0] != nil }
        names += groups.keys.filter { !order.contains($0) && !$0.isEmpty }.sorted()
        if groups[""] != nil { names.append("") }
        var out: [(name: String, items: [(meeting: Meeting, item: ActionItem)])] = []
        for n in names { out.append((name: n, items: (groups[n] ?? []).sorted { date($0) < date($1) })) }
        return (own: own, projects: out)
    }

    /// Teams first, then projects in the user's order: where an item can go.
    var placesForWork: (teams: [String], projects: [String]) { (knowHow.areas.map(\.name), productsInOrder.map(\.name)) }
}

import Foundation

/// After a meeting, what was said becomes where things stand (0.12): one project at a time, its changes and actions together, with one
/// "That's right". The status is asked by itself, because it's the line others act on.
enum Settle {
    enum Source: Hashable {
        case meeting(UUID)
        case project(String)
        /// Everything that needs the user, as the badge counts it.
        case all
    }

    struct Act: Identifiable, Equatable {
        var meetingID: UUID
        var item: ActionItem
        var id: UUID { item.id }
    }

    struct Step: Identifiable, Equatable {
        /// The project, or nil for actions about no project with a page.
        var project: String?
        var changes: [ProjectStatus.Proposal]
        var actions: [Act]
        var id: String { project ?? "-" }
        /// The status change, asked by itself.
        var status: ProjectStatus.Proposal? { changes.last { $0.action == .status } }
        var others: [ProjectStatus.Proposal] { changes.filter { $0.action != .status } }
    }

    /// `actions`: the ones to go through. Each lands on the first project it counts toward that has a page; the rest come last.
    static func steps(_ source: Source, projects: [ProjectStatus], actions: [(meeting: Meeting, item: ActionItem)]) -> [Step] {
        var out: [Step] = []
        for p in projects.sorted(by: { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }) {
            let changes: [ProjectStatus.Proposal]
            switch source {
            case .meeting(let id): changes = p.proposals.filter { $0.meetingID == id }
            case .project(let name): changes = p.matches(name) ? p.proposals : []
            case .all: changes = p.proposals
            }
            if !changes.isEmpty { out.append(Step(project: p.name, changes: changes, actions: [])) }
        }
        var loose: [Act] = []
        for a in actions {
            let names = a.item.projects(in: a.meeting)
            let act = Act(meetingID: a.meeting.id, item: a.item)
            if let page = projects.first(where: { p in names.contains { p.matches($0) } }) {
                if case .project(let only) = source, !page.matches(only) { continue }
                if let i = out.firstIndex(where: { $0.project == page.name }) { out[i].actions.append(act) }
                else { out.append(Step(project: page.name, changes: [], actions: [act])) }
            } else if case .project = source { continue } else { loose.append(act) }
        }
        // Projects whose status may move come first.
        out = out.enumerated().sorted { a, b in
            let x = a.element.status != nil, y = b.element.status != nil
            return x != y ? x : a.offset < b.offset
        }.map(\.element)
        if !loose.isEmpty { out.append(Step(project: nil, changes: [], actions: loose)) }
        return out
    }
}

extension MeetingStore {
    /// What's left to go through. For a meeting, all its actions; otherwise the user's own, as the Inbox counts them.
    func settleSteps(_ source: Settle.Source) -> [Settle.Step] {
        if case .all = source { return once("settle") { workOutSteps(source).filter { $0.project.map { follow.level($0) != .nothing } ?? true } } }
        return workOutSteps(source)
    }
    private func workOutSteps(_ source: Settle.Source) -> [Settle.Step] {
        let decided = Set(ranking.decided)
        func waiting(_ a: ActionItem) -> Bool { !a.done && !a.isDismissed && !a.isMaybe && !decided.contains(a.id) }
        var list: [(meeting: Meeting, item: ActionItem)] = []
        if case .meeting(let id) = source {
            if let m = meeting(id) { list = (m.actions ?? []).filter(waiting).map { (meeting: m, item: $0) } }
        } else {
            let handed = Set(handoffs.map(\.id))
            let since = Date().addingTimeInterval(-14 * 86_400)
            for m in keptMeetings.filter({ $0.startedAt >= since }).sorted(by: { $0.startedAt > $1.startedAt }) {
                list += (m.actions ?? []).filter { waiting($0) && $0.mine == true && !handed.contains($0.id) }.map { (meeting: m, item: $0) }
            }
        }
        return Settle.steps(source, projects: projects, actions: list)
    }

    /// Actions from this meeting, or the last two weeks, that nobody has: going through it isn't over while there are some (0.29).
    func nobodyHas(_ source: Settle.Source) -> [Settle.Act] {
        let since = Date().addingTimeInterval(-14 * 86_400)
        let from: [Meeting]
        if case .meeting(let id) = source { from = meeting(id).map { [$0] } ?? [] } else { from = keptMeetings.filter { $0.startedAt >= since }.sorted { $0.startedAt > $1.startedAt } }
        return from.flatMap { m in
            (m.actions ?? []).filter { a in
                !a.done && !a.isDismissed && !a.isMaybe && a.mine != true
                    && ["", "unknown", "none"].contains((a.owner ?? "").trimmingCharacters(in: .whitespaces).lowercased())
            }.map { Settle.Act(meetingID: m.id, item: $0) }
        }
    }

    /// "That's right" on one project: the lines in sight are confirmed and the actions kept or dropped, with one Undo.
    /// How a project stands, answered by itself: what Jonas heard, what it was, or something else.
    func answerStatus(_ l: ProjectStatus.Level, _ p: ProjectStatus.Proposal, _ page: ProjectStatus) {
        let was = page.levelSetByUser == true ? page.level : (p.previousLevel ?? .unknown)
        if l == (p.newLevel ?? page.level) { changeProject("Status: \(l.words)", from: page, to: StatusBook.confirm(p.id, in: page)) }
        else if l == was { changeProject("Kept \(was.words)", from: page, to: StatusBook.reject(p.id, in: page)) }
        else {
            UndoCenter.shared.together("Status: \(l.words)") {
                changeProject("Status", from: page, to: StatusBook.reject(p.id, in: page))
                setStatus(l, reason: "", in: page.name)
            }
        }
    }

    /// A meeting that ended in the last two hours and still has something to say yes to (0.62).
    func justEnded(_ now: Date) -> (meeting: Meeting, steps: [Settle.Step])? {
        let away = UserDefaults.standard.string(forKey: "endedLater") ?? ""
        guard let m = keptMeetings.filter({ !$0.isOwn && $0.given == nil && $0.summary != nil && $0.endedAt.map { $0 <= now && now.timeIntervalSince($0) < 2 * 3600 } == true }).max(by: { $0.startedAt < $1.startedAt }),
              m.id.uuidString != away else { return nil }
        let steps = settleSteps(.meeting(m.id))
        return steps.isEmpty ? nil : (m, steps)
    }

    func settle(_ step: Settle.Step, lines: [ChangeLines.Line], dropping dropped: Set<UUID>) {
        let kept = step.actions.filter { !dropped.contains($0.id) }.count
        var said = lines.isEmpty ? [] : [lines.count == 1 ? "1 change" : "\(lines.count) changes"]
        if kept > 0 { said.append(kept == 1 ? "1 action" : "\(kept) actions") }
        UndoCenter.shared.together("\(step.project ?? "Actions"): \(said.isEmpty ? "dropped \(dropped.count)" : NextStep.list(said) + " kept")") {
            if let name = step.project, let page = project(named: name) { confirmLines(page, lines) }
            for (mid, acts) in Dictionary(grouping: step.actions, by: \.meetingID) {
                keepActions(mid, dropping: dropped, only: Set(acts.map(\.id)))
            }
        }
    }
}

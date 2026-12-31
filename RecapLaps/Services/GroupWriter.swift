import Foundation

/// Sorts a project's page into its groups (0.75): when the page is opened and there are none yet, and once a day after it changed. One AI call each time; nothing on the page itself changes.
@MainActor
final class GroupWriter: ObservableObject {
    static let shared = GroupWriter()
    @Published private(set) var writing: String?
    @Published private(set) var problem: String?

    private static func tries(_ id: String) -> Int {
        let t = UserDefaults.standard.dictionary(forKey: "groupTries") as? [String: String] ?? [:]
        guard let p = t[id]?.split(separator: "|"), p.count == 2, String(p[0]) == TodayLog.day() else { return 0 }
        return Int(p[1]) ?? 0
    }
    private static func tried(_ id: String) {
        var t = UserDefaults.standard.dictionary(forKey: "groupTries") as? [String: String] ?? [:]
        t[id] = "\(TodayLog.day())|\(tries(id) + 1)"
        UserDefaults.standard.set(t, forKey: "groupTries")
    }

    func writeIfDue(_ name: String, _ store: MeetingStore, now: Date = Date()) async {
        guard !Demo.isOn, !Features.paused, store.workReady, writing == nil, let p = store.project(named: name), !store.knowHow.isTeam(p), Self.tries(p.id) < 2 else { return }
        if let m = store.projectMap(name) { guard p.updatedAt > m.madeAt, now.timeIntervalSince(m.madeAt) > 12 * 3600 else { return } }
        guard store.groupFacts(p).refs.count >= GroupPrompt.least else { return }
        await UsageNow.$byItself.withValue(true) { await write(name, store, now: now) }
    }

    func write(_ name: String, _ store: MeetingStore, now: Date = Date()) async {
        guard writing == nil, !Demo.isOn, let p = store.project(named: name) else { return }
        guard let client = ClaudeClient.current(deep: true) else { problem = ClaudeError.noKey.userMessage; return }
        let facts = store.groupFacts(p)
        guard !facts.refs.isEmpty else { return }
        writing = p.id; problem = nil
        defer { writing = nil }
        Self.tried(p.id)
        let was = store.projectMap(name)?.changedAt
        do {
            let reply = try await client.send(BriefRequest(instructions: GroupPrompt.rules, background: store.dayBackground, meetingSoFar: facts.text, ask: "Sort the page.", maxTokens: 7000, mustBeComplete: true), onText: { _ in })
            store.used("day", calls: 1)
            guard let m = GroupPrompt.read(reply, facts: facts, page: p.id, now: now) else { problem = "The groups didn\u{2019}t come back right. Try again."; return }
            // Something the user changed meanwhile stands.
            guard store.projectMap(name)?.changedAt == was else { return }
            store.changeWork { b in b.maps.removeAll { $0.id == m.id }; b.maps.append(m) }
            Platform.announce("\(p.name) is sorted into groups")
        } catch { problem = ClaudeClient.message(for: error) }
    }
}

/// One thing in a group, as it is right now.
enum GroupThing: Identifiable {
    case item(ProjectStatus.Item, Date?), action(RankedActions.Row), gap(String), ticket(JiraItem)
    var id: String { ref }
    var ref: String {
        switch self {
        case .item(let i, _): return "item:" + i.id.uuidString
        case .action(let r): return "action:" + r.id.uuidString
        case .gap(let g): return "gap:" + MeetingLibrary.key(g)
        case .ticket(let t): return "jira:" + t.key
        }
    }
    var kind: ProjectStatus.Kind? { if case .item(let i, _) = self { return i.kind } else { return nil } }
    var title: String {
        switch self {
        case .item(let i, _): return i.kind == .milestone ? ProjectLine.title(i.text) : i.text
        case .action(let r): return r.item.text
        case .gap(let g): return g
        case .ticket(let t): return t.summary
        }
    }
    var due: Date? { switch self { case .item(_, let d): return d; case .action(let r): return r.input.due; case .ticket(let t): return t.targetEnd; case .gap: return nil } }
}

@MainActor
extension MeetingStore {
    func projectMap(_ name: String) -> ProjectMap? { project(named: name).flatMap { p in work.maps.first { $0.id == p.id } } }

    /// Everything open on the page, by its handle.
    func groupThings(_ p: ProjectStatus) -> [String: GroupThing] {
        once("groups|" + p.id) {
            var out: [String: GroupThing] = [:]
            func add(_ t: GroupThing) { out[t.ref] = t }
            for r in MilestoneOrder.rows(p.open(.milestone).filter { $0.outOfPlan != true && follows($0, on: p) }) { add(.item(r.item, r.due)) }
            for i in p.open(.risk) where i.outOfPlan != true && i.column != .resolved && follows(i, on: p) { add(.item(i, nil)) }
            for i in p.open(.ask) + p.open(.decision) { add(.item(i, nil)) }
            for r in rankedActions(for: p.name) { add(.action(r)) }
            for g in p.openGaps { add(.gap(g)) }
            if let j = jiraProject(forPage: p.name) { for t in jira.items where t.project == j && t.type == "Epic" && !t.isDone { add(.ticket(t)) } }
            return out
        }
    }

    func groupFacts(_ p: ProjectStatus) -> GroupFacts {
        var f = GroupFacts()
        let all = groupThings(p)
        func who(_ s: String?) -> String { (s ?? "").isEmpty ? "Nobody" : isMe(s ?? "") ? "you" : TeamName.owner(s ?? "") }
        func day(_ d: Date?) -> String { d.map { $0.formatted(.dateTime.month(.wide).day()) } ?? "no date" }
        func words(_ s: String) -> String { shortNames(String(s.prefix(260)).replacingOccurrences(of: "\n", with: " ")) }
        f.meetings = Array(Set(p.meetingIDs))
        f.text = "PROJECT: \(p.name). \(p.level.words). Today is \(day(Date())).\n"
        if let m = work.maps.first(where: { $0.id == p.id }), !m.groups.isEmpty {
            f.text += "\nGROUPS NOW:\n"
            for (n, g) in m.groups.enumerated() { f.groups["G\(n + 1)"] = g; f.text += "G\(n + 1) \(g.name)\(g.named == true ? " (the reader\u{2019}s own name)" : "")\n" }
        }
        // As the user put them: where each one is now.
        let now = work.maps.first { $0.id == p.id }
        func place(_ ref: String) -> String { now?.groups.firstIndex { $0.refs.contains(ref) }.map { " [in G\($0 + 1)]" } ?? "" }
        func list(_ head: String, _ letter: String, _ things: [GroupThing], _ say: (GroupThing) -> String) {
            guard !things.isEmpty else { return }
            f.text += "\n\(head):\n"
            for t in things { f.add(letter, t.ref, words(say(t)) + place(t.ref)) }
        }
        let things = Array(all.values)
        let items = things.compactMap { t -> (ProjectStatus.Item, Date?)? in if case .item(let i, let d) = t { return (i, d) } else { return nil } }
        func of(_ k: ProjectStatus.Kind) -> [GroupThing] { items.filter { $0.0.kind == k }.sorted { ($0.1 ?? .distantFuture, $1.0.updatedAt) < ($1.1 ?? .distantFuture, $0.0.updatedAt) }.map { .item($0.0, $0.1) } }
        func item(_ t: GroupThing) -> ProjectStatus.Item? { if case .item(let i, _) = t { return i } else { return nil } }
        list("DATES", "M", Array(of(.milestone).prefix(60))) { t in "\(t.title), \(day(t.due))\(item(t)?.isFirm == true ? "" : ", not confirmed"). \(who(item(t)?.holder)) has it" }
        list("OPEN ACTIONS", "A", rankedActions(for: p.name).prefix(110).map { .action($0) }) { t in if case .action(let r) = t { return "\(r.item.mine == true ? "you" : who(r.item.owner)): \(r.item.text), \(day(r.input.due))" } else { return "" } }
        list("RISKS", "R", Array(of(.risk).prefix(60))) { t in "\(t.title). \(who(item(t)?.holder)) has it" }
        list("HELP NEEDED", "H", Array(of(.ask).prefix(20))) { $0.title }
        list("NOT KNOWN YET", "Q", p.openGaps.prefix(20).map { .gap($0) }) { $0.title }
        list("TICKETS (epics)", "J", things.filter { if case .ticket = $0 { return true } else { return false } }.sorted { $0.ref < $1.ref }.prefix(40).map { $0 }) { t in if case .ticket(let j) = t { return "\(j.summary), \(j.status), \(day(j.targetEnd))" } else { return "" } }
        list("DECIDED, the newest", "D", of(.decision).compactMap { item($0) }.sorted { $0.updatedAt > $1.updatedAt }.prefix(40).map { .item($0, nil) }) { $0.title }
        return f
    }

    /// The group an action, a date, a risk or a question is in: its project's page and which.
    func group(ofRef ref: String, on project: String) -> ProjectGroup? { projectMap(project)?.group(of: ref) }
    func group(of m: Matter) -> ProjectGroup? {
        guard !m.project.isEmpty, let map = projectMap(m.project) else { return nil }
        return m.refs.lazy.compactMap { r in
            map.group(of: r.kind == "action" ? "action:" + r.id : r.kind == "question" ? "gap:" + MeetingLibrary.key(r.id) : r.kind == "ticket" ? "jira:" + r.id : "item:" + r.id)
        }.first
    }

    private func changeMap(_ project: String, _ label: String, _ change: (inout ProjectMap) -> Void) {
        guard let was = projectMap(project) else { return }
        changeWork { b in if let i = b.maps.firstIndex(where: { $0.id == was.id }) { change(&b.maps[i]) } }
        UndoCenter.shared.record(label) { [weak self] in
            self?.changeWork { b in if let i = b.maps.firstIndex(where: { $0.id == was.id }) { var back = was; back.changedAt = Date(); b.maps[i] = back } }
        }
    }
    func renameGroup(_ id: UUID, _ name: String, on project: String) { changeMap(project, "Renamed the group") { $0.rename(id, name) } }
    func moveToGroup(_ ref: String, _ id: UUID, on project: String) {
        let to = projectMap(project)?.groups.first { $0.id == id }?.name ?? "another group"
        changeMap(project, "Moved to \(to)") { $0.move(ref, to: id) }
    }
}

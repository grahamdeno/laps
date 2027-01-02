import Foundation

/// What the user follows (0.37, approved 2026-12-28): work by their people, and everything on projects they answer for. The rest stays in the meetings' records, one tap
/// away; nothing is deleted or left out of a summary.
struct Follow: Equatable {
    enum Level: String, CaseIterable {
        case everything, people, nothing
        var words: String {
            switch self {
            case .everything: return "Everything"
            case .people: return "My people"
            case .nothing: return "Nothing"
            }
        }
    }

    /// `KnowHow.plain` of each name.
    var people: Set<String> = []
    /// Only pages the user chose something for; the rest are everything.
    var levels: [String: Level] = [:]
    /// Work they don't follow that holds up what they do is still shown.
    var holdups = true

    var isOn: Bool { levels.values.contains { $0 != .everything } }
    func level(_ project: String) -> Level { levels[ProjectStatus.key(project)] ?? .everything }
    func isMine(_ name: String?) -> Bool {
        guard let name, !name.isEmpty else { return false }
        // "Dana and Ravi": one of them is enough.
        return ([name] + name.components(separatedBy: " and ")).contains { people.contains(KnowHow.plain($0)) }
    }

    /// `projects`: the ones it counts toward, by their pages' names. On none, or on one the user answers for, it's followed.
    func shows(owner: String?, mine: Bool, projects: [String], waitingOn: String? = nil) -> Bool {
        if !isOn || mine { return true }
        let on = projects.map(level)
        if on.isEmpty || on.contains(.everything) { return true }
        if on.contains(.people), isMine(owner) { return true }
        return holdups && isMine(waitingOn)
    }
}

extension MeetingStore {
    static let holdupsKey = "followHoldups"
    static var tellsHoldups: Bool {
        get { UserDefaults.standard.object(forKey: holdupsKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: holdupsKey) }
    }

    /// The user's people: the ones they chose, else everyone in their own team.
    var myPeople: [String] {
        if let chosen = knowHow.myPeople { return chosen }
        let me = AppSettings.userName
        guard !me.isEmpty else { return [] }
        var seen = Set<String>()
        return knowHow.area(of: me).flatMap(\.everyone).filter { !isMe($0) && seen.insert(KnowHow.plain($0)).inserted }
    }

    var follow: Follow {
        once("follow\(Self.tellsHoldups)") {
            var f = Follow(people: Set(self.myPeople.map(KnowHow.plain)), holdups: Self.tellsHoldups)
            // On hold or finished (0.84): nothing about it comes up until it's brought back.
            for p in self.projects { if p.isResting { f.levels[p.id] = .nothing } else if let l = p.follow.flatMap(Follow.Level.init(rawValue:)) { f.levels[p.id] = l } }
            return f
        }
    }

    func follows(_ a: ActionItem, in m: Meeting, waitingOn: String? = nil) -> Bool {
        follow.shows(owner: a.owner, mine: a.mine == true, projects: a.projects(in: m).compactMap { project(named: $0)?.name }, waitingOn: waitingOn)
    }

    /// A risk or date on a page: by who has it, or because something of theirs waits on it.
    func follows(_ i: ProjectStatus.Item, on page: ProjectStatus) -> Bool {
        let f = follow, owned = !(i.roamOwner ?? "").isEmpty
        if f.shows(owner: i.roamOwner, mine: owned && isMe(i.roamOwner ?? ""), projects: [page.name]) { return true }
        guard f.holdups else { return false }
        let id = "item:" + i.id.uuidString
        return page.needs.contains { n in
            guard n.to == id, n.state == .yes, let first = page.items.first(where: { "item:" + $0.id.uuidString == n.from }) else { return false }
            return f.isMine(first.roamOwner) || !(first.roamOwner ?? "").isEmpty && isMe(first.roamOwner ?? "")
        }
    }

    /// A question: on a project where only their people count, when one of them could answer it.
    func follows(_ q: OpenQuestion) -> Bool {
        let f = follow
        guard f.isOn else { return true }
        let on = q.projects.isEmpty ? [answerPage(q)].compactMap { $0 } : q.projects
        if f.shows(owner: nil, mine: false, projects: on) { return true }
        return on.contains { f.level($0) == .people } && whoCanAnswer(q).contains { f.isMine($0.name) || isMe($0.name) }
    }

    /// Open actions the user doesn't follow, in their order (0.37).
    var notFollowed: [RankedActions.Row] {
        guard follow.isOn else { return [] }
        return once("notFollowed\(Self.tellsHoldups)") {
            let r = RankedActions(store: self, mineOnly: false)
            return r.list.compactMap { r.rows[$0] }.filter { !self.follows($0.item, in: $0.meeting, waitingOn: $0.input.waitingOn) }
        }
    }

    func setFollow(_ level: Follow.Level, for name: String) {
        editProject(name, label: "\(name): \(level.words.lowercased())") { $0.follow = level == .everything ? nil : level.rawValue }
    }

    func setMyPeople(_ names: [String]) {
        let was = knowHow.myPeople
        guard names != myPeople || was == nil else { return }
        changeKnowHow { $0.myPeople = names }
        UndoCenter.shared.record("Changed your people") { [weak self] in self?.changeKnowHow { $0.myPeople = was } }
    }

    /// For the AI, with the order of the projects: what to lead with. Empty until the user chooses something.
    var followText: String {
        let f = follow
        guard f.isOn else { return "" }
        let team = myPeople.prefix(30).map(TeamName.short).joined(separator: ", ")
        let lines = projects.compactMap { p -> String? in
            switch f.level(p.name) {
            case .everything: return nil
            case .people: return "\(p.name): only what their people do"
            case .nothing: return "\(p.name): nothing, unless they ask"
            }
        }
        return "WHAT THE READER FOLLOWS (their own choice). Their people: \(team.isEmpty ? "none named" : team). Everything on their projects, except: \(lines.joined(separator: "; ")). "
            + "Lead with what they follow, and keep the rest to a line. Never leave anything out of a summary's lists or a status update for this reason.\n"
    }
}

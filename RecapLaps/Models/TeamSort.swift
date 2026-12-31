import Foundation

/// People in no team, and the team each most likely belongs to with the reason (0.43, drawing approved 2026-12-28). Worked out on the device; nobody is placed until the user says so.
enum TeamSort {
    struct Someone: Equatable, Identifiable { var name: String; var why: String; var id: String { KnowHow.plain(name) } }

    /// The team whose lead someone is in small meetings with most: at least 3, and twice as often as any other lead.
    static func met(_ person: String, invites: [[String]], leads: [(team: String, lead: String)]) -> (team: String, lead: String, times: Int)? {
        let k = KnowHow.plain(person)
        let theirs = invites.filter { $0.count <= 8 }.map { Set($0.map(KnowHow.plain)) }.filter { $0.contains(k) }
        let n = leads.map { l in (team: l.team, lead: l.lead, times: theirs.filter { $0.contains(KnowHow.plain(l.lead)) }.count) }.sorted { $0.times > $1.times }
        guard let first = n.first, first.times >= 3, n.count < 2 || first.times >= n[1].times * 2 else { return nil }
        return first
    }
}

@MainActor
extension MeetingStore {
    static func offTeamsKey(_ name: String) -> String { "never:team:" + KnowHow.plain(name) }
    /// The user said they aren't on any of their teams.
    func isOffTeams(_ name: String) -> Bool { learned.isSettled(Self.offTeamsKey(name)) }

    var peopleWithNoTeam: [String] {
        // Someone on a team under another of their names is on it (0.75).
        let book = peopleBook(), placed = Set(knowHow.areas.flatMap(\.everyone).flatMap { n in [n] + (book.person(n).map { [$0.name] } ?? []) }.map(KnowHow.plain))
        return everyone.filter { let k = KnowHow.plain($0); return !k.isEmpty && !placed.contains(k) && !isMe($0) && !isOffTeams($0) && !Tell.several($0) }
    }

    /// For each team, who Jonas thinks is on it; "" holds everyone else.
    func teamGuesses() -> [String: [TeamSort.Someone]] {
        let w = myWork(), invites = keptMeetings.filter { !$0.isOwn }.map { $0.attendees ?? [] }.filter { !$0.isEmpty }
        let leads = knowHow.areas.compactMap { a in a.lead.map { (team: a.name, lead: $0) } }
        var out: [String: [TeamSort.Someone]] = [:]
        for n in peopleWithNoTeam {
            let k = KnowHow.plain(n), seen = w.seen[k]?.first ?? ""
            if let t = w.likelyTeam(n) { out[Subject.key(t), default: []].append(.init(name: n, why: "Has \(t) work" + (seen.isEmpty ? "" : ". \(seen)"))) }
            else if let m = TeamSort.met(n, invites: invites, leads: leads) { out[Subject.key(m.team), default: []].append(.init(name: n, why: "In \(m.times) small meetings with \(m.lead)")) }
            else { out["", default: []].append(.init(name: n, why: seen)) }
        }
        return out
    }

    func putOnTeam(_ names: [String], _ team: String) {
        guard !names.isEmpty, let a = knowHow.area(named: team) else { return }
        UndoCenter.shared.together("\(names.count == 1 ? names[0] : "\(names.count) people") on \(a.name)") {
            changeArea(a.id, label: "\(names.count == 1 ? names[0] : "\(names.count) people") on \(a.name)") { x in
                let have = Set(x.everyone.map(KnowHow.plain))
                x.members += names.filter { !have.contains(KnowHow.plain($0)) }
            }
        }
    }

    func offTeams(_ names: [String]) {
        UndoCenter.shared.together(names.count == 1 ? "\(names[0]) isn\u{2019}t on your teams" : "\(names.count) people aren\u{2019}t on your teams") {
            for n in names { settleOrder(Self.offTeamsKey(n), label: "\(n) isn\u{2019}t on your teams") }
        }
    }
}

import Foundation

/// Jonas puts people on teams by itself when two things agree (0.76, approved 2026-12-31): the team's work, and small meetings with that team's lead. It says so on Today, with Undo.
@MainActor
extension MeetingStore {
    struct Placing: Equatable { var name: String; var team: String; var why: String }

    func sureOfTeam() -> [Placing] {
        let w = myWork(), invites = keptMeetings.filter { !$0.isOwn }.map { $0.attendees ?? [] }.filter { !$0.isEmpty }
        let leads = knowHow.areas.compactMap { a in a.lead.map { (team: a.name, lead: $0) } }
        // Taken back once, never done again.
        let no = Set(work.did.filter { $0.rule == .placed && $0.undoneAt != nil }.compactMap { $0.person.map(KnowHow.plain) })
        return peopleWithNoTeam.compactMap { n in
            guard !no.contains(KnowHow.plain(n)), knowHow.facts(n)?.known == nil, let t = w.likelyTeam(n), let m = TeamSort.met(n, invites: invites, leads: leads), Subject.key(m.team) == Subject.key(t) else { return nil }
            return Placing(name: n, team: t, why: "Has \(t) work, and was in \(m.times) small meetings with \(m.lead)")
        }
    }

    func placeAlone() {
        guard !Demo.isOn, workReady, projectsReady, !work.paused, !knowHow.areas.isEmpty else { return }
        let sure = sureOfTeam()
        guard !sure.isEmpty else { return }
        UndoCenter.shared.together(sure.count == 1 ? "Placed \(sure[0].name) on \(sure[0].team)" : "Placed \(sure.count) people on teams") {
            for p in sure {
                putOnTeam([p.name], p.team)
                let was = knowHow.facts(p.name)
                changeKnowHow { $0.setFacts(p.name) { $0.placedOn = p.team; $0.placedWhy = p.why } }
                UndoCenter.shared.record("Placed \(p.name)") { [weak self] in self?.changeKnowHow { k in k.setFacts(p.name) { $0.placedOn = was?.placedOn; $0.placedWhy = was?.placedWhy } } }
                var d = Did(rule: .placed, title: "\(p.name) on \(p.team)", detail: p.why)
                d.person = p.name; d.team = p.team
                logDid(d)
            }
        }
    }

    /// Took someone off a team Jonas put them on.
    func unplace(_ name: String, _ team: String) {
        let k = KnowHow.plain(name)
        if let a = knowHow.area(named: team) { changeArea(a.id, label: "\(name) isn\u{2019}t on \(a.name)") { x in x.members.removeAll { KnowHow.plain($0) == k } } }
        changeKnowHow { $0.setFacts(name) { $0.placedOn = nil; $0.placedWhy = nil } }
    }

    /// One address, two names: joined by itself, with Undo.
    func joinAlone(_ pairs: [(from: String, to: String)]) {
        guard !Demo.isOn, workReady, !work.paused else { return }
        let no = Set(work.did.filter { $0.rule == .placed && $0.undoneAt != nil }.map(\.title))
        for p in pairs {
            let title = "\(p.from) is \(p.to)"
            guard !no.contains(title), !work.did.contains(where: { $0.title == title && $0.undoneAt == nil }) else { continue }
            sameName(p.from, p.to)
            logDid(Did(rule: .placed, title: title, detail: "Both are written with the same address"))
        }
    }

    /// Placed or joined in the last day, and not taken back or looked at.
    func placedLately(_ now: Date = Date()) -> [Did] {
        let seen = UserDefaults.standard.object(forKey: "placedSeen") as? Date ?? .distantPast
        return work.did.filter { $0.rule == .placed && $0.undoneAt == nil && $0.at > seen && now.timeIntervalSince($0.at) < 86_400 }
    }

    /// Someone coming that nobody has explained: no team, no role, nothing the user said. One, the first.
    func unexplained(_ m: UpcomingMeeting) -> String? {
        guard m.attendees.count <= 12 else { return nil }
        return m.attendees.first { n in
            let c = PersonName.clean(n)
            return c.contains(" ") && !isMe(c) && knowHow.area(of: c).isEmpty && knowHow.facts(c).map { $0.says.isEmpty && $0.known == nil && $0.customerOf == nil && $0.helps.isEmpty } ?? true
                && (people.first { KnowHow.plain($0.name) == KnowHow.plain(c) }?.role ?? "").isEmpty && !isOffTeams(c)
        }.map(PersonName.clean)
    }

    /// Changes what's known about someone, with Undo.
    func editFacts(_ name: String, _ label: String, _ change: @escaping (inout PersonFacts) -> Void) {
        let was = knowHow.facts(name)
        changeKnowHow { $0.setFacts(name, change) }
        UndoCenter.shared.record(label) { [weak self] in self?.changeKnowHow { k in k.setFacts(name) { f in let id = f.id; f = was ?? PersonFacts(name); f.id = id } } }
    }

    struct OnProject: Identifiable { var project: String; var words: String; var late: Bool; var id: String { project } }
    /// Someone's part in each project: what they have there, soonest first, and what they help with.
    func onProjects(_ name: String, now: Date = Date()) -> [OnProject] {
        let k = KnowHow.plain(name), rows = followedRows.filter { r in r.item.owner.map { KnowHow.plain(MeetingFocus.matchPerson($0, people: people)?.name ?? $0) == k } ?? false }
        let helps = knowHow.facts(name)?.helps ?? []
        return productsInOrder.compactMap { p in
            var things: [(text: String, due: Date?)] = MilestoneOrder.rows(p.open(.milestone).filter { $0.outOfPlan != true && $0.holder.map(KnowHow.plain) == k }).map { (ProjectLine.title($0.item.text), $0.due) }
            things += rows.filter { r in r.item.counts(toward: p.name, in: r.meeting) }.map { ($0.item.text, $0.input.due) }
            let help = helps.first { $0.project.map(MeetingLibrary.key) == MeetingLibrary.key(p.name) }
            let customer = knowHow.facts(name)?.customerOf.map(MeetingLibrary.key) == MeetingLibrary.key(p.name)
            guard !things.isEmpty || help != nil || customer || p.lead.map(KnowHow.plain) == k else { return nil }
            things.sort { ($0.due ?? .distantFuture) < ($1.due ?? .distantFuture) }
            var words = [p.lead.map(KnowHow.plain) == k ? "Leads it" : nil, customer ? "The customer" : nil, help.map { "Helps \($0.words)" }].compactMap { $0 }
            if let t = things.first { words.append("Has \(Tell.lower(t.text)), \(Tell.lower(FrontLines.due(t.due, now: now)))" + (things.count > 1 ? ", and \(things.count - 1) more" : "")) } else { words.append("Nothing open") }
            return OnProject(project: p.name, words: words.joined(separator: ". "), late: things.contains { FrontLines.daysLate($0.due, now: now) > 0 })
        }
    }
}

extension MeetingStore {
    /// What today needs with someone, in today's order (0.78): a message to them, a question they'd answer, something they'd take on, or the line that names them. So their page never says nothing is needed while Today does.
    func mattersWith(_ name: String, now: Date = Date()) -> [Matter] {
        let k = KnowHow.plain(name)
        func them(_ s: String) -> Bool { !s.isEmpty && KnowHow.plain(MeetingFocus.matchPerson(s, people: people)?.name ?? s) == k }
        var says = [name, GoesBy.called(name)].compactMap { $0 }
        let first = MeetingBrief.firstWord(name)
        if first.count > 1, !GoesBy.isShared(name), !NameMarks.words.contains(first.lowercased()) { says.append(first) }
        let rx = try? NSRegularExpression(pattern: "(?<![\\p{L}\\p{N}])(?:" + says.map(NSRegularExpression.escapedPattern(for:)).joined(separator: "|") + ")(?![\\p{L}\\p{N}])")
        func named(_ s: String) -> Bool { rx?.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil }
        return liveMatters(now).filter { m in m.tell.contains { them($0.who) } || them(m.askWho) || (m.best.map { them($0.who) } ?? false) || named(m.title) }
    }
}

import Foundation

/// Explain my work (0.32): puts the picture together from what's stored, and lands answers where each belongs. One answer is one Undo.
extension MeetingStore {
    /// Questions put aside, on this device, until Start over.
    static let workAsideKey = "explainAside"
    /// The user went through it once, so Today stops offering it.
    static let workDoneKey = "explainedWork"

    var workAside: Set<String> {
        get { Set(UserDefaults.standard.stringArray(forKey: Self.workAsideKey) ?? []) }
        set { UserDefaults.standard.set(Array(newValue), forKey: Self.workAsideKey); objectWillChange.send() }
    }

    var orgMap: WorkMap? { mapBook.maps.first { $0.kind == .organization } }

    /// The names an answer can mean: the people list, teams, the map and the user.
    private var workPeople: [Person] {
        var out = people, seen = Set(people.map { KnowHow.plain($0.name) })
        for n in knowHow.areas.flatMap(\.everyone) + (orgMap?.boxes.map(\.title) ?? []) + [AppSettings.userName] where seen.insert(KnowHow.plain(n)).inserted && !KnowHow.plain(n).isEmpty { out.append(Person(name: n, role: "")) }
        return out
    }

    func myWork() -> MyWork { once("myWork") { workOutMine() } }
    private func workOutMine() -> MyWork {
        let org = (orgMap ?? WorkMap(kind: .organization, title: "Your organization")).filled(knowHow.areas, people: people)
        let me = AppSettings.userName.trimmingCharacters(in: .whitespacesAndNewlines)
        var out = MyWork(org: org, teams: knowHow.areas, people: people, me: MeetingFocus.matchPerson(me, people: people)?.name ?? me, aside: workAside.union(learned.settled.filter { $0.key.hasPrefix("never:team:") }.map { String($0.key.dropFirst(6)) }))
        out.projects = products.map { s in
            let w = work(for: s.name)
            var p = MyWork.Project(name: s.name, lead: s.lead)
            var seen = Set<String>()
            for a in w.areas {
                for x in a.people where x.name != "You" && seen.insert(x.id).inserted { p.people.append(x.name) }
                guard !a.id.isEmpty else { continue }
                let open = a.steps.filter { $0.state != .done }.sorted(by: ProductWork.inOrder)
                // The step something waits on or is held up by says most; else the next one.
                let held = Set(w.waits.filter(\.confirmed).flatMap { [$0.from, $0.to] })
                let step = open.first { held.contains($0.id) } ?? open.first
                let covers = knowHow.covers.filter { $0.yes && Subject.key($0.area) == a.id && $0.project.map { s.matches($0) } == true }.map(\.person)
                let who = covers.first ?? step?.who ?? a.people.first?.name
                guard step != nil || who != nil else { continue }
                p.cells.append(.init(team: a.name, title: step?.title ?? "Works on it", who: who,
                                     sure: who.map { n in !covers.isEmpty || knowHow.area(of: n).contains { $0.id == a.id } } ?? true, steps: Set(open.map(\.id))))
            }
            for c in knowHow.covers where c.yes && c.project.map({ s.matches($0) }) == true && seen.insert(KnowHow.plain(c.person)).inserted { p.people.append(c.person) }
            if let l = s.lead, !l.isEmpty, seen.insert(KnowHow.plain(l)).inserted { p.people.append(l) }
            p.steps = w.steps.filter { $0.state != .done }.sorted(by: ProductWork.inOrder).prefix(12).map { (id: $0.id, title: $0.title) }
            p.waits = w.waits.compactMap { h in
                guard let a = w.step(h.from), let b = w.step(h.to), a.state != .done, b.state != .done else { return nil }
                return .init(from: h.from, to: h.to, fromTitle: a.title, toTitle: b.title, fromTeam: a.area, toTeam: b.area, sure: h.confirmed)
            }
            return p
        }
        // Where each name was given something to do, so a question can say who it means (0.35).
        for m in keptMeetings where !m.isOwn {
            for a in m.actions ?? [] where !a.isDismissed {
                for n in OwnerNames.read(a.owner, knowHow: knowHow, me: updateName).people {
                    let k = KnowHow.plain(n)
                    out.times[k, default: 0] += 1
                    if (out.seen[k]?.count ?? 0) < 3 { out.seen[k, default: []].append("\(m.title), \(ShelfView.day(m.startedAt)): \(a.text)") }
                }
            }
        }
        // A name with no action still came from somewhere: a risk it has, or an invite (0.41).
        func place(_ n: String, _ words: String) { let k = KnowHow.plain(n); if !k.isEmpty, (out.seen[k]?.count ?? 0) < 3 { out.seen[k, default: []].append(words) } }
        for p in products { for r in p.open(.risk) { if let o = r.holder { place(o, "Has a risk on \(p.name): \(r.text)") } } }
        for m in keptMeetings where !m.isOwn { for n in m.attendees ?? [] { place(n, "On the invite to \(m.title), \(ShelfView.day(m.startedAt))") } }
        return out
    }

    // MARK: Landing an answer

    /// Makes what an answer says true, as one change with one Undo. Returns what it did.
    @discardableResult
    func apply(_ facts: [WorkFact], to work: MyWork) -> [WorkFact] {
        guard !facts.isEmpty else { return [] }
        var done: [WorkFact] = []
        let label = facts.count == 1 ? facts[0].words(work.first) : "\(facts.count) answers about your work"
        UndoCenter.shared.together(label) {
            // Teams and projects first, so the rest can name one made by the same answer.
            for f in facts {
                switch f {
                case .newTeam(let t) where knowHow.area(named: t) == nil: addArea(t); done.append(f)
                case .newProject(let j) where project(named: j) == nil && knowHow.area(named: j) == nil: addProject(j); done.append(f)
                default: break
                }
            }
            for f in facts { if case .same(let a, let b) = f { sameName(a, b); done.append(f) } }
            for f in facts {
                if let p = f.person, !isLeaving(f) { list(p) }
                if case .worksFor(_, let boss?) = f { list(boss) }
            }
            for f in facts {
                switch f {
                case .team(let p, let t, let leads): if join(p, t, leads: leads) { done.append(f) }
                case .job(let p, let j):
                    if let i = people.firstIndex(where: { KnowHow.plain($0.name) == KnowHow.plain(p) }), people[i].role != j {
                        var l = people
                        l[i].role = j
                        changePeople(f.words(work.first), l)
                    }
                    done.append(f)
                default: break
                }
            }
            var map = (orgMap ?? WorkMap(kind: .organization, title: "Your organization")).filled(knowHow.areas, people: people)
            for f in facts { if land(f, on: &map) { done.append(f) } }
            if map.boxes != orgMap?.boxes || map.links != orgMap?.links { saveMap(map, label: label) }
            for f in facts {
                switch f {
                case .on(let p, let j):
                    guard let page = project(named: j), let t = knowHow.area(of: p).first else { continue }
                    if !knowHow.covers.contains(where: { $0.yes && KnowHow.plain($0.person) == KnowHow.plain(p) && $0.project.map { page.matches($0) } == true }) { setCover(p, area: t.name, project: page.name, true) }
                    done.append(f)
                case .leads(let j, let p):
                    guard project(named: j) != nil else { continue }
                    editProject(j, label: f.words(work.first)) { $0.lead = p }
                    done.append(f)
                case .waits(let j, let from, let to, let yes, _):
                    guard !yes || !self.work(for: j).goesInCircles(from: from, to: to) else { continue }
                    answerWaits([(from: from, to: to)], yes, in: j)
                    done.append(f)
                case .left(let p):
                    setTeams([], for: p)
                    for c in knowHow.covers where KnowHow.plain(c.person) == KnowHow.plain(p) { removeCover(c) }
                    for s in products where s.lead.map(KnowHow.plain) == KnowHow.plain(p) { editProject(s.name, label: "Nobody leads \(s.name)") { $0.lead = nil } }
                    done.append(f)
                default: break
                }
            }
        }
        return facts.filter(done.contains)
    }

    private func isLeaving(_ f: WorkFact) -> Bool { if case .left = f { return true } else { return false } }

    /// Someone new joins the people list, so they're known everywhere.
    private func list(_ name: String) {
        let k = KnowHow.plain(name)
        guard !k.isEmpty, k != KnowHow.plain(AppSettings.userName), !people.contains(where: { KnowHow.plain($0.name) == k }) else { return }
        changePeople("Added \(name)", people + [Person(name: name, role: "")])
    }

    private func join(_ person: String, _ team: String, leads: Bool) -> Bool {
        guard let a = knowHow.area(named: team) else { return false }
        let k = KnowHow.plain(person)
        if a.lead.map(KnowHow.plain) == k { return true }
        if !leads, a.members.contains(where: { KnowHow.plain($0) == k }) { return true }
        changeArea(a.id, label: leads ? "\(person) leads \(a.name)" : "\(person) is on \(a.name)") { x in
            x.members.removeAll { KnowHow.plain($0) == k }
            // Whoever led it before stays on the team.
            if leads { if let was = x.lead { x.members.insert(was, at: 0) }; x.lead = person } else { x.members.append(person) }
        }
        return true
    }

    /// What an answer changes on who works for whom.
    private func land(_ f: WorkFact, on m: inout WorkMap) -> Bool {
        func id(_ name: String) -> String {
            if let b = m.boxes.first(where: { KnowHow.plain($0.title) == KnowHow.plain(name) }) { return b.id }
            let b = WorkMap.Box(id: WorkMap.newID(), title: name, area: knowHow.area(of: name).first?.name)
            m.boxes.append(b)
            return b.id
        }
        switch f {
        case .worksFor(let p, let boss):
            let who = id(p)
            if let boss {
                let up = id(boss)
                guard who != up else { return false }
                // The user said so: a loop means the other one was wrong.
                if m.reaches(who, up) { m.links.removeAll { $0.to == up } }
                m.link(up, who, sure: true)
                m.confirm(up)
            } else { m.links.removeAll { $0.to == who } }
            m.confirm(who)
            return true
        case .notUnder(let p, let boss):
            let who = id(p), up = id(boss)
            m.links.removeAll { $0.from == up && $0.to == who }
            return true
        case .team(let p, let t, _):
            let who = id(p)
            if let i = m.boxes.firstIndex(where: { $0.id == who }) { m.boxes[i].area = t; m.boxes[i].sure = true }
            return false
        case .left(let p):
            if let b = m.boxes.first(where: { KnowHow.plain($0.title) == KnowHow.plain(p) }) { m.remove(b.id) }
            return false
        default: return false
        }
    }

    /// Everything dashed on the organization is right.
    func confirmWork() {
        guard let was = orgMap else { return }
        var m = was
        for i in m.boxes.indices { m.boxes[i].sure = true }
        for i in m.links.indices { m.links[i].sure = true }
        saveMap(m, label: "Confirmed \(was.toConfirm) on your organization")
    }

    /// The organization as it's drawn, kept, so a tap or a drag has something to change.
    func keepOrgMap() {
        let m = (orgMap ?? WorkMap(kind: .organization, title: "Your organization")).filled(knowHow.areas, people: people)
        guard !m.boxes.isEmpty, m.boxes != orgMap?.boxes else { return }
        changeMaps { b in if let i = b.maps.firstIndex(where: { $0.id == m.id }) { b.maps[i] = m } else { b.maps.append(m) } }
    }

    /// Asks everything again. Only who works for whom is cleared: people, teams and projects stay.
    func startWorkOver() {
        let aside = workAside, done = UserDefaults.standard.bool(forKey: Self.workDoneKey), was = orgMap
        changeMaps { $0.maps.removeAll { $0.kind == .organization } }
        workAside = []
        UserDefaults.standard.set(false, forKey: Self.workDoneKey)
        keepOrgMap()
        UndoCenter.shared.record("Started over") { [weak self] in
            self?.changeMaps { b in
                b.maps.removeAll { $0.kind == .organization }
                if let was { b.maps.append(was) }
            }
            self?.workAside = aside
            UserDefaults.standard.set(done, forKey: Self.workDoneKey)
        }
    }

    /// Someone in several meetings lately who's in no team and on no map: one question on Today.
    var newWorkName: (name: String, meetings: Int)? {
        guard !knowHow.areas.isEmpty, UserDefaults.standard.bool(forKey: Self.workDoneKey) else { return nil }
        let since = Date().addingTimeInterval(-30 * 86_400), aside = workAside, gone = Set(knowHow.gone)
        var n: [String: (String, Int)] = [:]
        for m in keptMeetings where m.startedAt > since {
            for a in Set(m.attendees ?? []) { let k = KnowHow.plain(a); if k.contains(" "), !gone.contains(PersonName.key(a)) { n[k] = (n[k]?.0 ?? PersonName.clean(a), (n[k]?.1 ?? 0) + 1) } }
        }
        let me = KnowHow.plain(AppSettings.userName), placed = Set(knowHow.areas.flatMap(\.everyone).map(KnowHow.plain) + (orgMap?.boxes.map { KnowHow.plain($0.title) } ?? []))
        return n.filter { $0.value.1 >= 3 && $0.key != me && !placed.contains($0.key) && !aside.contains("team:" + $0.key) && !isOffTeams($0.key) }
            .max { a, b in a.value.1 != b.value.1 ? a.value.1 < b.value.1 : a.key > b.key }.map { (name: $0.value.0, meetings: $0.value.1) }
    }

    // MARK: What was said

    /// The AI's reading of spoken or typed words as facts with full names. `later`: someone put on a project before anyone said their team.
    func workFacts(_ r: ExplainPrompt.Reply, _ w: MyWork) -> (facts: [WorkFact], later: [WorkFact]) {
        let known = workPeople
        func name(_ s: String?) -> String? {
            let t = (s ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !t.isEmpty, t.lowercased() != "null" else { return nil }
            if ["me", "i", "the reader", "reader"].contains(t.lowercased()) { return w.me.isEmpty ? nil : w.me }
            return MeetingFocus.matchPerson(t, people: known)?.name ?? String(t.prefix(60))
        }
        func words(_ s: String?, _ most: Int = 60) -> String? {
            let t = (s ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return t.isEmpty || t.lowercased() == "null" ? nil : String(t.prefix(most))
        }
        var out: [WorkFact] = [], later: [WorkFact] = [], teamed = Set<String>()
        let made = Set(r.facts.filter { $0.kind == "new_project" }.compactMap { words($0.project).map(ProjectStatus.key) })
        func page(_ s: String?) -> String? {
            guard let n = words(s) else { return nil }
            return project(named: n)?.name ?? (made.contains(ProjectStatus.key(n)) ? n : nil)
        }
        for f in r.facts {
            switch f.kind {
            case "new_team": if let t = words(f.team), knowHow.area(named: t) == nil { out.append(.newTeam(t)) }
            case "new_project": if let j = words(f.project), project(named: j) == nil { out.append(.newProject(j)) }
            case "team":
                guard let p = name(f.person), let t = words(f.team) else { continue }
                let known = knowHow.area(named: t)?.name
                if known == nil, !out.contains(.newTeam(t)) { out.append(.newTeam(t)) }
                out.append(.team(p, known ?? t, leads: f.leads == true))
                teamed.insert(KnowHow.plain(p))
            case "works_for":
                guard let p = name(f.person) else { continue }
                if let b = name(f.boss) { out.append(.worksFor(p, b)) } else if f.top == true { out.append(.worksFor(p, nil)) }
            case "not_under": if let p = name(f.person), let b = name(f.boss) { out.append(.notUnder(p, b)) }
            case "leads_project":
                guard let j = page(f.project) else { continue }
                if f.nobody == true { out.append(.leads(project: j, "")) } else if let p = name(f.person) { out.append(.leads(project: j, p)) }
            case "on_project": if let j = page(f.project), let p = name(f.person) { later.append(.on(p, j)) }
            case "job": if let p = name(f.person), let j = words(f.job) { out.append(.job(p, j)) }
            case "same_person":
                guard let a = name(f.person), let b = words(f.name).map({ name($0) ?? $0 }), KnowHow.plain(a) != KnowHow.plain(b), KnowHow.plain(a) != KnowHow.plain(w.me) else { continue }
                out.append(.same(a, b))
            case "left": if let p = name(f.person) { out.append(.left(p)) }
            case "waits":
                guard let j = page(f.project), let q = w.projects.first(where: { $0.name == j }), let i = step(f.item, q), let o = step(f.on, q), i.id != o.id else { continue }
                out.append(.waits(project: j, from: o.id, to: i.id, yes: f.no != true, words: "\(i.title) waits on \(o.title)"))
            default: continue
            }
        }
        // Someone is put on a project as their team; without one, that's asked first.
        var wait: [WorkFact] = []
        for f in later { if let p = f.person, teamed.contains(KnowHow.plain(p)) || !knowHow.area(of: p).isEmpty { out.append(f) } else { wait.append(f) } }
        var seen = Set<WorkFact>()
        return (out.filter { seen.insert($0).inserted }, wait)
    }

    private func step(_ ref: String?, _ p: MyWork.Project) -> (id: String, title: String)? {
        guard let r = ref, let n = Int(r.filter(\.isNumber)), p.steps.indices.contains(n - 1) else { return nil }
        return p.steps[n - 1]
    }
}

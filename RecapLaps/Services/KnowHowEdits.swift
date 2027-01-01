import Foundation

/// The user's changes to how they work (0.10), each with its own Undo, and where their notes apply.
extension MeetingStore {
    // MARK: Notes

    @discardableResult
    func saveNote(_ note: StandingNote) -> Bool {
        var n = note
        n.text = n.text.trimmingCharacters(in: .whitespacesAndNewlines)
        n.about = n.about?.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !n.text.isEmpty, (n.scope != .project && n.scope != .topic) || !(n.about ?? "").isEmpty else { return false }
        let before = knowHow.notes.first { $0.id == n.id }
        n.updatedAt = Date()
        let saved = n
        changeKnowHow { k in
            if let i = k.notes.firstIndex(where: { $0.id == saved.id }) { k.notes[i] = saved } else { k.notes.append(saved) }
        }
        UndoCenter.shared.record(before == nil ? "Added a note" : "Changed a note") { [weak self] in
            self?.changeKnowHow { k in
                if let before, let i = k.notes.firstIndex(where: { $0.id == before.id }) { k.notes[i] = before }
                else { k.notes.removeAll { $0.id == saved.id } }
            }
        }
        return true
    }

    func deleteNote(_ id: UUID) {
        guard let was = knowHow.notes.first(where: { $0.id == id }) else { return }
        changeKnowHow { $0.notes.removeAll { $0.id == id } }
        UndoCenter.shared.record("Deleted a note") { [weak self] in
            self?.changeKnowHow { k in if !k.notes.contains(where: { $0.id == id }) { k.notes.append(was) } }
        }
    }

    func notes(on action: UUID) -> [StandingNote] { knowHow.notes.filter { $0.actionID == action } }

    /// Notes for the AI about some words, or "" when none apply.
    func standingText(about words: String, projects: [String] = [], action: UUID? = nil, area: String? = nil) -> String {
        KnowHow.text(knowHow.notes(about: words, projects: projects, action: action, area: area))
    }

    /// What a meeting said against a note, waiting for the user.
    var notesThatDiffer: [(note: StandingNote, said: StandingNote.Differs)] {
        knowHow.notes.flatMap { n in n.differs.filter { !$0.answered }.map { (note: n, said: $0) } }
            .sorted { $0.said.date > $1.said.date }
    }

    func recordDiffers(_ found: [(note: Int, said: String)], among notes: [StandingNote], meeting: Meeting) {
        guard !found.isEmpty else { return }
        changeKnowHow { k in
            for f in found where notes.indices.contains(f.note - 1) {
                guard let i = k.notes.firstIndex(where: { $0.id == notes[f.note - 1].id }),
                      // A summary written again says the same thing again.
                      !k.notes[i].differs.contains(where: { $0.meetingID == meeting.id }) else { continue }
                k.notes[i].differs.append(.init(said: String(f.said.prefix(300)), meetingID: meeting.id, date: meeting.startedAt))
            }
        }
    }

    func answerDiffers(_ id: UUID, note: UUID) {
        func set(_ on: Bool) {
            changeKnowHow { k in
                guard let i = k.notes.firstIndex(where: { $0.id == note }), let j = k.notes[i].differs.firstIndex(where: { $0.id == id }) else { return }
                k.notes[i].differs[j].answered = on
            }
        }
        set(true)
        UndoCenter.shared.record("Kept your note") { set(false) }
    }

    // MARK: The organization

    /// Whether someone covers an area on a project (nil: every project).
    func setCover(_ person: String, area: String, project: String?, _ yes: Bool) {
        let answer = Cover(person: person, area: area, project: project, yes: yes)
        let before = knowHow.covers.first { $0.key == answer.key }
        changeKnowHow { k in
            k.covers.removeAll { $0.key == answer.key }
            k.covers.append(answer)
        }
        let on = project.map { " on \($0)" } ?? " on every project"
        UndoCenter.shared.record(yes ? "\(person) covers \(area)\(on)" : "\(person) doesn't cover \(area)\(on)") { [weak self] in
            self?.changeKnowHow { k in
                k.covers.removeAll { $0.key == answer.key }
                if let before { k.covers.append(before) }
            }
        }
    }

    func removeCover(_ c: Cover) {
        changeKnowHow { $0.covers.removeAll { $0.key == c.key } }
        UndoCenter.shared.record("Removed what \(c.person) covers") { [weak self] in
            self?.changeKnowHow { k in if !k.covers.contains(where: { $0.key == c.key }) { k.covers.append(c) } }
        }
    }

    /// Takes in what was read and checked: an area read again is replaced, others stay; new people join the people list.
    /// One change, one Undo.
    func saveOrg(_ draft: OrgDraft) {
        let areasBefore = knowHow.areas, peopleBefore = people
        let read = draft.areas.filter { !$0.name.trimmingCharacters(in: .whitespaces).isEmpty }
        guard !read.isEmpty else { return }
        changeKnowHow { k in
            for a in read { if let i = k.areas.firstIndex(where: { $0.id == a.id }) { k.areas[i] = a } else { k.areas.append(a) } }
        }
        var list = people
        for a in read {
            for name in a.everyone {
                let role = draft.role(of: name)
                if let i = list.firstIndex(where: { KnowHow.plain($0.name) == KnowHow.plain(name) }) {
                    if list[i].role.isEmpty { list[i].role = role ?? a.name }
                } else { list.append(Person(name: name, role: role ?? a.name)) }
            }
        }
        if list != people { setPeople(list) }
        let peopleAfter = people
        UndoCenter.shared.record("Saved your organization") { [weak self] in
            guard let self else { return }
            self.changeKnowHow { k in
                for a in read where k.areas.contains(a) {
                    k.areas.removeAll { $0.id == a.id }
                    if let was = areasBefore.first(where: { $0.id == a.id }) { k.areas.append(was) }
                }
            }
            if self.people == peopleAfter { self.setPeople(peopleBefore) }
        }
    }

    func changeArea(_ id: String, label: String, _ change: (inout FunctionalArea) -> Void) {
        guard let was = knowHow.areas.first(where: { $0.id == id }) else { return }
        var now = was
        change(&now)
        guard now != was else { return }
        // Its page, with the team's own work, takes the new name too (0.44): otherwise it would turn into a project.
        let page = now.name != was.name ? project(named: was.name).flatMap { ProjectStatus.key($0.name) == ProjectStatus.key(was.name) ? $0 : nil } : nil
        UndoCenter.shared.together(label) {
            changeKnowHow { k in if let i = k.areas.firstIndex(where: { $0.id == id }) { k.areas[i] = now } }
            UndoCenter.shared.record(label) { [weak self] in
                self?.changeKnowHow { k in if let i = k.areas.firstIndex(of: now) { k.areas[i] = was } }
            }
            if let page, canRename(page.name, to: now.name) { renameProject(page.name, to: now.name) }
        }
    }

    /// An area with nobody listed yet: a component from Jira, or a team that was listed as a project (0.13).
    func addArea(_ name: String) {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !n.isEmpty, knowHow.area(named: n) == nil else { return }
        let new = FunctionalArea(name: n, lead: nil, members: [])
        changeKnowHow { $0.areas.append(new) }
        UndoCenter.shared.record("Added \(n)") { [weak self] in
            // Someone put in it since stays.
            self?.changeKnowHow { k in k.areas.removeAll { $0 == new } }
        }
    }

    func deleteArea(_ id: String) {
        guard let was = knowHow.areas.first(where: { $0.id == id }) else { return }
        changeKnowHow { $0.areas.removeAll { $0.id == id } }
        UndoCenter.shared.record("Deleted \(was.name)") { [weak self] in
            self?.changeKnowHow { k in if !k.areas.contains(where: { $0.id == id }) { k.areas.append(was) } }
        }
    }

    /// Makes someone an action's owner, then asks once whether to go to them next time.
    func give(_ item: ActionItem, meetingID: UUID, to person: String) {
        updateAction(meetingID: meetingID, actionID: item.id, label: "\(person) owns it") { $0.owner = person; $0.mine = false }
        guard let m = meeting(meetingID) else { return }
        askCover(person, area: knowHow.area(for: item.text, tagged: item.area), project: item.projects(in: m).first)
    }

    func askCover(_ person: String, area: FunctionalArea?, project: String?) {
        // The lead, or someone already answered for, needs no question.
        guard let area, area.lead.map(KnowHow.plain) != KnowHow.plain(person),
              !knowHow.covers.contains(where: { Subject.key($0.area) == area.id && KnowHow.plain($0.person) == KnowHow.plain(person)
                  && ($0.project == nil || $0.project.map(ProjectStatus.key) == project.map(ProjectStatus.key)) }) else { return }
        coverQuestion = CoverQuestion(person: person, area: area.name, project: project)
    }

    // MARK: Saved answers

    typealias Answer = (project: String, gap: ProjectStatus.GapState)

    /// The user's saved answers, newest first; on some projects (by key) or all.
    func answers(on keys: Set<String>? = nil) -> [Answer] {
        projects.filter { p in keys.map { !$0.isDisjoint(with: ([p.name] + p.aliases).map(ProjectStatus.key)) } ?? true }
            .flatMap { p in p.answered.map { (project: p.name, gap: $0) } }
            .sorted { $0.gap.at > $1.gap.at }
    }

    /// Answers a meeting contradicted, waiting for the user.
    var answersThatDiffer: [(answer: Answer, said: StandingNote.Differs)] {
        answers().compactMap { a in a.gap.differs.flatMap { $0.answered ? nil : (answer: a, said: $0) } }
    }

    func recordAnswerDiffers(_ found: [(Answer, String)], meeting: Meeting) {
        for (a, said) in found {
            guard var page = project(named: a.project), let i = page.gapStates.firstIndex(where: { $0.key == a.gap.key }),
                  page.gapStates[i].differs?.meetingID != meeting.id, page.gapStates[i].answer == a.gap.answer else { continue }
            page.gapStates[i].differs = .init(said: String(said.prefix(300)), meetingID: meeting.id, date: meeting.startedAt)
            saveProject(page)
        }
    }

    func keepAnswer(_ a: Answer) {
        editProject(a.project, label: "Kept your answer") { p in
            if let i = p.gapStates.firstIndex(where: { $0.key == a.gap.key }) { p.gapStates[i].differs?.answered = true }
        }
    }

    // MARK: Addresses

    func setAddress(_ email: String, for name: String) -> Bool { setAddresses([email], for: name) }

    /// The addresses to use for someone, the main one first, three at most (0.27). They take the place of the ones used before.
    @discardableResult
    func setAddresses(_ emails: [String], for name: String) -> Bool {
        var list: [String] = []
        for raw in emails {
            let e = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard e.contains("@"), !e.contains(where: \.isWhitespace), !e.contains(";"), !e.contains(",") else { return false }
            if !list.contains(where: { $0.lowercased() == e.lowercased() }) { list.append(e) }
        }
        list = Array(list.prefix(Contact.most))
        guard !list.isEmpty else { return false }
        let ids = Set(list.map { $0.lowercased() })
        let before = knowHow.contacts
        changeKnowHow { k in
            k.contacts.removeAll { $0.byUser && PersonName.key($0.name) == PersonName.key(name) || ids.contains($0.id) }
            for (n, e) in list.enumerated() { k.contacts.append(Contact(name: name, email: e, byUser: true, main: n == 0 && list.count > 1 ? true : nil)) }
        }
        UndoCenter.shared.record(list.count == 1 ? "Saved an address for \(name)" : "Saved \(list.count) addresses for \(name)") { [weak self] in
            self?.changeKnowHow { k in
                k.contacts.removeAll { ids.contains($0.id) }
                for c in before where !k.contacts.contains(where: { $0.id == c.id }) { k.contacts.append(c) }
            }
        }
        return true
    }

    /// Takes out an address the user typed or picked for someone. One on an invite is found again.
    func forgetAddresses(of name: String) {
        let gone = knowHow.contacts.filter { $0.byUser && PersonName.key($0.name) == PersonName.key(name) }
        guard !gone.isEmpty else { return }
        changeKnowHow { k in k.contacts.removeAll { c in gone.contains { $0.id == c.id } } }
        UndoCenter.shared.record("Removed \(name)'s address") { [weak self] in
            self?.changeKnowHow { k in for c in gone where !k.contacts.contains(where: { $0.id == c.id }) { k.contacts.append(c) } }
        }
    }

    /// Takes in the addresses on the last year's invites, at most once a day unless asked.
    func refreshAddresses(force: Bool = false) async {
        let key = "addressesReadAt16"   // read again by 0.16, which finds more
        let last = UserDefaults.standard.object(forKey: key) as? Date ?? .distantPast
        guard !Demo.isOn, force || Date().timeIntervalSince(last) > 86_400, CalendarReminders.shared.hasCalendarAccess else { return }
        let watched = CalendarReminders.calendarIDs
        let known = Set(peopleBook().list().map(\.id))
        let found = await Task.detached(priority: .utility) { CalendarReminders.addresses(in: watched, known: known) }.value
        UserDefaults.standard.set(Date(), forKey: key)
        let have = Set((people.map(\.name) + knowHow.areas.flatMap(\.everyone)).map(KnowHow.plain)), twice = KnowHow.joined(knowHow.contacts, found, known: have)
        let next = knowHow.adding(found)
        if next.contacts != knowHow.contacts { changeKnowHow { $0.contacts = next.contacts } }
        if !twice.isEmpty, isOn(Did.Rule.placed) { joinAlone(twice) }
    }

    // MARK: Handed off

    var handoffs: [Handoff] { once("handoffs") { Handoff.all(discussions, meetings: keptMeetings) } }

    /// Meetings the user asked for details of that are on the calendar now: their actions are done, with the usual Undo.
    func finishScheduled() {
        guard isOn(Did.Rule.calendar) else { return }
        let no = Set(work.did.filter { $0.undoneAt != nil }.compactMap(\.actionID))
        for h in handoffs where !no.contains(h.item.id) && h.draft.kind == .meeting && CalendarReminders.shared.isScheduled(h.draft.subject, since: h.at) {
            UndoCenter.shared.together("Marked done: \(h.item.text)") {
                setAction(meetingID: h.meetingID, actionID: h.item.id, done: true)
                logDid(Did(rule: .calendar, title: h.item.text, detail: "It's on your calendar", meetingID: h.meetingID, actionID: h.item.id))
            }
        }
    }
}

/// "Go to Owen for security next time?"
struct CoverQuestion: Identifiable, Equatable {
    var person: String
    var area: String
    var project: String?
    var id: String { person + area + (project ?? "") }
}

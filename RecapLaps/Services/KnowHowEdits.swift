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
    func standingText(about words: String, projects: [String] = [], action: UUID? = nil) -> String {
        KnowHow.text(knowHow.notes(about: words, projects: projects, action: action))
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

    // MARK: Who handles what

    func setHandles(_ name: String, topic: String, _ handles: Bool) {
        let answer = TopicPerson(topic: topic, name: name, handles: handles)
        let before = knowHow.people.first { $0.key == answer.key }
        changeKnowHow { k in
            k.people.removeAll { $0.key == answer.key }
            k.people.append(answer)
        }
        UndoCenter.shared.record(handles ? "\(name) handles \(topic)" : "\(name) doesn't handle \(topic)") { [weak self] in
            self?.changeKnowHow { k in
                k.people.removeAll { $0.key == answer.key }
                if let before { k.people.append(before) }
            }
        }
    }

    // MARK: Addresses

    func setAddress(_ email: String, for name: String) -> Bool {
        let e = email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard e.contains("@"), !e.contains(where: \.isWhitespace), !e.contains(";"), !e.contains(",") else { return false }
        let before = knowHow.contacts
        changeKnowHow { k in
            k.contacts.removeAll { $0.byUser && KnowHow.plain($0.name) == KnowHow.plain(name) || $0.id == e.lowercased() }
            k.contacts.append(Contact(name: name, email: e, byUser: true))
        }
        UndoCenter.shared.record("Saved an address for \(name)") { [weak self] in
            self?.changeKnowHow { k in
                k.contacts.removeAll { $0.id == e.lowercased() }
                for c in before where !k.contacts.contains(where: { $0.id == c.id }) { k.contacts.append(c) }
            }
        }
        return true
    }

    /// Takes in the addresses on the last year's invites, at most once a day unless asked.
    func refreshAddresses(force: Bool = false) async {
        let key = "addressesReadAt"
        let last = UserDefaults.standard.object(forKey: key) as? Date ?? .distantPast
        guard !Demo.isOn, force || Date().timeIntervalSince(last) > 86_400, CalendarReminders.shared.hasCalendarAccess else { return }
        let watched = CalendarReminders.calendarIDs
        let found = await Task.detached(priority: .utility) { CalendarReminders.addresses(in: watched) }.value
        UserDefaults.standard.set(Date(), forKey: key)
        let next = knowHow.adding(found)
        if next.contacts != knowHow.contacts { changeKnowHow { $0.contacts = next.contacts } }
    }

    // MARK: Handed off

    var handoffs: [Handoff] { Handoff.all(discussions, meetings: keptMeetings) }

    /// Meetings the user asked for details of that are on the calendar now: their actions are done, with the usual Undo.
    func finishScheduled() {
        for h in handoffs where h.draft.kind == .meeting && CalendarReminders.shared.isScheduled(h.draft.subject, since: h.at) {
            setAction(meetingID: h.meetingID, actionID: h.item.id, done: true)
        }
    }
}

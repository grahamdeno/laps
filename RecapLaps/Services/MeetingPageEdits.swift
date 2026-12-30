import Foundation

// What the user settles on a meeting's own page (0.36, approved 2026-12-28). Kept where a meeting already keeps what was answered (`answeredOpen`).
extension MeetingStore {
    /// Marks a line settled on these meetings, with Undo.
    func settle(_ text: String, on ids: [UUID], label: String) {
        let k = MeetingLibrary.key(text)
        let changed = ids.filter { id in
            guard var m = meeting(id), !(m.answeredOpen ?? []).contains(where: { MeetingLibrary.key($0) == k }) else { return false }
            m.answeredOpen = (m.answeredOpen ?? []) + [text]
            save(m)
            return true
        }
        guard !changed.isEmpty else { return }
        UndoCenter.shared.record(label) { [weak self] in
            for id in changed {
                guard var m = self?.meeting(id) else { continue }
                let left = (m.answeredOpen ?? []).filter { MeetingLibrary.key($0) != k }
                m.answeredOpen = left.isEmpty ? nil : left
                self?.save(m)
            }
        }
    }

    /// A question on the page is answered, or doesn't need an answer. The answer goes with the project whose question it is, as any saved answer does.
    func settleQuestion(_ text: String, in meetings: [Meeting], answer: String?) {
        guard let newest = meetings.max(by: { $0.startedAt < $1.startedAt }) else { return }
        let a = answer?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "", state: ProjectStatus.GapState.State = answer == nil ? .notNeeded : .answered
        let label = answer == nil ? "Not needed" : "Answered"
        UndoCenter.shared.together(label) {
            settle(text, on: [newest.id], label: label)
            let asking = projects.filter { p in p.openGaps.contains { GapMatch.similar($0, text) } }.map(\.name)
            if !asking.isEmpty { answerQuestion(OpenQuestion(text: text, projects: asking), state, a) }
            else if !a.isEmpty, let p = answerProject(for: text, in: meetings) { setGap(text, .answered, answer: a, in: p) }
        }
    }

    /// Where a typed answer is kept: the one project of the meeting it came up in, or the only one its words name.
    func answerProject(for text: String, in meetings: [Meeting]) -> String? {
        let k = MeetingLibrary.key(text)
        guard let m = meetings.first(where: { ($0.record?.openQuestions ?? []).contains { MeetingLibrary.key($0) == k } }) else { return nil }
        let names = MeetingLibrary.projects(of: m).compactMap { project(named: $0)?.name }
        if names.count == 1 { return names[0] }
        let said = names.filter { text.range(of: "\\b" + NSRegularExpression.escapedPattern(for: $0) + "\\b", options: [.regularExpression, .caseInsensitive]) != nil }
        return said.count == 1 ? said[0] : nil
    }

    /// Fixes a decision's words in every meeting here that has it. One Undo.
    func reword(decision old: String, to new: String, in meetings: [Meeting]) {
        let k = MeetingLibrary.key(old), t = new.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, t != old else { return }
        var changed: [(id: UUID, at: Int, was: String)] = []
        for x in meetings {
            guard var m = meeting(x.id), var r = m.record, let i = r.decisions.firstIndex(where: { MeetingLibrary.key($0) == k }) else { continue }
            changed.append((m.id, i, r.decisions[i]))
            r.decisions[i] = t
            m.record = r
            m.moveNote(k, to: MeetingLibrary.key(t))
            save(m)
            moveRefs(m.id, k, to: MeetingLibrary.key(t))
        }
        guard !changed.isEmpty else { return }
        UndoCenter.shared.record("Fixed the words") { [weak self] in
            for c in changed {
                guard var m = self?.meeting(c.id), var r = m.record, r.decisions.indices.contains(c.at), r.decisions[c.at] == t else { continue }
                r.decisions[c.at] = c.was
                m.record = r
                m.moveNote(MeetingLibrary.key(t), to: k)
                self?.save(m)
                self?.moveRefs(m.id, MeetingLibrary.key(t), to: k)
            }
        }
    }

    /// It was decided and has changed since: it leaves the list and what goes to the AI; the meeting's record keeps it.
    func noLongerTrue(_ decision: String, in meetings: [Meeting]) {
        let k = MeetingLibrary.key(decision)
        settle(decision, on: meetings.filter { ($0.record?.decisions ?? []).contains { MeetingLibrary.key($0) == k } }.map(\.id), label: "No longer true")
    }

    /// What points at a reworded decision still does (0.55).
    func moveRefs(_ meeting: UUID, _ old: String, to new: String) {
        let was = DecisionNote.Ref(meeting: meeting, key: old), now = DecisionNote.Ref(meeting: meeting, key: new)
        for x in keptMeetings where (x.decided ?? []).contains(where: { $0.replacedBy == was || $0.ask == was }) {
            guard var m = self.meeting(x.id), var l = m.decided else { continue }
            for i in l.indices { if l[i].replacedBy == was { l[i].replacedBy = now }; if l[i].ask == was { l[i].ask = now } }
            m.decided = l
            save(m)
        }
    }
}

extension Meeting {
    mutating func moveNote(_ old: String, to new: String) {
        guard var l = decided, let i = l.firstIndex(where: { $0.key == old }) else { return }
        l[i].key = new
        decided = l
    }
}

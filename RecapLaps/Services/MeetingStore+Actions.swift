import Foundation

/// What was kept, the order of open actions, and changing one.
@MainActor
extension MeetingStore {
    // MARK: Inbox (0.8.5)

    /// Marks Inbox items as decided (kept in ranking.json so iPad and Mac agree). Undoable.
    func decide(_ ids: [UUID], label: String) {
        if label.hasPrefix("Done") { TubeDrums.play(.done) }
        if label.hasPrefix("Kept") || label.hasPrefix("Done") { judged(kept: ids.count) }
        changeRanking(label) { r in
            for id in ids where !r.decided.contains(id) { r.decided.append(id) }
            if r.decided.count > 2000 { r.decided.removeFirst(r.decided.count - 2000) }
        }
    }

    /// What the user kept when a meeting ended (0.12). Kept ones are decided, so the Inbox doesn't ask again; dropped ones are
    /// marked as not actions instead of being removed, so they can be brought back. One Undo for all of it.
    func keepActions(_ meetingID: UUID, dropping dropped: Set<UUID>, only: Set<UUID>? = nil) {
        guard var m = meeting(meetingID), let before = m.actions else { return }
        let here = before.map(\.id).filter { only?.contains($0) ?? true }
        let drop = Set(here).intersection(dropped)
        if !drop.isEmpty {
            for i in before.indices where drop.contains(before[i].id) { m.actions?[i].dismissed = "dropped" }
            save(m)
        }
        let fresh = before.filter { here.contains($0.id) && !drop.contains($0.id) && !$0.isMaybe && !ranking.decided.contains($0.id) }.map(\.id)
        guard !drop.isEmpty || !fresh.isEmpty else { return }
        var r = ranking
        r.decided.append(contentsOf: fresh)
        saveRankingQuietly(r)
        judged(kept: fresh.count, not: drop.count)
        DueReminders.refresh(keptMeetings)
        UndoCenter.shared.record(drop.isEmpty ? "Kept \(fresh.count == 1 ? "1 action" : "\(fresh.count) actions")" : "Kept \(fresh.count), dropped \(drop.count)") { [weak self] in
            guard let self else { return }
            if var back = self.meeting(meetingID) {
                for i in (back.actions ?? []).indices where back.actions?[i].dismissed == "dropped" && drop.contains(back.actions?[i].id ?? UUID()) { back.actions?[i].dismissed = nil }
                self.save(back)
            }
            var q = self.ranking
            q.decided.removeAll { fresh.contains($0) }
            self.saveRankingQuietly(q)
        }
    }

    /// An action that belongs to no project and came from no meeting (0.33): it used to be put under the latest meeting, related or not.
    func addOwnAction(_ text: String) -> (meetingID: UUID, actionID: UUID) {
        let a = ActionItem(id: UUID(), text: text, done: false, owner: "you", due: nil, mine: true, kind: "action")
        let m = Meeting.holding(a)
        save(m)
        DueReminders.refresh(keptMeetings)
        UndoCenter.shared.record(UndoWords.named("Added an action", text)) { [weak self] in self?.softDelete(m.id) }
        return (m.id, a.id)
    }

    /// An action the user told Jonas about, their own or someone else's, with nothing to hang it on (0.62). Undoable.
    func addHeld(_ text: String, owner: String?, due: String?, project: String?) {
        var a = ActionItem(id: UUID(), text: text, done: false, owner: owner ?? "you", due: due.map { ActionDue.typed($0, meetingDate: Date()) }, mine: owner == nil, kind: "action")
        a.project = project
        let m = Meeting.holding(a)
        save(m)
        DueReminders.refresh(keptMeetings)
        UndoCenter.shared.record(UndoWords.named("Added an action", text)) { [weak self] in self?.softDelete(m.id) }
    }

    /// An email, call or chat the user told Jonas about, in their own words, kept with what it's about (0.62). No AI reads it. Undoable.
    func logGiven(_ words: String, how: String?, from: String?, project: String?, about: UUID?, at: Date = Date()) {
        var m = Meeting.new(startedAt: at)
        m.endedAt = at
        m.title = Given.logged(how, from: from)
        m.project = project
        m.given = Given(kind: how == "email" ? .email : .words, from: from, told: true, about: about.flatMap { givenAbout($0) })
        m.laps = [Lap(id: UUID(), number: 1, startedAt: at, endedAt: at, transcript: words)]
        m.summary = "- " + words
        save(m)
        UndoCenter.shared.record("Kept: \(m.title)") { [weak self] in self?.softDelete(m.id) }
    }

    /// The user's own words about something they gave Jonas (0.64). Undoable.
    func setGivenNote(_ words: String, on id: UUID) {
        guard var m = meeting(id), m.given != nil else { return }
        let was = m.given?.note, t = words.trimmingCharacters(in: .whitespacesAndNewlines)
        guard t != (was ?? "") else { return }
        m.given?.note = t.isEmpty ? nil : t
        save(m)
        UndoCenter.shared.record("Changed your words on \(m.title)") { [weak self] in
            guard let self, var back = self.meeting(id) else { return }
            back.given?.note = was
            self.save(back)
        }
    }

    /// What an id stands for, to keep something with it.
    func givenAbout(_ id: UUID) -> Given.About? {
        for m in keptMeetings { if let a = m.actions?.first(where: { $0.id == id }) { return .init(id: id, title: a.text, project: a.projects(in: m).first) } }
        for p in projects { if let i = p.items.first(where: { $0.id == id }) { return .init(id: id, title: i.text, project: p.name) } }
        return nil
    }

    /// Everything known to have happened to an action or a line on a project's page, newest first (0.62).
    func whatHappened(_ id: UUID) -> [Happened] {
        once("happened\(id)") {
            var out: [Happened] = []
            for m in keptMeetings where m.given?.about?.id == id {
                out.append(.init(id: m.id.uuidString, title: m.title, under: "\(ShelfView.day(m.startedAt)). \(m.given?.told == true ? "You told me" : "You gave it to me")", at: m.startedAt, meeting: m.id))
            }
            if let m = keptMeetings.first(where: { ($0.actions ?? []).contains { $0.id == id } }) {
                let own = m.isOwn
                out.append(.init(id: "from", title: own ? "You added it" : "It came up in \(m.title)", under: ShelfView.day(m.startedAt), at: m.startedAt, meeting: own ? nil : m.id))
            }
            if let i = projects.lazy.flatMap(\.items).first(where: { $0.id == id }) {
                for s in i.sources { out.append(.init(id: s.meetingID.uuidString + "\(s.date.timeIntervalSince1970)", title: s.heard.map { "\u{201C}\($0)\u{201D}" } ?? "It came up in \(s.meetingTitle)", under: s.heard == nil ? ShelfView.day(s.date) : "\(s.meetingTitle), \(ShelfView.day(s.date))", at: s.date, meeting: s.meetingID)) }
            }
            return out.sorted { $0.at > $1.at }
        }
    }

    /// Adds an action from a discussion to a meeting's actions, as the reader's own. Undoable.
    func addAction(_ text: String, to meetingID: UUID) {
        guard var m = meetings.first(where: { $0.id == meetingID }) else { return }
        let item = ActionItem(id: UUID(), text: text, done: false, owner: "you", due: nil, mine: true, kind: "action")
        m.actions = (m.actions ?? []) + [item]
        save(m)
        DueReminders.refresh(keptMeetings)
        UndoCenter.shared.record(UndoWords.named("Added an action", text)) { [weak self] in
            guard let self, var back = self.meetings.first(where: { $0.id == meetingID }) else { return }
            back.actions?.removeAll { $0.id == item.id }
            self.save(back)
        }
    }

    /// Adds a question to a project's "report can't say yet" list. Undoable.
    func addQuestion(_ text: String, toProject name: String) {
        guard let page = project(named: name) else { return }
        var s = page
        guard !s.gaps.contains(where: { MeetingTopics.key($0) == MeetingTopics.key(text) }) else { return }
        s.gaps.append(text)
        changeProject("Added a question to \(page.name)", from: page, to: s)
    }

    // MARK: Ranking (0.8.4)

    /// Changes the user's order. Every change can be undone; the file is only written once the user has ranked.
    func changeRanking(_ label: String, _ change: (inout RankFile) -> Void) {
        let before = ranking
        var r = ranking
        change(&r)
        guard r != before else { return }
        r.touch(since: before)
        ranking = r
        writeRanking()
        let after = r
        // Undo puts back only the axes this change touched and nothing changed since (Fable #12), so undoing an
        // older entry from Recent changes doesn't wipe later ranking.
        UndoCenter.shared.record(label) { [weak self] in
            guard let self else { return }
            var now = self.ranking
            if after.list != before.list, now.list == after.list { now.list = before.list }
            if after.payoff != before.payoff, now.payoff == after.payoff { now.payoff = before.payoff }
            if after.effort != before.effort, now.effort == after.effort { now.effort = before.effort }
            if after.projects != before.projects, now.projects == after.projects { now.projects = before.projects }
            for h in before.heard where !h.answered { if let i = now.heard.firstIndex(where: { $0.id == h.id }), after.heard.first(where: { $0.id == h.id })?.answered == true { now.heard[i].answered = false } }
            // Decisions one by one, so another device's (or a later one) stay.
            let added = Set(after.decided).subtracting(before.decided)
            now.decided.removeAll { added.contains($0) }
            guard now != self.ranking else { return }
            now.touch(since: self.ranking)
            self.ranking = now
            self.writeRanking()
        }
    }

    /// Saves the order file without an Undo entry of its own, for a change that has one already (0.12).
    func saveRankingQuietly(_ next: RankFile) {
        guard next != ranking else { return }
        var r = next
        if r.decided.count > 2000 { r.decided.removeFirst(r.decided.count - 2000) }
        r.touch(since: ranking)
        ranking = r
        writeRanking()
    }

    /// ranking.json is in iCloud but not downloaded yet: don't write over it (Fable #14).
    var rankingIsPlaceholder: Bool {
        FileManager.default.fileExists(atPath: directory.appendingPathComponent(".ranking.json.icloud").path)
    }

    @discardableResult
    func writeRanking() -> Bool {
        guard !rankingIsPlaceholder else { return notSaved("ranking", rankingURL) }
        switch onDisk("ranking", rankingURL) {
        case .same, .missing: break
        case .unreadable: return notSaved("ranking", rankingURL)
        case .changed(let disk):
            if let theirs = try? Self.decoder.decode(RankFile.self, from: disk) {
                ranking = RankFile.merge(mine: SyncMerge.asStored(ranking), theirs: theirs,
                                         base: seen["ranking"].flatMap { try? Self.decoder.decode(RankFile.self, from: $0) })
            } else if !keptDamaged("ranking", disk) {
                return notSaved("ranking", rankingURL)
            }
        }
        return writeShared(ranking, "ranking", rankingURL)
    }

    func writeSeries() {
        if let data = try? Self.encoder.encode(seriesNames) {
            UndoJournal.shared.willWrite(seriesURL, data)
            try? data.write(to: seriesURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            wroteFile(seriesURL, data)
        }
    }

    /// Renames a meeting. An empty name puts back the default.
    func rename(_ id: UUID, to title: String) {
        guard var m = meeting(id) else { return }
        let old = m.title
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        m.title = t.isEmpty ? Meeting.defaultTitle(for: m.startedAt) : t
        guard m.title != old else { return }
        save(m)
        UndoCenter.shared.record("Renamed to \(m.title)") { [weak self] in
            guard var back = self?.meeting(id) else { return }
            back.title = old
            self?.save(back)
        }
    }

    func setArchived(_ id: UUID, _ archived: Bool) {
        guard var m = meeting(id) else { return }
        m.archived = archived ? true : nil
        save(m)
        UndoCenter.shared.record(archived ? "Archived \(m.title)" : "Moved \(m.title) back") { [weak self] in
            guard var back = self?.meeting(id) else { return }
            back.archived = archived ? nil : true
            self?.save(back)
        }
    }

    /// Removes meetings deleted more than 30 days ago.
    func purgeExpired(now: Date = Date()) {
        for m in meetings {
            if let d = m.deletedAt, now.timeIntervalSince(d) > Self.keepDeletedFor { delete(m.id) }
        }
    }

    func setAction(meetingID: UUID, actionID: UUID, done: Bool) {
        // Finished is finished everywhere: other copies of the same job go with it, listed, as one Undo (0.75).
        if done, let a = meeting(meetingID)?.actions?.first(where: { $0.id == actionID }) {
            let copies = SameJob.copies(of: a, in: keptMeetings), all = Set([actionID] + copies.map(\.action.id))
            // What was written for it and not sent, and the questions that only asked whether it was done (0.76).
            let unsent = waitingStarted.filter { $0.actionID.map(all.contains) ?? false }
            let asked = a.mine == true ? projects.flatMap { p in p.openGaps.filter { SameJob.asksIfDone($0, a.text) }.map { (page: p.name, text: $0) } } : []
            let waiting = a.mine == true ? followedRows.first { $0.id == actionID }?.input.waitingOn : nil
            let on = meeting(meetingID).flatMap { a.projects(in: $0).first } ?? ""
            let with = [copies.isEmpty ? nil : copies.count == 1 ? "1 copy" : "\(copies.count) copies", unsent.isEmpty ? nil : unsent.count == 1 ? "an unsent draft" : "\(unsent.count) unsent drafts", asked.isEmpty ? nil : asked.count == 1 ? "1 question" : "\(asked.count) questions"].compactMap { $0 }
            UndoCenter.shared.together("Marked done" + (with.isEmpty ? "" : ", with \(NextStep.list(with))") + ": \(a.text)") {
                setOneAction(meetingID: meetingID, actionID: actionID, done: true)
                for c in copies { setOneAction(meetingID: c.meeting, actionID: c.action.id, done: true) }
                for s in unsent { dropStarted(s.id) }
                for q in asked { setGap(q.text, .answered, answer: "Done", in: q.page) }
            }
            // Someone was waiting for it: the words are there, never sent.
            if let waiting, isKnown(waiting) { UndoCenter.shared.offer(.finished(a.text, who: waiting, project: on)) }
            return
        }
        setOneAction(meetingID: meetingID, actionID: actionID, done: done)
    }

    private func setOneAction(meetingID: UUID, actionID: UUID, done: Bool) {
        var unlearned = 0
        updateAction(meetingID: meetingID, actionID: actionID, label: done ? "Marked done" : "Marked not done") { a in
            // A Maybe that turned out real: forget lessons like it, so similar items show under Actions again.
            if done, ActionLearning.showsAsMaybe(a) { unlearned = ActionLearning.unlearn(like: a.text); a.kind = "action" }
            a.done = done
            DoneLog.set(a.id, done)
        }
        if unlearned > 0 { Platform.announce("Similar items will show under Actions again") }
    }

    /// Puts back an earlier summary (with its record and actions); the current one becomes an earlier version.
    func restoreSummary(meetingID: UUID, version: UUID) {
        guard var m = meeting(meetingID), let v = m.earlierSummaries?.first(where: { $0.id == version }) else { return }
        var earlier = (m.earlierSummaries ?? []).filter { $0.id != version }
        if let now = m.summary { earlier.append(SummaryVersion(writtenBefore: Date(), summary: now, record: m.record, actions: m.actions)) }
        m.earlierSummaries = Array(earlier.suffix(5))
        m.summary = v.summary
        m.record = v.record
        m.actions = v.actions
        save(m)
    }

    /// Changes one action item and records how to put it back (0.8.3).
    /// A new date moves that one action to where it now belongs; the rest of the user's order stays (0.43).
    private func placeAgain(_ id: UUID) -> (before: RankFile, after: RankFile)? {
        guard ranking.list.contains(id) || ranking.payoff.contains(id) else { return nil }
        let before = ranking
        var r = ranking
        r.list.removeAll { $0 == id }
        r.payoff.removeAll { $0 == id }
        saveRankingQuietly(r)
        return (before, ranking)
    }

    /// First, last, or above or below another action, as said in a chat (0.43).
    func placeAction(_ id: UUID, _ to: String, by other: UUID? = nil) {
        let full = RankedActions(store: self, mineOnly: false).fullList
        guard full.contains(id) else { return }
        var out = full.filter { $0 != id }
        switch to {
        case "first": out.insert(id, at: 0)
        case "last": out.append(id)
        default:
            guard let other, let at = out.firstIndex(of: other) else { return }
            out.insert(id, at: to == "above" ? at : at + 1)
        }
        guard out != full else { return }
        changeRanking("Moved an action") { $0.list = out }
    }

    func updateAction(meetingID: UUID, actionID: UUID, label: String, offer: Bool = true, _ change: (inout ActionItem) -> Void) {
        guard var m = meeting(meetingID), var actions = m.actions,
              let i = actions.firstIndex(where: { $0.id == actionID }) else { return }
        let before = actions[i]
        change(&actions[i])
        // The day it was finished, kept with it (0.39).
        if actions[i].done != before.done { actions[i].doneAt = actions[i].done ? Date() : nil }
        let after = actions[i]
        guard after != before else { return }
        let order = after.due != before.due ? placeAgain(actionID) : nil
        m.actions = actions
        save(m)
        DueReminders.refresh(keptMeetings)
        // A word swapped for another, or an idea nobody owns put under Maybe, is worth noticing when it keeps happening (0.18).
        if before.text != after.text { learnWords(actionID, from: before.text, to: after.text, project: after.projects(in: m).first, meetingID: meetingID) }
        if !before.isMaybe, after.isMaybe, (after.owner ?? "").trimmingCharacters(in: .whitespaces).isEmpty, after.mine != true {
            learn(Correction(kind: .maybe, place: actionID, project: after.projects(in: m).first, meetingID: meetingID))
        }
        UndoCenter.shared.record(UndoWords.named(label, after.text)) { [weak self] in
            guard var back = self?.meeting(meetingID), var list = back.actions,
                  let j = list.firstIndex(where: { $0.id == actionID }) else { return }
            if before.dismissed == nil, after.dismissed == "discussion", list[j].dismissed == "discussion" {
                ActionLearning.remove(list[j].text)
            }
            // Only this change comes out: one made since (another receipt in the same chat) stays true (0.9.6).
            list[j].takeOut(after, before: before)
            back.actions = list
            self?.save(back)
            // Its old place comes back with its old date, unless the order was changed since (0.43).
            if let self, let order, self.ranking.list == order.after.list, self.ranking.payoff == order.after.payoff {
                var r = self.ranking
                r.list = order.before.list; r.payoff = order.before.payoff
                self.saveRankingQuietly(r)
            }
        }
        // Someone else's work changed: offer to tell them, beside Undo (0.31).
        guard offer, let who = after.owner, after.mine != true, !after.done, !after.isDismissed, !after.isMaybe, !isMe(who) else { return }
        let project = after.projects(in: m).first ?? m.title
        if KnowHow.plain(who) != KnowHow.plain(before.owner ?? "") { UndoCenter.shared.offer(.given(after.text, who: who, project: project, risk: false)) }
        else if after.due != before.due, let to = ActionDue.date(from: after.due, meetingDate: m.startedAt) {
            UndoCenter.shared.offer(.moved(Tell.thing(after.text), from: ActionDue.date(from: before.due, meetingDate: m.startedAt), to: to, who: who, project: project))
        }
    }

    /// Not an action. Only "just discussion" teaches the sorting; nothing is ever hidden from Claude's list.
    func dismissAction(meetingID: UUID, actionID: UUID, reason: String) {
        var text = ""
        updateAction(meetingID: meetingID, actionID: actionID, label: reason == "done" ? "Marked done" : "Not an action") { a in
            text = a.text
            if reason == "done" { a.done = true } else { a.dismissed = reason }
        }
        if reason != "done" { judged(not: 1) }
        if reason == "discussion", !text.isEmpty { ActionLearning.learn(notAnAction: text) }
    }

    func tagSpeakers(meetingID: UUID, lapID: UUID, speakers: [String]) {
        guard var m = meeting(meetingID), let i = m.laps.firstIndex(where: { $0.id == lapID }) else { return }
        m.laps[i].speakers = speakers.isEmpty ? nil : speakers
        save(m)
    }

    /// Meetings whose title, summary, briefs or transcript contain the words, most recent first.
    func search(_ query: String) -> [Meeting] {
        MeetingSearch.matches(keptMeetings.filter { !$0.isOwn }, query: query)
    }

    /// Ended meetings with a summary, most recent first, for use as background. Archived ones count; deleted don't.
    func pastMeetings(excluding id: UUID?, limit: Int) -> [Meeting] {
        guard limit > 0 else { return [] }
        return meetings
            .filter { $0.id != id && !$0.isDeleted && $0.endedAt != nil && !($0.summary ?? "").isEmpty }
            .sorted { $0.startedAt > $1.startedAt }
            .prefix(limit)
            .map { $0 }
    }
}

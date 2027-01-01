import Foundation

/// Makes a change the user confirmed on a card in a chat (0.9.6). Called only from the card's button, never with what
/// the AI wrote. The receipt says done only after the file is saved; if it can't be saved, the change is taken back.
@MainActor
enum ChatChanges {
    /// The Undo entry behind each receipt, while the app is open (Undo is kept in memory only).
    private static var undoEntries: [UUID: UUID] = [:]

    static func undoEntry(_ change: UUID) -> UUID? { undoEntries[change] }

    /// `keep` stores the change's new state where it came from; it's called again if the user undoes it later.
    static func apply(_ change: ChatChange, store: MeetingStore, keep: @escaping (ChatChange) -> Void) {
        guard change.isWaiting else { return }
        var c = change
        c.at = Date()
        func fail(_ why: String) {
            c.state = "failed"
            c.note = why
            keep(c)
            Platform.announce(why)
        }
        guard let kind = c.known else { return fail("This version of the app can't make that change.") }
        if [.move, .riskMove, .questionMove].contains(kind) { store.makeTeamPage(c.value) }
        if let why = changedSince(c, kind, store: store) { return fail(why) }

        let before = UndoCenter.shared.recent.first?.id
        let was = action(c, store)
        perform(c, kind, store: store)
        guard let entry = UndoCenter.shared.recent.first?.id, entry != before else {
            return fail("It was already that way, so nothing changed.")
        }
        let saved: Bool
        switch kind {
        case .person, .personName, .mergePeople, .term: saved = true
        case .log, .handed: saved = true
        case .addAction where c.meetingID == nil: saved = true
        case .team, .note: saved = !store.knowHowWaiting
        case .projectOrder, .actionOrder: saved = store.rankingSaved
        default: if let m = c.meetingID { saved = store.isSaved(m) } else { saved = store.projectsSaved }
        }
        guard saved else {
            UndoCenter.shared.undo(entry)
            return fail("That couldn't be saved, so nothing changed. Try again in a moment.")
        }
        c.state = "done"
        undoEntries[c.id] = entry
        let done = c
        UndoCenter.shared.whenUndone(entry) {
            var back = done
            back.at = Date()
            if let was, let now = action(done, store), !putBack(kind, was, now) {
                // Changed again since, so Undo left it alone: the receipt never says otherwise (0.9.7).
                back.note = "You've changed it since, so it was left as it is."
                Platform.announce("You've changed it since, so it was left as it is.")
            } else {
                back.state = "undone"
            }
            keep(back)
        }
        keep(c)
        TubeDrums.play(c.isMerge || kind == .mergeProjects || kind == .mergePeople ? .merge : kind == .done ? .done : .right)
        Platform.announce("\(c.receipt): \(c.item)")
    }

    private static func action(_ c: ChatChange, _ store: MeetingStore) -> ActionItem? {
        guard let m = c.meetingID, let id = c.actionID else { return nil }
        return store.meeting(m)?.actions?.first { $0.id == id }
    }

    /// Whether what this change touched is back as it was.
    private static func putBack(_ kind: ChatChange.Kind, _ was: ActionItem, _ now: ActionItem) -> Bool {
        switch kind {
        case .done: return now.done == was.done
        case .reopen: return now.done == was.done && now.dismissed == was.dismissed
        case .notAction: return now.dismissed == was.dismissed
        case .owner: return now.owner == was.owner
        case .due: return now.due == was.due
        case .wording: return now.text == was.text
        case .move: return now.project == was.project
        default: return true
        }
    }

    static func decline(_ change: ChatChange, keep: (ChatChange) -> Void) {
        guard change.isWaiting else { return }
        var c = change
        c.state = "declined"
        c.at = Date()
        keep(c)
        Platform.announce("Nothing changed")
    }

    /// Why the change no longer fits: the item is gone, or isn't what the card showed.
    private static func changedSince(_ c: ChatChange, _ kind: ChatChange.Kind, store: MeetingStore) -> String? {
        let gone = "That item isn't there any more, so nothing changed."
        let moved = "That item has changed since, so nothing was changed. Ask again."
        if let id = c.actionID {
            guard let a = c.meetingID.flatMap({ store.meeting($0) })?.actions?.first(where: { $0.id == id }) else { return gone }
            if a.text != c.item { return moved }
            if kind == .move, c.value.flatMap({ store.project(named: $0) }) == nil { return "There\u{2019}s no project called \(c.value ?? "that") yet, so nothing moved. Make it first." }
            if kind == .owner, a.owner != c.was { return moved }
            if kind == .due, a.due != c.was { return moved }
            if kind == .mergeActions {
                for (i, other) in (c.with ?? []).enumerated() {
                    let now = store.keptMeetings.flatMap { $0.actions ?? [] }.first { $0.id == other }
                    guard let now, !now.done, !now.isDismissed else { return gone }
                    if let also = c.also, i < also.count, now.text != also[i] { return moved }
                }
            }
            return nil
        }
        switch kind {
        case .person, .personName, .mergePeople, .team, .term, .note: return nil
        case .handed: return store.work.handed.contains { $0.id == c.itemID && $0.isOpen } ? nil : gone
        case .meetingName, .meetingProject:
            guard let m = c.meetingID.flatMap({ store.meeting($0) }) else { return gone }
            return m.title == c.item ? nil : moved
        default: break
        }
        if kind == .log { return nil }
        if kind == .addAction, c.meetingID == nil { return nil }
        if kind == .addAction { return c.meetingID.flatMap({ store.meeting($0) }) == nil ? "That meeting isn't there any more, so nothing was added." : nil }
        guard store.projectsReady else { return "Your projects are still coming down from iCloud. Ask again in a moment." }
        if kind == .newProject { return store.project(named: c.item).map { "There\u{2019}s already a project called \($0.name)." } }
        guard let p = c.project.flatMap({ store.project(named: $0) }) else { return gone }
        if kind == .close {
            guard let it = p.items.first(where: { $0.id == c.itemID }) else { return gone }
            if it.text != c.item { return moved }
        }
        if [.lineWording, .riskOwner, .riskBoard, .riskScore, .riskMove, .mergeLines].contains(kind) {
            let ids: [UUID] = [c.itemID].compactMap { $0 } + (c.with ?? [])
            let texts: [String] = [c.item] + (c.also ?? [])
            for (i, id) in ids.enumerated() {
                guard let it = p.items.first(where: { $0.id == id }) else { return gone }
                if i < texts.count, it.text != texts[i] { return moved }
            }
            if kind == .riskOwner, p.items.first(where: { $0.id == c.itemID })?.roamOwner != c.was { return moved }
        }
        if [.answer, .questionWording, .questionNotNeeded, .mergeQuestions, .questionMove].contains(kind), !([c.item] + (c.also ?? [])).allSatisfy(p.gaps.contains) { return gone }
        if kind == .riskMove || kind == .mergeProjects || kind == .questionMove, c.value.flatMap({ store.project(named: $0) }) == nil { return gone }
        if kind == .status, p.level.words != c.was { return moved }
        if kind == .projectOrder, store.place(of: p.name).map({ "\($0)" }) != c.was { return moved }
        return nil
    }

    private static func perform(_ c: ChatChange, _ kind: ChatChange.Kind, store: MeetingStore) {
        let value = c.value ?? ""
        if let m = c.meetingID, let a = c.actionID {
            switch kind {
            case .done: store.setAction(meetingID: m, actionID: a, done: true)
            case .reopen:
                store.updateAction(meetingID: m, actionID: a, label: "Opened again") { $0.done = false; $0.dismissed = nil }
            case .notAction: store.dismissAction(meetingID: m, actionID: a, reason: "vague")
            case .owner:
                guard !value.isEmpty else { return }
                let me = AppSettings.userName
                let mine = value == "You" || (!me.isEmpty && value.caseInsensitiveCompare(me) == .orderedSame)
                store.updateAction(meetingID: m, actionID: a, label: "Changed the owner") { $0.owner = value; $0.mine = mine }
            case .due: store.updateAction(meetingID: m, actionID: a, label: "Changed when it's due") { $0.due = ActionDue.typed(value, meetingDate: store.meeting(m)?.startedAt ?? Date()) }
            case .wording:
                store.updateAction(meetingID: m, actionID: a, label: "Edited an action") { x in
                    if x.originalText == nil { x.originalText = x.text }
                    x.text = value
                }
            case .actionOrder: store.placeAction(a, value, by: c.with?.first)
            case .move: store.updateAction(meetingID: m, actionID: a, label: "Moved to \(value)") { $0.project = value }
            case .mergeActions: store.mergeActions(a, in: m, with: c.with ?? [], text: value, owner: c.owner, due: c.was)
            default: break
            }
            return
        }
        if kind == .addAction, let m = c.meetingID { store.addAction(c.item, to: m); return }
        if kind == .addAction { store.addHeld(c.item, owner: c.owner, due: c.was, project: c.project); return }
        if kind == .log { store.logGiven(c.item, how: c.column, from: c.owner, project: c.project, about: c.with?.first); return }
        switch kind {
        case .newProject: store.addProject(c.item); return
        case .handed:
            guard let h = store.work.handed.first(where: { $0.id == c.itemID }) else { return }
            if value == "tomorrow" { store.handedTomorrow(h) } else if value == "drop" { store.handedDrop(h) } else { store.handedDid(h) }
            return
        case .person:
            store.addPeople([.init(name: c.item, email: nil, role: value)])
            return
        case .personName, .mergePeople: store.sameName(c.item, value); return
        case .team:
            if c.isNewTeam, store.knowHow.area(named: value) == nil {
                UndoCenter.shared.together("Made \(value), with \(c.item) in it") {
                    store.addArea(value)
                    store.changeArea(Subject.key(value), label: "\(c.item) is in \(value)") { $0.members.append(c.item) }
                }
                return
            }
            store.changeArea(Subject.key(value), label: "\(c.item) is in \(value)") { a in
                if !a.everyone.contains(where: { PersonName.key($0) == PersonName.key(c.item) }) { a.members.append(c.item) }
            }
            return
        case .term:
            let had = store.glossary.first { $0.id == c.item.lowercased() }
            store.saveTerm(GlossaryTerm(term: c.item, meaning: value, addedFrom: had?.addedFrom, checked: true), replacing: had)
            return
        case .note:
            store.saveNote(StandingNote(text: c.item, scope: c.project == nil ? .everything : .project, about: c.project))
            return
        case .meetingName: if let m = c.meetingID { store.rename(m, to: value) }; return
        case .meetingProject: if let m = c.meetingID { store.linkMeeting(m, to: value, true) }; return
        default: break
        }
        guard let p = c.project else { return }
        switch kind {
        case .lineWording: if let id = c.itemID { store.editLine(id, text: value, in: p) }
        case .riskOwner:
            guard let id = c.itemID, !value.isEmpty else { return }
            store.editRisk(id, in: p, label: RiskTrail.hasIt(value)) { it in
                it.roamOwner = value
                // Someone has it now, so it isn't in Nobody owns it.
                if RiskBoard.Column(stored: it.roam) == .notRoamed { it.roam = RiskBoard.Column.owned.stored }
                it.updatedAt = Date()
            }
        case .riskBoard: if let id = c.itemID { store.moveRisk(id, to: RiskBoard.Column(stored: value), in: p) }
        case .riskScore:
            let n = value.split(separator: ",").map { Int($0) ?? 0 }
            guard let id = c.itemID, n.count == 2 else { return }
            store.editRisk(id, in: p, label: "Score: \(ChatChange.scoreWords(value))") { it in
                if n[0] > 0 { it.likelihood = n[0] }
                if n[1] > 0 { it.impact = n[1] }
            }
        case .riskMove: if let id = c.itemID { store.moveRisks([id], from: p, to: value) }
        case .mergeLines: if let id = c.itemID { store.mergeLines(id, with: c.with ?? [], text: value, owner: c.owner, column: c.column, in: p) }
        case .questionWording: store.mergeQuestions([c.item], into: value, in: p)
        case .questionMove: store.moveQuestion(c.item, from: p, to: value)
        case .questionNotNeeded: store.setGap(c.item, .notNeeded, in: p)
        case .mergeQuestions: store.mergeQuestions([c.item] + (c.also ?? []), into: value, in: p)
        case .renameProject: store.renameProject(p, to: value)
        case .mergeProjects: store.mergeProject(p, into: value)
        case .projectOrder: if let n = Int(value) { store.placeProject(p, at: n) }
        case .answer: store.setGap(c.item, .answered, answer: value, in: p)
        case .status:
            // Nothing readable would hand the status back to the AI.
            guard let level = ProjectStatus.Level(rawValue: value) else { return }
            store.setStatus(level, reason: c.reason ?? "", in: p)
        case .position: store.addPosition(c.item, to: p)
        case .addQuestion: store.addQuestion(c.item, toProject: p)
        case .addRisk:
            store.editProject(p, label: "Added a risk to \(p)") { page in
                page.items.append(.init(id: UUID(), kind: .risk, text: c.item, heardCount: 1, confirmed: true, closed: false, sources: [], updatedAt: Date(), roam: c.owner == nil ? nil : RiskBoard.Column.owned.stored, roamOwner: c.owner))
            }
        case .addDate: store.addMilestone(c.item, date: c.value.flatMap { ActionDue.date(from: ActionDue.typed($0, meetingDate: Date()), meetingDate: Date()) }, owner: c.owner, in: p)
        case .close:
            guard let id = c.itemID else { return }
            store.editProject(p, label: "Closed: \(c.item)") { page in
                guard let i = page.items.firstIndex(where: { $0.id == id }) else { return }
                page.items[i].closed = true
                page.items[i].updatedAt = Date()
            }
        default: break
        }
    }
}

extension MeetingStore {
    /// What proposals in a chat are matched against.
    func chatRecords(this action: UUID? = nil, addTo meeting: UUID? = nil, excluding live: UUID? = nil) -> ChatProposal.Records {
        ChatProposal.Records(meetings: keptMeetings.filter { $0.id != live }, projects: projects + knowHow.areas.filter { project(named: $0.name) == nil }.map { ProjectStatus(name: $0.name, updatedAt: .distantPast) }, people: people, known: everyone,
                             readerName: AppSettings.userName, thisAction: action, newActionMeeting: meeting, teams: knowHow.areas, inOrder: productsInOrder, hasOrder: !ranking.projects.isEmpty, terms: glossary, handed: work.handed)
    }

    /// While a meeting records (0.76): its own actions can't be changed by what the AI wrote, but one can be added to it.
    func liveRecords(_ live: Meeting) -> ChatProposal.Records {
        var r = chatRecords(addTo: live.id, excluding: live.id)
        var shell = live
        // Only its name goes in, so nothing in it can be picked.
        shell.actions = []; shell.laps = []
        r.meetings.append(shell)
        return r
    }

    /// Open actions from the same meeting, or on the same project about the same thing, so a chat about one can finish the other (0.38).
    func actionsNear(_ a: ActionItem, in meeting: Meeting, most: Int = 20) -> String {
        let words = GapMatch.words(a.text), on = Set(a.projects(in: meeting).map(MeetingLibrary.key))
        var found: [(n: Int, line: String)] = []
        for m in keptMeetings {
            for o in m.actions ?? [] where o.id != a.id && !o.done && !o.isDismissed {
                let shared = GapMatch.words(o.text).intersection(words).count
                guard m.id == meeting.id || shared > 1 && !on.isDisjoint(with: o.projects(in: m).map(MeetingLibrary.key)) else { continue }
                found.append((shared, "- \(o.text) | \(o.mine == true ? "the reader" : o.owner.map { TeamName.owner($0) } ?? "nobody") [id \(o.id.uuidString)]"))
            }
        }
        return found.sorted { $0.n > $1.n }.prefix(most).map(\.line).joined(separator: "\n")
    }

    /// Several lines on one page become one (0.17): the first keeps its place, with everything heard about the others.
    func mergeLines(_ id: UUID, with others: [UUID], text: String, owner: String? = nil, column: String? = nil, in project: String) {
        editProject(project, label: "Merged \(others.count + 1) into 1") { p in
            p = StatusBook.merged(id, with: others, text: text, owner: owner, column: column, in: p, at: Date())
        }
    }

    /// Questions a page can't answer yet become one. One question alone only gets new words.
    func mergeQuestions(_ list: [String], into text: String, in project: String) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, let first = list.first else { return }
        editProject(project, label: list.count > 1 ? "Merged \(list.count) questions" : "Changed the wording") { p in
            guard let at = p.gaps.firstIndex(of: first) else { return }
            p.gaps[at] = t
            p.gaps.removeAll { list.dropFirst().contains($0) && $0 != t }
            let keys = Set(list.map(MeetingLibrary.key))
            // What the user already did with one of them stays with the new one.
            let had = p.gapStates.first { keys.contains($0.key) && $0.answer != nil } ?? p.gapStates.first { keys.contains($0.key) }
            p.gapStates.removeAll { keys.contains($0.key) }
            if var s = had { s.key = MeetingLibrary.key(t); s.text = t; p.gapStates.append(s) }
        }
    }

    /// Several actions become one; the others leave the list as duplicates, and can be brought back.
    func mergeActions(_ id: UUID, in meetingID: UUID, with others: [UUID], text: String, owner: String?, due: String?) {
        let me = AppSettings.userName
        UndoCenter.shared.together("Merged \(others.count + 1) actions") {
            updateAction(meetingID: meetingID, actionID: id, label: "Merged") { a in
                if a.text != text {
                    if a.originalText == nil { a.originalText = a.text }
                    a.text = text
                }
                if let owner, owner != a.owner { a.owner = owner; a.mine = owner == "You" || (!me.isEmpty && owner.caseInsensitiveCompare(me) == .orderedSame) }
                if let due { a.due = due }
            }
            for o in others {
                guard let m = keptMeetings.first(where: { ($0.actions ?? []).contains { $0.id == o } }) else { continue }
                dismissAction(meetingID: m.id, actionID: o, reason: "duplicate")
            }
        }
    }

    /// The newest copy of a change made in a discussion (it may have been decided on another screen or device).
    func chatChange(_ c: ChatChange) -> ChatChange {
        for d in discussions {
            for t in d.turns { if let have = t.changes?.first(where: { $0.id == c.id }) { return ChatChange.later(have, c) } }
        }
        return c
    }

    /// Keeps a change's new state with the discussion turn, or the question asked during a meeting, it came from.
    func keepChange(_ c: ChatChange) {
        for d in discussions {
            for (i, t) in d.turns.enumerated() {
                guard let j = t.changes?.firstIndex(where: { $0.id == c.id }) else { continue }
                var copy = d
                copy.turns[i].changes?[j] = c
                saveDiscussion(copy)
                return
            }
        }
        for m in meetings {
            for (i, a) in (m.liveAsks ?? []).enumerated() {
                guard let j = a.changes?.firstIndex(where: { $0.id == c.id }) else { continue }
                var copy = m
                copy.liveAsks?[i].changes?[j] = c
                save(copy)
                return
            }
        }
    }
}

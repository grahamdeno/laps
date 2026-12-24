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
        if let why = changedSince(c, kind, store: store) { return fail(why) }

        let before = UndoCenter.shared.recent.first?.id
        let was = action(c, store)
        perform(c, kind, store: store)
        guard let entry = UndoCenter.shared.recent.first?.id, entry != before else {
            return fail("It was already that way, so nothing changed.")
        }
        let saved: Bool
        if let m = c.meetingID { saved = store.isSaved(m) } else { saved = store.projectsSaved }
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
            if kind == .owner, a.owner != c.was { return moved }
            if kind == .due, a.due != c.was { return moved }
            return nil
        }
        if kind == .addAction { return c.meetingID.flatMap({ store.meeting($0) }) == nil ? "That meeting isn't there any more, so nothing was added." : nil }
        guard store.projectsReady else { return "Your projects are still coming down from iCloud. Ask again in a moment." }
        guard let p = c.project.flatMap({ store.project(named: $0) }) else { return gone }
        if kind == .close {
            guard let it = p.items.first(where: { $0.id == c.itemID }) else { return gone }
            if it.text != c.item { return moved }
        }
        if kind == .answer, !p.gaps.contains(c.item) { return gone }
        if kind == .status, p.level.words != c.was { return moved }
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
            case .due: store.updateAction(meetingID: m, actionID: a, label: "Changed when it's due") { $0.due = value }
            case .wording:
                store.updateAction(meetingID: m, actionID: a, label: "Edited an action") { x in
                    if x.originalText == nil { x.originalText = x.text }
                    x.text = value
                }
            case .move: store.updateAction(meetingID: m, actionID: a, label: "Moved to \(value)") { $0.project = value }
            default: break
            }
            return
        }
        if kind == .addAction, let m = c.meetingID { store.addAction(c.item, to: m); return }
        guard let p = c.project else { return }
        switch kind {
        case .answer: store.setGap(c.item, .answered, answer: value, in: p)
        case .status:
            // Nothing readable would hand the status back to the AI.
            guard let level = ProjectStatus.Level(rawValue: value) else { return }
            store.setStatus(level, reason: c.reason ?? "", in: p)
        case .position: store.addPosition(c.item, to: p)
        case .addQuestion: store.addQuestion(c.item, toProject: p)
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
        ChatProposal.Records(meetings: keptMeetings.filter { $0.id != live }, projects: projects, people: people,
                             readerName: AppSettings.userName, thisAction: action, newActionMeeting: meeting)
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

import Foundation

/// The user's own changes to a project page (0.9.2): their position notes, and each risk's ROAM column, owner,
/// score and whether it's outside their plan. Every change can be undone.
extension MeetingStore {
    func editProject(_ name: String, label: String, _ change: (inout ProjectStatus) -> Void) {
        guard let before = project(named: name) else { return }
        var after = before
        change(&after)
        guard after != before else { return }
        changeProject(label, from: before, to: after)
    }

    func addPosition(_ text: String, to project: String) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        editProject(project, label: "Added to your position") {
            $0.position.append(.init(id: UUID(), text: t, addedAt: Date()))
        }
    }

    func editPosition(_ id: UUID, text: String, in project: String) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        editProject(project, label: t.isEmpty ? "Removed from your position" : "Changed your position") { p in
            if t.isEmpty { p.position.removeAll { $0.id == id } }
            else if let i = p.position.firstIndex(where: { $0.id == id }) { p.position[i].text = t; p.position[i].addedAt = Date() }
        }
    }

    /// A change the user makes to one risk: it's theirs from now on, so Claude's later suggestions don't replace it.
    func editRisk(_ id: UUID, in project: String, label: String, _ change: (inout ProjectStatus.Item) -> Void) {
        let it = self.project(named: project)?.items.first { $0.id == id }
        let named = UndoWords.named(label, it.map { ProjectLine.title($0.text) } ?? "")
        // The same risk on another project's page changes with it, as one Undo (0.42).
        let spots = [(project, id)] + twins(id).map { ($0.project, $0.item.id) }
        UndoCenter.shared.together(named) {
            for (page, risk) in spots {
                editProject(page, label: named) { p in
                    guard let i = p.items.firstIndex(where: { $0.id == risk }) else { return }
                    change(&p.items[i])
                    p.items[i].roamSuggested = false
                }
            }
        }
    }

    /// Naming someone means the risk is owned (0.27): one nobody had sorted yet moves to Owned. Taking the name off leaves a mitigated or accepted one where it is.
    func setRiskOwner(_ id: UUID, _ owner: String?, in project: String) {
        defer {
            if let owner, !isMe(owner), let r = self.project(named: project)?.items.first(where: { $0.id == id }), r.roamOwner == owner {
                UndoCenter.shared.offer(.given(r.text, who: owner, project: project, risk: true))
            }
        }
        editRisk(id, in: project, label: owner.map { "\($0) has it" } ?? "Nobody has it") { r in
            r.roamOwner = owner
            let now = RiskBoard.Column(stored: r.roam)
            if owner != nil, now == .notRoamed { r.roam = RiskBoard.Column.owned.stored }
            if owner == nil, now == .owned { r.roam = RiskBoard.Column.notRoamed.stored }
        }
    }

    func moveRisk(_ id: UUID, to column: RiskBoard.Column, in project: String) {
        editRisk(id, in: project, label: column.plain) { it in
            if column == .resolved { it.closed = true }
            else {
                it.closed = false
                it.roam = column.stored
                // Put back under "Nobody owns it", so the name comes off too.
                if column == .notRoamed { it.roamOwner = nil }
            }
            it.updatedAt = Date()
        }
    }
}

// 0.9.3: setting the status yourself, the questions a report can't answer yet, and milestones linked to Jira.
extension MeetingStore {
    /// What the user's own records say about a project's state (0.9.3), for reports and cards.
    func statusSignals(_ page: ProjectStatus) -> [String] { StatusSignals.reasons(page, jira: jiraItems(forPage: page.name)) }

    /// Jira items for a status page's project (empty when no Jira project matches it).
    func jiraItems(forPage name: String) -> [JiraItem] {
        guard let p = jiraProject(forPage: name) else { return [] }
        return jira.items.filter { $0.project == p }
    }

    /// The user's own name (0.33). Actions already heard for them become theirs; one Undo for all of it.
    func nameYou(_ name: String) {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines), was = AppSettings.userName
        guard !n.isEmpty, n != was else { return }
        let full = KnowHow.plain(n), first = full.split(separator: " ").first.map(String.init) ?? full
        // A first name alone is only theirs when nobody else on the people list has it.
        let shared = people.contains { let p = KnowHow.plain($0.name); return p != full && p.split(separator: " ").first.map(String.init) == first }
        func theirs(_ owner: String?) -> Bool { let o = KnowHow.plain(owner ?? ""); return !o.isEmpty && (o == full || (o == first && !shared) || SharedOwner.includes(n, in: owner, people: people)) }
        UndoCenter.shared.together("You\u{2019}re \(n)") {
            for m in keptMeetings { for a in m.actions ?? [] where a.mine != true && theirs(a.owner) { updateAction(meetingID: m.id, actionID: a.id, label: "Yours: \(a.text)", offer: false) { $0.mine = true } } }
            UndoCenter.shared.record("You\u{2019}re \(n)") { [weak self] in AppSettings.userName = was; self?.unshareName(); self?.objectWillChange.send() }
        }
        AppSettings.userName = n
        shareName()
        objectWillChange.send()
    }

    // MARK: Telling someone (0.31)

    /// The user's name as the people list writes it: with only a first name set, they were offered by their full name beside "You" (0.73).
    var myFullName: String { MeetingFocus.matchPerson(AppSettings.userName, people: people)?.name ?? AppSettings.userName }

    func isMe(_ name: String) -> Bool {
        let n = KnowHow.plain(name)
        return ["", "you", "me"].contains(n) || (!AppSettings.userName.isEmpty && (SharedOwner.isSame(AppSettings.userName, name, people: people) || n == once("myListedName") { MeetingFocus.matchPerson(AppSettings.userName, people: people).map { KnowHow.plain($0.name) } ?? "" }))
    }

    /// Nothing to say to, or ask of, the user themself (0.68).
    func notToMe(_ m: Matter) -> Matter {
        guard m.tell.contains(where: { isMe($0.who) }) || (!m.askWho.isEmpty && isMe(m.askWho)) else { return m }
        var out = m
        out.tell.removeAll { isMe($0.who) }
        if isMe(out.askWho) { out.askWho = "" }
        return out
    }

    /// Two projects want the user: the one they pick goes to the top of their own list, and the card is settled, as one Undo. Nobody is written to.
    func putFirst(_ w: AcrossProjects.Wanted, settling key: String) {
        UndoCenter.shared.together("\(w.project) first") {
            let r = RankedActions(store: self, mineOnly: true)
            if let id = r.list.first(where: { r.rows[$0]?.item.text == w.what }) {
                let full = ActionRank.reorderSubset(full: r.fullList, newOrder: ActionRank.move(id, to: 0, in: r.list))
                changeRanking("\(w.project) first") { $0.list = full }
            }
            settleOrder(key, label: "\(w.project) first")
        }
    }

    /// The owner of a date that moved hears about it from the user, when it isn't their own.
    private func offerToTell(_ id: UUID, moved to: Date, from before: ProjectStatus?, in project: String) {
        guard let old = before?.items.first(where: { $0.id == id }), let now = self.project(named: project)?.items.first(where: { $0.id == id }), now.text != old.text,
              let who = now.roamOwner, !isMe(who) else { return }
        let was = MilestoneOrder.rows([old]).first?.due
        // The same day said another way isn't news.
        if let was, Calendar.current.isDate(was, inSameDayAs: to) { return }
        // Something else of theirs on this project that has no date.
        let open = self.project(named: project)?.open(.milestone).first { i in
            i.id != id && i.roamOwner.map { KnowHow.plain($0) == KnowHow.plain(who) } == true && MilestoneOrder.dateWords(i.text) == nil
        }
        UndoCenter.shared.offer(.moved(ProjectLine.title(now.text), from: was, to: to, who: who, project: project, open: open.map { ProjectLine.title($0.text) }))
    }

    /// The status sentence can still tell of the date before (0.33): new words are offered on the project's page, never put there by themselves.
    private func statusMayBeOld(_ id: UUID, from before: ProjectStatus?, in project: String) {
        guard let before, let old = before.items.first(where: { $0.id == id }), let page = self.project(named: project), let now = page.items.first(where: { $0.id == id }), now.text != old.text else { return }
        let was = MilestoneOrder.rows([old]).first?.due, is_ = MilestoneOrder.rows([now]).first?.due
        oldStatus = StatusWords.offer(note: page.levelSetByUser == true ? page.levelReason ?? page.note : page.note, title: ProjectLine.title(now.text), from: was, to: is_).map { OldStatus(project: page.name, words: $0) }
    }

    func useStatusWords(_ words: String, in project: String) {
        editProject(project, label: "Updated why \(project) is where it is") { p in
            p.note = words
            if p.levelSetByUser == true { p.levelReason = words }
        }
        oldStatus = nil
    }

    // MARK: Milestones by hand (0.26)

    func finishMilestone(_ id: UUID, _ done: Bool, in project: String) {
        guard let it = self.project(named: project)?.items.first(where: { $0.id == id }) else { return }
        editProject(project, label: "\(ProjectLine.title(it.text)): \(done ? "done" : "not done")") { $0 = MilestoneEdit.finish(id, done, in: $0) }
        if done { used(Feature.roadmap.rawValue) }
        Platform.announce(done ? "Marked done" : "Marked not done")
    }

    /// Help that was asked for has come (0.56).
    func closeAsk(_ id: UUID, in project: String) {
        guard let it = self.project(named: project)?.items.first(where: { $0.id == id }) else { return }
        editProject(project, label: "\(ProjectLine.title(it.text)): done") { p in
            guard let i = p.items.firstIndex(where: { $0.id == id }) else { return }
            p.items[i].closed = true; p.items[i].confirmed = true; p.items[i].updatedAt = Date()
            p.proposals.removeAll { $0.itemID == id }
        }
    }

    func setMilestoneDate(_ id: UUID, _ date: Date?, in project: String) {
        let before = self.project(named: project)
        defer { if let date { offerToTell(id, moved: date, from: before, in: project); statusMayBeOld(id, from: before, in: project) } }
        let title = before?.items.first { $0.id == id }.map { ProjectLine.title($0.text) } ?? ""
        let label = UndoWords.named(date.map { "Moved to \($0.formatted(.dateTime.month(.abbreviated).day()))" } ?? "No date", title)
        UndoCenter.shared.together(label) {
            editProject(project, label: label) { p in
                guard let i = p.items.firstIndex(where: { $0.id == id }) else { return }
                let new = MilestoneEdit.dated(p.items[i].text, date)
                guard new != p.items[i].text else { return }
                p.items[i].previousText = p.items[i].text
                p.items[i].text = new
                p.items[i].confirmed = true
                // The user's date, not Jira's.
                p.items[i].reportUses = "meeting"
                p.items[i].updatedAt = Date()
                p.proposals.removeAll { $0.itemID == id }
            }
            // Theirs from now on, so an import asks instead of moving it (0.70).
            changeThreads(label) { $0.setDate(.line(id), date, how: .setByUser, at: Date()) }
        }
        used(Feature.roadmap.rawValue)
    }

    func setMilestoneOwner(_ id: UUID, _ owner: String?, in project: String) {
        editProject(project, label: owner.map { "\($0) has it" } ?? "Nobody has it") { p in
            guard let i = p.items.firstIndex(where: { $0.id == id }) else { return }
            p.items[i].roamOwner = owner
            p.items[i].roamSuggested = false
            p.items[i].updatedAt = Date()
        }
    }

    func dropMilestone(_ id: UUID, in project: String) {
        editProject(project, label: "Taken off the plan") { $0 = MilestoneEdit.drop(id, from: $0) }
    }

    func addMilestone(_ text: String, date: Date?, owner: String?, in project: String) {
        editProject(project, label: "Added a milestone") { $0 = MilestoneEdit.add(text, date: date, owner: owner, to: $0) }
        used(Feature.roadmap.rawValue)
    }

    /// The user sets the status; it stays until they change it or say yes to the AI's suggestion.
    func setStatus(_ level: ProjectStatus.Level?, reason: String, in project: String) {
        let r = reason.trimmingCharacters(in: .whitespacesAndNewlines)
        editProject(project, label: level.map { "Status set to \($0.words)" } ?? "The AI sets the status again") { p in
            guard let level else {
                // Back to the AI: its newest waiting suggestion, if any, takes effect.
                if let w = p.proposals.last(where: { $0.action == .status }) { p = StatusBook.confirm(w.id, in: p) }
                p.levelSetByUser = nil
                p.levelReason = nil
                return
            }
            p.proposals.removeAll { $0.action == .status }
            if p.level != level {
                p.previousLevel = p.level
                p.levelChangedAt = Date()
                if r.isEmpty { p.note = "" } // the AI's old reason no longer fits
            }
            p.level = level
            p.levelSetByUser = true
            p.levelReason = r.isEmpty ? nil : r
            if !r.isEmpty { p.note = r }
        }
    }

    /// Asked, Answered (with an optional answer), Not needed or Later for one question; nil clears it.
    func setGap(_ text: String, _ state: ProjectStatus.GapState.State?, answer: String? = nil, in project: String) {
        let key = MeetingLibrary.key(text)
        let label: String
        switch state {
        case .asked: label = "Marked asked"
        case .answered: label = "Answered"
        case .notNeeded: label = "Not needed"
        case .later: label = "Later"
        default: label = "Back to ask"
        }
        editProject(project, label: label) { p in
            p.gapStates.removeAll { $0.key == key }
            if let state {
                let a = answer?.trimmingCharacters(in: .whitespacesAndNewlines)
                p.gapStates.append(.init(key: key, text: text, state: state, answer: (a?.isEmpty ?? true) ? nil : a, at: Date()))
                p.gapStates = Array(p.gapStates.suffix(200))
            }
        }
    }

    /// Links a milestone to a Jira item ("" says it has none), or clears the link (nil: matched by words again).
    func linkMilestone(_ id: UUID, to key: String?, in project: String) {
        editProject(project, label: key.map { $0.isEmpty ? "Not in Jira" : "Linked to \($0)" } ?? "Link cleared") { p in
            guard let i = p.items.firstIndex(where: { $0.id == id }) else { return }
            p.items[i].jiraKey = key
        }
    }

    /// The user's own words for a line on a project's page (0.13): theirs, so it's firm.
    func editLine(_ id: UUID, text: String, in project: String) {
        // A risk two projects share keeps the same words on both, or it would come apart (0.42).
        let also = twins(id)
        guard !also.isEmpty else { changeLine(id, text: text, in: project); return }
        UndoCenter.shared.together("Changed the wording") {
            changeLine(id, text: text, in: project)
            for t in also { changeLine(t.item.id, text: text, in: t.project) }
        }
    }

    private func changeLine(_ id: UUID, text: String, in project: String) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        if let was = self.project(named: project)?.items.first(where: { $0.id == id }), was.text != t {
            learnWords(id, from: was.text, to: t, project: self.project(named: project)?.name, meetingID: was.sources.last?.meetingID)
        }
        editProject(project, label: "Changed the wording") { p in
            guard let i = p.items.firstIndex(where: { $0.id == id }), p.items[i].text != t else { return }
            p.items[i].previousText = p.items[i].text
            p.items[i].text = t
            p.items[i].confirmed = true
            p.items[i].reportUses = nil
            p.items[i].updatedAt = Date()
            p.proposals.removeAll { $0.itemID == id && $0.action != .close }
        }
    }

    /// The one list of people (0.27): the same names as Settings, People, and the user. Every place that picks someone reads it.
    var everyone: [String] { once("everyone") { listEveryone() } }
    private func listEveryone() -> [String] {
        var out = peopleBook().list().map(\.name)
        let me = AppSettings.userName.trimmingCharacters(in: .whitespacesAndNewlines)
        let mine = MeetingFocus.matchPerson(me, people: people)?.name ?? me
        if !mine.isEmpty, !out.contains(where: { PersonName.key($0) == PersonName.key(mine) }) { out.append(mine) }
        return out.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    /// The functional area whose work a line is (0.13).
    func setArea(_ id: UUID, to area: String?, in project: String) {
        editProject(project, label: area.map { "Moved to \($0)" } ?? "Not in a team") { p in
            guard let i = p.items.firstIndex(where: { $0.id == id }) else { return }
            p.items[i].area = area
        }
    }

    /// The user's answer on what waits on what (0.13): right, or not.
    func answerWaits(_ list: [(from: String, to: String)], _ yes: Bool, in project: String) {
        guard !list.isEmpty else { return }
        editProject(project, label: yes ? (list.count == 1 ? "It waits on that" : "\(list.count) waits confirmed") : "Doesn't wait on that") { p in
            for w in list {
                if let i = p.needs.firstIndex(where: { $0.from == w.from && $0.to == w.to }) {
                    p.needs[i].state = yes ? .yes : .no
                    p.needs[i].at = Date()
                } else {
                    p.needs.append(.init(from: w.from, to: w.to, state: yes ? .yes : .no, at: Date()))
                }
            }
        }
    }

    func useDate(_ which: String?, for id: UUID, in project: String) {
        editProject(project, label: which == "jira" ? "Reports use Jira's date" : "Reports use the meeting's date") { p in
            guard let i = p.items.firstIndex(where: { $0.id == id }) else { return }
            p.items[i].reportUses = which
        }
    }
}

extension MeetingStore {
    /// Names a voice in a finished meeting (0.14): on its transcript, in what the AI wrote, and on lines of project pages that came from it.
    func nameVoice(_ from: String, _ to: String, in id: UUID) {
        guard let before = meeting(id) else { return }
        let n = to.trimmingCharacters(in: .whitespacesAndNewlines)
        let after = before.namingVoice(from, n)
        guard after != before else { return }
        UndoCenter.shared.together("That's \(n)") {
            save(after)
            VoiceMemory.shared.rename(from, n, in: id)
            UndoCenter.shared.record("That's \(n)") { [weak self] in
                guard let self, var now = self.meeting(id) else { return }
                VoiceMemory.shared.rename(n, from, in: id)
                now.voices = before.voices
                now.actions = before.actions; now.summary = before.summary; now.record = before.record
                for i in now.laps.indices { if let l = before.laps.first(where: { $0.id == now.laps[i].id }) { now.laps[i] = l } }
                self.save(now)
            }
            guard !VoiceLabel.isNamed(from) else { return }
            let short = n == VoiceLabel.you ? "You" : TeamName.short(n)
            func named(_ s: String) -> String { s.replacingOccurrences(of: NSRegularExpression.escapedPattern(for: from) + "(?![0-9])", with: NSRegularExpression.escapedTemplate(for: short), options: .regularExpression) }
            for p in projects where p.items.contains(where: { $0.sources.last?.meetingID == id && ($0.text + ($0.roamOwner ?? "")).contains(from) }) {
                editProject(p.name, label: "That's \(n)") { page in
                    for i in page.items.indices where page.items[i].sources.last?.meetingID == id {
                        page.items[i].text = named(page.items[i].text)
                        page.items[i].roamOwner = page.items[i].roamOwner.map(named)
                    }
                }
            }
        }
    }

    /// A transcript from Teams (0.14): a meeting of its own, or the words and names of one recorded here. Returns the meeting.
    @discardableResult
    func addTranscript(_ lines: [TranscriptFile.Line], title: String, startedAt: Date, joining: UUID?) -> UUID? {
        let me = AppSettings.userName
        guard !lines.isEmpty else { return nil }
        if let id = joining, let before = meeting(id) {
            save(TranscriptFile.joined(lines, to: before, me: me))
            UndoCenter.shared.record("Used the Teams transcript") { [weak self] in
                guard let self, var now = self.meeting(id) else { return }
                for i in now.laps.indices {
                    guard let l = before.laps.first(where: { $0.id == now.laps[i].id }) else { continue }
                    now.laps[i].said = l.said; now.laps[i].pieces = l.pieces; now.laps[i].transcript = l.transcript
                }
                now.voices = before.voices
                self.save(now)
            }
            Task { _ = await Summarizer.summarize(meetingID: id, store: self) }
            return id
        }
        let m = TranscriptFile.meeting(lines, title: title, startedAt: startedAt, me: me)
        save(m)
        UndoCenter.shared.record("Added \(m.title)") { [weak self] in self?.softDelete(m.id) }
        if Date().timeIntervalSince(startedAt) < SummaryQueue.maxAge - 86_400 {
            SummaryQueue.add(m.id)
            SummaryQueue.resume(store: self)
        } else {
            // The queue gives up on old meetings; this one was just asked for.
            Task { _ = await Summarizer.summarize(meetingID: m.id, store: self) }
        }
        return m.id
    }

    /// The user says a meeting is, or isn't, about a project (0.13). Up to 3, as the summary is told; the page of one just added
    /// takes in the meeting. Undoable.
    func linkMeeting(_ id: UUID, to project: String, _ on: Bool) {
        if on, let a = wholeTeam(project) { setWholeTeam(id, a.name); return }
        guard var m = meeting(id), m.record != nil else { return }
        let was = (project: m.project, projects: m.record?.projects ?? [], given: m.given?.projects)
        var names = MeetingLibrary.projects(of: m).filter { MeetingLibrary.key($0) != MeetingLibrary.key(project) }
        if on { names = Array((names + [project]).prefix(m.given == nil ? 3 : 8)) }
        m.record?.projects = names
        // The first is kept as the user's choice, so writing the summary again doesn't lose it.
        m.project = names.first
        if m.given != nil { m.given?.projects = names.count > 1 ? names : nil }
        save(m)
        UndoCenter.shared.record(on ? "Linked to \(project)" : "Not about \(project)") { [weak self] in
            guard let self, var back = self.meeting(id) else { return }
            back.record?.projects = was.projects
            back.project = was.project
            back.given?.projects = was.given
            self.save(back)
        }
        if on, self.project(named: project) != nil { Task { await StatusUpdater.update(meetingID: id, store: self) } }
    }

    /// Marks a question suggested in a past meeting as asked (or no longer needed), so it stops coming back. Undoable.
    func markAsked(_ question: String, inMeeting id: UUID) {
        guard var m = meeting(id) else { return }
        let k = MeetingTopics.key(question)
        guard !(m.askedQuestions ?? []).contains(where: { MeetingTopics.key($0) == k }) else { return }
        m.askedQuestions = (m.askedQuestions ?? []) + [question]
        save(m)
        UndoCenter.shared.record("Marked asked") { [weak self] in
            guard let self, var back = self.meeting(id) else { return }
            back.askedQuestions?.removeAll { MeetingTopics.key($0) == k }
            self.save(back)
        }
    }
}

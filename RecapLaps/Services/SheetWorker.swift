import Foundation

/// Fills in actions' sheets and talks them through (0.50). Only when the user opens or answers one.
@MainActor
final class SheetWorker: ObservableObject {
    static let shared = SheetWorker()
    /// Actions being worked on.
    @Published private(set) var working = Set<UUID>()
    @Published var problem: [UUID: String] = [:]
    /// Takes back what the last answer added.
    @Published private(set) var undos: [UUID: UUID] = [:]
    /// The next meeting with someone, looked up at most once a minute: the calendar is slow to ask.
    var nextSeen: [String: (at: Date, meeting: UpcomingMeeting?)] = [:]
    private var toWeave: [UUID: [String]] = [:]
    private var weaving: Task<Void, Never>?
    /// Whose last answers are worked in.
    @Published private(set) var wove = Set<UUID>()

    /// Makes the sheets for these actions in one call: one the user opened, or everything one person has.
    func work(_ actions: [(item: ActionItem, meeting: Meeting)], store: MeetingStore) async {
        let list = actions.filter { !working.contains($0.item.id) }.prefix(4)
        guard !list.isEmpty else { return }
        guard let client = ClaudeClient.current(deep: true) else { for a in list { problem[a.item.id] = ClaudeError.noKey.userMessage }; return }
        let ids = Set(list.map(\.item.id))
        working.formUnion(ids)
        for i in ids { problem[i] = nil }
        defer { working.subtract(ids) }
        let r = store.sheetRecords(Array(list)), names = store.fullNames
        do {
            let reply = try await client.send(BriefRequest(instructions: WorkSheetPrompt.rules + "\n" + WorkSheetPrompt.workTask, background: store.dayBackground, meetingSoFar: r.text, ask: "Fill in the sheets now.", maxTokens: 10_000, mustBeComplete: true), onText: { _ in })
            store.used("sheet", calls: 1)
            guard let made = WorkSheetPrompt.read(reply, sheets: r.sheets, book: store.jira, keys: r.keys, person: store.sheetPerson, full: { names.whole($0) }), !made.isEmpty else {
                for i in ids { problem[i] = "It didn\u{2019}t come back right. Try again." }
                return
            }
            // Done, dismissed or deleted meanwhile: it isn't brought back.
            store.keepSheets(made.filter { store.openAction($0.id) != nil && store.sheet($0.id) == nil })
            Platform.announce(made.count == 1 ? "What we know is ready" : "What to ask is ready")
        } catch { for i in ids { problem[i] = ClaudeClient.message(for: error) } }
    }

    /// What the user said about it, or that they'd like to begin. The answer goes on the sheet as one change.
    func talk(_ sheet: TalkSheet, you: String, store: MeetingStore) async {
        guard !working.contains(sheet.id), let m = store.meeting(sheet.meetingID), let a = m.actions?.first(where: { $0.id == sheet.id }) else { return }
        guard let client = ClaudeClient.current(deep: true) else { problem[sheet.id] = ClaudeError.noKey.userMessage; return }
        working.insert(sheet.id)
        problem[sheet.id] = nil
        defer { working.remove(sheet.id) }
        let r = store.sheetRecords([(item: a, meeting: m)]), names = store.fullNames
        var ask = "THE SHEET NOW:\n" + sheet.text() + "\nTHE TALK SO FAR:\n"
        for t in sheet.talk.suffix(12) { ask += (t.you.isEmpty ? "" : "READER: \(t.you)\n") + "YOU: \(t.jonas) \(t.ask)\n" }
        ask += you.isEmpty ? "\nThe reader is ready to begin. Say in a sentence where this stands, and ask your first question." : "\nREADER NOW:\n\(you)"
        do {
            let reply = try await client.send(BriefRequest(instructions: WorkSheetPrompt.rules + "\n" + WorkSheetPrompt.talkTask, background: store.dayBackground, meetingSoFar: r.text, ask: store.shortNames(ask), maxTokens: 5000, mustBeComplete: true), onText: { _ in })
            store.used("sheet", calls: 1)
            // Deleted with its meeting while this was going.
            guard let now = store.sheet(sheet.id) else { return }
            guard let made = WorkSheetPrompt.readTalk(reply, you: you, was: sheet, book: store.jira, keys: r.keys, person: store.sheetPerson, full: { names.whole($0) }) else { problem[sheet.id] = "It didn\u{2019}t come back right. Say it again."; return }
            // Answered meanwhile on the page or another device: only what this reply changed is changed.
            var out = now.taking(made, from: sheet)
            if let l = made.talk.last { out.talk = Array((now.talk + [l]).suffix(40)) }
            if let new = r.sheets["A1"] { out.title = new.title; out.project = new.project; out.meetings = Array(Set(now.meetings + new.meetings)) }
            let moved = out.differs(from: now)
            store.changeSheet(out, moved ? "\(made.talk.last?.added.isEmpty ?? true ? "Changed" : "Added to") \(out.title)" : nil)
            undos[sheet.id] = moved ? UndoCenter.shared.recent.first?.id : nil
            Platform.announce("Jonas answered")
        } catch { problem[sheet.id] = ClaudeClient.message(for: error) }
    }

    /// Answers someone gave, worked into the sheets a few seconds after the last one, so several go together.
    func weave(_ ids: [UUID], _ words: String, store: MeetingStore) {
        guard !ids.isEmpty, !Demo.isOn else { return }
        for i in ids { toWeave[i, default: []].append(words); wove.remove(i) }
        startWeaving(store)
    }
    /// The answer was undone before it was worked in.
    func unweave(_ ids: [UUID], _ words: String) { for i in ids { toWeave[i]?.removeAll { $0 == words }; if toWeave[i]?.isEmpty == true { toWeave[i] = nil } } }

    private func startWeaving(_ store: MeetingStore) {
        weaving?.cancel()
        weaving = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            guard let self, !Task.isCancelled else { return }
            let list = toWeave
            toWeave = [:]
            // From here a later answer starts a round of its own.
            weaving = nil
            var later = false
            for (i, said) in list {
                guard let s = store.sheet(i), store.openAction(i) != nil else { continue }
                // It's talking about something else right now: after that.
                if self.working.contains(i) { self.toWeave[i] = said + (self.toWeave[i] ?? []); later = true; continue }
                await self.talk(s, you: said.joined(separator: "\n"), store: store)
                if self.problem[i] == nil { self.wove.insert(i) }
            }
            if later, self.weaving == nil { self.startWeaving(store) }
        }
    }
}

@MainActor
extension MeetingStore {
    func sheet(_ action: UUID) -> TalkSheet? { work.sheets.first { $0.id == action } }

    func openAction(_ id: UUID) -> (item: ActionItem, meeting: Meeting)? {
        for m in keptMeetings { if let a = m.actions?.first(where: { $0.id == id }) { return a.done || a.isDismissed ? nil : (a, m) } }
        return nil
    }

    func sheetPerson(_ s: String) -> String? {
        let k = KnowHow.plain(s)
        guard !k.isEmpty else { return nil }
        if let p = dayPeople.first(where: { KnowHow.plain($0) == k }) { return p }
        let by = dayPeople.filter { MeetingBrief.first($0).lowercased() == k }
        return Set(by.map(KnowHow.plain)).count == 1 ? by[0] : nil
    }

    /// The first version, kept quietly: working something out isn't a change to undo.
    func keepSheets(_ list: [TalkSheet]) {
        guard !list.isEmpty else { return }
        changeWork { b in for s in list { b.sheets.removeAll { $0.id == s.id }; b.sheets.append(s) } }
    }

    /// `label`: nil when only the talk went on.
    func changeSheet(_ s: TalkSheet, _ label: String?) {
        let was = sheet(s.id)
        keepSheets([s])
        guard let label else { return }
        UndoCenter.shared.record(label) { [weak self] in
            guard let self else { return }
            // What was said stays said; the sheet goes back.
            guard let now = self.sheet(s.id) else { return }
            guard let was else { self.changeWork { $0.sheets.removeAll { $0.id == s.id } }; return }
            self.keepSheets([now.without(s, was: was)])
        }
    }

    func editSheet(_ id: UUID, _ label: String, _ change: (inout TalkSheet) -> Void) {
        guard var s = sheet(id) else { return }
        change(&s)
        s.changedAt = Date()
        changeSheet(s, label)
    }

    /// Someone answered: it's known now. A question also open on the project's page is answered there too.
    /// `line`: how it reads on the sheet.
    func answerSheet(_ id: UUID, _ open: TalkSheet.Open, _ text: String, line: String, from: String) {
        UndoCenter.shared.together("Answered: \(open.text)") {
            let p = sheet(id)?.project ?? ""
            notToAsk(open)
            editSheet(id, "Answered") { $0.answer(open.id, line, from: from) }
            if let page = project(named: p), let g = TalkSheet.one(page.openGaps, like: open.text, { $0 }) { setGap(g, .answered, answer: text.isEmpty ? "Yes" : text, in: page.name) }
        }
    }

    /// Puts what a meeting answered on every sheet that was waiting for it. Returns the actions changed.
    @discardableResult func answerSheets(_ a: HeardAnswer) -> [UUID] {
        var out: [UUID] = []
        for s in work.sheets {
            guard let o = s.waiting(for: a.question) else { continue }
            notToAsk(o)
            editSheet(s.id, "Answered") { x in
                x.answer(o.id, a.answer, from: "\(a.meetingTitle), \(ShelfView.day(a.at))")
                if !x.meetings.contains(a.meetingID) { x.meetings.append(a.meetingID) }
            }
            out.append(s.id)
        }
        return out
    }

    func notNeeded(_ id: UUID, _ open: TalkSheet.Open) {
        UndoCenter.shared.together("Not needed: \(open.text)") {
            notToAsk(open)
            editSheet(id, "Not needed: \(open.text)") { s in s.open.removeAll { $0.id == open.id } }
        }
    }
    /// Off the meeting it was to be asked in.
    private func notToAsk(_ o: TalkSheet.Open) {
        guard let i = o.askIn, AskAt.questions(i).contains(o.text) else { return }
        AskAt.set(o.text, i, false)
        UndoCenter.shared.record("To ask") { [weak self] in AskAt.set(o.text, i, true); self?.objectWillChange.send() }
    }

    func sheets(waitingFor a: HeardAnswer) -> [UUID] { work.sheets.filter { $0.waiting(for: a.question) != nil }.map(\.id) }

    /// What a meeting answered, or didn't, of what this person was to be asked.
    func answers(from person: String) -> [HeardAnswer] {
        let k = KnowHow.plain(person), asked = work.sheets.flatMap(\.open).filter { KnowHow.plain($0.who) == k }
        return openAnswers().filter { a in a.action == nil && asked.contains { GapMatch.similar($0.text, a.question) } }
    }

    /// Onto the list for Jira, and off the sheet.
    func sheetInJira(_ s: TalkSheet, _ edits: [JiraFix.Edit]) {
        guard jiraChangeable else { return }
        UndoCenter.shared.together("Added to your Jira list") {
            addToJira(edits, why: s.title)
            editSheet(s.id, "Added to your Jira list") { $0.edits = [] }
        }
    }

    /// Everything to ask one person: on their own actions, and on anyone's where they're the one who would know.
    func toAsk(_ person: String) -> [(sheet: TalkSheet, open: [TalkSheet.Open])] {
        let k = KnowHow.plain(person)
        return work.sheets.compactMap { s in
            guard openAction(s.id) != nil, s.project.isEmpty || follow.level(s.project) != .nothing else { return nil }
            let l = s.open.filter { KnowHow.plain($0.who) == k }
            return l.isEmpty ? nil : (s, l)
        }.sorted { ($0.sheet.project, $0.sheet.title) < ($1.sheet.project, $1.sheet.title) }
    }

    /// Their open actions without a sheet yet, that the user follows.
    func unworked(_ person: String) -> [(item: ActionItem, meeting: Meeting)] {
        let k = KnowHow.plain(person)
        return keptMeetings.flatMap { m in
            (m.actions ?? []).filter { a in
                !a.done && !a.isDismissed && !a.isMaybe && a.mine != true && sheet(a.id) == nil && follows(a, in: m) && a.owner.map { KnowHow.plain(MeetingFocus.matchPerson($0, people: people)?.name ?? $0) == k } == true
            }.map { (item: $0, meeting: m) }
        }
    }

    /// To ask in a meeting they're coming to: on every sheet, and on that meeting's brief.
    func askThere(_ list: [(sheet: TalkSheet, open: [TalkSheet.Open])], at m: UpcomingMeeting) {
        let id = MeetingBrief.id(m.title, m.start)
        UndoCenter.shared.together("To ask in \(m.title)") {
            let new = list.flatMap(\.open).map(\.text).filter { !AskAt.questions(id).contains($0) }
            for q in new { AskAt.set(q, id, true) }
            UndoCenter.shared.record("To ask") { [weak self] in for q in new { AskAt.set(q, id, false) }; self?.objectWillChange.send() }
            for x in list {
                let ids = Set(x.open.map(\.id))
                editSheet(x.sheet.id, "To ask") { s in for i in s.open.indices where ids.contains(s.open[i].id) { s.open[i].askIn = id } }
            }
        }
    }

    func askedThem(_ list: [(sheet: TalkSheet, open: [TalkSheet.Open])]) {
        UndoCenter.shared.together("Asked") {
            for x in list {
                let ids = Set(x.open.map(\.id))
                editSheet(x.sheet.id, "Asked") { s in for i in s.open.indices where ids.contains(s.open[i].id) { s.open[i].askedAt = Date() } }
            }
        }
    }

    /// The next meeting they're in, over the next days.
    func nextWith(_ person: String, now: Date = Date()) -> UpcomingMeeting? {
        let k = KnowHow.plain(person), kept = SheetWorker.shared.nextSeen[k]
        if let kept, now.timeIntervalSince(kept.at) < 60, kept.meeting.map({ $0.start > now }) ?? true { return kept.meeting }
        let ahead = Demo.isOn ? CalendarReminders.shared.todaysMeetings(now: now) : CalendarReminders.shared.meetings(from: now, to: now.addingTimeInterval(7 * 86_400))
        let found = ahead.filter { $0.start > now && MeetingBrief.isHere(person, $0.attendees) }.min { $0.start < $1.start }
        SheetWorker.shared.nextSeen[k] = (now, found)
        return found
    }

    // MARK: What goes with it

    /// The actions with handles, what was said about each, their projects' pages and tickets.
    func sheetRecords(_ list: [(item: ActionItem, meeting: Meeting)]) -> (text: String, sheets: [String: TalkSheet], keys: Set<String>) {
        func day(_ d: Date) -> String { d.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()) }
        var t = "", sheets: [String: TalkSheet] = [:], keys = Set<String>(), pages: [ProjectStatus] = []
        for (n, x) in list.enumerated() {
            let on = x.item.projects(in: x.meeting).first.flatMap { project(named: $0) }
            if let on, !pages.contains(where: { $0.id == on.id }) { pages.append(on) }
            var s = sheet(x.item.id) ?? TalkSheet(id: x.item.id, meetingID: x.meeting.id)
            s.title = x.item.text; s.project = on?.name ?? ""
            t += "\nACTION A\(n + 1): \(x.item.text)\n"
            t += "Who has it: \(x.item.mine == true ? "the reader" : x.item.owner ?? "nobody"). "
            if let d = ActionDue.date(from: x.item.due, meetingDate: x.meeting.startedAt) { t += "Due \(JiraBook.dayText(d)), \(day(d)). " }
            t += "From \(x.meeting.title), \(day(x.meeting.startedAt)).\n"
            if let k = ticket(for: x.item.id)?.key { keys.insert(k) }
            let words = GapMatch.words(x.item.text)
            // What was said about it, where it came up and since.
            let about = [x.meeting] + keptMeetings.filter { m in m.id != x.meeting.id && !m.isOwn && m.startedAt > x.meeting.startedAt && isFollowed(m) && Quiet.mentions(m, words) }.sorted { $0.startedAt > $1.startedAt }.prefix(4)
            for m in about {
                if !s.meetings.contains(m.id) { s.meetings.append(m.id) }
                let lines = Self.said(m, words)
                if !lines.isEmpty { t += "Said in \(m.title), \(day(m.startedAt)):\n" + lines.joined(separator: "\n") + "\n" }
            }
            for i in jira.items where !i.proposed && !i.isDone && JiraMilestones.words(i.summary).count > 1 {
                guard pageName(forJira: i.project).map({ follow.level($0) != .nothing }) ?? true else { continue }
                let w = JiraMilestones.words(i.summary)
                if w.intersection(words).count >= max(2, w.count * 2 / 3) { keys.insert(i.key) }
            }
            keys.formUnion(JiraMentions.keys(in: x.item.text).map { $0.uppercased() })
            sheets["A\(n + 1)"] = s
        }
        for m in Dictionary(grouping: list, by: { $0.meeting.id }).values.compactMap({ $0.first?.meeting }) { t += "\nTHE MEETING \(m.title), \(day(m.startedAt)):\n" + String((m.summary ?? "").prefix(2500)) + "\n" }
        for p in pages {
            t += "\nPROJECT \(p.name): \(p.level.words). \(StatusReport.say(p, signals: statusSignals(p)))\n" + p.positionText + p.answersText
            for r in MilestoneOrder.rows(p.open(.milestone).filter { $0.outOfPlan != true }).prefix(12) { t += "- date: \(r.item.text)" + (r.due.map { " [\(JiraBook.dayText($0))]" } ?? "") + " | \(r.item.holder ?? "nobody") has it\n" }
            for r in p.open(.risk).filter({ $0.outOfPlan != true }).prefix(8) { t += "- risk: \(r.text) | \(r.holder ?? "nobody") has it\n" }
            for g in p.openGaps.prefix(8) { t += "- open question: \(g)\n" }
        }
        let tickets = keys.compactMap(jira.item)
        if !tickets.isEmpty { t += "\nTICKETS THAT MAY BE FOR THESE:\n" + tickets.map(JiraFixContext.whole).joined(separator: "\n") + "\n" }
        t += standingText(about: list.map(\.item.text).joined(separator: " "), projects: pages.map(\.name))
        let quoted = Set(sheets.values.flatMap(\.meetings))
        return (shortNames(t, also: keptMeetings.filter { quoted.contains($0.id) }), sheets, Set(tickets.map(\.key)))
    }

    /// The lines around where it was talked about.
    private static func said(_ m: Meeting, _ words: Set<String>) -> [String] {
        let all = HeardContext.phrases(m)
        guard words.count > 1 else { return [] }
        var keep = Set<Int>()
        for i in all.indices {
            let near = all[i].text + " " + (i + 1 < all.count ? all[i + 1].text : "")
            if GapMatch.words(near).intersection(words).count >= max(2, words.count / 2) { for j in max(0, i - 2)...min(all.count - 1, i + 4) { keep.insert(j) } }
            if keep.count > 40 { break }
        }
        return keep.sorted().map { i in (all[i].speakers.count == 1 ? all[i].speakers[0] + ": " : "") + all[i].text }
    }
}

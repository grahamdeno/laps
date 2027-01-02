import Foundation

/// Works everything through (0.49): in the evening, in the morning when something is new, and after a meeting only what it answered. Nothing is sent or changed by it.
@MainActor
final class DayWorker: ObservableObject {
    static let shared = DayWorker()
    @Published private(set) var working = false
    @Published private(set) var problem: String?
    /// Meetings whose answers are being looked for.
    @Published private(set) var listening = Set<UUID>()

    private static let triesKey = "dayTries"
    /// Times it was tried today on this device, so a failing call isn't made over and over.
    private static var tries: Int {
        get { let t = UserDefaults.standard.string(forKey: triesKey)?.split(separator: "|") ?? []; return t.first.map(String.init) == TodayLog.day() ? Int(t.last ?? "0") ?? 0 : 0 }
        set { UserDefaults.standard.set("\(TodayLog.day())|\(newValue)", forKey: triesKey) }
    }

    private static let triedKey = "dayTriedAt"
    private static var tried: Date? { UserDefaults.standard.object(forKey: triedKey) as? Date }

    func refreshIfDue(_ store: MeetingStore) async {
        guard !Demo.isOn, !Features.paused, !working, store.workReady, ClaudeClient.current() != nil, !store.followedPages.isEmpty else { return }
        // What a meeting changed is added by itself (0.75); everything is read again only in the morning, in the evening and when Jira is new.
        await updateIfReady(store)
        guard !working else { return }
        let updating = store.canUpdateDay()
        guard DayRules.isDue(last: store.dayRun?.madeAt, tried: Self.tried, fresh: updating ? store.jiraIsNewForDay : store.hasNewForDay, today: Self.tries, now: Date(), onlyNew: store.dayOnlyNew, updated: !(store.dayRun?.covered ?? []).isEmpty) else { return }
        let same = store.dayRun != nil && !store.hasNewForDay
        await UsageNow.$byItself.withValue(true) { await UsageNow.$sameAsBefore.withValue(same) { await run(store) } }
    }

    func run(_ store: MeetingStore) async {
        guard !working else { return }
        guard let client = ClaudeClient.current(deep: true) else { problem = ClaudeError.noKey.userMessage; return }
        working = true
        problem = nil
        defer { working = false }
        Self.tries += 1
        UserDefaults.standard.set(Date(), forKey: Self.triedKey)
        let facts = store.dayFacts(), names = store.fullNames
        let request = BriefRequest(instructions: DayPrompt.rules, background: store.dayBackground, meetingSoFar: facts.text, ask: "Work it through now.", maxTokens: 10_000, mustBeComplete: true)
        // Left for another app, or locked, partway: it's asked once more when Jonas is back (0.85). "Could not reach" used to stay on Today until morning.
        let going = KeepGoing("", "", shown: false)
        defer { going.end(nil) }
        do {
            // Read as it's written: a long answer never runs into the wait for the first word.
            var reply: String
            do { reply = try await client.send(request, onText: { _ in }) } catch where going.cutOff(error) {
                await going.back()
                reply = try await client.send(request, onText: { _ in })
            }
            store.used("day", calls: 1)
            guard let r = DayPrompt.read(reply, facts: facts, book: store.jira, known: store.dayPeople, full: { names.whole($0) }) else { problem = "It didn\u{2019}t come back right. Try again."; return }
            // What the user put on today stays there when the day is worked through again (0.77).
            let kept = (store.dayRun?.matters ?? []).filter { m in m.added.map { Calendar.current.isDateInToday($0) } ?? false && store.isOpen(m) && !r.matters.contains { !Set($0.refs.map(\.id)).isDisjoint(with: m.refs.map(\.id)) } }
            store.changeWork { b in var r = r; r.matters += kept; b.days.append(r) }
            Platform.announce("Today is worked through")
        } catch { problem = ClaudeClient.message(for: error) }
    }

    // MARK: After a meeting, only what it changed (0.75)

    private static let updateKey = "dayUpdateTried"
    private var gone = Set<UUID>()
    /// The user went through a meeting: it's added at once. With something left for later, it waits its half hour.
    func wentThrough(_ id: UUID, _ store: MeetingStore) async {
        gone.insert(id)
        // The last tap is saved first.
        try? await Task.sleep(nanoseconds: 1_500_000_000)
        await updateIfReady(store)
    }

    /// Meetings that are over and gone through (or half an hour old), together in one small call. Nothing changed: no call.
    @discardableResult
    func updateIfReady(_ store: MeetingStore, asked: Bool = false, now: Date = Date()) async -> Bool {
        guard !Demo.isOn, asked || !Features.paused, !working, store.workReady, store.canUpdateDay(now) else { return false }
        let waiting = store.meetingsForUpdate(now)
        let ready = waiting.filter { m in asked || DayUpdate.ready((m.id, m.endedAt ?? m.startedAt, gone.contains(m.id) && store.settleSteps(.meeting(m.id)).isEmpty), now: now) }
        guard !ready.isEmpty else { return false }
        let what = ready.filter(store.changedAnything), title = ready.last?.title ?? "", ids = ready.map(\.id)
        guard !what.isEmpty else {
            store.addToDay(DayUpdate(), after: title, ids, quiet: true)
            return true
        }
        // A call that failed isn't made again right away.
        let last = UserDefaults.standard.object(forKey: Self.updateKey) as? Date
        guard asked || last.map({ now.timeIntervalSince($0) > 5 * 60 }) ?? true, let client = ClaudeClient.current(deep: true) else { return false }
        working = true
        problem = nil
        defer { working = false }
        UserDefaults.standard.set(now, forKey: Self.updateKey)
        let names = store.fullNames, (facts, shown) = store.updateFacts(what, now: now)
        let request = BriefRequest(instructions: DayPrompt.updateRules, background: store.dayBackground, meetingSoFar: facts.text, ask: "Say what changed.", maxTokens: 4000, mustBeComplete: true)
        do {
            let reply = try await UsageNow.$byItself.withValue(!asked) { try await client.send(request, job: .dayUpdate, onText: { _ in }) }
            store.used("day", calls: 1)
            guard let u = DayPrompt.readUpdate(reply, now: shown, facts: facts, book: store.jira, known: store.dayPeople, full: { names.whole($0) }) else { problem = "It didn\u{2019}t come back right. Try again."; return false }
            store.addToDay(u, after: title, ids)
            Platform.announce("Today is up to date with \(title)")
            return true
        } catch { problem = ClaudeClient.message(for: error); return false }
    }

    /// What a meeting answered of what the user wanted to know. Then, late in the day, everything.
    func afterMeeting(_ id: UUID, store: MeetingStore) async {
        guard !Demo.isOn, !Features.paused, store.workReady, let m = store.meeting(id), m.summary != nil, !m.isDeleted, !m.isOwn else { return }
        // What they wanted to know, then which of their own jobs were said to be finished (0.76).
        let wanted = store.questionsFor(m), jobs = store.jobsToHear(m), outs = store.handedToHear(m)
        let asked = wanted + jobs.map { (text: "Is this finished: \($0.text)", project: $0.project) } + outs.map { (text: $0.listenFor, project: $0.project) }
        if !asked.isEmpty, !listening.contains(id), !store.work.answers.contains(where: { $0.meetingID == id }), let client = ClaudeClient.current() {
            listening.insert(id)
            let names = store.fullNames
            var list = ""
            for (n, q) in asked.enumerated() { list += "\(n + 1). \(q.text)\n" }
            let text = m.laps.map { l in l.threadPieces.joined(separator: "\n") }.joined(separator: "\n")
            let request = BriefRequest(instructions: DayPrompt.answersRules, background: "", meetingSoFar: store.shortNames("THE MEETING: \(m.title)\n" + String((m.summary ?? "").prefix(3000)) + "\n\nTRANSCRIPT:\n" + String((text.isEmpty ? m.allTranscript : text).suffix(60_000))),
                                       ask: "THE QUESTIONS:\n" + store.shortNames(list), maxTokens: 2000, mustBeComplete: true)
            if let reply = try? await client.send(request, job: .after, meeting: id) {
                store.used("day", calls: 1)
                var found = DayPrompt.readAnswers(reply, questions: asked, meeting: m, full: { names.whole($0) })
                // What was with the user and was said to be done (0.76): their list is ticked, with the words and Undo.
                let heard = found.compactMap { a in outs.first { $0.listenFor == a.question }.map { (handed: $0, answer: a) } }
                found.removeAll { a in outs.contains { $0.listenFor == a.question } }
                store.handedHeard(heard.filter { $0.answer.answered && !$0.answer.quote.isEmpty }, in: m)
                // One question at most about a job, and only when it was said with the words to show for it.
                var one = false
                found = found.compactMap { a in
                    guard let j = jobs.first(where: { "Is this finished: \($0.text)" == a.question }) else { return a }
                    guard a.answered, !a.quote.isEmpty, !one else { return nil }
                    one = true
                    var x = a; x.action = j.id; return x
                }
                // Asked about already, from what was with the user.
                found.removeAll { a in a.action != nil && store.work.answers.contains { $0.action == a.action && $0.state.isEmpty } }
                if !found.isEmpty { store.changeWork { $0.answers += found } }
            }
            listening.remove(id)
        }
        await refreshIfDue(store)
        // Not gone through: it's added half an hour after the end, while the app is open. Later, when Today is opened.
        let wait = 30 * 60 + 5 - Date().timeIntervalSince(m.endedAt ?? Date())
        if wait > 0 {
            Task { [weak store] in
                try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
                if let store { await DayWorker.shared.updateIfReady(store) }
            }
        }
    }
}

@MainActor
extension MeetingStore {
    /// There's a page from today to add to. A new day starts with everything.
    func canUpdateDay(_ now: Date = Date()) -> Bool { dayRun.map { Calendar.current.isDate($0.madeAt, inSameDayAs: now) } ?? false }
    var jiraIsNewForDay: Bool { dayRun.map { r in jira.importedAt.map { $0 > r.madeAt } ?? false } ?? true }

    /// Over, written up, and not in today's page yet.
    func meetingsForUpdate(_ now: Date = Date()) -> [Meeting] {
        guard let run = dayRun else { return [] }
        let read = Set(work.days.flatMap { $0.meetings + ($0.covered ?? []) }), since = max(run.madeAt.addingTimeInterval(-6 * 3600), now.addingTimeInterval(-24 * 3600))
        return keptMeetings.filter { $0.summary != nil && !$0.isOwn && $0.startedAt > since && !read.contains($0.id) && isFollowed($0) }.sorted { $0.startedAt < $1.startedAt }
    }

    /// Whether it left anything Today could show: work, a decision, an answer, an open question, or a line on a project's page.
    func changedAnything(_ m: Meeting) -> Bool {
        if (m.actions ?? []).contains(where: { !$0.isDismissed && !$0.isMaybe }) || !m.standingDecisions.isEmpty || !(m.record?.openQuestions ?? []).isEmpty { return true }
        return work.answers.contains { $0.meetingID == m.id && $0.answered } || projects.contains { p in p.items.contains { $0.sources.contains { $0.meetingID == m.id } } }
    }

    func addToDay(_ u: DayUpdate, after title: String, _ ids: [UUID], quiet: Bool = false) {
        guard let id = dayRun?.id else { return }
        changeWork { b in
            guard let i = b.days.firstIndex(where: { $0.id == id }) else { return }
            var r = u.on(b.days[i], after: title, meetings: ids)
            // Nothing changed is still said, so the page doesn't look forgotten.
            if quiet { r.changed = b.days[i].changed }
            b.days[i] = r
        }
    }

    /// Only the meetings and the projects they touched, and what Today says about those now, each with a handle.
    func updateFacts(_ meetings: [Meeting], now: Date = Date()) -> (DayFacts, [String: String]) {
        let ids = Set(meetings.map(\.id))
        var on = Set(meetings.flatMap { MeetingLibrary.projects(of: $0) }.compactMap { project(named: $0)?.name })
        for p in projects where p.items.contains(where: { i in i.sources.contains { ids.contains($0.meetingID) } }) { on.insert(p.name) }
        var f = dayFacts(now: now, only: .init(projects: on, meetings: ids)), shown: [String: String] = [:]
        var t = "\nTODAY NOW:\n"
        for (n, m) in liveMatters(now).filter({ m in on.contains(m.project) || m.project.isEmpty || m.refs.contains { $0.meeting.map(ids.contains) ?? false } }).enumerated() {
            shown["T\(n + 1)"] = m.id
            let handles = f.refs.filter { m.refs.contains($0.value) }.map(\.key).sorted()
            t += "T\(n + 1) \(m.title). \(m.line)" + (handles.isEmpty ? "" : " [\(handles.joined(separator: ", "))]") + "\n"
        }
        f.text += shortNames(shown.isEmpty ? t + "Nothing about these.\n" : t)
        return (f, shown)
    }
}

@MainActor
extension MeetingStore {
    /// The user would rather it waits for something new (0.67).
    var dayOnlyNew: Bool { work.isOn("dayonlynew", usually: false) }
    var dayRun: DayRun? {
        guard var r = work.days.max(by: { $0.madeAt < $1.madeAt }) else { return nil }
        if r.matters.contains(where: { notToMe($0) != $0 }) { r.matters = r.matters.map { notToMe($0) } }
        return r
    }

    /// Projects the user follows, in their order.
    var followedPages: [ProjectStatus] { let f = follow; return productsInOrder.filter { f.level($0.name) != .nothing } }

    func isFollowed(_ m: Meeting) -> Bool {
        let f = follow, on = MeetingLibrary.projects(of: m).compactMap { project(named: $0)?.name }
        return on.isEmpty || on.contains { f.level($0) != .nothing }
    }

    /// Something no run has read: a meeting of the last day and a half whose summary is in, or a newer Jira export.
    var hasNewForDay: Bool {
        guard let last = dayRun else { return true }
        if let j = jira.importedAt, j > last.madeAt { return true }
        let read = Set(work.days.flatMap { $0.meetings + ($0.covered ?? []) }), since = Date().addingTimeInterval(-36 * 3600)
        return keptMeetings.contains { $0.summary != nil && !$0.isOwn && $0.startedAt > since && !read.contains($0.id) && isFollowed($0) }
    }

    private func isFollowed(_ project: String) -> Bool { project.isEmpty || follow.level(self.project(named: project)?.name ?? project) != .nothing }

    /// Everyone as first name and last initial, the longest names first, and no email addresses.
    /// `also`: older meetings whose words are in it.
    func shortNames(_ text: String, also: [Meeting] = []) -> String {
        var seen = Set<String>()
        var raw: [String] = dayPeople
        raw += jira.items.compactMap(\.assignee)
        for m in Array(keptMeetings.prefix(60)) + also { raw += m.attendees ?? []; raw += (m.actions ?? []).compactMap(\.owner) }
        for m in also { for l in m.laps { raw += l.speakers ?? [] } }
        var names: [String] = []
        for r in raw { for n in [r, PersonName.clean(r)] where n.contains(" ") && TeamName.owner(n) != n && seen.insert(n).inserted { names.append(n) } }
        var t = text
        for n in names.sorted(by: { ($0.count, $0) > ($1.count, $1) }) { t = t.replacingOccurrences(of: n, with: TeamName.owner(n)) }
        return t.replacingOccurrences(of: #"[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}"#, with: "(address)", options: .regularExpression)
    }

    var dayPeople: [String] {
        var seen = Set<String>()
        return (everyone + projects.flatMap { p in p.items.compactMap(\.holder) + [p.lead].compactMap { $0 } }).map(PersonName.clean).filter { !$0.isEmpty && seen.insert(KnowHow.plain($0)).inserted }
    }

    var dayBackground: String {
        var s = "TODAY: \(Date().formatted(.dateTime.weekday(.wide).month(.wide).day().year().hour().minute()))\n"
        if !AppSettings.userName.isEmpty { s += "THE READER: \(TeamName.short(AppSettings.userName))\n" }
        s += projectOrderText + knowHow.orgText
        if !people.isEmpty { s += "PEOPLE: " + people.prefix(60).map { $0.role.isEmpty ? TeamName.short($0.name) : "\(TeamName.short($0.name)) (\($0.role))" }.joined(separator: "; ") + "\n" }
        if !jira.isEmpty {
            s += "JIRA AS OF: \(jira.importedAt.map(ShelfView.day) ?? "not known")\nSTATUSES: \(JiraFixContext.statuses(jira).joined(separator: ", "))\nLINK TYPES: \(JiraFixContext.relations(jira).joined(separator: ", "))\n"
            s += "SPRINTS: \(JiraFixContext.sprints(jira).prefix(20).joined(separator: ", "))\n"
        }
        return s + standingText(about: "today", projects: followedPages.map(\.name))
    }

    /// What the user follows, as lines with handles.
    struct DayPart { var projects: Set<String>; var meetings: Set<UUID> }
    /// `only`: after a meeting, the projects it touched and itself (0.75).
    func dayFacts(now: Date = Date(), only: DayPart? = nil) -> DayFacts {
        func day(_ d: Date) -> String { d.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()) }
        func who(_ s: String?) -> String { (s ?? "").isEmpty ? "nobody" : TeamName.owner(s ?? "") }
        func touches(_ names: [String]) -> Bool { only.map { o in names.contains { o.projects.contains($0) } } ?? true }
        var f = DayFacts(), t = "", keys: [String] = []
        let pages = Array(followedPages.filter { only?.projects.contains($0.name) ?? true }.prefix(10)), week = now.addingTimeInterval(-7 * 86_400), today = Calendar.current.startOfDay(for: now)
        for p in pages {
            f.projects[MeetingLibrary.key(p.name)] = p.name
            let since: String = p.levelChangedAt.map { " since \(day($0))" } ?? ""
            t += "\nPROJECT: \(p.name)\nStatus: \(p.level.words)\(since). \(StatusReport.say(p, signals: statusSignals(p)))\n"
            t += p.leadText + p.positionText + p.answersText
            let items = jiraItems(forPage: p.name)
            let dates = p.open(.milestone).filter { $0.outOfPlan != true && follows($0, on: p) }
            for r in MilestoneOrder.rows(dates).prefix(12) {
                let h = f.add("M", .init(kind: "date", id: r.item.id.uuidString, project: p.name, was: r.item.text))
                var when = " (no date)"
                if let d = r.due { when = " (\(day(d))" + (d < today ? ", passed)" : ")") }
                var l = "\(h) [date] \(r.item.text)\(when) | \(who(r.item.holder)) has it"
                if let j = JiraMilestones.link(r.item, among: items) { keys.append(j.item.key); l += " | " + (j.suggested ? "maybe " : "") + "ticket \(j.item.key)" }
                if !r.item.isFirm { l += " | heard once" }
                t += l + "\n"
            }
            let risks = p.open(.risk).filter { $0.outOfPlan != true && $0.column != .resolved && follows($0, on: p) }
            for r in risks.prefix(10) {
                let h = f.add("R", .init(kind: "risk", id: r.id.uuidString, project: p.name, was: r.text))
                let weight = (r.likelihood ?? 0) * (r.impact ?? 0)
                t += "\(h) [risk] \(r.text) | \(who(r.holder)) has it" + (weight >= ChangeLines.serious ? " | serious" : "") + "\n"
            }
            for g in p.openGaps.prefix(10) {
                let q = OpenQuestion(text: g, projects: [p.name], meetingID: p.lastMeetingID, area: p.gapAreas[MeetingLibrary.key(g)])
                guard follows(q) else { continue }
                let h = f.add("Q", .init(kind: "question", id: g, project: p.name, was: g))
                let can: [String] = whoCanAnswer(q).prefix(2).map { TeamName.short($0.name) }
                var l = "\(h) [question] \(g)"
                if !can.isEmpty { l += " | " + can.joined(separator: " or ") + " could say" }
                if p.gapState(g)?.state == .asked { l += " | asked, no answer yet" }
                t += l + "\n"
            }
            for w in p.needs where w.state == .yes {
                guard let first = p.items.first(where: { "item:" + $0.id.uuidString == w.from }), let then = p.items.first(where: { "item:" + $0.id.uuidString == w.to }) else { continue }
                t += "Waits: " + w.words(from: ProjectLine.title(first.text), to: ProjectLine.title(then.text)) + "\n"
            }
            let decided = p.items.filter { (i: ProjectStatus.Item) -> Bool in i.kind == .decision && !i.closed && !i.isPast && i.outOfPlan != true && i.updatedAt >= week }
            for d in decided.suffix(6) { t += "Decided \(day(d.updatedAt)): \(d.text)\n" }
        }
        let ranked = RankedActions(store: self, mineOnly: false)
        t += "\nOPEN ACTIONS, in the reader's order:\n"
        let rows: [RankedActions.Row] = ranked.list.compactMap { ranked.rows[$0] }.filter { follows($0.item, in: $0.meeting, waitingOn: $0.input.waitingOn) }.filter { r in
            guard let only else { return true }
            return only.meetings.contains(r.meeting.id) || r.item.projects(in: r.meeting).contains { n in project(named: n).map { only.projects.contains($0.name) } ?? false }
        }
        for r in rows.prefix(45) {
            let on = r.item.projects(in: r.meeting).first ?? "", page = project(named: on)?.name ?? ""
            let h = f.add("A", .init(kind: "action", id: r.id.uuidString, project: page, was: r.item.text, meeting: r.meeting.id))
            var l = "\(h) \(r.item.mine == true ? "THE READER" : who(r.item.owner)): \(r.item.text)"
            if let d = r.input.due { l += " | due \(day(d))" }
            if !on.isEmpty { l += " | \(on)" }
            if let s = sheet(r.id) {
                if !s.missing.isEmpty { l += " | not known yet: " + s.missing.prefix(3).map(\.text).joined(separator: "; ") }
                if !s.assumed.isEmpty { l += " | only assumed: " + s.assumed.prefix(2).map(\.text).joined(separator: "; ") }
            }
            t += l + " | from \(r.meeting.title), \(day(r.meeting.startedAt))\n"
        }
        // Tickets: the ones linked, talked about, late, or in the sprint now.
        if !jira.isEmpty {
            let ours = Set(pages.compactMap { jiraProject(forPage: $0.name) })
            let recent = keptMeetings.filter { $0.startedAt > week && isFollowed($0) && (only?.meetings.contains($0.id) ?? true) }
            let said = recent.reduce(into: Set<String>()) { $0.formUnion(JiraMentions.keys(in: ($1.summary ?? "") + " " + $1.allTranscript)) }
            let open = jira.items.filter { !$0.isDone && !$0.proposed && ours.contains($0.project) }
            var list = keys.compactMap(jira.item) + open.filter { said.contains($0.key.lowercased()) }
            let soon = now.addingTimeInterval(21 * 86_400)
            let near: [JiraItem] = open.filter { (i: JiraItem) -> Bool in (i.targetEnd ?? .distantFuture) < soon }
            if only == nil { list += near.sorted { ($0.targetEnd ?? now) < ($1.targetEnd ?? now) } }
            var seen = Set<String>()
            t += "\nTICKETS IN JIRA:\n"
            for i in list where seen.insert(i.key).inserted && seen.count <= 45 {
                f.refs[i.key.uppercased()] = .init(kind: "ticket", id: i.key, project: pageName(forJira: i.project) ?? "", was: i.summary)
                t += JiraFixContext.line(i) + "\n"
            }
            let mine = jira.changes.filter { c in isFollowed(jira.item(c.key).flatMap { pageName(forJira: $0.project) } ?? "") }
            if !mine.isEmpty { t += "Already on the reader's list for Jira: " + mine.suffix(12).map { "\($0.key) \($0.field) to \(String($0.to.prefix(60)))" }.joined(separator: "; ") + "\n" }
        }
        if only == nil, let plan = piPlan {
            t += "\nTHE PLAN, \(plan.words):\n"
            for o in plan.objectives.prefix(20) {
                var l = "- " + o.title
                if let x = o.team { l += " (\(x))" }
                if let x = o.iteration { l += ", \(x)" }
                t += l + "\n"
            }
        }

        let since = min(dayRun?.madeAt ?? .distantFuture, now.addingTimeInterval(-30 * 3600))
        t += "\nMEETINGS SINCE \(day(max(since, week))):\n"
        let seenNow = keptMeetings.filter { if let only { return only.meetings.contains($0.id) }; return $0.summary != nil && !$0.isOwn && ($0.endedAt ?? $0.startedAt) > max(since, week) && isFollowed($0) }.sorted { $0.startedAt < $1.startedAt }
        f.read = seenNow.map(\.id)
        for (n, m) in seenNow.suffix(10).enumerated() {
            f.meetings["N\(n + 1)"] = m.id
            t += "\nN\(n + 1) \(m.title), \(m.startedAt.formatted(.dateTime.weekday(.wide).hour().minute()))\n" + String((m.summary ?? "").prefix(2400)) + "\n"
            if let r = m.record {
                if !m.standingDecisions.isEmpty { t += "Decided: " + m.standingDecisions.prefix(8).joined(separator: "; ") + "\n" }
                if !r.openQuestions.isEmpty { t += "Left open: " + r.openQuestions.prefix(8).joined(separator: "; ") + "\n" }
            }
        }
        for a in work.answers.suffix(12) where (only == nil ? a.at > max(since, week) : only!.meetings.contains(a.meetingID)) && isFollowed(a.project) { t += a.answered ? "Answered in \(a.meetingTitle): \(a.question) \(a.answer)\n" : "Didn't come up in \(a.meetingTitle): \(a.question)\n" }

        let next = CalendarReminders.shared.meetings(from: now, to: now.addingTimeInterval(36 * 3600)).filter { $0.start > now }.prefix(14)
        if !next.isEmpty {
            t += "\nMEETINGS AHEAD:\n"
            for m in next {
                t += "- \(m.start.formatted(.dateTime.weekday(.abbreviated).hour().minute())) \(m.title)"
                if AppSettings.sendInvitees, !m.attendees.isEmpty { t += ": " + m.attendees.prefix(12).map(TeamName.short).joined(separator: ", ") }
                t += "\n"
            }
        }
        let told = work.told.filter { $0.at > now.addingTimeInterval(-14 * 86_400) && ($0.projects.isEmpty || $0.projects.contains(where: isFollowed)) && touches($0.projects) }.suffix(8)
        if !told.isEmpty { t += "\nWHAT THE READER TOLD PEOPLE:\n"; for x in told { t += "- \(day(x.at)), to \(TeamName.owner(x.to)): \(String(x.words.prefix(700)))\n" } }
        t += handedText(ids: false, now: now)
        if only == nil, let last = dayRun, !last.matters.isEmpty {
            t += "\nLAST TIME (\(last.madeAt.formatted(.dateTime.weekday(.wide).hour().minute()))), and what became of it:\n"
            for m in last.matters where isFollowed(m.project) {
                let k = work.matterMark(m.id), left: [String] = DayRules.left(m, k ?? .init(id: m.id)).map { TeamName.owner($0.who) }
                var end = "still open"
                switch k?.state ?? "" {
                case "done": end = "the reader dealt with it"
                case "dropped": end = "the reader dropped it"
                case "settled":
                    end = "decided"
                    if let d = k?.date, !d.isEmpty { end += ", " + d }
                    if !left.isEmpty { end += "; still to tell: " + left.joined(separator: ", ") }
                default: if let n = k?.putOff.count, n > 0 { end = "put off \(n) times" }
                }
                t += "- \(m.title). You said: \(m.best?.label ?? "nothing to choose"). \(end)\n"
            }
        }
        let over = work.matters.filter { (k: MatterMark) -> Bool in ["done", "dropped"].contains(k.state) && k.at > now.addingTimeInterval(-14 * 86_400) && isFollowed(k.project) && touches([k.project]) }.suffix(30)
        if !over.isEmpty { t += "\nDEALT WITH OR DROPPED BY THE READER: don't bring one back unless something new was said about it since:\n"; for k in over { t += "- \(k.title) (\(k.state), \(day(k.at)))\n" } }
        for k in work.matters.suffix(60) where isFollowed(k.project) && touches([k.project]) { for (other, yes) in k.same { t += "The reader said \u{201C}\(k.title)\u{201D} and \u{201C}\(other)\u{201D} are \(yes ? "the same" : "separate").\n" } }
        f.text = shortNames(t)
        return f
    }

    /// What the user wanted to know from a meeting: what they put on it, then its projects' open questions someone there could answer.
    func questionsFor(_ m: Meeting) -> [(text: String, project: String)] {
        let near = AskAt.list(m.startedAt).filter { id, _ in
            let p = id.split(separator: "|")
            guard let at = p.last.flatMap({ Double($0) }) else { return false }
            return abs(at - m.startedAt.timeIntervalSince1970) < 45 * 60
        }.flatMap(\.value)
        var out: [(text: String, project: String)] = []
        func add(_ q: String, _ p: String) { if !out.contains(where: { GapMatch.similar($0.text, q) }), out.count < 14 { out.append((q, p)) } }
        for q in near { add(q, projects.first { $0.gaps.contains { GapMatch.similar($0, q) } }?.name ?? "") }
        // Put on it from another device (0.50).
        for s in work.sheets { for o in s.open { if let i = o.askIn, let at = i.split(separator: "|").last.flatMap({ Double($0) }), abs(at - m.startedAt.timeIntervalSince1970) < 45 * 60, out.count < 14, !out.contains(where: { MeetingLibrary.key($0.text) == MeetingLibrary.key(o.text) }) { out.append((o.text, s.project)) } } }
        let on = MeetingLibrary.projects(of: m).compactMap { project(named: $0) }.filter { follow.level($0.name) != .nothing }
        // Ones the last run was waiting for, by who was in the room.
        for x in dayRun?.matters ?? [] where !x.unknown.isEmpty && (on.contains { $0.name == x.project } || MeetingBrief.isHere(x.askWho, m.attendees ?? [])) && work.matterMark(x.id)?.state != "dropped" { add(x.unknown, x.project) }
        // Somebody told the user something (0.76): what else they could have answered on what it's about.
        if let who = m.given?.from, m.given?.told == true {
            for p in on { for g in p.openGaps where whoCanAnswer(OpenQuestion(text: g, projects: [p.name], meetingID: nil)).contains(where: { KnowHow.plain($0.name) == KnowHow.plain(who) }) { add(g, p.name) } }
        }
        for p in on { for s in p.gapStates where s.state == .asked && s.at > m.startedAt.addingTimeInterval(-86_400) { add(s.text, p.name) } }
        return out
    }

    // MARK: What Today shows

    func isOpen(_ r: Matter.Ref) -> Bool {
        switch r.kind {
        case "date", "risk":
            guard let i = project(named: r.project)?.items.first(where: { $0.id.uuidString == r.id }), !i.closed, i.outOfPlan != true else { return false }
            return r.kind == "risk" ? i.column != .resolved : i.text == r.was
        case "ask": return project(named: r.project)?.open(.ask).contains { $0.id.uuidString == r.id } ?? false
        case "action":
            let a = r.meeting.flatMap { meeting($0) }.flatMap { $0.isDeleted ? nil : $0 }?.actions?.first { $0.id.uuidString == r.id } ?? keptMeetings.lazy.compactMap { $0.actions?.first { $0.id.uuidString == r.id } }.first
            return a.map { !$0.done && !$0.isDismissed } ?? false
        case "question": return project(named: r.project)?.openGaps.contains { MeetingLibrary.key($0) == MeetingLibrary.key(r.id) } ?? false
        default: return jira.item(r.id).map { !$0.isDone } ?? false
        }
    }

    /// Open while the thing it's named for is. Someone still to tell keeps it open too.
    func isOpen(_ m: Matter) -> Bool {
        guard follow.level(m.project) != .nothing || m.project.isEmpty else { return false }
        return m.lead.map { isOpen($0) } ?? false
    }

    /// The pick shared with Projects comes first (0.56), so the two pages never name different things.
    func liveMatters(_ now: Date = Date()) -> [Matter] {
        once("matters") {
            let own = ownMatters(now)
            guard let m = pushing(now).matter, !m.tell.isEmpty || own.contains(where: { $0.id == m.id }) else { return own }
            return [m] + own.filter { $0.id != m.id }
        }
    }

    /// Cards that a matter already holds, also one put off today: it doesn't come back as a card.
    func covered(by list: [Matter], now: Date = Date()) -> Set<String> {
        var out = Set(work.handed.filter { $0.isOpen }.compactMap { h in h.action.flatMap { isHanded(action: $0, now: now) ? "a-" + $0.uuidString : nil } })
        let away = (dayRun?.matters ?? []).filter { m in work.matterMark(m.id)?.isAway(TodayLog.day(now), now) ?? false }
        for r in (list + away).flatMap(\.refs) {
            if r.kind == "action" { out.insert("a-" + r.id) }
            if r.kind == "question" { out.insert(TodayTalk.questionID(r.id, r.project)) }
        }
        return out
    }

    private func mark(_ m: Matter, _ label: String, _ change: @escaping (inout MatterMark) -> Void) {
        let was = work.matterMark(m.id)
        changeWork { $0.mark(m, change) }
        UndoCenter.shared.record(label) { [weak self] in
            self?.changeWork { b in b.matters.removeAll { $0.id == m.id }; var back = was ?? MatterMark(id: m.id, title: m.title); back.at = Date(); b.matters.append(back) }
        }
    }

    /// Takes a choice: the date, who has it, or the change on the user's Jira list. One Undo.
    func settle(_ m: Matter, _ c: Matter.Choice) {
        tookTop(m, .acted)
        // Nothing is marked done that couldn't be: Jira may still be arriving.
        if c.day == nil, c.who.isEmpty, !jiraChangeable { return }
        guard c.day == nil && c.who.isEmpty || c.ref != nil else { return }
        let label = c.day.map { "\(m.project.isEmpty ? "Moved" : m.project): \($0.formatted(.dateTime.month(.wide).day()))" } ?? (c.who.isEmpty ? c.label : "\(c.who) has it")
        UndoCenter.shared.together(label) {
            if let d = c.day {
                if let r = c.ref, r.kind == "date", let id = UUID(uuidString: r.id) { setMilestoneDate(id, d, in: r.project) }
                else if let r = c.ref, r.kind == "action", let id = UUID(uuidString: r.id), let mid = r.meeting { updateAction(meetingID: mid, actionID: id, label: label) { $0.due = ActionDue.words(d) } }
            } else if !c.who.isEmpty {
                if let r = c.ref, r.kind == "action", let id = UUID(uuidString: r.id), let mid = r.meeting { updateAction(meetingID: mid, actionID: id, label: label) { $0.owner = c.who; $0.mine = self.isMe(c.who) } }
                else if let r = c.ref, r.kind == "risk", let id = UUID(uuidString: r.id) { setRiskOwner(id, c.who, in: r.project) }
                else if let r = c.ref, r.kind == "date", let id = UUID(uuidString: r.id) { setMilestoneOwner(id, c.who, in: r.project) }
            } else { addToJira(c.edits, why: m.line) }
            let left = m.tell.isEmpty ? "done" : "settled"
            mark(m, label) { $0.state = left; $0.date = c.date; if c.day == nil, c.who.isEmpty { $0.inJira = true } }
        }
    }

    func addToJira(_ edits: [JiraFix.Edit], why: String) {
        UndoCenter.shared.together("Added to your Jira list") {
            for k in Array(Set(edits.filter { $0.act == "set" }.map(\.key))).sorted() {
                var fields: [String: String] = [:]
                for e in edits where e.act == "set" && e.key == k { fields[e.field] = e.to }
                try? jiraUpdate(k, fields, why: String(why.prefix(200)))
            }
            for e in edits where e.act == "link" { try? jiraLink(e.key, e.field, e.to) }
        }
    }

    func matterInJira(_ m: Matter, _ edits: [JiraFix.Edit]) {
        tookTop(m, .acted)
        guard jiraChangeable else { return }
        UndoCenter.shared.together("Added to your Jira list") { addToJira(edits, why: m.line); mark(m, "Added to your Jira list") { $0.inJira = true } }
    }
    func putOff(_ m: Matter) { tookTop(m, .putOff); mark(m, "Not today: \(m.title)") { if !$0.putOff.contains(TodayLog.day()) { $0.putOff.append(TodayLog.day()) } } }
    func hide(_ m: Matter, until: Date) { tookTop(m, .putOff); mark(m, "Later: \(m.title)") { $0.hiddenUntil = until } }
    func answer(_ m: Matter, _ q: Matter.Ref, _ text: String) {
        tookTop(m, .acted)
        UndoCenter.shared.together("Answered: \(q.id)") { setGap(q.id, .answered, answer: text, in: q.project); mark(m, "Answered") { $0.state = m.tell.isEmpty ? "done" : "settled" } }
    }
    /// "Add to today", on a project (0.77): one of the user's own actions joins today's plan.
    func addToToday(_ a: ActionItem, in m: Meeting, now: Date = Date()) {
        let p = a.projects(in: m).compactMap { project(named: $0)?.name }.first ?? ""
        let ref = Matter.Ref(kind: "action", id: a.id.uuidString, project: p, was: a.text, meeting: m.id), id = Matter.id([ref]), was = work.matterMark(id)
        var x = Matter(id: id, project: p, title: a.text, line: FrontLines.due(ActionDue.date(from: a.due, meetingDate: m.startedAt), now: now) + ".", refs: [ref])
        x.place = "You added it"; x.added = now; x.at = now
        let run = dayRun?.id
        changeWork { b in
            b.matters.removeAll { $0.id == id }
            if let i = b.days.firstIndex(where: { $0.id == run }) { b.days[i].matters.removeAll { $0.id == id }; b.days[i].matters.append(x); b.days[i].updatedAt = now }
            else { var d = DayRun(); d.madeAt = now.addingTimeInterval(-86_400); d.matters = [x]; b.days.append(d) }
        }
        UndoCenter.shared.record("On today: \(a.text)") { [weak self] in
            self?.changeWork { b in
                for i in b.days.indices { b.days[i].matters.removeAll { $0.id == id && $0.added == now } }
                if let was { b.matters.removeAll { $0.id == id }; b.matters.append(was) }
            }
        }
    }
    func drop(_ m: Matter) { mark(m, "Dropped: \(m.title)") { $0.state = "dropped" } }
    func finish(_ m: Matter) { tookTop(m, .acted); mark(m, "Handled: \(m.title)") { $0.state = "done" } }

    /// The user's own action in it, or someone else's, is done.
    func finishAction(_ m: Matter) {
        tookTop(m, .acted)
        guard let r = m.lead, r.kind == "action", let id = UUID(uuidString: r.id), let mid = r.meeting else { finish(m); return }
        UndoCenter.shared.together("Done: \(r.was)") {
            setAction(meetingID: mid, actionID: id, done: true)
            mark(m, "Done") { $0.state = m.tell.isEmpty ? "done" : "settled" }
        }
    }

    /// They know now. Kept, so Jonas can say when it stops being true.
    func toldThem(_ m: Matter, _ s: Matter.Say, words: String) {
        tookTop(m, .acted)
        let t = Told(to: s.who, words: words, projects: m.project.isEmpty ? [] : [m.project])
        UndoCenter.shared.together("\(s.who) \(s.who.hasSuffix("s") && !s.who.contains(" ") ? "know" : "knows")") {
            changeWork { $0.told.append(t) }
            UndoCenter.shared.record("Told") { [weak self] in self?.changeWork { $0.told.removeAll { $0.id == t.id } } }
            let rest = m.tell.filter { $0.who != s.who && !(self.work.matterMark(m.id)?.told.contains($0.who) ?? false) }
            mark(m, "Told \(s.who)") { k in k.told.append(s.who); if rest.isEmpty, k.state == "settled" || m.choices.isEmpty { k.state = "done" } }
        }
    }

    /// "I sent this", on a report or an update.
    func sent(_ words: String, to: String, projects: [String]) {
        let t = Told(to: to, words: words, projects: projects)
        changeWork { $0.told.append(t) }
        UndoCenter.shared.record("Kept what you sent") { [weak self] in self?.changeWork { $0.told.removeAll { $0.id == t.id } } }
    }

    func sameThing(_ m: Matter, _ yes: Bool) {
        guard let s = m.same else { return }
        UndoCenter.shared.together(yes ? "Same thing" : "Separate") {
            // A date and its ticket are linked for good, so reports and Jira checks use it too.
            if yes, s.ref.kind == "ticket", let r = m.ref("date"), let id = UUID(uuidString: r.id) { linkMilestone(id, to: s.ref.id, in: r.project) }
            mark(m, yes ? "Same thing" : "Separate") { $0.same[s.title] = yes }
        }
    }

    // MARK: What meetings answered

    /// Not dealt with yet, from the last day.
    func openAnswers(_ now: Date = Date()) -> [HeardAnswer] {
        work.answers.filter { a in a.state.isEmpty && (a.action.map { openAction($0) != nil } ?? true) && now.timeIntervalSince(a.at) < 24 * 3600 && meeting(a.meetingID).map { !$0.isDeleted } ?? false && (a.project.isEmpty || follow.level(a.project) != .nothing) }
            .sorted { $0.answered != $1.answered ? $0.answered : $0.at > $1.at }
    }
    func markAnswer(_ a: HeardAnswer, _ state: String, _ label: String) {
        changeWork { b in if let i = b.answers.firstIndex(where: { $0.id == a.id }) { b.answers[i].state = state } }
        UndoCenter.shared.record(label) { [weak self] in self?.changeWork { b in if let i = b.answers.firstIndex(where: { $0.id == a.id }) { b.answers[i].state = "" } } }
    }
    func keepAnswer(_ a: HeardAnswer) {
        UndoCenter.shared.together("Answered: \(a.question)") {
            if let p = project(named: a.project) { setGap(p.gaps.first { GapMatch.similar($0, a.question) } ?? a.question, .answered, answer: a.answer, in: p.name) }
            answerSheets(a)
            markAnswer(a, "yes", "Answered")
        }
    }
    func askLater(_ a: HeardAnswer, at m: UpcomingMeeting) {
        let id = MeetingBrief.id(m.title, m.start)
        UndoCenter.shared.together("To ask in \(m.title)") {
            AskAt.set(a.question, id, true)
            UndoCenter.shared.record("To ask") { [weak self] in AskAt.set(a.question, id, false); self?.objectWillChange.send() }
            markAnswer(a, "ask", "To ask")
        }
    }
    func dropAnswer(_ a: HeardAnswer) { markAnswer(a, "dropped", "Dropped: \(a.question)") }

    /// The next meeting someone who could answer is in, or one about the same project.
    func nextChance(_ a: HeardAnswer, now: Date = Date()) -> UpcomingMeeting? {
        let ahead = Demo.isOn ? CalendarReminders.shared.todaysMeetings(now: now).filter { $0.start > now } : CalendarReminders.shared.meetings(from: now, to: now.addingTimeInterval(4 * 86_400)).filter { $0.start > now }.sorted { $0.start < $1.start }
        let who = whoCanAnswer(OpenQuestion(text: a.question, projects: a.project.isEmpty ? [] : [a.project], meetingID: nil)).map(\.name)
        return ahead.first { m in who.contains { MeetingBrief.isHere($0, m.attendees) } } ?? ahead.first { m in
            var x = Meeting.new(startedAt: m.start); x.title = m.title; x.attendees = m.attendees
            return !a.project.isEmpty && MeetingFocus.project(x, projects: projects, past: keptMeetings).map { MeetingLibrary.key($0) == MeetingLibrary.key(a.project) } ?? false
        }
    }

    /// Meetings of followed projects that ended today and weren't recorded, asked about once.
    func unrecorded(_ now: Date = Date()) -> [UpcomingMeeting] {
        let seen = Set(UserDefaults.standard.stringArray(forKey: "unrecordedSeen") ?? [])
        return CalendarReminders.shared.todaysMeetings(now: now).filter { m in
            guard (m.end ?? m.start.addingTimeInterval(1800)) < now, m.people > 0, !seen.contains(MeetingBrief.id(m.title, m.start)) else { return false }
            guard !keptMeetings.contains(where: { !$0.isOwn && abs($0.startedAt.timeIntervalSince(m.start)) < 25 * 60 }) else { return false }
            var x = Meeting.new(startedAt: m.start); x.title = m.title; x.attendees = m.attendees
            guard let p = MeetingFocus.project(x, projects: projects, past: keptMeetings), let name = project(named: p)?.name else { return false }
            return follow.level(name) != .nothing
        }
    }
    func sawUnrecorded(_ m: UpcomingMeeting) {
        UserDefaults.standard.set(Array(((UserDefaults.standard.stringArray(forKey: "unrecordedSeen") ?? []) + [MeetingBrief.id(m.title, m.start)]).suffix(60)), forKey: "unrecordedSeen")
        objectWillChange.send()
    }

    // MARK: If someone asks

    struct Sayable: Identifiable, Equatable { var id: String { project }; var project: String; var state: String; var words: String; var warn: Bool }

    /// One line the user can say for each followed project that's late, at risk or waiting on them.
    func sayable(_ now: Date = Date()) -> [Sayable] {
        let run = dayRun, mine = Set(liveMatters(now).filter { m in m.ref("action").map { r in r.meeting.flatMap { meeting($0) }?.actions?.first { $0.id.uuidString == r.id }?.mine == true } ?? false }.map(\.project))
        let today = Calendar.current.startOfDay(for: now)
        return followedPages.compactMap { p in
            let bad = p.level == .atRisk || p.level == .offTrack
            let late = MilestoneOrder.rows(p.open(.milestone).filter { $0.outOfPlan != true }).contains { ($0.due ?? .distantFuture) < today }
            guard bad || late || mine.contains(p.name) else { return nil }
            // The AI's line, while the page hasn't changed since.
            let kept = run.flatMap { r in p.updatedAt <= r.madeAt ? r.say.first { $0.project == p.name }?.text : nil }
            let words = kept ?? MeetingBrief.ended(StatusReport.say(p, signals: statusSignals(p)))
            guard words.count > 1 else { return nil }
            return Sayable(project: p.name, state: p.level == .offTrack ? "off track" : late ? "late" : bad ? "at risk" : "waiting on you", words: words, warn: bad || late)
        }
    }
}

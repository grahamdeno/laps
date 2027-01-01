import Foundation

// What Today's one matter can do, on the store (0.54). Each is one Undo.
extension MeetingStore {
    /// What Today is about now: the same for the page and for its count.
    func dayMoment(_ now: Date) -> DayMoment {
        if Demo.isOn, let m = Demo.moment { return m }
        // The user said to wrap up, whatever the hour (0.75).
        if WrapUpDay.isOn(now) { return .evening }
        let todays = CalendarReminders.shared.todaysMeetings(now: now), next = TodayTalk.coming(todays, now: now).first { $0.start > now }
        let had = todays.contains { $0.start <= now } || keptMeetings.contains { !$0.isOwn && Calendar.current.isDate($0.startedAt, inSameDayAs: now) }
        return .now(now, had: had, next: next?.start)
    }

    func ownAction(_ m: Matter) -> ActionItem? {
        guard let r = m.lead, r.kind == "action", let a = r.meeting.flatMap({ meeting($0) })?.actions?.first(where: { $0.id.uuidString == r.id }) else { return nil }
        return a.mine == true ? a : nil
    }

    /// Due today or before, and the user's own.
    func isDue(_ m: Matter, now: Date) -> Bool {
        guard let a = ownAction(m), let mt = m.lead?.meeting.flatMap({ meeting($0) }), let d = ActionDue.date(from: a.due, meetingDate: mt.startedAt) else { return false }
        return Calendar.current.startOfDay(for: d) <= Calendar.current.startOfDay(for: now)
    }

    /// The one person on the list an action names, by first name or whole. Two, or the user: nobody.
    func personIn(_ text: String) -> String? {
        // With its capital, and never the first word: "Mark it done" and "it will be" aren't Mark or Will.
        let words = Set(text.split { !$0.isLetter }.dropFirst().map(String.init))
        let hits = people.map(\.name).filter { n in let first = MeetingBrief.first(n); return first.count > 2 && words.contains(first) && !isMe(n) }
        if hits.count == 1 { return hits[0] }
        let whole = hits.filter { text.localizedCaseInsensitiveContains($0) }
        return whole.count == 1 ? whole[0] : nil
    }

    struct Due: Equatable { var id: UUID; var text: String; var on = Date.distantPast }
    /// The user's own open actions due today or before, that nobody put off.
    func ownDue(_ now: Date) -> [Due] {
        let left = TodayLog.shared.left(now)
        return once("ownDue" + TodayLog.day(now) + "\(Int(now.timeIntervalSince1970 / 60))" + left.sorted().joined()) {
            let end = Calendar.current.startOfDay(for: now)
            let away = Set((dayRun?.matters ?? []).filter { work.matterMark($0.id)?.isAway(TodayLog.day(now), now) ?? false }.compactMap { $0.lead?.id })
            return keptMeetings.flatMap { m in
                (m.actions ?? []).compactMap { a -> Due? in
                    guard a.mine == true, !a.done, !a.isDismissed, !a.isMaybe, !left.contains("a-" + a.id.uuidString), !away.contains(a.id.uuidString), !isHanded(action: a.id, now: now), follows(a, in: m),
                          let d = ActionDue.date(from: a.due, meetingDate: m.startedAt), Calendar.current.startOfDay(for: d) <= end else { return nil }
                    return Due(id: a.id, text: a.text, on: d)
                }
            }
        }
    }

    /// The evening's question for a matter, or nil when there's nothing fair to ask tonight.
    func eveningQuestion(_ m: Matter, now: Date) -> String? {
        let ahead = (Demo.isOn ? Demo.tomorrow(now).map { [$0] } ?? [] : CalendarReminders.shared.meetings(from: now, to: now.addingTimeInterval(4 * 86_400)).filter { $0.start > now }).map(\.title)
        let had = CalendarReminders.shared.todaysMeetings(now: now).filter { $0.start <= now }.map(\.title)
        if EveningCheck.fits(m.check, ahead: ahead, had: had) { return m.check }
        return ownAction(m) == nil ? nil : "Is it done? \(m.title)"
    }

    /// Tonight's checks still to answer: due first, at most three, and none takes an answered one's place. `at`: the first one's place among them all.
    func eveningChecks(_ now: Date) -> (list: [Matter], at: Int, total: Int) {
        let ask = liveMatters(now).filter { (work.matterMark($0.id)?.state ?? "").isEmpty && eveningQuestion($0, now: now) != nil }
        let first = ask.filter { isDue($0, now: now) } + ask.filter { !isDue($0, now: now) }
        let ids = Demo.isOn ? first.prefix(EveningCheck.most).map(\.id) : EveningCheck.chosen(TodayLog.day(now), from: first.map(\.id))
        let left = ids.compactMap { id in ask.first { $0.id == id } }
        return (left, (left.first.flatMap { f in ids.firstIndex(of: f.id) } ?? 0) + 1, ids.count)
    }

    /// Yes: the user's own is done; someone chosen has it; anything else is dealt with.
    func checkedYes(_ m: Matter) {
        if ownAction(m) != nil { finishAction(m) }
        else if let c = m.best, !c.who.isEmpty, (GapMatch.words(m.check).contains(MeetingBrief.firstWord(c.who).lowercased()) || m.check.contains(MeetingBrief.first(c.who))) { settle(m, c) }
        else { finish(m) }
    }

    /// Not yet, and when: the action's own date moves, so nothing says it's late.
    func notYet(_ m: Matter, until day: Date) {
        guard let a = ownAction(m), let mid = m.lead?.meeting else { putOff(m); return }
        UndoCenter.shared.together("Moved to \(TodayTalk.near(day, Date())): \(a.text)") {
            updateAction(meetingID: mid, actionID: a.id, label: "Moved") { $0.due = ActionDue.words(day) }
            putOff(m)
        }
    }

    /// It comes back in the morning, and isn't held against anyone as put off.
    func dontKnow(_ m: Matter, now: Date) {
        counted(.wrong)
        hide(m, until: Calendar.current.startOfDay(for: now.addingTimeInterval(86_400)).addingTimeInterval(4 * 3600))
    }

    /// A meeting still to come today that's about this project, with the one person who'd know invited. Unsure means none.
    func meetingFor(_ m: Matter, now: Date) -> UpcomingMeeting? {
        guard !m.askWho.isEmpty else { return nil }
        return CalendarReminders.shared.todaysMeetings(now: now).filter { $0.start > now }.sorted { $0.start < $1.start }.first { u in
            guard MeetingBrief.isHere(m.askWho, u.attendees) else { return false }
            guard !m.project.isEmpty else { return true }
            var x = Meeting.new(startedAt: u.start); x.title = u.title; x.attendees = u.attendees
            return MeetingFocus.project(x, projects: projects, past: keptMeetings).map { MeetingLibrary.key($0) == MeetingLibrary.key(m.project) } ?? false
        }
    }

    func moves(_ m: Matter, now: Date) -> [NextMove] {
        let k = work.matterMark(m.id) ?? MatterMark(id: m.id)
        var out = NextMove.moves(m, left: DayRules.left(m, k), settled: k.state == "settled", mine: ownAction(m) != nil,
                              knows: { who in self.everyone.contains { KnowHow.plain($0) == KnowHow.plain(who) } }, meeting: meetingFor(m, now: now).map { ($0.title, $0.start) })
        // Someone else has it and nothing is written: the nudge is.
        if out == [.finish], k.state != "settled", let r = m.lead, r.kind == "action", let mt = r.meeting.flatMap({ meeting($0) }), let a = mt.actions?.first(where: { $0.id.uuidString == r.id }), a.mine != true,
           let who = a.owner, everyone.contains(where: { KnowHow.plain($0) == KnowHow.plain(who) }) {
            out.insert(.nudge(who: who, text: a.text, project: m.project, due: ActionDue.date(from: a.due, meetingDate: mt.startedAt)), at: 0)
        }
        return out
    }

    /// It goes on the meeting's questions, and comes back once the meeting is over.
    func askMatter(_ m: Matter, _ question: String, title: String, start: Date) {
        let id = MeetingBrief.id(title, start)
        let end = CalendarReminders.shared.todaysMeetings(now: Date()).first { $0.title == title && $0.start == start }?.end ?? start.addingTimeInterval(1800)
        tookTop(m, .acted)
        UndoCenter.shared.together("To ask in \(title)") {
            AskAt.set(question, id, true)
            UndoCenter.shared.record("To ask") { [weak self] in AskAt.set(question, id, false); self?.objectWillChange.send() }
            hide(m, until: end)
        }
    }

    /// The words, ready to change and send. Jonas never sends them.
    func writeTo(_ s: Matter.Say, about m: Matter) {
        let date = JiraBook.day(work.matterMark(m.id)?.date ?? "") ?? m.best?.day, words = Matter.words(s.words, date: date)
        var t = Tell(who: s.who, project: m.project, words: words, subject: m.project.isEmpty ? m.title : "\(m.project): \(m.title)")
        if ownAction(m) != nil { t.about = m.lead.flatMap { UUID(uuidString: $0.id) } }
        t.done = { [weak self] in self?.toldThem(m, s, words: words) }
        UndoCenter.shared.telling = t
    }

    /// How it's going, to the person who has it. Once it's written, the matter waits two days for them.
    func nudge(_ x: NextMove, about m: Matter) {
        guard case .nudge(let who, let text, let project, let due) = x else { return }
        var t = Tell.status(text, who: who, project: project, due: due)
        t.done = { [weak self] in self?.hide(m, until: Date().addingTimeInterval(2 * 86_400)) }
        UndoCenter.shared.telling = t
    }

    // MARK: How Today is doing, counted on the user's devices only

    func counted(_ u: TodayUse, _ n: Int = 1) { used(u.rawValue, count: n) }
    func todayUse(_ u: TodayUse) -> Int { work.total([u.rawValue]).n }

    /// Once a day on this device.
    func countedOnce(_ u: TodayUse, _ n: Int = 1, key: String = "", now: Date = Date()) {
        guard !Demo.isOn, workReady else { return }
        let k = u.rawValue + key, day = TodayLog.day(now), was = UserDefaults.standard.stringArray(forKey: "todayCounted") ?? []
        let today = was.first == day ? was : [day]
        guard !today.contains(k) else { return }
        UserDefaults.standard.set(today + [k], forKey: "todayCounted")
        counted(u, n)
    }

    /// What became of the first thing on Today, once for each.
    func tookTop(_ m: Matter, _ u: TodayUse) { if TodayTop.id == m.id { counted(u); TodayTop.id = nil } }
    /// A meeting's questions were shown.
    func offered(_ b: MeetingBrief) { if !b.asks.isEmpty { countedOnce(.offered, min(3, b.asks.count), key: b.id) } }
}

/// "Wrap up my day" (0.75, drawing 86): the evening's page before the evening, for this day on this device.
enum WrapUpDay {
    static func isOn(_ now: Date = Date()) -> Bool { UserDefaults.standard.string(forKey: "wrapUpDay") == TodayLog.day(now) }
    static func set(_ on: Bool, _ now: Date = Date()) { UserDefaults.standard.set(on ? TodayLog.day(now) : "", forKey: "wrapUpDay") }
}

/// The first thing on Today right now, for counting what became of it.
@MainActor enum TodayTop { static var id: String? }

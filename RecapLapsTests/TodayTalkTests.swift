import XCTest
@testable import RecapLaps

/// 0.11: Today as a conversation. Made-up people and work.
final class TodayTalkTests: XCTestCase {
    private var cal: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "America/New_York")!; return c }
    /// Friday, December 25, 2026, 10:30 in the morning.
    private var now: Date { cal.date(from: DateComponents(year: 2026, month: 12, day: 25, hour: 10, minute: 30))! }

    private func action(_ text: String, owner: String? = nil, mine: Bool? = nil, dueIn days: Int?) -> TodayTalk.Action {
        TodayTalk.Action(item: ActionItem(id: UUID(), text: text, done: false, owner: owner, mine: mine), meetingID: UUID(), meetingTitle: "Orion standup",
                         meetingDate: now.addingTimeInterval(-3 * 86_400), due: days.map { cal.date(byAdding: .day, value: $0, to: now)! }, reason: "For Priya")
    }

    private func topics(_ a: [TodayTalk.Action], _ ahead: [TodayTalk.Ahead] = [], left: Set<String> = []) -> [TodayTalk.Topic] {
        TodayTalk.topics(actions: a, ahead: ahead, left: left, now: now, calendar: cal)
    }

    func testWhatTheUserOwesComesBeforeOtherPeoplesLateWork() {
        let list = topics([action("Get the form approved", owner: "Dana Reyes", dueIn: -1), action("Send the list", mine: true, dueIn: 0),
                           action("Plan the review", mine: true, dueIn: 9)])
        XCTAssertEqual(list.map(\.subject), ["Send the list", "Get the form approved"], "one due later isn't raised while another is due")
        XCTAssertTrue(list[0].say.contains("is due today"))
        XCTAssertTrue(list[1].say.hasPrefix("Dana has"))
    }

    func testWithNothingDueItRaisesTheFirstOnTheList() {
        let list = topics([action("Plan the review", mine: true, dueIn: nil), action("Book a room", mine: true, dueIn: 9)])
        XCTAssertEqual(list.map(\.subject), ["Plan the review"])
        XCTAssertTrue(list[0].say.contains("first on your list"))
        XCTAssertTrue(topics([]).isEmpty)
    }

    func testLateWorkNobodyOwnsIsNeverPinnedOnSomeone() {
        XCTAssertTrue(topics([action("Fix the access", owner: " ", dueIn: -2)]).isEmpty)
    }

    func testAQuestionForAMeetingWithinTheHourComesFirst() {
        let soon = TodayTalk.Ahead(title: "Orion sync", start: now.addingTimeInterval(1800), project: "ORION", questions: ["How much downtime?", "Who approves?"])
        let mine = action("Send the list", mine: true, dueIn: 0)
        XCTAssertEqual(topics([mine], [soon]).map(\.subject), ["How much downtime?", "Send the list"])
        var later = soon
        later.start = now.addingTimeInterval(3 * 3600)
        XCTAssertEqual(topics([mine], [later]).map(\.subject), ["Send the list", "How much downtime?"])
        // Left for tomorrow: the next question takes its place, and a meeting that began asks nothing.
        XCTAssertEqual(topics([mine], [later], left: [TodayTalk.questionID("How much downtime?", "ORION")]).map(\.subject), ["Send the list", "Who approves?"])
        later.start = now.addingTimeInterval(-60)
        XCTAssertEqual(topics([mine], [later]).map(\.subject), ["Send the list"])
    }

    func testTheOpeningSaysOnlyWhatTheRecordsSay() {
        var orion = ProjectStatus(name: "Orion", level: .atRisk, updatedAt: now)
        orion.levelChangedAt = now.addingTimeInterval(-3600)
        let lyra = ProjectStatus(name: "Lyra", level: .offTrack, updatedAt: now)
        let said = TodayTalk.opening(projects: [orion, lyra], why: { $0.name == "Orion" ? "The form is late" : nil }, now: now, calendar: cal)
        XCTAssertEqual(said, "Good morning. Lyra is still off track. Orion is now at risk. The form is late.")
        XCTAssertEqual(TodayTalk.opening(projects: [], why: { _ in nil }, now: now, calendar: cal),
                       "Good morning. Nothing has moved on your projects since yesterday.")
    }

    func testTheCardAsksAboutItInPlainWords() {
        XCTAssertEqual(TodayTalk.asDone("Send Priya the vendor list", by: nil).ask, "Did the vendor list go to Priya?")
        XCTAssertEqual(TodayTalk.asDone("Send my notes to the whole team.", by: nil).ask, "Did your notes go to the whole team?")
        XCTAssertEqual(TodayTalk.asDone("Book the training room", by: nil).ask, "Did you book the training room?")
        XCTAssertEqual(TodayTalk.asDone("Write the rollback plan", by: "Ravi").ask, "Did Ravi write the rollback plan?")
        XCTAssertEqual(TodayTalk.asDone("Vendor access for the pilot", by: nil).ask, "Is this done? Vendor access for the pilot", "not a verb it knows: the words as they are")
        XCTAssertEqual(topics([action("Send Priya the vendor list", mine: true, dueIn: 0)]).first?.yes, "Yes, it went")
    }

    func testTheHeadlineNamesTheProjectInMostTrouble() {
        var orion = ProjectStatus(name: "Orion", level: .atRisk, updatedAt: now)
        let lyra = ProjectStatus(name: "Lyra", level: .onTrack, updatedAt: now)
        XCTAssertEqual(TodayTalk.headline([lyra, orion], now: now, calendar: cal), "Orion is at risk.")
        orion.items = [ProjectStatus.Item(id: UUID(), kind: .milestone, text: "Cutover Jan 9", heardCount: 1, confirmed: true, closed: false, sources: [], updatedAt: now)]
        XCTAssertEqual(TodayTalk.headline([lyra, orion], now: now, calendar: cal), "The Orion cutover is in doubt.")
        XCTAssertEqual(TodayTalk.headline([lyra], now: now, calendar: cal), "Everything is on track.")
        XCTAssertEqual(TodayTalk.headline([], now: now, calendar: cal), "Good morning.")
    }

    func testMovingItSkipsTheWeekendAndReadsBackAsThatDay() {
        let next = TodayTalk.nextWorkday(after: now, calendar: cal)
        XCTAssertEqual(next.name, "Monday")
        let read = ActionDue.date(from: next.due, meetingDate: now.addingTimeInterval(-20 * 86_400), calendar: cal)
        XCTAssertEqual(read, cal.date(from: DateComponents(year: 2026, month: 12, day: 28)))
    }

    func testAMoveAlwaysMovesIt() {
        func day(_ d: Int, _ m: Int = 12, _ y: Int = 2026) -> Date { cal.date(from: DateComponents(year: y, month: m, day: d))! }
        let none = TodayTalk.nextMove(due: nil, now: now, calendar: cal)
        XCTAssertEqual(none.name, "Monday")
        XCTAssertEqual(none.until, day(27), "off Today through the weekend")
        XCTAssertEqual(TodayTalk.nextMove(due: day(20), now: now, calendar: cal).due, none.due, "late: from today, not from when it was due")
        XCTAssertEqual(TodayTalk.nextMove(due: day(28), now: now, calendar: cal).name, "Tuesday", "already due Monday")
        XCTAssertEqual(TodayTalk.nextMove(due: day(6, 1, 2027), now: now, calendar: cal).name, "Jan 7", "too far off for a weekday's name")
    }

    @MainActor func testSomethingMovedStaysOffTodayUntilThen() {
        let log = TodayLog(saved: UserDefaults(suiteName: UUID().uuidString)!)
        let id = "moved-" + UUID().uuidString, now = Date(), until = now.addingTimeInterval(86_400)
        log.did("Moved", leaving: (id, until)) { UndoCenter.shared.record("Moved") {} }
        XCTAssertTrue(log.left(now).contains(id))
        XCTAssertTrue(log.left(until).contains(id))
        XCTAssertFalse(log.left(until.addingTimeInterval(86_400)).contains(id))
        XCTAssertEqual(log.words, "1 for another day")
        if let line = log.lines.last { log.undo(line) } else { XCTFail("no line") }
        XCTAssertFalse(log.left(now).contains(id), "Undo brings it back")
    }

    func testWhatIsSaidCarriesWhatItsAbout() {
        let t = topics([action("Send the list.", mine: true, dueIn: 0)])[0]
        XCTAssertEqual(TodayTalk.question("she has it", about: t), "About \u{201C}Send the list\u{201D}: she has it")
        XCTAssertEqual(TodayTalk.question("what's next?", about: nil), "what's next?")
    }

    @MainActor func testWhatWasHandledTodayCanBePutBackAfterARestart() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = MeetingStore(directory: dir), saved = UserDefaults(suiteName: UUID().uuidString)!
        var m = Meeting.new(startedAt: Date())
        let sent = ActionItem(id: UUID(), text: "Send the list", done: false), book = ActionItem(id: UUID(), text: "Book the room", done: false, due: "Friday")
        m.actions = [sent, book]
        store.save(m)
        let log = TodayLog(saved: saved)
        log.did("Done: the list", back: .done(meeting: m.id, action: sent.id)) { store.setAction(meetingID: m.id, actionID: sent.id, done: true) }
        log.did("For Monday: the room", leaving: ("a-room", Date()), back: .due(meeting: m.id, action: book.id, was: "Friday", now: "Monday")) {
            store.updateAction(meetingID: m.id, actionID: book.id, label: "Moved") { $0.due = "Monday" }
        }
        log.leave("a-later", "For tomorrow: later")
        UndoCenter.shared.startFresh()   // what a restart, or thirty newer changes, does to the Undo list
        let again = TodayLog(saved: saved)
        XCTAssertEqual(again.shown().map(\.text), ["Done: the list", "For Monday: the room", "For tomorrow: later"])
        XCTAssertEqual(again.words, "1 done, 2 for another day")
        for l in again.shown() { XCTAssertTrue(again.canUndo(l, in: store)); again.undo(l, in: store) }
        let now = try XCTUnwrap(store.meeting(m.id)?.actions)
        XCTAssertEqual(now.map(\.done), [false, false])
        XCTAssertEqual(now[1].due, "Friday")
        XCTAssertTrue(again.left().isEmpty)
        XCTAssertTrue(TodayLog(saved: saved).shown().isEmpty)
    }

    @MainActor func testUndoIsNotOfferedOnceItWasChangedAgainAndTheListEndsAtMidnight() {
        let store = MeetingStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        var m = Meeting.new(startedAt: Date())
        let a = ActionItem(id: UUID(), text: "Send the list", done: false)
        m.actions = [a]
        store.save(m)
        let log = TodayLog(saved: UserDefaults(suiteName: UUID().uuidString)!)
        log.did("Done: the list", back: .done(meeting: m.id, action: a.id)) { store.setAction(meetingID: m.id, actionID: a.id, done: true) }
        UndoCenter.shared.startFresh()
        store.setAction(meetingID: m.id, actionID: a.id, done: false)
        XCTAssertFalse(log.canUndo(log.shown()[0], in: store))
        XCTAssertTrue(log.shown(Date().addingTimeInterval(86_400)).isEmpty)
    }

    func testEachThingSitsOnceUnderTheFirstMeetingItMattersFor() {
        func m(_ t: String, _ min: Double, _ who: [String]) -> UpcomingMeeting { UpcomingMeeting(title: t, start: now.addingTimeInterval(min * 60), end: nil, people: who.count, attendees: who) }
        let coming = [m("Orion sync", 10, ["Ravi Shah", "Priya Shah"]), m("Vega planning", 70, ["Ravi Shah", "Dana Reyes"])]
        let list = TodayTalk.topics(actions: [action("Send Priya the vendor list", mine: true, dueIn: 0), action("Book the training room", mine: true, dueIn: 0), action("Get the legal date", owner: "Dana Reyes", dueIn: -2)], ahead: [], now: now)
        let cards = list.map(TodayCard.topic) + [.checks(2)]
        func brief(_ u: UpcomingMeeting, own: [MeetingBrief.Line]) -> MeetingBrief {
            var b = MeetingBrief(title: u.title, start: u.start, projects: ["Orion"], room: u.attendees)
            b.asks = [.init(id: "ask-1", text: "Did the copy test pass?", detail: "")]
            b.between = own
            return b
        }
        // The vendor list is a card already, so it isn't a line too.
        let twin = MeetingBrief.Line(id: "own-" + list[0].id.dropFirst(2), text: "Send Priya the vendor list", detail: "")
        let extra = MeetingBrief.Line(id: "own-" + UUID().uuidString, text: "Write the plan", detail: "")
        let briefs = Dictionary(uniqueKeysWithValues: coming.map { (MeetingBrief.id($0.title, $0.start), brief($0, own: [twin, extra])) })
        let day = TodayPlan.build(cards: cards, coming: coming, briefs: briefs)
        XCTAssertEqual(day.stops[0].rows.map(\.id), [list[0].id, "ask-1", extra.id], "Priya is coming; the question and the plan show here, once")
        XCTAssertEqual(day.stops[1].rows.count, 1, "Dana is only in this one")
        XCTAssertEqual(day.anyTime.map(\.id), [list[1].id, "c-checks"], "nobody coming has to do with the room")
        XCTAssertTrue(TodayPlan.build(cards: [], coming: coming, briefs: briefs, hide: { _, _ in true }).isEmpty)
        let none = TodayPlan.build(cards: cards, coming: [], briefs: [:])
        XCTAssertEqual(none.anyTime.count, cards.count, "no meetings: everything, in its own order")
    }

    func testAMeetingStaysForItsFirstTenMinutes() {
        func at(_ min: Double, end: Double? = nil) -> UpcomingMeeting { UpcomingMeeting(title: "M\(Int(min))", start: now.addingTimeInterval(min * 60), end: end.map { now.addingTimeInterval($0 * 60) }, people: 2) }
        XCTAssertEqual(TodayTalk.coming([at(60), at(-4), at(-12), at(30), at(-6, end: -1)], now: now).map(\.title), ["M-4", "M30", "M60"])
    }

    @MainActor func testLeftForTomorrowCanBeTakenBackAndEndsWithTheDay() {
        let log = TodayLog(saved: UserDefaults(suiteName: UUID().uuidString)!)
        log.leave("a-test", "Left", now: now)
        XCTAssertTrue(log.left(now).contains("a-test"))
        XCTAssertFalse(log.left(now.addingTimeInterval(86_400)).contains("a-test"))
        log.undo(log.lines[0])
        XCTAssertTrue(log.lines.isEmpty)
        XCTAssertFalse(log.left(now).contains("a-test"))
        log.did("Nothing changed") {}
        XCTAssertTrue(log.lines.isEmpty, "no line for a change that didn't happen")
    }
}

/// 0.31: the one brief style, the words to tell someone, and a project's line. Made-up people and work.
final class PictureTests: XCTestCase {
    private func brief(_ what: String, value: [String] = [], questions: [String]? = nil) -> BriefData {
        BriefData(what: what, stands: "", value: value, terms: [], askedOfYou: nil, headline: "", facts: [], why: "", worthAsking: nil, questions: questions)
    }

    func testABriefLeadsWithWhatItIsThenHowItWorks() {
        let b = brief("A cutover is the night everyone moves over. First they copy the data, e.g. Every record. Then they check it.")
        XCTAssertEqual(b.lead.what, "A cutover is the night everyone moves over.")
        XCTAssertTrue(b.lead.how.hasPrefix("First they copy"))
        XCTAssertEqual(brief("One plain sentence about it.").lead.how, "", "nothing is lost or repeated when there's one sentence")
        XCTAssertEqual(brief("It's v2. Small.").lead.what, "It's v2. Small.")
        XCTAssertEqual(brief("x", questions: ["A?", "B?", "C?"]).toSay, ["A?", "B?"])
        XCTAssertEqual(brief("x", value: ["Say this"], questions: ["A?"]).toSay, ["Say this"])
    }

    func testTheWordsToTellSomeone() {
        let day = { (m: Int, d: Int) in Calendar.current.date(from: DateComponents(year: 2027, month: m, day: d))! }
        XCTAssertEqual(Tell.moved("Cutover", from: day(1, 9), to: day(1, 16), who: "Ravi Shah", project: "Orion", open: "Rerun the copy test").words,
                       "Ravi, the cutover moves from January 9 to January 16. Can you rerun the copy test before then?")
        XCTAssertEqual(Tell.the("SSO launch"), "the SSO launch")
        XCTAssertEqual(Tell.thing("Write the rollback plan"), "The rollback plan")
        XCTAssertEqual(Tell.thing("Send Priya the vendor list"), "The vendor list")
        XCTAssertEqual(Tell.thing("Finish onboarding"), "Finish onboarding")
    }

    func testAFarDateIsBrokenOffAndCloseOnesStayReadable() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        func p(_ id: String, _ k: PicLine.Point.Kind, _ days: Double) -> PicLine.Point { .init(id: id, kind: k, date: now.addingTimeInterval(days * 86_400)) }
        let far = PicLine.places([p("a", .past, -14), p("b", .past, -7), p("now", .now, 0), p("c", .next, 20), p("d", .next, 160)], width: 830)
        XCTAssertNotNil(far.breakAt)
        XCTAssertTrue(far.breakAt! > far.at[3] && far.breakAt! < far.at[4])
        for w: CGFloat in [322, 830] {
            let close = PicLine.places([p("a", .past, -40), p("b", .past, -1), p("now", .now, 0), p("c", .next, 1), p("d", .next, 2)], width: w)
            XCTAssertEqual(close.at, close.at.sorted())
            for (x, y) in zip(close.at, close.at.dropFirst()) { XCTAssertGreaterThanOrEqual(y - x, 27, "at \(w)") }
            XCTAssertLessThanOrEqual(close.at.last!, w * 0.94)
        }
        let late = PicLine.places([p("a", .past, -14), p("now", .now, 0), p("c", .late, -3), p("d", .next, 9)], width: 830)
        XCTAssertLessThan(late.at[2], late.now, "a date that has passed is behind today")
    }

    func testOneLinePerPersonAfterAMeeting() {
        let now = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 27, hour: 10))!
        func day(_ n: Int) -> Date { Calendar.current.date(byAdding: .day, value: n, to: now)! }
        let list = TellAfter.people([.moved(title: "Cutover", from: day(13), to: day(20), who: ["Ravi Shah", "Priya Shah", "you"], project: "Orion"),
                                     .gave(text: "Write the rollback plan", due: day(4), who: "Ravi Shah", project: "Orion"),
                                     .gave(text: "Run load tests", due: nil, who: "Dana Reyes", project: "Orion")], isMe: { $0 == "you" }, now: now)
        XCTAssertEqual(list.map(\.who), ["Ravi Shah", "Priya Shah", "Dana Reyes"])
        XCTAssertEqual(list[0].why, "Cutover moves to Jan 16. Has the rollback plan")
        XCTAssertEqual(list[0].words, "Ravi, the cutover moves from January 9 to January 16. You have the rollback plan, due Thursday. Does that still work for you?")
        XCTAssertEqual(list[2].words, "Dana, you have this one: run load tests. Does that still work for you?")
    }

    @MainActor func testPeopleToTellWaitForTodayThreeDays() {
        let saved = UserDefaults(suiteName: UUID().uuidString)!
        let p = TellAfter.people([.gave(text: "Run load tests", due: nil, who: "Dana Reyes", project: "Orion")], isMe: { _ in false })
        TellLater(saved: saved).add(p)
        XCTAssertEqual(TellLater(saved: saved).people.map(\.who), ["Dana Reyes"])
        XCTAssertTrue(TellLater(saved: saved, now: Date().addingTimeInterval(4 * 86_400)).people.isEmpty)
    }

    func testTheLineShowsWhereADateWas() {
        let now = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 27, hour: 10))!
        var item = ProjectStatus.Item(id: UUID(), kind: .milestone, text: "Cutover Jan 16", heardCount: 1, confirmed: true, closed: false, sources: [], updatedAt: now)
        item.previousText = "Cutover Jan 9"
        var page = ProjectStatus(name: "Orion", level: .atRisk, updatedAt: now)
        page.items = [item]
        let line = PicLine.build(ProjectLine.build(page, meetings: [], jira: [], now: now), page: page, now: now)
        XCTAssertEqual(line.points.map(\.kind), [.now, .was, .next])
        let at = PicLine.places(line.points, width: 800)
        XCTAssertEqual(at.now, 128, accuracy: 0.5)
        XCTAssertEqual((at.at[1] - at.at[0]) / (at.at[2] - at.at[1]), 13.0 / 7, accuracy: 0.15, "thirteen days look longer than seven")
        XCTAssertNil(at.breakAt)
        var two = ProjectLine.build(page, meetings: [], jira: [], now: now)
        two.ahead.append(ProjectLine.Ahead(id: "z", text: "Training", date: now.addingTimeInterval(34 * 86_400), late: false))
        XCTAssertEqual(PicLine.build(two, page: page, now: now).points.map(\.kind), [.now, .was, .next, .next], "the date after a moved one still shows")
        XCTAssertEqual(PicLine.build(two, page: page, afterMove: 1, now: now).points.map(\.kind), [.now, .was, .next])
        page.items[0].previousText = nil
        XCTAssertEqual(PicLine.build(ProjectLine.build(page, meetings: [], jira: [], now: now), page: page, now: now).points.map(\.kind), [.now, .late], "the next date of a project at risk is in doubt")
        page.level = .onTrack
        XCTAssertEqual(PicLine.build(ProjectLine.build(page, meetings: [], jira: [], now: now), page: page, now: now).points.map(\.kind), [.now, .next])
    }

    /// 0.48: what stands under the headline.
    func testTheBriefUnderTheHeadline() {
        let now = Date(timeIntervalSince1970: 1_798_000_000), day = 86_400.0
        func item(_ t: String, _ days: Double) -> ProjectStatus.Item {
            .init(id: UUID(), kind: .milestone, text: t + "; " + now.addingTimeInterval(days * day).formatted(.dateTime.month(.abbreviated).day()), heardCount: 1, confirmed: true, closed: false,
                  sources: [.init(meetingID: UUID(), meetingTitle: "Orion sync", date: now.addingTimeInterval(-30 * day), heard: nil)], updatedAt: now.addingTimeInterval(-9 * day))
        }
        var orion = ProjectStatus(name: "Orion", updatedAt: now), vega = ProjectStatus(name: "Vega", updatedAt: now), lyra = ProjectStatus(name: "Lyra", updatedAt: now)
        orion.level = .atRisk; vega.level = .onTrack; lyra.level = .onTrack
        orion.items = [item("Copy test", -9), item("Pilot opens", 20)]
        vega.items = [item("Demo", -4)]
        let lines = TodayTalk.brief([vega, orion, lyra], why: { $0.name == "Orion" ? "The copy test failed twice" : "" }, meetings: [(title: "Orion sync", start: now.addingTimeInterval(3600)), (title: "Standup", start: now.addingTimeInterval(7200))], now: now)
        XCTAssertEqual(lines.first, "The copy test failed twice.")
        XCTAssertTrue(lines.contains { $0.hasPrefix("Copy test was due") })
        XCTAssertTrue(lines.contains { $0.hasPrefix("Next on Orion: Pilot opens") })
        XCTAssertTrue(lines.contains("Vega is marked on track, with dates that have passed."))
        XCTAssertTrue(lines.last?.hasPrefix("2 meetings left today. First is Orion sync") ?? false)
        XCTAssertEqual(TodayTalk.brief([lyra], why: { _ in "" }, meetings: [], now: now), [], "nothing to say, nothing shown")
        XCTAssertEqual(TodayTalk.inDoubt([vega, orion])?.name, "Orion")
    }
}

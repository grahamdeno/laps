import XCTest
@testable import RecapLaps

/// Today after the argument (0.54). All names and projects are made up.
@MainActor
final class TodayNowTests: XCTestCase {
    private let nine = Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: Date())!
    private func matter() -> Matter {
        var m = Matter(id: "m-1", project: "Orion", title: "Find out when the approval ends", line: "Nobody has said.")
        m.unknown = "when does the approval end?"; m.askWho = "Priya Shah"
        m.refs = [.init(kind: "risk", id: "r1")]
        return m
    }
    private func moves(_ m: Matter, settled: Bool = false, mine: Bool = false, left: [Matter.Say]? = nil, meeting: (title: String, start: Date)? = nil) -> [String] {
        NextMove.moves(m, left: left ?? m.tell, settled: settled, mine: mine, knows: { $0 != "Leaders" }, meeting: meeting).map(\.words)
    }

    func testTheButtonIsTheRealNextStep() {
        var m = matter()
        XCTAssertEqual(moves(m), ["Mark handled"])
        m.tell = [.init(who: "Priya Shah", words: "Priya, when does it end?")]
        XCTAssertEqual(moves(m).first, "Write to Priya")
        XCTAssertEqual(moves(m, mine: true), ["Write to Priya", "It\u{2019}s done"])
        // Someone in a meeting still to come would know: ask there.
        XCTAssertEqual(moves(m, meeting: ("Orion sync", nine)).prefix(2), ["Ask Priya at \(nine.clock)", "Write to Priya"])
    }

    func testADateIsNotCalledProgressWhenSomeoneHasToHear() {
        var m = matter()
        m.choices = [.init(label: "January 19", why: "Free then", date: "2027-01-19", best: true)]
        XCTAssertEqual(moves(m), ["Use January 19"])
        m.tell = [.init(who: "Leaders", words: "It moves to {date}.")]
        XCTAssertEqual(moves(m), ["Use January 19, then tell leaders"])
        // Decided: the same spot offers the words.
        XCTAssertEqual(moves(m, settled: true), ["Read the message"])
        XCTAssertEqual(moves(m, settled: true, left: [.init(who: "Dana Reyes", words: "Hi")]), ["Write to Dana"])
        XCTAssertEqual(moves(m, settled: true, left: []), ["Mark handled"])
    }

    func testTheEveningAsksOnlyWhatCanBeAnsweredTonight() {
        XCTAssertTrue(EveningCheck.fits("Did you send Priya the vendor list?", ahead: ["Orion sync"], had: []))
        // The meeting is tomorrow.
        XCTAssertFalse(EveningCheck.fits("Did the change board prep give a date?", ahead: ["Change board prep"], had: []))
        // It repeats each day, and today's has happened.
        XCTAssertTrue(EveningCheck.fits("Did the change board prep give a date?", ahead: ["Change board prep"], had: ["Change board prep"]))
        XCTAssertFalse(EveningCheck.fits("When does the approval end?", ahead: [], had: []))
        XCTAssertFalse(EveningCheck.fits("Leaders still have the old date", ahead: [], had: []))
        XCTAssertFalse(EveningCheck.fits("", ahead: [], had: []))
    }

    func testChecksAreChosenOnceAndNeverRefilled() {
        let keep = UserDefaults(suiteName: "checks-\(UUID().uuidString)")!
        XCTAssertEqual(EveningCheck.chosen("2026-12-29", from: [], keep: keep), [])
        XCTAssertEqual(EveningCheck.chosen("2026-12-29", from: ["a", "b", "c", "d"], keep: keep), ["a", "b", "c"])
        XCTAssertEqual(EveningCheck.chosen("2026-12-29", from: ["b", "c", "d"], keep: keep), ["a", "b", "c"])
        XCTAssertEqual(EveningCheck.chosen("2026-12-30", from: ["d"], keep: keep), ["d"])
    }

    func testYouCanStopOnlyWhenItIsTrue() {
        XCTAssertEqual(StopLine.words(due: [], reportDue: false, tonight: nil, first: "9:00 tomorrow").line, "Nothing I know of is due before 9:00 tomorrow.")
        XCTAssertEqual(StopLine.words(due: ["Send the list"], reportDue: false, tonight: nil, first: nil).title, "Before you stop")
        XCTAssertEqual(StopLine.words(due: [], reportDue: true, tonight: nil, first: nil).title, "Before you stop")
        XCTAssertEqual(StopLine.words(due: [], reportDue: false, tonight: ("Night cutover", "9:00"), first: nil).title, "Before you stop")
    }

    func testSomethingLateIsNeverCalledDueToday() {
        XCTAssertEqual(StopLine.words(due: ["Send the list"], late: 1, was: "yesterday", reportDue: false, tonight: nil, first: nil).line, "This was due yesterday: send the list.")
        XCTAssertEqual(StopLine.words(due: ["Send the list"], reportDue: false, tonight: nil, first: nil).line, "This is due today: send the list.")
        XCTAssertEqual(StopLine.words(due: ["a", "b"], late: 1, reportDue: false, tonight: nil, first: nil).line, "2 things of yours are due, 1 of them late.")
        XCTAssertEqual(StopLine.words(due: ["a", "b"], late: 2, reportDue: false, tonight: nil, first: nil).line, "2 things of yours are late.")
    }

    func testTheLinesSayWhatIsBehindThem() {
        XCTAssertEqual(MoreLine.title(3, due: 0), "3 more, none due today")
        XCTAssertEqual(MoreLine.title(3, due: 1), "3 more, 1 due today")
        XCTAssertEqual(MoreLine.title(1, due: 1), "1 more, due today")
        XCTAssertEqual(MoreLine.title(0, due: 0), "Everything else")
        XCTAssertEqual(MoreLine.under(answers: 1, ready: 2, unrecorded: "Orion sync"), "1 answer from a meeting, 2 ready for you, Orion sync wasn\u{2019}t recorded")
        XCTAssertEqual(StandLine.words([("Orion", "at risk")], about: "Lyra", unknown: 0), "Orion is at risk. Lyra has something open.")
        XCTAssertEqual(StandLine.words([("Orion", "at risk")], about: "Orion", unknown: 2), "Orion is at risk. 2 have no status yet.")
        XCTAssertEqual(StandLine.words([("Orion", "at risk"), ("Vega", "at risk"), ("Lyra", "late")], about: "Orion", unknown: 0), "Orion and Vega are at risk. 1 more needs care.")
        XCTAssertEqual(StandLine.words([], about: nil, unknown: 0), "Nothing you follow is marked late or at risk.")
    }

    func testOneCountForThePageAndItsNumber() {
        func m(_ id: String) -> Matter { Matter(id: id, title: id) }
        var d = DayList(moment: .morning, live: [m("a"), m("b"), m("c")])
        d.dueMatters = ["b"]
        XCTAssertEqual([d.count, d.more, d.dueInMore], [3, 2, 1])
        // Evening: the checks, and everything under way beside them.
        d.moment = .evening; d.checks = [m("a")]
        XCTAssertEqual([d.count, d.more, d.dueInMore, d.dueCount], [3, 2, 1, 1])
        // What's due is on the page itself: counted once, and not again under way (0.68).
        let id = UUID()
        d.live[1].refs = [.init(kind: "action", id: id.uuidString)]
        d.onPage = [.init(id: id, text: "Send the list")]
        XCTAssertEqual([d.count, d.more, d.dueInMore, d.dueCount], [3, 1, 0, 1])
        XCTAssertFalse(d.isStopped)
        d.onPage = []; d.live[1].refs = []
        XCTAssertEqual(d.otherMatters.map(\.id), ["b", "c"])
        XCTAssertEqual(DayList(moment: .morning).count, 0)
    }

    func testTheLikelyDaysAreWorkDays() {
        let c = Calendar.current, wed = c.date(from: DateComponents(year: 2026, month: 12, day: 30, hour: 17))!
        let days = NewDays.list(wed).map { c.component(.day, from: $0) }
        XCTAssertEqual(days.prefix(2).map { $0 }, [31, 4])
        XCTAssertFalse(NewDays.list(wed).contains { [1, 7].contains(c.component(.weekday, from: $0)) })
    }

    func testNotYetMovesTheDateAndOneUndoPutsItBack() throws {
        let s = MeetingStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        var mt = Meeting.new(startedAt: Date().addingTimeInterval(-7200))
        mt.title = "Orion sync"; mt.endedAt = Date().addingTimeInterval(-3600); mt.summary = "- The list is late"
        let a = ActionItem(id: UUID(), text: "Send Priya the vendor list", done: false, due: ActionDue.words(Date()), mine: true)
        mt.actions = [a]
        s.save(mt)
        var m = Matter(id: "", title: "Send Priya the vendor list")
        m.refs = [.init(kind: "action", id: a.id.uuidString, was: a.text, meeting: mt.id)]; m.id = Matter.id(m.refs); m.check = "Did you send Priya the vendor list?"
        var run = DayRun(); run.matters = [m]
        s.changeWork { $0.days = [run] }
        XCTAssertEqual(s.ownDue(Date()).map(\.id), [a.id])
        XCTAssertTrue(s.isDue(m, now: Date()))
        XCTAssertEqual(s.eveningQuestion(m, now: Date()), "Did you send Priya the vendor list?")
        let day = BackPlan.workday(Date(), 2, .current)
        s.notYet(m, until: day)
        XCTAssertEqual(s.meeting(mt.id)?.actions?.first?.due, ActionDue.words(day))
        XCTAssertTrue(s.ownDue(Date()).isEmpty)
        XCTAssertTrue(s.liveMatters().isEmpty)
        UndoCenter.shared.undoLatest()
        XCTAssertEqual(s.meeting(mt.id)?.actions?.first?.due, a.due)
        XCTAssertEqual(s.liveMatters().map(\.id), [m.id])
        // Not known: gone tonight, and not counted as put off.
        s.dontKnow(m, now: Date())
        XCTAssertEqual(s.work.matterMark(m.id)?.putOff, [])
        XCTAssertTrue(s.liveMatters().isEmpty)
    }

    func testTheCountsReadAsShares() {
        let n: [TodayUse: Int] = [.opened: 10, .more: 2, .acted: 6, .putOff: 2, .evening: 4, .evenings: 5, .offered: 10, .asked: 6]
        let l = TodayUse.lines { n[$0] ?? 0 }
        XCTAssertEqual(l.map(\.now), ["75%, 6 of 8", "80%, 4 of 5", "60%, 6 of 10", "0%, 0 of 8", "20%, 2 of 10"])
        XCTAssertTrue(l.allSatisfy { $0.good == true })
        XCTAssertTrue(TodayUse.lines { _ in 0 }.allSatisfy { $0.good == nil })
    }
}

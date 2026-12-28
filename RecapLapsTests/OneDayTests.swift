import XCTest
@testable import RecapLaps

/// Things true for one day only (0.35). Everything here is made up.
final class OneDayTests: XCTestCase {
    private var cal: Calendar { Calendar.current }
    private func day(_ m: Int, _ d: Int) -> Date { cal.date(from: DateComponents(year: 2026, month: m, day: d, hour: 9))! }

    func testACanceledMeetingFallsOffTheDayAfter() {
        let t = "Tomorrow's stand-up is canceled; urgent items go through chat."
        XCTAssertFalse(OneDay.isOver(t, said: day(12, 23), now: day(12, 23)))
        XCTAssertFalse(OneDay.isOver(t, said: day(12, 23), now: day(12, 24)))
        XCTAssertTrue(OneDay.isOver(t, said: day(12, 23), now: day(12, 25)))
        XCTAssertTrue(OneDay.isOver("No sync today", said: day(12, 1), now: day(12, 2)))
        XCTAssertTrue(OneDay.isOver("Ravi is out Dec 24", said: day(12, 23), now: day(12, 28)))
    }

    func testARealDecisionStays() {
        for t in ["Kim takes over onboarding from Dana.", "The cutover moves to Dec 24.", "Ravi ships the copy test tomorrow.", "The weekly sync is canceled for good.",
                  "We agreed in today's meeting to use one database.", "The license is renewed to September 2027."] {
            XCTAssertFalse(OneDay.isOver(t, said: day(12, 23), now: day(12, 31)), t)
        }
    }

    func testTheListAndThePageDropItAndTheRecordKeepsIt() {
        var m = Meeting(title: "Stand-up", startedAt: day(12, 23))
        m.record = MeetingRecord(decisions: ["Tomorrow's stand-up is canceled.", "Kim takes over onboarding."], openQuestions: [], risks: [], projects: ["Orion"])
        XCTAssertEqual(MeetingLibrary.decided([m], now: day(12, 28)).map(\.text), ["Kim takes over onboarding."])
        XCTAssertEqual(MeetingLibrary.decided([m], now: day(12, 23)).count, 2)
        XCTAssertEqual(m.record?.decisions.count, 2)
    }

    func testWhatWasDismissedOrAnsweredIsntStillOpen() {
        var m = Meeting(title: "Stand-up", startedAt: day(12, 22)), later = Meeting(title: "Stand-up", startedAt: day(12, 23))
        m.record = MeetingRecord(decisions: [], openQuestions: ["Does the shed need a permit?", "Who has the key?"], risks: [], projects: [])
        var a = ActionItem(id: UUID(), text: "Paint the door", done: false); a.dismissed = "discussion"
        m.actions = [a, ActionItem(id: UUID(), text: "Order the paint", done: false)]
        later.answeredOpen = ["Who has the key?"]
        XCTAssertEqual(Set(MeetingLibrary.stillOpen([m, later]).map(\.text)), ["Does the shed need a permit?", "Order the paint"])
    }

    func testTomorrowReadOnAnotherDayIsItsDate() {
        XCTAssertEqual(OneDay.dated("Quick call; tomorrow's meeting is canceled.", said: day(12, 23), now: day(12, 28)), "Quick call; Dec 24's meeting is canceled.")
        XCTAssertEqual(OneDay.dated("See you tomorrow", said: day(12, 23), now: day(12, 23)), "See you tomorrow")
    }
}

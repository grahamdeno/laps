import XCTest
@testable import RecapLaps

/// Finding a meeting by what's remembered (0.55). All names and projects are made up.
final class MeetingFindTests: XCTestCase {
    private let cal = Calendar.current
    private func day(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 10) -> Date { cal.date(from: DateComponents(year: y, month: m, day: d, hour: h))! }
    private lazy var now = day(2026, 12, 29)
    private func meeting(_ title: String, _ at: Date, _ who: [String], _ said: String) -> Meeting {
        var m = Meeting.new(startedAt: at); m.title = title; m.attendees = who
        m.laps = [Lap(id: UUID(), number: 1, startedAt: at, endedAt: at, transcript: said, brief: nil, briefError: nil)]
        return m
    }
    private func q(_ s: String) -> MeetingQuery { MeetingQuery.parse(s, now: now) }

    func testWhoWhatAndAboutWhen() {
        let a = meeting("Orion sync", day(2026, 12, 9), ["Ravi Shah", "Dana Reyes"], "We waited. The test server comes back Friday. Thanks.")
        let b = meeting("Data review", day(2026, 12, 22), ["Ravi Shah"], "Nobody asked for the test server yet.")
        let c = meeting("Lyra standup", day(2026, 12, 4), ["Kim Park"], "We share the test server with Orion.")
        let all = [a, b, c]
        // Invited people count, though nobody said the name.
        XCTAssertEqual(q("ravi test server early dec").matches(all).map(\.title), ["Orion sync"])
        XCTAssertEqual(q("test server").matches(all).map(\.title), ["Data review", "Orion sync", "Lyra standup"])
        XCTAssertEqual(q("what did we say about the test server").matches(all).count, 3)
        XCTAssertEqual(q("early december").matches(all).map(\.title), ["Orion sync", "Lyra standup"])
        XCTAssertEqual(q("dec 22").matches(all).map(\.title), ["Data review"])
        XCTAssertEqual(q("last week").matches(all).map(\.title), ["Data review"])
        XCTAssertEqual(q("three weeks ago").matches(all).map(\.title), ["Orion sync", "Lyra standup"])
        XCTAssertTrue(q("marcus").matches(all).isEmpty)
        XCTAssertTrue(q("").matches(all).isEmpty)
        XCTAssertEqual(q("test server").sentence(a), "The test server comes back Friday.")
    }

    func testWordsThatOnlyLookLikeDatesStayWords() {
        XCTAssertEqual(q("it may slip").words, ["it", "may", "slip"])
        XCTAssertNil(q("it may slip").from)
        XCTAssertNotNil(q("in may").from)
        XCTAssertEqual(q("decision").words, ["decision"])
        XCTAssertNil(q("decision").from)
        // A month still to come this year is last year's.
        XCTAssertEqual(MeetingQuery.parse("november", now: day(2027, 1, 5)).from, cal.startOfDay(for: day(2026, 11, 1)))
    }

    func testARowSaysSomething() {
        XCTAssertEqual(MeetingLine.line("> Date: 2026-09-08\n> Location: [Insert Location]\n- The copy test passed. Kim is next."), "The copy test passed.")
        XCTAssertEqual(MeetingLine.line("## Summary\n- Version 1.6.2 goes out on Monday"), "Version 1.6.2 goes out on Monday")
        XCTAssertEqual(MeetingLine.line("Date: today"), "")
        XCTAssertEqual(MeetingLine.line(nil), "No summary yet")
        var m = meeting("Orion sync", now, ["Ravi Shah", "Kim Park", "Dana Reyes", "Luis Vega"], "")
        XCTAssertEqual(MeetingLine.people(m, me: "Dana Reyes"), "Ravi, Kim and 1 more")
        m.attendees = ["Ravi Shah", "Priya Shah"]
        XCTAssertEqual(MeetingLine.people(m, me: "Dana Reyes"), "Ravi and Priya")
        m.actions = [ActionItem(id: UUID(), text: "Send it", done: false, mine: true), ActionItem(id: UUID(), text: "Check it", done: false), ActionItem(id: UUID(), text: "Sent", done: true, mine: true)]
        XCTAssertEqual(MeetingLine.yours(m), 1)
    }

    func testTheCalendarGoesToTheNearestDay() {
        let g = MonthGrid.days(day(2026, 12, 9))
        XCTAssertEqual(g.compactMap { $0 }.count, 31)
        XCTAssertEqual(g.prefix { $0 == nil }.count, (3 - cal.firstWeekday + 7) % 7)   // December 1, 2026 is a Tuesday
        let have = [day(2026, 12, 4, 0), day(2026, 12, 9, 0)]
        XCTAssertEqual(MonthGrid.nearest(day(2026, 12, 7, 0), in: have), have[0])
        XCTAssertEqual(MonthGrid.nearest(day(2026, 11, 1, 0), in: have), have[0])
        XCTAssertNil(MonthGrid.nearest(now, in: []))
    }
}

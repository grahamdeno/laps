import XCTest
@testable import RecapLaps

final class FrontTests: XCTestCase {
    private let now = Calendar.current.date(from: DateComponents(year: 2026, month: 6, day: 17, hour: 9))!
    private func d(_ n: Double) -> Date { now.addingTimeInterval(n * 86_400) }

    func testLateIsSaidInDays() {
        XCTAssertEqual(FrontLines.due(d(-1), now: now), "1 day late")
        XCTAssertEqual(FrontLines.due(d(-3), now: now), "3 days late")
        XCTAssertEqual(FrontLines.due(nil, now: now), "No date")
        XCTAssertEqual(FrontLines.daysLate(d(2), now: now), 0)
    }

    func testTheLatestComesFirstAndNoDateLast() {
        let l: [(String, Date?)] = [("none", nil), ("friday", d(2)), ("old", d(-9)), ("yesterday", d(-1))]
        XCTAssertEqual(FrontLines.latestFirst(l) { $0.1 }.map(\.0), ["old", "yesterday", "friday", "none"])
    }

    func testBetweenHasOneLineAPerson() {
        func f(_ t: String, _ who: String, _ due: Date?, _ mine: Bool) -> FrontLines.Fact { .init(action: UUID(), meeting: UUID(), text: t, due: due, who: who, mine: mine) }
        let b = FrontLines.between([f("Send the list", "Dana Reyes", d(-2), false), f("Rerun the test", "Dana Reyes", d(1), false), f("Book the room", "Priya Shah", nil, true),
                                    f("Write the plan", "Ravi Shah", d(40), false), f("Fix it", "the team", d(-3), false)], now: now)
        XCTAssertEqual(b.map(\.who), ["Dana Reyes", "Priya Shah"])
        XCTAssertEqual(b[0].under, "Has: send the list, 2 days late. 1 more")
        XCTAssertTrue(b[1].under.hasPrefix("Yours for them: "))
    }

    func testTheSidebarShowsWhatNeedsYouThenPinsThenTheRest() {
        let s = SideProjects.split([("Orion", .atRisk, true, true), ("Lyra", .onTrack, false, false), ("Vega", .onTrack, false, false), ("Nova", .onTrack, false, true)], pinned: [ProjectStatus.key("Lyra"), ProjectStatus.key("Orion")])
        XCTAssertEqual(s.need, ["Orion", "Nova"])
        XCTAssertEqual(s.pinned, ["Lyra"])
        XCTAssertEqual(SideProjects.more(s), "1 more, all on track")
        let u = SideProjects.split([("Orion", .onTrack, true, true), ("Lyra", .unknown, false, false), ("Vega", .atRisk, true, false)], pinned: [])
        XCTAssertEqual(SideProjects.more(u), "2 more, 1 in trouble")
    }
}

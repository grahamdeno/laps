import XCTest
@testable import RecapLaps

@MainActor
final class TodayThreadTests: XCTestCase {
    private var d: UserDefaults!
    override func setUp() async throws { d = UserDefaults(suiteName: "today-thread"); d.removePersistentDomain(forName: "today-thread") }

    func testOneConversationADay() {
        let now = Date(timeIntervalSince1970: 1_798_000_000)
        let a = TodayThread.id(now, d)
        XCTAssertEqual(TodayThread.id(now.addingTimeInterval(60), d), a)
        XCTAssertNotEqual(TodayThread.id(now.addingTimeInterval(86_400), d), a)
        // Another device, the same day: the same conversation.
        let other = UserDefaults(suiteName: "thread-other-\(UUID().uuidString)")!
        XCTAssertEqual(TodayThread.id(now, other), a)
    }

    func testWhatsSaidStaysWithWhatItWasAbout() {
        let t = (0..<4).map { _ in UUID() }
        TodayThread.tag(t[0], key: "m1", title: "Monitoring", d)
        TodayThread.tag(t[1], key: "m1", title: "Monitoring", d)
        TodayThread.tag(t[2], key: "m2", title: "Budget", d)
        let g = TodayThread.groups(t, d)
        XCTAssertEqual(g.map(\.key), ["m1", "m2", ""])
        XCTAssertEqual(g[0].turns, [t[0], t[1]])
        XCTAssertEqual(g[1].title, "Budget")
        XCTAssertEqual(g[2].turns, [t[3]])
    }

    /// Still up after midnight: the same conversation until 4, then a new one with yesterday's a tap away (0.85).
    func testTheConversationStaysPastMidnight() throws {
        let c = Calendar.current
        func at(_ day: Int, _ h: Int, _ m: Int) throws -> Date { try XCTUnwrap(c.date(from: DateComponents(year: 2026, month: 6, day: day, hour: h, minute: m))) }
        let d = try XCTUnwrap(UserDefaults(suiteName: "past-midnight-\(UUID())"))
        let evening = TodayThread.id(try at(10, 23, 50), d)
        XCTAssertEqual(TodayThread.id(try at(11, 0, 4), d), evening)
        XCTAssertEqual(TodayThread.id(try at(11, 3, 59), d), evening)
        XCTAssertNotEqual(TodayThread.id(try at(11, 4, 0), d), evening)

        var said = Discussion(id: evening)
        XCTAssertNil(TodayThread.before([said], now: try at(11, 9, 0)), "Nothing was said in it")
        said.turns = [Discussion.Turn(id: UUID(), askedAt: try at(10, 23, 50), question: "Who has the lights?")]
        XCTAssertNil(TodayThread.before([said], now: try at(11, 0, 4)), "It's the one that's open")
        XCTAssertEqual(TodayThread.before([said], now: try at(11, 9, 0))?.id, evening)
        XCTAssertEqual(TodayThread.before([said], now: try at(11, 9, 0))?.name, "Yesterday")
        XCTAssertEqual(TodayThread.before([said], now: try at(13, 9, 0))?.name, try at(10, 12, 0).formatted(.dateTime.weekday(.wide)))
        XCTAssertNil(TodayThread.before([said], now: try at(20, 9, 0)))
    }
}

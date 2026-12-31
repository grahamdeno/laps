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
}

import XCTest
@testable import RecapLaps

/// Tapping a notice (0.72): none records by itself; a meeting's reminder asks (0.73).
final class NoticeTapTests: XCTestCase {
    func testNoNoticeRecordsByItself() {
        typealias H = ReminderNotificationHandler
        XCTAssertEqual(H.tapped(id: "meeting-1-2", kind: nil, title: "Orion sync"), .ask("Orion sync"))
        XCTAssertEqual(H.tapped(id: "brief-meeting-1-2", kind: CalendarReminders.briefKind, title: nil), .brief)
        XCTAssertEqual(H.tapped(id: "due-1", kind: nil, title: nil), .today)
        XCTAssertEqual(H.tapped(id: "oldRead", kind: nil, title: nil), .open)
        XCTAssertEqual(H.tapped(id: "ready-1", kind: "ready", title: nil), .open)
        XCTAssertEqual(H.tapped(id: "nameCue-1", kind: SpeakUpCue.notificationKind, title: nil), .open)
        XCTAssertEqual(H.tapped(id: "anything new", kind: nil, title: "A title"), .open)
    }
}

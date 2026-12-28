import XCTest
@testable import RecapLaps

/// The user's name, asked once on Today (0.33).
@MainActor
final class YourNameTests: XCTestCase {
    func testActionsHeardForThemBecomeTheirsAndOneUndoTakesItBack() {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString), was = AppSettings.userName
        defer { AppSettings.userName = was; UndoCenter.shared.startFresh(); try? FileManager.default.removeItem(at: dir) }
        AppSettings.userName = ""
        let store = MeetingStore(directory: dir)
        store.setPeople([Person(name: "Dana Reyes", role: ""), Person(name: "Dana Cole", role: "")])
        var m = Meeting(title: "Garden sync", startedAt: Date())
        m.actions = [("Order wood", "Alex"), ("Call the yard", "Alex Moss"), ("Paint", "Dana"), ("Sweep", nil)].map { ActionItem(id: UUID(), text: $0.0, done: false, owner: $0.1, mine: false) }
        store.save(m)
        store.nameYou("Alex Moss")
        XCTAssertEqual(AppSettings.userName, "Alex Moss")
        XCTAssertEqual(store.meeting(m.id)?.actions?.map { $0.mine == true }, [true, true, false, false])
        UndoCenter.shared.undoLatest()
        XCTAssertEqual(AppSettings.userName, "")
        XCTAssertEqual(store.meeting(m.id)?.actions?.map { $0.mine == true }, [false, false, false, false])
        store.nameYou("Dana Reyes")
        XCTAssertEqual(store.meeting(m.id)?.actions?.map { $0.mine == true }, [false, false, false, false], "two Danas: a first name alone isn't enough")
    }
}

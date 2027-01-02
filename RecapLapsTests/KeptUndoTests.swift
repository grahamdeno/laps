import XCTest
@testable import RecapLaps

/// Undo after a restart (0.32): a change comes out of the files alone, and only while nothing it touched has changed since.
@MainActor
final class KeptUndoTests: XCTestCase {
    private func part(_ json: String) throws -> JSONPart { try JSONDecoder().decode(JSONPart.self, from: Data(json.utf8)) }
    private func undone(_ b: String, _ a: String, _ n: String) throws -> JSONPart? {
        let d = try XCTUnwrap(KeptUndo.parts(try part(b), try part(a)))
        return KeptUndo.takeOut(d.before, d.after, from: try part(n), at: "now")
    }

    func testOnlyTheChangeComesOut() throws {
        let b = #"[{"id":"1","text":"Copy","done":false},{"id":"2","text":"Test","done":false}]"#
        let a = #"[{"id":"1","text":"Copy","done":true},{"id":"2","text":"Test","done":false}]"#
        let n = #"[{"id":"3","text":"New","done":false},{"id":"1","text":"Copy","done":true},{"id":"2","text":"Test it","done":true}]"#
        XCTAssertEqual(try undone(b, a, n), try part(#"[{"id":"3","text":"New","done":false},{"id":"1","text":"Copy","done":false},{"id":"2","text":"Test it","done":true}]"#))
    }

    func testSomethingChangedSinceStaysAsItIs() throws {
        XCTAssertNil(try undone(#"{"due":"Jan 9"}"#, #"{"due":"Jan 16"}"#, #"{"due":"Jan 20"}"#))
        XCTAssertNil(try undone(#"[{"id":"1","n":1}]"#, #"[{"id":"1","n":2}]"#, "[]"), "the line is gone")
        XCTAssertNil(try undone("[]", #"[{"id":"1","n":1}]"#, #"[{"id":"1","n":5}]"#), "what it added was changed")
    }

    func testAddedGoesAndRemovedComesBack() throws {
        XCTAssertEqual(try undone("[]", #"[{"id":"1","n":1,"updatedAt":"a"}]"#, #"[{"id":"1","n":1,"updatedAt":"b"},{"id":"2","n":3}]"#), try part(#"[{"id":"2","n":3}]"#))
        XCTAssertEqual(try undone(#"["a","b"]"#, #"["b"]"#, #"["b","c"]"#), try part(#"["b","c","a"]"#))
    }

    func testAnOrderComesBackWholeOrNotAtAll() throws {
        XCTAssertEqual(try undone(#"["a","b","c"]"#, #"["c","a","b"]"#, #"["c","a","b"]"#), try part(#"["a","b","c"]"#))
        XCTAssertNil(try undone(#"["a","b","c"]"#, #"["c","a","b"]"#, #"["b","c","a"]"#))
    }

    func testWhenItWasSavedMovesOn() throws {
        XCTAssertEqual(try undone(#"{"x":1,"updatedAt":"1"}"#, #"{"x":2,"updatedAt":"2"}"#, #"{"x":2,"y":5,"updatedAt":"9"}"#), try part(#"{"x":1,"y":5,"updatedAt":"now"}"#))
    }

    /// The same feature counted on two days, in the tap that made the change: a count since doesn't stop the Undo, and stays (0.51).
    func testACountSinceDoesNotStopAnUndo() throws {
        let u = { (n: Int) in #""uses":[{"key":"roadmap","day":"1","n":3},{"key":"roadmap","day":"2","n":\#(n)}]"# }
        XCTAssertEqual(try undone("{\"x\":1,\(u(1))}", "{\"x\":2,\(u(2))}", "{\"x\":2,\(u(5))}"), try part("{\"x\":1,\(u(5))}"))
    }

    func testRecentChangesWorkAfterARestart() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let file = dir.appendingPathComponent("recent.json")
        defer { UndoJournal.shared.stop(); UndoCenter.shared.startFresh(); try? FileManager.default.removeItem(at: dir) }
        UndoCenter.shared.startFresh()
        let store = MeetingStore(directory: dir.appendingPathComponent("Meetings", isDirectory: true))
        var m = Meeting(title: "Garden sync", startedAt: Date())
        let one = ActionItem(id: UUID(), text: "Order wood", done: false), two = ActionItem(id: UUID(), text: "Call Dana", done: false)
        m.actions = [one, two]
        store.save(m)
        UndoJournal.shared.start(store, file: file)
        store.setAction(meetingID: m.id, actionID: one.id, done: true)
        try await waitForFile(file)

        // The app is closed and opened again, and something else changes meanwhile.
        UndoJournal.shared.stop(); UndoCenter.shared.startFresh()
        let again = MeetingStore(directory: store.directory)
        again.updateAction(meetingID: m.id, actionID: two.id, label: "Edited", offer: false) { $0.text = "Call Dana today" }
        UndoCenter.shared.startFresh()
        UndoJournal.shared.start(again, file: file)
        let e = try XCTUnwrap(UndoCenter.shared.recent.first)
        XCTAssertEqual(e.label, "Marked done: Order wood")
        UndoCenter.shared.undo(e.id)
        XCTAssertNil(UndoCenter.shared.problem)
        XCTAssertEqual(again.meeting(m.id)?.actions?.map(\.done), [false, false])
        XCTAssertEqual(again.meeting(m.id)?.actions?.last?.text, "Call Dana today", "what came later stays")
        XCTAssertTrue(UndoCenter.shared.recent.isEmpty)
    }

    func testAMeetingDeletedForGoodIsForgottenHereToo() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let file = dir.appendingPathComponent("recent.json")
        defer { UndoJournal.shared.stop(); UndoCenter.shared.startFresh(); try? FileManager.default.removeItem(at: dir) }
        UndoCenter.shared.startFresh()
        let store = MeetingStore(directory: dir.appendingPathComponent("Meetings", isDirectory: true))
        let m = Meeting(title: "Garden sync", startedAt: Date())
        store.save(m)
        UndoJournal.shared.start(store, file: file)
        store.rename(m.id, to: "Shed sync")
        try await waitForFile(file)
        store.delete(m.id)
        XCTAssertTrue(UndoCenter.shared.recent.isEmpty)
        XCTAssertFalse(try String(contentsOf: file, encoding: .utf8).contains("Shed"))
    }

    func testFindKnowsTheAppsOwnPages() {
        XCTAssertTrue(Finder.names("Jira tickets triage", "jira"))
        XCTAssertTrue(Finder.names("Updates report status", "status rep"))
        XCTAssertFalse(Finder.names("People team", "j"))
        XCTAssertFalse(Finder.names("People team", "people jira"))
    }

    private func waitForFile(_ url: URL) async throws {
        for _ in 0..<400 { if FileManager.default.fileExists(atPath: url.path) { return }; try await Task.sleep(nanoseconds: 50_000_000) }
        XCTFail("nothing was kept")
    }
}

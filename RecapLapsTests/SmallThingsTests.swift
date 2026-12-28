import XCTest
@testable import RecapLaps

/// The reviewers' small suggestions (0.33). Everything here is made up.
@MainActor
final class SmallThingsTests: XCTestCase {
    private var dir: URL!
    override func setUp() { dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true); UndoCenter.shared.startFresh() }
    override func tearDown() { try? FileManager.default.removeItem(at: dir); UndoCenter.shared.startFresh() }

    func testAnActionOnNoProjectIsKeptByItself() throws {
        let store = MeetingStore(directory: dir)
        var m = Meeting(title: "Garden sync", startedAt: Date())
        m.summary = "- Wood is late"
        store.save(m)
        let made = store.addOwnAction("Book the dentist")
        XCTAssertNil(store.meeting(m.id)?.actions, "not under the latest meeting")
        XCTAssertEqual(store.activeMeetings.map(\.id), [m.id], "and not shown as a meeting")
        XCTAssertTrue(store.search("dentist").isEmpty)
        XCTAssertEqual(DiscussionScope.all.meetings(store.keptMeetings).count, 1)
        XCTAssertEqual(RankedActions(store: store, mineOnly: true).list, [made.actionID])
        // It's there after a restart, and Undo takes it away without leaving anything in Recently Deleted.
        XCTAssertEqual(MeetingStore(directory: dir).meeting(made.meetingID)?.isOwn, true)
        UndoCenter.shared.undoLatest()
        XCTAssertTrue(RankedActions(store: store, mineOnly: true).list.isEmpty)
        XCTAssertTrue(store.deletedMeetings.isEmpty)
    }

    func testAnOlderMeetingFileIsAMeeting() throws {
        let m = Meeting(title: "Garden sync", startedAt: Date())
        var o = try XCTUnwrap(JSONSerialization.jsonObject(with: MeetingStore.encoder.encode(m)) as? [String: Any])
        o["own"] = nil
        XCTAssertFalse(try MeetingStore.decoder.decode(Meeting.self, from: JSONSerialization.data(withJSONObject: o)).isOwn)
    }

    func testUndoSaysWhatItWas() {
        XCTAssertEqual(UndoWords.named("Marked done", "Order wood."), "Marked done: Order wood")
        XCTAssertEqual(UndoWords.named("Kept: Order wood", "Order wood"), "Kept: Order wood")
        XCTAssertEqual(UndoWords.named("Dropped a worry", "The vendor may not have enough people for the whole summer"), "Dropped a worry: The vendor may not have enough people\u{2026}")
        XCTAssertEqual(UndoWords.named("Not in a team", ""), "Not in a team")
    }

    func testNewStatusWordsOnlyWhenTheOldOnesAreAboutThatDate() {
        let c = Calendar.current
        func day(_ m: Int, _ d: Int) -> Date { c.date(from: DateComponents(year: 2027, month: m, day: d))! }
        XCTAssertEqual(StatusWords.offer(note: "Cutover on Jan 9 is at risk.", title: "Database move", from: day(1, 9), to: day(1, 16)), "Database move moved from Jan 9 to Jan 16.")
        XCTAssertEqual(StatusWords.offer(note: "The cutover may slip.", title: "Cutover", from: nil, to: day(1, 16)), "Cutover is now set for Jan 16.")
        XCTAssertNil(StatusWords.offer(note: "Training has no owner.", title: "Cutover", from: day(1, 9), to: day(1, 16)))
        XCTAssertNil(StatusWords.offer(note: "Cutover is now Jan 16.", title: "Cutover", from: day(1, 9), to: day(1, 16)), "it says so already")
        XCTAssertNil(StatusWords.offer(note: "", title: "Cutover", from: day(1, 9), to: day(1, 16)))
    }

    func testAMatchInWhatWasSaidGoesWithTheMeeting() {
        let store = MeetingStore(directory: dir)
        var m = Meeting(title: "Garden sync", startedAt: Date())
        m.laps = [Lap(id: UUID(), number: 1, startedAt: Date(), endedAt: Date().addingTimeInterval(60), transcript: "We start with the shed. The gravel arrives on Tuesday. Then lunch.")]
        store.save(m)
        XCTAssertEqual(store.find("gravel").first { $0.kind == .meeting }?.said, "The gravel arrives on Tuesday.")
    }
}

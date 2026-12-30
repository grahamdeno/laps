import XCTest
@testable import RecapLaps

/// Telling Jonas about something from outside a meeting, and what one yes does (0.62). All made up.
@MainActor
final class SendToJonasTests: XCTestCase {
    private func store() -> (MeetingStore, ActionItem) {
        let s = MeetingStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        var m = Meeting.new(startedAt: Date().addingTimeInterval(-86_400))
        m.title = "Orion sync"; m.endedAt = m.startedAt.addingTimeInterval(900); m.summary = "- The report is asked for"
        let a = ActionItem(id: UUID(), text: "Send the vendor report", done: false, owner: "Ravi Shah", due: "Friday", mine: false)
        m.actions = [a]
        s.save(m)
        s.saveProject(ProjectStatus(name: "Orion", updatedAt: Date()))
        return (s, a)
    }

    func testAnEmailInHisWordsIsKeptWithItsAction() throws {
        let (s, a) = store()
        let r = ChatProposal.read("I'll keep it.\nCHANGE {\"do\": \"log\", \"value\": \"Ravi needs until Tuesday. ravi@example.com\", \"how\": \"email\", \"owner\": \"Ravi Shah\", \"id\": \"\(a.id.uuidString)\"}", in: s.chatRecords())
        let c = try XCTUnwrap(r.changes.first)
        XCTAssertEqual(c.known, .log)
        XCTAssertFalse(c.item.contains("@"))
        XCTAssertEqual(c.from, "Email from Ravi, kept with \u{201C}Send the vendor report\u{201D}")
        var kept: ChatChange?
        ChatChanges.apply(c, store: s) { kept = $0 }
        XCTAssertEqual(kept?.state, "done")
        let list = s.whatHappened(a.id)
        XCTAssertEqual(list.map(\.title), ["Email from Ravi", "It came up in Orion sync"])
        XCTAssertTrue(list[0].under.hasSuffix("You told me"))
        // Nothing for the AI to read, and nothing waiting.
        let m = try XCTUnwrap(list[0].meeting.flatMap { s.meeting($0) })
        XCTAssertNotNil(m.summary); XCTAssertEqual(m.given?.isWaiting, false)
        UndoCenter.shared.undoLatest()
        XCTAssertEqual(s.whatHappened(a.id).count, 1)
    }

    func testSomeoneOwesHimSomethingAndARiskAndADate() {
        let (s, _) = store()
        let r = ChatProposal.read("""
            Three things.
            CHANGE {"do": "add_action", "value": "Send the test plan", "owner": "Kim Park", "due": "Friday", "project": "Orion"}
            CHANGE {"do": "add_risk", "project": "Orion", "value": "The rehearsal may slip"}
            CHANGE {"do": "add_date", "project": "Orion", "value": "Rehearsal", "due": "Jan 26"}
            """, in: s.chatRecords())
        XCTAssertEqual(r.changes.map(\.kind), ["add_action", "add_risk", "add_date"])
        XCTAssertEqual(r.changes[0].detail, "Kim Park has it, due Friday")
        XCTAssertTrue(SpokenYes.readBack(r.changes).hasPrefix("3 changes. Add this action: Send the test plan"))
        var done = 0
        for c in r.changes { ChatChanges.apply(c, store: s) { if $0.state == "done" { done += 1 } } }
        XCTAssertEqual(done, 3)
        let kim = s.keptMeetings.flatMap { $0.actions ?? [] }.first { $0.text == "Send the test plan" }
        XCTAssertEqual(kim?.owner, "Kim Park"); XCTAssertEqual(kim?.mine, false); XCTAssertEqual(kim?.project, "Orion")
        XCTAssertEqual(s.project(named: "Orion")?.open(.risk).count, 1)
        XCTAssertEqual(s.project(named: "Orion")?.open(.milestone).count, 1)
    }

    func testWhatItGoesWithNeedsMoreThanOneSharedWord() {
        let report = UUID(), room = UUID()
        let list = [(id: report, text: "Send the vendor report", owner: Optional("Ravi Shah")), (id: room, text: "Book the big room", owner: Optional("Kim Park"))]
        XCTAssertEqual(GoesWith.best("We need until Tuesday for the report", from: "Ravi Shah", among: list), [report])
        XCTAssertEqual(GoesWith.best("The report is long", from: nil, among: list), [])
        XCTAssertEqual(GoesWith.best("The vendor report is late", from: nil, among: list), [report])
    }

    func testAnOlderRecordStillLoads() throws {
        let g = try JSONDecoder().decode(Given.self, from: Data(#"{"kind":"email","from":"Ravi Shah"}"#.utf8))
        XCTAssertNil(g.about); XCTAssertNil(g.told)
    }

    func testOnlyWhatWasReadBackTakesASpokenYes() {
        var t = Discussion.Turn(id: UUID(), askedAt: Date(), question: "q")
        t.changes = [ChatChange(kind: "done", item: "Paint the door")]
        XCTAssertTrue(SpokenYes.several(t, now: { $0 }).isEmpty)
        t.changes = (0..<3).map { ChatChange(kind: "done", item: "Door \($0)") }
        XCTAssertEqual(SpokenYes.several(t, now: { $0 }).count, 3)
        t.changes = (0..<6).map { ChatChange(kind: "done", item: "Door \($0)") }
        XCTAssertTrue(SpokenYes.several(t, now: { $0 }).isEmpty)
    }
}

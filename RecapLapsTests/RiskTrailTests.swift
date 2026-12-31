import XCTest
@testable import RecapLaps

/// 0.40: a risk from heard to over. Made-up people and work.
final class RiskTrailTests: XCTestCase {
    private let day = Date(timeIntervalSince1970: 1_798_000_000)
    private func risk(owner: String? = nil, links: [RiskLink] = []) -> ProjectStatus.Item {
        var r = ProjectStatus.Item(id: UUID(), kind: .risk, text: "The copy test keeps failing", heardCount: 1, confirmed: true, closed: false,
                                   sources: [.init(meetingID: UUID(), meetingTitle: "Orion sync", date: day, heard: nil)], updatedAt: day)
        r.roamOwner = owner; r.roam = owner == nil ? nil : "owned"
        if !links.isEmpty { r.link(links) }
        return r
    }
    private func trail(_ r: ProjectStatus.Item, acts: [UUID: RiskTrail.Act] = [:], book: JiraBook = JiraBook(), started: [Started] = []) -> RiskTrail {
        RiskTrail.make(r, acts: acts, meetings: [:], decisions: [:], book: book, started: started, now: day)
    }

    func testNobodyHasItNeedsAStep() {
        let t = trail(risk())
        XCTAssertEqual(t.reached, 1); XCTAssertFalse(t.moving); XCTAssertEqual(t.next, "No owner heard yet")
        XCTAssertEqual(trail(risk(owner: "Ravi Shah")).next, "Ravi Shah has it, with no next step")
    }

    func testAnOpenActionMovesItAndAFinishedOneAsks() {
        let a = UUID(), r = risk(owner: "Ravi Shah", links: [RiskLink(.action, a.uuidString, at: day)])
        let open = trail(r, acts: [a: .init(text: "Replace the test", owner: "Ravi", due: nil, done: false)])
        XCTAssertTrue(open.moving); XCTAssertFalse(open.askOver); XCTAssertEqual(open.steps.last?.state, .ahead)
        let done = trail(r, acts: [a: .init(text: "Replace the test", owner: "Ravi", due: nil, done: true)])
        XCTAssertFalse(done.moving); XCTAssertTrue(done.askOver); XCTAssertEqual(done.reached, 5); XCTAssertEqual(done.steps.last?.title, "Is it over?")
    }

    func testARiskWithANameIsntNobodys() {
        var r = risk(owner: "Ravi Shah"); r.roam = nil; r.likelihood = 3; r.impact = 3
        XCTAssertEqual(r.column, .owned)
        var p = ProjectStatus(name: "Orion", updatedAt: day); p.items = [r]
        XCTAssertFalse(StatusSignals.reasons(p, jira: [], now: day).contains { $0.contains("nobody has") })
        p.items[0].roamOwner = nil
        XCTAssertTrue(StatusSignals.reasons(p, jira: [], now: day).contains { $0.contains("nobody has") })
        r.roamOwner = "Voice"; r.roam = "owned"
        XCTAssertEqual(r.column, .notRoamed, "a voice nobody named isn't someone"); XCTAssertNil(r.holder)
        XCTAssertFalse(ProjectStatus.Item.isVoice("Voice of the Customer team"))
        r.roam = "accepted"
        XCTAssertEqual(r.column, .accepted)
    }

    func testATicketIsFollowedInTheExport() {
        var i = JiraItem(key: "ORION-88", summary: "Replace the copy test", type: "Story", status: "In Progress"), b = JiraBook()
        b.items = [i]
        let r = risk(links: [RiskLink(.ticket, "ORION-88", at: day)])
        XCTAssertEqual(trail(r, book: b).reached, 4); XCTAssertEqual(trail(r, book: b).next, "ORION-88, in progress")
        i.status = "Done"; b.items = [i]
        XCTAssertTrue(trail(r, book: b).askOver)
    }

    func testAWrittenTicketWaits() {
        let r = risk(owner: "Ravi")
        var s = Started(kind: .ticket, title: "Replace the copy test", why: ""); s.riskID = r.id
        let t = trail(r, started: [s])
        XCTAssertEqual(t.next, "Ticket written, not in Jira yet"); XCTAssertEqual(t.reached, 3); XCTAssertEqual(t.steps.first { $0.started != nil }?.state, .now)
    }

    func testOneTakenOffStaysOff() {
        let l = RiskLink(.action, UUID().uuidString, at: day)
        var r = risk(links: [l])
        r.unlink(l.id); r.link([l])
        XCTAssertTrue(r.story.isEmpty, "the AI finds it again")
        var mine = l; mine.byUser = true; r.link([mine])
        XCTAssertEqual(r.story.count, 1, "the user adds it back")
        var no = l; no.wrong = true
        XCTAssertEqual(ProjectStatus.Item.mergedLinks([l], [no])?.first?.wrong, true)
    }

    func testTheReplyIsRead() throws {
        let r = try XCTUnwrap(RiskStepPrompt.read(#"{"links": ["A2", "ORION-12"], "next": {"kind": "message", "title": "Ask Ravi", "body": "Can you take it?"}}"#))
        XCTAssertEqual(r.links ?? [], ["A2", "ORION-12"]); XCTAssertEqual(r.next?.kind, "message")
        XCTAssertNil(try XCTUnwrap(RiskStepPrompt.read(#"{"links": []}"#)).next)
        XCTAssertEqual(StartPrompt.ties(#"{"items": [], "links": [{"risk": "K1", "to": "A2"}]}"#).first?.to, "A2")
        XCTAssertTrue(StartPrompt.ties("Sorry").isEmpty)
    }
}

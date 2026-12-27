import XCTest
@testable import RecapLaps

@MainActor
final class AskAnywhereTests: XCTestCase {
    private func store() -> MeetingStore {
        let s = MeetingStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true))
        s.saveProject(ProjectStatus(name: "ORION", aliases: ["Orion cutover"], updatedAt: Date()))
        return s
    }

    func testAPageSaysWhatItIsAbout() {
        let s = store()
        XCTAssertEqual(AskAbout.page(.project("Orion cutover"), s), AskAbout(scope: .project("ORION"), title: "ORION"))
        var m = Meeting.new(startedAt: Date())
        m.title = "Standup"
        s.save(m)
        XCTAssertEqual(AskAbout.page(.meeting(m.id), s), AskAbout(scope: .meeting(m.id), title: "Standup"))
        let p = AskAbout.page(.person("Dana Reyes"), s)
        XCTAssertEqual(p?.title, "Dana Reyes")
        XCTAssertFalse(p?.viewing?.contains("Reyes") ?? true)
        XCTAssertEqual(AskAbout.page(.inbox, s)?.isEverything, true)
        // A page that is a conversation has no button.
        XCTAssertNil(AskAbout.page(.newDiscussion("", "all"), s))
        XCTAssertNil(AskAbout.page(.find, s))
    }

    func testItIsPickedUpWhereItWasLeft() {
        let s = store(), ask = AskAnywhere()
        ask.arrived(AskAbout.page(.project("ORION"), s))
        ask.start(s)
        XCTAssertTrue(ask.open)
        XCTAssertEqual(ask.talk?.discussion.scopeValue, .project("ORION"))
        // Nothing asked: nothing to come back to.
        ask.putDown(s)
        XCTAssertNil(ask.talk)

        ask.start(s)
        var d = ask.talk!.discussion
        d.turns = [Discussion.Turn(id: UUID(), askedAt: Date(), question: "Why?", answer: "Because.")]
        d.updatedAt = Date()
        s.saveDiscussion(d)
        ask.putDown(s)
        XCTAssertFalse(ask.open)
        XCTAssertEqual(ask.answers(s), 1)
        // On another page it's still the same one.
        ask.arrived(AskAbout())
        ask.start(s)
        XCTAssertEqual(ask.talk?.discussion.id, d.id)
        // Everything: a new one; the first keeps its subject.
        ask.everything(s)
        XCTAssertNotEqual(ask.talk?.discussion.id, d.id)
        XCTAssertEqual(ask.talk?.discussion.scopeValue, .all)
        ask.end()
        XCTAssertNil(ask.talk)
        // Back on the project, its one conversation goes on.
        ask.start(s, about: AskAbout.page(.project("ORION"), s))
        XCTAssertEqual(ask.talk?.discussion.id, d.id)
        XCTAssertEqual(ask.talk?.thread, "ORION")
        // A milestone gets one of its own.
        ask.start(s, about: .milestone("Cutover", on: "ORION"))
        XCTAssertNotEqual(ask.talk?.discussion.id, d.id)
    }

    func testHoldingListensOnce() {
        let s = store(), ask = AskAnywhere()
        ask.start(s, listen: true)
        XCTAssertTrue(ask.tookListening())
        XCTAssertFalse(ask.tookListening())
    }

    func testNamingSomeoneMeansOwned() {
        let s = store()
        let r = ProjectStatus.Item(id: UUID(), kind: .risk, text: "One admin", heardCount: 1, confirmed: true, closed: false, sources: [], updatedAt: Date())
        s.editProject("ORION", label: "x") { $0.items = [r] }
        func column() -> RiskBoard.Column? { s.project(named: "ORION")?.items.first.map { RiskBoard.Column(stored: $0.roam) } }
        s.setRiskOwner(r.id, "Dana Reyes", in: "ORION")
        XCTAssertEqual(column(), .owned)
        s.moveRisk(r.id, to: .mitigated, in: "ORION")
        s.setRiskOwner(r.id, nil, in: "ORION")
        XCTAssertEqual(column(), .mitigated)
    }
}

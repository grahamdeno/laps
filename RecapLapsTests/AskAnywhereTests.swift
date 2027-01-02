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
        XCTAssertEqual(AskAbout.page(.project("Orion cutover"), s), AskAbout(scope: .project("ORION"), title: "ORION", top: PageTop(kind: .project, name: "ORION")))
        var m = Meeting.new(startedAt: Date())
        m.title = "Standup"
        s.save(m)
        XCTAssertEqual(AskAbout.page(.meeting(m.id), s), AskAbout(scope: .meeting(m.id), title: "Standup", top: PageTop(kind: .meeting, name: "Standup")))
        let p = AskAbout.page(.person("Dana Reyes"), s)
        XCTAssertEqual(p?.title, "Dana Reyes")
        XCTAssertFalse(p?.viewing?.contains("Reyes") ?? true)
        XCTAssertEqual(AskAbout.page(.inbox, s)?.isEverything, true)
        // A page that is a conversation has no button.
        XCTAssertNil(AskAbout.page(.newDiscussion("", "all"), s))
        XCTAssertNil(AskAbout.page(.find, s))
    }

    func testTheOneConversationOpensAboutThePage() {
        let s = store(), ask = AskAnywhere()
        ask.arrived(AskAbout.page(.project("ORION"), s))
        ask.start(s)
        XCTAssertTrue(ask.open)
        XCTAssertEqual(ask.talk?.about.scope, .project("ORION"))
        let one = ask.talk!.discussion.id
        // Another page beside it: the conversation goes along.
        ask.arrived(AskAbout())
        XCTAssertEqual(ask.talk?.discussion.id, one)
        XCTAssertEqual(ask.talk?.about, AskAbout())
        ask.putDown(s)
        XCTAssertFalse(ask.open)
        XCTAssertNil(ask.talk)

        // It opens again where it was left, about a milestone, a project or everything.
        ask.start(s)
        var d = ask.talk!.discussion
        XCTAssertEqual(d.id, one)
        d.turns = [Discussion.Turn(id: UUID(), askedAt: Date(), question: "Why?", answer: "Because.")]
        d.updatedAt = Date()
        s.saveDiscussion(d)
        ask.putDown(s)
        ask.start(s, about: .milestone("Cutover", on: "ORION"))
        XCTAssertEqual(ask.talk?.discussion.id, one)
        XCTAssertEqual(ask.talk?.discussion.turns.count, 1)
        ask.everything(s)
        XCTAssertEqual(ask.talk?.discussion.id, one)
        XCTAssertEqual(ask.talk?.about.isEverything, true)
    }

    /// Talking is a call with Jonas; the box stays as it was.
    func testTalkingIsACall() {
        let s = store(), ask = AskAnywhere()
        ask.start(s, listen: true)
        XCTAssertFalse(ask.open)
        XCTAssertNil(ask.talk)
        JonasCall.shared.end()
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

import XCTest
@testable import RecapLaps

/// 0.44: work for a whole team. Every name, team and project is made up.
@MainActor
final class WholeTeamTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_798_000_000)
    private let ops = FunctionalArea(name: "Operations", lead: "Dana Reyes", members: ["Kim Park", "Ravi Shah"])
    private let data = FunctionalArea(name: "Data", lead: "Marcus Lee", members: [])

    private func store() -> MeetingStore {
        let s = MeetingStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        s.saveOrg(OrgDraft(areas: [ops, data]))
        for n in ["ORION", "LYRA"] { s.saveProject(ProjectStatus(name: n, updatedAt: t0)) }
        return s
    }

    private func planning(_ days: Double = 0) -> Meeting {
        var m = Meeting.new(startedAt: t0.addingTimeInterval(days * 86_400))
        m.title = "Sprint planning"
        m.endedAt = m.startedAt.addingTimeInterval(1800)
        m.summary = "S"
        m.attendees = ["Dana Reyes", "Kim Park", "Ravi Shah", "Marcus Lee"]
        m.record = MeetingRecord(decisions: [], openQuestions: [], risks: [], projects: ["ORION", "LYRA"])
        m.actions = [ActionItem(id: UUID(), text: "Send the sprint goal", done: false), ActionItem(id: UUID(), text: "Finish the ORION test plan", done: false, area: "Operations")]
        return m
    }

    func testAskedOnceAndSortedWithOneUndo() {
        let s = store(), m = planning()
        s.save(m)
        XCTAssertEqual(s.teamQuestion(m)?.name, "Operations", "most of the people are in it")
        XCTAssertEqual(m.actions?[0].projects(in: m), ["ORION", "LYRA"], "before: on every project")
        s.setWholeTeam(m.id, "Operations")
        let now = s.meeting(m.id)!
        XCTAssertEqual(now.actions?.map { $0.projects(in: now) }, [["Operations"], ["ORION"]])
        XCTAssertNil(s.teamQuestion(now))
        XCTAssertEqual(MeetingLibrary.projects(of: now), ["Operations", "ORION", "LYRA"])
        XCTAssertTrue(s.teamPages.contains { $0.name == "Operations" })
        XCTAssertFalse(s.products.contains { $0.name == "Operations" })
        let w = s.teamWork(ops)
        XCTAssertEqual(w.own.map(\.item.text), ["Send the sprint goal"])
        XCTAssertEqual(w.projects.map(\.name), ["ORION"])
        UndoCenter.shared.undo(UndoCenter.shared.recent[0].id)
        XCTAssertNil(s.meeting(m.id)?.project)
        XCTAssertEqual(s.meeting(m.id)?.actions?.compactMap(\.project), [])
    }

    func testTheNextOneTakesTheTeamAndANoIsKept() {
        let s = store(), m = planning(), next = planning(21)
        s.save(m); s.save(next)
        s.setWholeTeam(m.id, "Operations")
        s.takeSeriesTeam(next.id)
        XCTAssertEqual(s.meeting(next.id)?.project, "Operations")
        let other = store(), a = planning()
        other.save(a)
        other.notWholeTeam(a)
        XCTAssertNil(other.teamQuestion(a))
        XCTAssertNil(other.team(for: planning(21)))
    }

    func testTheSummarySaysWhereEachActionGoes() {
        let a = BriefParser.parseAction("Dana R. | check who is out | Friday | quick | Operations | team")
        XCTAssertEqual(a.project, "team")
        let pages = [ProjectStatus(name: "ORION", updatedAt: t0)]
        XCTAssertEqual(WholeTeam.place(a.text, said: a.project, projects: pages, team: "Operations"), "Operations")
        XCTAssertEqual(WholeTeam.place("x", said: "ORION", projects: pages, team: "Operations"), "ORION")
        XCTAssertEqual(WholeTeam.place("Move the ORION date", said: nil, projects: pages, team: "Operations"), "ORION")
        XCTAssertNil(BriefParser.parseAction("Dana R. | check | Friday | quick | Operations").project)
    }

    func testARiskGoesToTheTeamAndRenamingKeepsIt() {
        let s = store()
        var p = s.project(named: "ORION")!
        let id = UUID()
        p.items = [.init(id: id, kind: .risk, text: "Two people out", heardCount: 1, confirmed: true, closed: false, sources: [], updatedAt: t0)]
        s.saveProject(p)
        s.moveRisks([id], from: "ORION", to: "Operations")
        XCTAssertEqual(s.project(named: "Operations")?.items.map(\.id), [id])
        s.changeArea(ops.id, label: "Renamed") { $0.name = "Platform" }
        XCTAssertEqual(s.teamPages.map(\.name), ["Platform"])
        XCTAssertEqual(s.project(named: "Platform")?.items.map(\.id), [id])
        let r = ChatProposal.read("CHANGE {\"do\": \"risk_move\", \"id\": \"\(id.uuidString)\", \"value\": \"Data\"}", in: s.chatRecords())
        var end = ""
        for c in r.changes { ChatChanges.apply(c, store: s) { end = $0.state } }
        XCTAssertEqual(end, "done")
        XCTAssertEqual(s.project(named: "Data")?.items.map(\.id), [id])
    }
}

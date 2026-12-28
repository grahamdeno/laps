import XCTest
@testable import RecapLaps

/// The user's order of their projects (0.35). Everything here is made up.
@MainActor
final class ProjectOrderTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_766_900_000)
    private func page(_ name: String, _ level: ProjectStatus.Level = .onTrack, last: Double? = nil) -> ProjectStatus {
        var p = ProjectStatus(name: name, level: level, updatedAt: now)
        p.lastMeetingDate = last.map { now.addingTimeInterval(-$0 * 86_400) }
        return p
    }
    private func risk(_ t: String, _ who: String? = nil, _ l: Int? = nil, _ i: Int? = nil) -> ProjectStatus.Item {
        .init(id: UUID(), kind: .risk, text: t, heardCount: 1, confirmed: true, closed: false, sources: [], updatedAt: now, roamOwner: who, likelihood: l, impact: i)
    }
    private func store() -> MeetingStore {
        let s = MeetingStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true))
        for p in [page("Lyra"), page("Orion", .atRisk), page("Vega")] { s.saveProject(p) }
        return s
    }

    func testWithNoOrderWorstComesFirstAsBefore() {
        let s = store()
        XCTAssertEqual(s.productsInOrder.map(\.name), ["Orion", "Lyra", "Vega"])
        XCTAssertNil(s.place(of: "Orion"))
        XCTAssertEqual(s.projectOrderText, "")
        XCTAssertNil(s.mismatch(now))
    }

    func testTheOrderWinsAndANewProjectWaitsAtTheBottom() {
        let s = store()
        s.orderProjects(["Vega", "Orion", "Lyra"])
        s.saveProject(page("Atlas", .offTrack))
        XCTAssertEqual(s.productsInOrder.map(\.name), ["Vega", "Orion", "Lyra", "Atlas"])
        XCTAssertEqual(s.place(of: "Orion"), 2)
        XCTAssertNil(s.place(of: "Atlas"))
        s.placeProject("Atlas", at: 1)
        XCTAssertEqual(s.productsInOrder.map(\.name), ["Atlas", "Vega", "Orion", "Lyra"])
        UndoCenter.shared.undo(UndoCenter.shared.recent[0].id)
        XCTAssertEqual(s.placedProjects.map(\.name), ["Vega", "Orion", "Lyra"])
    }

    func testARenamedProjectKeepsItsPlace() {
        let s = store()
        s.orderProjects(["Vega", "Orion", "Lyra"])
        s.renameProject("Vega", to: "Altair")
        XCTAssertEqual(s.place(of: "Altair"), 1)
    }

    func testItsSavedAndReadBack() throws {
        let s = store()
        s.orderProjects(["Lyra", "Vega", "Orion"])
        let again = MeetingStore(directory: s.directory)
        again.load()
        XCTAssertEqual(again.productsInOrder.map(\.name), ["Lyra", "Vega", "Orion"])
        let old = try JSONDecoder().decode(RankFile.self, from: Data(#"{"list":[]}"#.utf8))
        XCTAssertEqual(old.projects, [])
        XCTAssertEqual(old.heard, [])
    }

    func testTwoDevicesAndAnOlderVersion() {
        var a = RankFile(), b = RankFile()
        a.projects = ["X", "Y"]; a.projectsAt = now; a.updatedAt = now
        // An older version saved the file without the order, later.
        b.updatedAt = now.addingTimeInterval(60)
        XCTAssertEqual(RankFile.merge(mine: a, theirs: b, base: a).projects, ["X", "Y"])
        XCTAssertEqual(RankFile.merge(mine: b, theirs: a, base: nil).projects, ["X", "Y"])
        b.projects = ["Y", "X"]; b.projectsAt = now.addingTimeInterval(60)
        XCTAssertEqual(RankFile.merge(mine: a, theirs: b, base: nil).projects, ["Y", "X"])
        XCTAssertEqual(RankFile.merge(mine: b, theirs: a, base: nil).projects, ["Y", "X"])
    }

    func testPlaceCountsButLateWorkStillWins() {
        func input(_ place: Int, _ due: Date?) -> RankInput { RankInput(id: UUID(), text: "x", due: due, size: .half, meetingDate: now, place: place, placeOf: 5, project: "P\(place)") }
        let late = input(5, now.addingTimeInterval(-3 * 86_400)), first = input(1, nil), last = input(5, nil)
        XCTAssertGreaterThan(ActionRank.payoffScore(late, now: now), ActionRank.payoffScore(first, now: now))
        XCTAssertGreaterThan(ActionRank.payoffScore(first, now: now), ActionRank.payoffScore(last, now: now))
        XCTAssertEqual(ActionRank.reason(first, now: now), "P1 is your #1")
        XCTAssertFalse(ActionRank.reason(last, now: now).contains("#"))
        XCTAssertEqual(ProjectOrder.bonus(place: 1, of: 1), 0)
    }

    func testMismatchOnlyForTheTopTwo() {
        var orion = page("Orion", last: 2), lyra = page("Lyra", last: 2), vega = page("Vega", last: 2)
        lyra.items = [risk("Room", "Priya Shah"), risk("Slides", "Dana Reyes")]
        orion.items = [risk("One database admin"), risk("Small thing", "Ravi Shah")]
        let m = ProjectOrder.mismatch([orion, vega, lyra], now: now)
        XCTAssertEqual(m?.title, "Nobody has its biggest risk")
        XCTAssertEqual(m?.detail, "One database admin. Lyra, your #3, has 2 people on its risks.")
        XCTAssertNil(ProjectOrder.mismatch([orion, vega, lyra], settled: { $0 == m?.id }, now: now))
        XCTAssertNil(ProjectOrder.mismatch([lyra, vega, orion], now: now))
        // The biggest one is in hand.
        orion.items = [risk("Big", "Ravi Shah", 3, 3), risk("Small", nil, 1, 1)]
        XCTAssertNil(ProjectOrder.mismatch([orion, vega, lyra], now: now))
        orion.lastMeetingDate = now.addingTimeInterval(-22 * 86_400); vega.items = []
        XCTAssertEqual(ProjectOrder.mismatch([orion, vega, lyra], now: now)?.title, "No meeting about it for 3 weeks")
    }

    func testWhatAMeetingSaid() {
        let r = ProjectOrder.takeHeard("SUMMARY\n- Fine\nOrder: 40 laptops\nORDER: Lyra | 2 | \u{201C}Lyra comes before Vega now\u{201D}")
        XCTAssertEqual(r.reply, "SUMMARY\n- Fine\nOrder: 40 laptops")
        XCTAssertEqual(r.found.first?.place, 2)
        let s = store()
        s.orderProjects(["Orion", "Vega", "Lyra"])
        let m = Meeting(title: "Sync", startedAt: Date())
        s.save(m)
        s.recordOrderHeard(r.found, meeting: m)
        XCTAssertEqual(s.orderHeard?.project, "Lyra")
        // Nothing moves until the user says so.
        XCTAssertEqual(s.place(of: "Lyra"), 3)
        s.answerOrderHeard(s.orderHeard!, move: true)
        XCTAssertEqual(s.placedProjects.map(\.name), ["Orion", "Lyra", "Vega"])
        XCTAssertNil(s.orderHeard)
        s.recordOrderHeard([("Vega", 1, "Vega first")], meeting: m)
        s.answerOrderHeard(s.orderHeard!, move: false)
        XCTAssertEqual(s.placedProjects.map(\.name), ["Orion", "Lyra", "Vega"])
        XCTAssertNil(s.orderHeard)
    }

    func testPuttingAProjectFirstByTalking() {
        let s = store()
        let r = ChatProposal.read("Vega goes first.\nCHANGE {\"do\": \"project_order\", \"project\": \"Vega\", \"value\": \"1\"}", in: s.chatRecords())
        XCTAssertEqual(r.changes.first?.detail, "No order yet → #1")
        XCTAssertTrue(s.ranking.projects.isEmpty)
        var kept: ChatChange?
        ChatChanges.apply(r.changes[0], store: s) { kept = $0 }
        XCTAssertEqual(kept?.state, "done")
        XCTAssertEqual(s.productsInOrder.first?.name, "Vega")
    }

    func testTheHeadlineFollowsTheOrder() {
        let a = page("Orion", .offTrack), b = page("Vega", .atRisk)
        XCTAssertEqual(TodayTalk.headline([a, b], now: now), "Orion is off track.")
        XCTAssertEqual(TodayTalk.headline([a, b], now: now, place: { $0.name == "Vega" ? 1 : 2 }), "Vega is at risk.")
    }
}

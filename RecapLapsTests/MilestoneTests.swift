import XCTest
@testable import RecapLaps

final class MilestoneTests: XCTestCase {
    private var calendar: Calendar { .current }
    private func day(_ n: Int, from now: Date = Date()) -> Date { calendar.date(byAdding: .day, value: n, to: calendar.startOfDay(for: now)) ?? now }
    private func item(_ t: String, _ kind: ProjectStatus.Kind = .milestone, closed: Bool = false, at: Date = Date()) -> ProjectStatus.Item {
        .init(id: UUID(), kind: kind, text: t, heardCount: 1, confirmed: true, closed: closed, sources: [], updatedAt: at)
    }
    private func due(_ t: String) -> Date? { MilestoneOrder.rows([item(t)]).first?.due }

    func testADateIsWrittenIntoTheWordsAndReadBack() {
        let d = day(20)
        for t in ["Cutover", "Cutover Jan 9", "Cutover; Jan 9", "Cutover; no date", "Cutover on January 9th", "Set up servers; test them all by hand first"] {
            let new = MilestoneEdit.dated(t, d)
            XCTAssertEqual(due(new).map(calendar.startOfDay), d, "\(t) became \(new)")
        }
        XCTAssertEqual(ProjectLine.title(MilestoneEdit.dated("Cutover on January 9th", d)), "Cutover")
        XCTAssertTrue(MilestoneEdit.dated("Set up servers; test them all by hand first", d).hasPrefix("Set up servers; test them all by hand first; "))
        XCTAssertNil(due(MilestoneEdit.dated("Cutover; Jan 9", nil)))
        XCTAssertEqual(ProjectLine.title(MilestoneEdit.dated("Cutover Jan 9", nil)), "Cutover")
    }

    func testDoneAndDroppedStayThatWay() {
        var p = ProjectStatus(name: "ORION", updatedAt: Date())
        let a = item("Boards ready Dec 22"), b = item("Reports automated by the vendor")
        p.items = [a, b]
        p = MilestoneEdit.finish(a.id, true, in: p)
        p = MilestoneEdit.drop(b.id, from: p)
        XCTAssertTrue(p.open(.milestone).isEmpty)
        XCTAssertEqual(p.movedAway.first?.became, MilestoneEdit.dropped)
        let again = StatusBook.apply(.init(level: .atRisk, note: "", changes: [
            .init(action: .add, ref: nil, kind: .milestone, text: "Boards ready Dec 29", heard: nil),
            .init(action: .add, ref: nil, kind: .milestone, text: "Reports automated by the vendor", heard: nil),
            .init(action: .add, ref: nil, kind: .milestone, text: "Training booked", heard: nil)], gaps: []), to: p, meetingID: UUID(), meetingTitle: "Standup", date: Date().addingTimeInterval(60))
        XCTAssertEqual(again.open(.milestone).map(\.text), ["Training booked"])
        // It isn't called a risk that wasn't one.
        XCTAssertTrue(StatusBook.notRiskExamples([p]).isEmpty)
        XCTAssertEqual(MilestoneEdit.finish(a.id, false, in: p).open(.milestone).map(\.id), [a.id])
    }

    func testWhatNeedsYou() {
        var p = ProjectStatus(name: "ORION", level: .atRisk, updatedAt: Date())
        p.levelChangedAt = day(-2)
        let late = item(MilestoneEdit.dated("Boards ready", day(-4))), next = item(MilestoneEdit.dated("Cutover", day(9))), loose = item("Search tuned"), jira = item("Training booked")
        p.items = [late, next, loose, jira]
        let n = ProjectNeeds.build(p, signals: ["Overdue"], hasDate: { $0.id == jira.id })
        XCTAssertEqual(n.late.map(\.id), [late.id])
        XCTAssertEqual(n.undated.map(\.id), [loose.id])
        XCTAssertNil(n.backOnTrack)
        p = MilestoneEdit.finish(late.id, true, in: p)
        XCTAssertEqual(ProjectNeeds.build(p, signals: []).backOnTrack?.id, late.id)
        // Something else is still wrong, or it's on track already.
        XCTAssertNil(ProjectNeeds.build(p, signals: ["1 Jira item is late and not started"]).backOnTrack)
        p.level = .onTrack
        XCTAssertNil(ProjectNeeds.build(p, signals: []).backOnTrack)
    }

    func testTheStoryIsTheDaysThatTurned() {
        var p = ProjectStatus(name: "ORION", updatedAt: Date())
        func heard(_ n: Int) -> [ProjectStatus.Source] { [.init(meetingID: UUID(), meetingTitle: "Standup", date: day(n), heard: nil)] }
        var moved = item(MilestoneEdit.dated("Cutover", day(9)))
        moved.versions = [.init(text: MilestoneEdit.dated("Cutover", day(5)), owner: nil, at: day(-10), source: nil), .init(text: moved.text, owner: nil, at: day(-6), source: nil)]
        var a = item("Go live on a Tuesday", .decision), b = item("Move search out", .decision)
        a.sources = heard(-6); b.sources = heard(-3)
        p.items = [moved, a, b, item("Kickoff", closed: true, at: day(-1))]
        let t = TurningPoints.build(p, meetings: [])
        XCTAssertEqual(t.days.map(\.date), [day(-6), day(-3), day(-1)])
        XCTAssertTrue(t.isStory)
        // Two things on one day are one point, the moved date first.
        XCTAssertEqual(t.days[0].events.map(\.kind), [.moved, .decided])
        XCTAssertTrue(t.days[0].events[0].text.hasPrefix("Cutover moved from "))
        p.items = [a]
        XCTAssertFalse(TurningPoints.build(p, meetings: []).isStory)
        p.items = (1...30).map { n in var d = item("Decision \(n)", .decision); d.sources = heard(-n); return d }
        let many = TurningPoints.build(p, meetings: [])
        XCTAssertEqual(many.days.count, TurningPoints.most)
        XCTAssertEqual(many.days.first?.date, day(-30))
    }

    func testADragSuggestsADateBetweenItsNeighbours() {
        func step(_ id: String, _ d: Int) -> WorkStep { WorkStep(id: id, refs: [id], title: id, date: day(d), state: d < 0 ? .late : .ahead, area: "Operations", who: nil, itemID: nil, key: nil) }
        let steps = [step("a", 4), step("b", 10), step("c", -3)]
        let l = TrackLayout.make(steps, waits: [])
        XCTAssertEqual(l.column, ["c": 0, "a": 1, "b": 2])
        XCTAssertEqual(l.date(at: 2, steps: steps, moving: "c"), day(7))
        XCTAssertEqual(l.date(at: 5, steps: steps, moving: "c"), day(17))
        // Never in the past.
        XCTAssertGreaterThanOrEqual(l.date(at: 0, steps: steps, moving: "b"), day(0))
    }

    @MainActor func testUndatedMilestonesLeaveTheTracks() {
        let dated = WorkStep(id: "a", refs: [], title: "a", date: day(3), state: .ahead), loose = WorkStep(id: "b", refs: [], title: "b", date: nil, state: .ahead), tied = WorkStep(id: "c", refs: [], title: "c", date: nil, state: .ahead)
        var w = ProductWork(project: "ORION")
        w.areas = [.init(id: "", name: "x", steps: [dated, loose, tied])]
        w.waits = [Wait(from: "c", to: "a", confirmed: true, source: .user)]
        let s = RoadmapCard.split(w)
        XCTAssertEqual(s.tracks.steps.map(\.id), ["a", "c"])
        XCTAssertEqual(s.undated.map(\.id), ["b"])
    }

    func testTheAIIsToldWhatIsSettled() {
        var p = ProjectStatus(name: "ORION", updatedAt: Date())
        let a = item("Boards ready"), b = item("Reports automated"); var c = item("Cutover")
        c.roamOwner = "Dana Reyes"
        p.items = [a, b, c]
        p = MilestoneEdit.drop(b.id, from: MilestoneEdit.finish(a.id, true, in: p))
        var m = Meeting.new(startedAt: Date())
        m.summary = "- Fine"
        let text = BriefPrompt.statusUpdate(project: p, meeting: m)?.meetingSoFar ?? ""
        XCTAssertTrue(text.contains("already done; never add them again: Boards ready"))
        XCTAssertTrue(text.contains("off the plan; never add them again: Reports automated"))
        XCTAssertTrue(text.contains("Dana R. has it"))
        XCTAssertFalse(text.contains("aren't risks"))
    }
}

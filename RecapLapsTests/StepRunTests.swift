import XCTest
@testable import RecapLaps

/// 0.47: going through a project's work one after another. Made-up names.
@MainActor
final class StepRunTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_798_000_000)
    private func step(_ t: String, _ days: Double?, _ state: WorkStep.State = .ahead) -> WorkStep {
        let id = UUID()
        return WorkStep(id: WorkStep.ref(id), refs: [], title: t, date: days.map { now.addingTimeInterval($0 * 86_400) }, state: state, area: nil, who: nil, itemID: id, key: nil)
    }

    func testTheOrderAndTheRun() throws {
        let a = step("Old", -20, .late), b = step("Newest late", -2, .late), c = step("Soon", 3), d = step("No date", nil), e = step("Finished", -5, .done), f = step("Later", 30)
        var r = StepRun([a, f, d, e, c, b])
        XCTAssertEqual(r.list.map(\.title), ["Newest late", "Old", "Soon", "Later", "No date"])
        XCTAssertFalse(r.show(e.id), "a finished one opens by itself")
        XCTAssertTrue(r.show(b.id))
        XCTAssertEqual(r.place, "1 of 2 late")
        XCTAssertFalse(r.hasEarlier)
        r.leave(b.id, StepRun.done, undo: nil)
        r.next()
        XCTAssertEqual(r.entry?.title, "Old")
        XCTAssertEqual(r.list.count, 5, "nothing moves")
        r.next()
        XCTAssertEqual(r.place, "1 of 3 next")
        // Undo brings it back where it was.
        r.back(b.id)
        XCTAssertEqual(r.entry?.title, "Newest late")
        r.leave(b.id, StepRun.done, undo: nil)
        r.show(d.id)
        r.leave(d.id, "Moved to Vega", undo: nil)
        r.next()
        XCTAssertTrue(r.ended)
        XCTAssertEqual(r.finished.map(\.title), ["Newest late"])
        XCTAssertEqual(r.stillLate.map(\.title), ["Old"])
        r.restore(b.id)
        XCTAssertTrue(r.ended, "undone from the page: nothing opens")
        r.earlier()
        XCTAssertEqual(r.entry?.title, "No date", "one that left can still be reached")
    }

    func testWhoATitleNames() {
        XCTAssertEqual(StepRun.named(in: "Ravi updates the diagram", people: ["Ravi Shah", "Kim Park"]), "Ravi Shah")
        XCTAssertNil(StepRun.named(in: "Kim updates the diagram", people: ["Kim Lee", "Kim Park"]), "it could be either")
        XCTAssertNil(StepRun.named(in: "Update the diagram", people: ["Kim Lee"]))
    }

    func testLateOnesAreOneMark() {
        let cal = Calendar.current
        func item(_ t: String, _ days: Double) -> ProjectStatus.Item {
            .init(id: UUID(), kind: .milestone, text: t + "; " + now.addingTimeInterval(days * 86_400).formatted(.dateTime.month(.abbreviated).day()), heardCount: 1, confirmed: true, closed: false,
                  sources: [.init(meetingID: UUID(), meetingTitle: "Orion sync", date: now.addingTimeInterval(-30 * 86_400), heard: nil)], updatedAt: now)
        }
        var page = ProjectStatus(name: "Orion", updatedAt: now)
        page.items = [item("One", -9), item("Two", -12), item("Three", -12), item("Pilot opens", 20)]
        let line = PicLine.build(ProjectLine.build(page, meetings: [], jira: [], now: now), page: page, now: now, calendar: cal)
        XCTAssertEqual(line.points.map(\.kind), [.now, .late, .next])
        XCTAssertEqual(line.points[1].count, 3)
        XCTAssertEqual(line.points[1].itemID, page.items[0].id, "it opens the newest late one")
    }
}

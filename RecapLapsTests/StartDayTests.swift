import XCTest
@testable import RecapLaps

/// 0.75: the morning's order, a project's groups, and the same job heard twice. Made-up people and projects.
final class StartDayTests: XCTestCase {
    func testTheOrderHoldsAndNewThingsComeAfter() {
        XCTAssertEqual(DayOrder.sorted(["c", "new", "a", "b"], by: ["a", "b", "c"]) { $0 }, ["a", "b", "c", "new"])
        XCTAssertEqual(DayOrder.sorted(["c", "a"], by: []) { $0 }, ["c", "a"])
        XCTAssertEqual(DayOrder.moved(["a", "b", "c"], "c", by: -1), ["a", "c", "b"])
        XCTAssertEqual(DayOrder.moved(["a", "b"], "a", by: -1), ["a", "b"])
    }

    func testTheOrderIsForOneDay() throws {
        let d = try XCTUnwrap(UserDefaults(suiteName: "startday-\(UUID())"))
        DayOrder.set(["a", "b"], "2026-12-31", keep: d)
        XCTAssertEqual(DayOrder.ids("2026-12-31", keep: d), ["a", "b"])
        XCTAssertTrue(DayOrder.ids("2027-01-01", keep: d).isEmpty)
    }

    func testAShortOneIsOfferedOnlyWhenTheFirstDoesntFit() {
        let m: [Int?] = [60, nil, 40, 10]
        XCTAssertEqual(DayOrder.fits(m, minutesLeft: 25) { $0 }, 3)
        XCTAssertNil(DayOrder.fits(m, minutesLeft: 90) { $0 })
        XCTAssertNil(DayOrder.fits([20, 10], minutesLeft: 25) { $0 })
        XCTAssertNil(DayOrder.fits(m, minutesLeft: nil) { $0 })
    }

    private func facts() -> GroupFacts {
        var f = GroupFacts()
        f.add("M", "item:1", "Cutover, January 6, not confirmed. Ravi S. has it")
        f.add("A", "action:1", "Ravi S.: run the copy test")
        f.add("A", "action:2", "Kim P.: write the way back")
        f.groups["G1"] = ProjectGroup(name: "My own name", named: true)
        return f
    }

    func testGroupsHoldOnlyWhatTheyWereGivenOnce() throws {
        let r = #"{"lead":{"text":"Orion waits on a copy test.","from":["A1"]},"groups":[{"was":"G1","name":"Other name","line":{"text":"Planned for January 6, not confirmed.","from":["M1"]},"waits":["a1","A9"],"then":["M1"],"rest":[]},{"was":"","name":"A way back","line":{"text":"Done by January 20.","from":["A2"]},"waits":["A1","A2"],"then":[],"rest":[]},{"name":"Empty","waits":["A1"]}]}"#
        let m = try XCTUnwrap(GroupPrompt.read(r, facts: facts(), page: "orion"))
        XCTAssertEqual(m.groups.map(\.name), ["My own name", "A way back"])
        XCTAssertEqual(m.groups[0].waits, ["action:1"])
        XCTAssertEqual(m.groups[1].waits, ["action:2"], "One thing is in one group")
        XCTAssertEqual(m.groups[1].line, "", "A date that wasn't given isn't said")
        XCTAssertEqual(m.lead, "Orion waits on a copy test.")
        XCTAssertNil(GroupPrompt.read("no", facts: facts(), page: "orion"))
    }

    func testMovingRenamingAndADeletedMeeting() {
        let meeting = UUID()
        var m = ProjectMap(id: "orion", lead: "Said in a meeting", groups: [.init(name: "One", line: "Words", waits: ["a"], others: ["b"]), .init(name: "Two")], meetings: [meeting])
        m.move("a", to: m.groups[1].id)
        XCTAssertEqual(m.groups.map(\.refs), [["b"], ["a"]])
        m.rename(m.groups[0].id, " Mine ")
        XCTAssertEqual(m.groups[0].name, "Mine")
        XCTAssertEqual(m.groups[0].named, true)
        var w = WorkBook()
        w.maps = [m]
        w.forget(meeting)
        XCTAssertEqual(w.maps[0].lead + w.maps[0].groups[0].line, "")
        XCTAssertEqual(w.maps[0].groups.map(\.name), ["Mine", "Two"])
    }

    func testARunKeepsItsUpdateAndTheOrdersReasons() throws {
        var r = DayRun(), m = Matter(id: "m-1", title: "Send the list")
        m.place = "Priya is waiting"; m.at = Date(timeIntervalSince1970: 5)
        r.matters = [m]; r.opening = "Today is about the review."; r.updatedAt = Date(timeIntervalSince1970: 9); r.updatedAfter = "Orion sync"; r.covered = [UUID()]
        XCTAssertEqual(try JSONDecoder().decode(DayRun.self, from: JSONEncoder().encode(r)), r)
    }

    func testTheSameJobAndNotAnother() {
        XCTAssertTrue(SameJob.same("Send the vendor list to Priya for review", "Send Priya the vendor list for review"))
        XCTAssertFalse(SameJob.same("Send the vendor list to Priya for review 2", "Send Priya the vendor list for review 3"))
        XCTAssertFalse(SameJob.same("Don't send the vendor list to Priya yet", "Send the vendor list to Priya yet today"))
        XCTAssertFalse(SameJob.same("Send the list", "Send the plan"))
        var a = Meeting.new(startedAt: Date()), b = Meeting.new(startedAt: Date())
        let one = ActionItem(id: UUID(), text: "Send the vendor list to Priya for review", done: false, mine: true)
        a.actions = [one]
        b.actions = [ActionItem(id: UUID(), text: "Send Priya the vendor list for review", done: false, mine: true), ActionItem(id: UUID(), text: "Send Priya the vendor list for review", done: false, owner: "Kim Park")]
        XCTAssertEqual(SameJob.copies(of: one, in: [a, b]).map(\.action.id), [b.actions?.first?.id])
    }
}

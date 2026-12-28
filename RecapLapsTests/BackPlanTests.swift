import XCTest
@testable import RecapLaps

/// 0.41: planning back from a date. Made-up people and work.
final class BackPlanTests: XCTestCase {
    private var cal: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "America/New_York")!; return c }
    private func at(_ m: Int, _ d: Int, _ y: Int = 2027) -> Date { cal.date(from: DateComponents(year: y, month: m, day: d))! }
    private func step(_ id: String, _ days: Int, _ waits: [String] = []) -> BackPlan.Step { .init(id: id, title: id, days: days, from: .said, why: "", waitsOn: waits) }

    func testStepsGoBackFromTheGoal() {
        // Cutover on Friday, Jan 15.
        let p = BackPlan(goal: "G", goalDate: at(1, 15), steps: [step("G", 1, ["B"]), step("B", 3, ["A"]), step("A", 5), step("T", 5, ["G"])]).scheduled(now: at(12, 28, 2026), calendar: cal)
        func s(_ id: String) -> BackPlan.Step { p.steps.first { $0.id == id }! }
        XCTAssertEqual(s("B").end, at(1, 14)); XCTAssertEqual(s("B").start, at(1, 12))
        XCTAssertEqual(s("A").end, at(1, 11)); XCTAssertEqual(s("A").start, at(1, 5), "weekends are out")
        XCTAssertEqual(s("T").start, at(1, 18), "what waits on the goal comes after it"); XCTAssertEqual(s("T").end, at(1, 22))
        XCTAssertTrue(p.fits); XCTAssertEqual(p.steps.first?.id, "T")
    }

    func testItSaysWhenItDoesntFit() {
        let p = BackPlan(goal: "G", goalDate: at(1, 15), steps: [step("G", 1, ["B"]), step("B", 8, ["A"]), step("A", 10)]).scheduled(now: at(1, 4), calendar: cal)
        XCTAssertEqual(p.late?.id, "A"); XCTAssertGreaterThan(p.short, 0)
        var moved = p; moved.goalDate = p.goalThatFits(calendar: cal)
        XCTAssertTrue(moved.scheduled(now: at(1, 4), calendar: cal).fits, "the day it offers works")
    }

    func testACircleDoesntHang() {
        let p = BackPlan(goal: "G", goalDate: at(1, 15), steps: [step("G", 1, ["A"]), step("A", 2, ["B"]), step("B", 2, ["A"])]).scheduled(now: at(1, 4), calendar: cal)
        XCTAssertEqual(p.steps.count, 3)
    }

    func testLengths() {
        XCTAssertEqual(BackPlan.days("2 weeks"), 10); XCTAssertEqual(BackPlan.days("1 week"), 5); XCTAssertEqual(BackPlan.days("A few days"), 3); XCTAssertEqual(BackPlan.days("a week"), 5)
        XCTAssertNil(BackPlan.days("soon")); XCTAssertEqual(BackPlan.length(10), "2 weeks"); XCTAssertEqual(BackPlan.length(3), "3 days")
    }

    func testTheReplyKeepsOnlyWhatsReal() throws {
        let id = UUID()
        let p = try XCTUnwrap(PlanPrompt.read(#"{"goal": "L1", "steps": [{"id": "L1", "days": 1, "from": "said", "waits_on": ["S1", "L9", "L1"]}, {"id": "S1", "title": "Order it", "days": 9.5, "from": "guess", "owner": "Ravi S."}, {"id": "L9", "title": "Made up", "days": 2}], "questions": [{"step": "S1", "question": "How long?", "choices": ["soon"], "ask": "Ravi S."}, {"step": "L9", "question": "x"}]}"#,
                                              handles: ["L1": id], titles: [id: "Cutover"], date: at(1, 15), full: { $0.replacingOccurrences(of: "Ravi S.", with: "Ravi Shah") }))
        XCTAssertEqual(p.steps.map(\.id), ["L1", "S1"]); XCTAssertEqual(p.steps[0].title, "Cutover"); XCTAssertEqual(p.steps[0].waitsOn, ["S1"]); XCTAssertEqual(p.steps[1].days, 10)
        XCTAssertEqual(p.questions.count, 1); XCTAssertEqual(p.questions[0].choices, ["3 days", "1 week", "2 weeks"]); XCTAssertEqual(p.questions[0].ask, "Ravi Shah")
        XCTAssertNil(PlanPrompt.read(#"{"goal": "L5", "steps": []}"#, handles: [:], titles: [:], date: at(1, 15), full: { $0 }))
    }
}

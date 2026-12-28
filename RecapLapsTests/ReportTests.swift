import XCTest
@testable import RecapLaps

/// 0.39: reports in the user's own words. Made-up people and work.
final class ReportTests: XCTestCase {
    private var cal: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "America/New_York")!; return c }
    private func at(_ m: Int, _ d: Int, _ h: Int = 0, y: Int = 2026) -> Date { cal.date(from: DateComponents(year: y, month: m, day: d, hour: h))! }
    private func plan(_ json: String) -> ReportPlan? { ReportPrompt.plan(json, projects: ["Orion", "Vega"], people: ["Ravi S.": "Ravi Shah", "Priya P.": "Priya Patel"], now: at(12, 28, 14), calendar: cal) }

    func testTheRequestIsCheckedAgainstTheAppsOwnLists() throws {
        let p = try XCTUnwrap(plan(#"{"title": "Orion, last 3 days", "from": "2026-12-26", "to": "2026-12-28", "ahead": "2027-01-28", "projects": ["orion", "Lyra"], "people": ["Ravi S.", "Sam Q."], "sections": ["Work done", "Blockers"], "unknown": []}"#))
        XCTAssertEqual(p.from, at(12, 26)); XCTAssertEqual(p.to, at(12, 29)); XCTAssertEqual(p.ahead, at(1, 29, y: 2027))
        XCTAssertEqual(p.projects, ["Orion"]); XCTAssertEqual(p.people, ["Ravi Shah"]); XCTAssertEqual(p.unknown, ["Sam Q.", "Lyra"])
        XCTAssertEqual(p.sections, ["Work done", "Blockers"])
        let bare = try XCTUnwrap(plan(#"{"title": "", "from": "2027-03-01", "to": "2027-04-01"}"#))
        XCTAssertEqual(bare.from, at(12, 28), "never looks back into the future"); XCTAssertEqual(bare.sections.count, 3); XCTAssertNil(bare.ahead)
        XCTAssertNil(plan("Sorry"))
    }

    func testTheReportSaysWhenNothingWasHeard() throws {
        var p = try XCTUnwrap(plan(#"{"title": "T", "projects": ["Orion"], "people": ["Ravi S.", "Priya P."]}"#))
        p.title = "Orion"
        XCTAssertEqual(ReportPrompt.quiet(p, said: "Ravi opened the test database", done: []), ["I heard nothing about Priya Patel on Orion in those days."])
        XCTAssertTrue(ReportPrompt.quiet(p, said: "Ravi opened it", done: ["Priya Patel"]).isEmpty)
        let s = try XCTUnwrap(ReportPrompt.read(#"{"sections": [{"head": "Work done", "lines": [{"text": "Test database opened", "note": "Ravi S., Dec 26"}, {"text": ""}]}, {"head": "Blockers", "lines": []}]}"#, plan: p, full: { $0.replacingOccurrences(of: "Ravi S.", with: "Ravi Shah") }))
        let t = WrittenReport(plan: p, sections: s).text
        XCTAssertTrue(t.contains("- Test database opened (Ravi Shah, Dec 26)\n")); XCTAssertTrue(t.contains("Blockers\n- Nothing heard\n"))
        XCTAssertNil(ReportPrompt.read("Sorry", plan: p, full: { $0 }))
    }

    func testAKeptReportStaysOnItsDay() throws {
        var r = KeptReport(title: "Orion", ask: "Orion", everyWeeks: 2, now: at(12, 28, 14), calendar: cal)
        XCTAssertEqual(r.nextAt, at(1, 11, y: 2027))
        XCTAssertFalse(r.isDue(at(1, 10, y: 2027))); XCTAssertTrue(r.isDue(at(1, 12, 9, y: 2027)))
        r.ran(at(1, 3, y: 2027), calendar: cal)
        XCTAssertEqual(r.nextAt, at(1, 11, y: 2027), "written early: the next one still comes")
        r.ran(at(2, 10, 9, y: 2027), calendar: cal)
        XCTAssertEqual(r.nextAt, at(2, 22, y: 2027), "a month away doesn't leave a pile")
        XCTAssertFalse(KeptReport(title: "A", ask: "A", everyWeeks: nil).isDue(.distantFuture))
        var b = WorkBook(); b.reports = [r]
        XCTAssertEqual(try JSONDecoder().decode(WorkBook.self, from: JSONEncoder().encode(b)).reports.first?.ask, "Orion")
        XCTAssertEqual(try JSONDecoder().decode(WorkBook.self, from: Data("{}".utf8)).reports.count, 0, "a file from before 0.39")
    }

    func testAnActionFinishedBeforeStillLoads() throws {
        let a = try JSONDecoder().decode(ActionItem.self, from: Data(#"{"id": "6F9619FF-8B86-D011-B42D-00C04FC964FF", "text": "Send it", "done": true}"#.utf8))
        XCTAssertNil(a.doneAt)
        XCTAssertEqual(DailyUpdate.start(.twoWeeks, now: at(12, 28, 14), calendar: cal), at(12, 14))
    }
}

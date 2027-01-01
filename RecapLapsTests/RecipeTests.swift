import XCTest
@testable import RecapLaps

/// 0.77: recipes, when they come, what's filed, and what one thing sets free. Made-up people and projects.
final class RecipeTests: XCTestCase {
    private var cal: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "America/New_York")!; return c }
    private func at(_ m: Int, _ d: Int, _ h: Int, _ min: Int = 0) -> Date { cal.date(from: DateComponents(year: 2027, month: m, day: d, hour: h, minute: min))! }

    func testAWeeklyOneIsDueOnItsDayAndTime() {
        // January 8, 2027 is a Friday.
        let w = ReportTimes(days: [6], minute: 900)
        XCTAssertEqual(w.last(at(1, 8, 14), sprintEnd: nil, calendar: cal), at(1, 1, 15))
        XCTAssertEqual(w.last(at(1, 8, 15), sprintEnd: nil, calendar: cal), at(1, 8, 15))
        XCTAssertEqual(w.next(at(1, 8, 14), sprintEnd: nil, calendar: cal), at(1, 8, 15))
        XCTAssertEqual(w.next(at(1, 8, 15), sprintEnd: nil, calendar: cal), at(1, 15, 15))
        XCTAssertEqual(w.words, "Fridays at 3:00 PM")
        XCTAssertEqual(ReportTimes(days: [2, 3, 4, 5, 6], minute: 450).words, "Weekdays at 7:30 AM")
        XCTAssertEqual(ReportTimes().words, "Only when you ask")
    }

    func testOneForASprintWaitsForItsEnd() {
        let s = ReportTimes(minute: 900, event: "sprint"), end = at(1, 15, 0)
        XCTAssertNil(s.last(at(1, 15, 14), sprintEnd: end, calendar: cal))
        XCTAssertEqual(s.last(at(1, 15, 16), sprintEnd: end, calendar: cal), at(1, 15, 15))
        XCTAssertEqual(s.next(at(1, 12, 9), sprintEnd: end, calendar: cal), at(1, 15, 15))
    }

    func testTalkingChangesOnlyTheRecipe() throws {
        let was = KeptReport(title: "New report", ask: "", everyWeeks: nil)
        let r = #"{"reply":"Done. Should it cover every project?","title":"Weekly for Dana","for":"Dana R.","days":[6,6,9],"time":"15:00","event":"none","dates":["2027-03-12","soon"],"covers":"All projects","length":"Half a page","never":["Dates not confirmed",""],"ask":"The last 7 days on all my projects.","advice":false}"#
        let got = try XCTUnwrap(RecipePrompt.read(r, was))
        XCTAssertEqual(got.recipe.id, was.id)
        XCTAssertEqual(got.recipe.when, ReportTimes(days: [6], minute: 900, event: "", dates: ["2027-03-12"]))
        XCTAssertEqual(got.recipe.never, ["Dates not confirmed"])
        XCTAssertTrue(got.recipe.request.contains("NEVER SAY: Dates not confirmed"))
        XCTAssertEqual(got.say, "Done. Should it cover every project?")
        XCTAssertNil(RecipePrompt.read("no", was))
    }

    func testAdviceKeepsOnlyWhatTheRecordsSay() throws {
        let facts = "Ravi S.: 7 open from meetings, 3 due in the next 7 days"
        let r = #"{"headline":"Ravi S. has 7 open. Move one.","line":"He has 12 meetings.","options":[{"title":"Wait","why":"No cost.","who":"Nobody N.","words":"Hi","best":false},{"title":"Give Priya P. one","why":"She has room.","who":"Priya P.","words":"Priya, can you take it?","best":true}],"rests":[{"title":"Ravi S.","detail":"7 open, 3 due","warn":true},{"title":"Priya P.","detail":"99 open"}],"unknown":"Who is on leave."}"#
        let a = try XCTUnwrap(RecipePrompt.readAdvice(r, facts: facts, known: ["Ravi Shah", "Priya Patel"], full: { $0.replacingOccurrences(of: "Ravi S.", with: "Ravi Shah").replacingOccurrences(of: "Priya P.", with: "Priya Patel") }))
        XCTAssertEqual(a.headline, "Ravi Shah has 7 open. Move one.")
        XCTAssertEqual(a.line, "", "12 isn't in the records")
        XCTAssertEqual(a.options.map(\.best), [true, false])
        XCTAssertEqual(a.options[0].who, "Priya Patel")
        XCTAssertEqual(a.options[1].words, "", "Nobody by that name is known")
        XCTAssertEqual(a.rests.map(\.title), ["Ravi Shah"])
    }

    func testFiledReportsAreKeptAndMerged() throws {
        var a = WorkBook(), b = WorkBook()
        let one = FiledReport(recipe: nil, title: "A", text: "A", at: at(1, 1, 9))
        var seen = one; seen.seenAt = at(1, 1, 10)
        a.filed = [one]; b.filed = [seen, FiledReport(recipe: nil, title: "B", text: "B", at: at(1, 2, 9))]
        let m = WorkBook.merge(mine: a, theirs: b, base: nil)
        XCTAssertEqual(m.filed.map(\.title), ["A", "B"])
        XCTAssertNotNil(m.filed[0].seenAt)
        XCTAssertFalse(a.isEmpty)
        XCTAssertEqual(try JSONDecoder().decode(WorkBook.self, from: JSONEncoder().encode(b)).filed.count, 2)
        XCTAssertTrue(try JSONDecoder().decode(WorkBook.self, from: Data("{}".utf8)).filed.isEmpty)
    }

    func testARecipeKeptBeforeThisReadsAsItWas() throws {
        let old = KeptReport(title: "Orion", ask: "Orion", everyWeeks: 2, now: at(1, 4, 9))
        var again = try JSONDecoder().decode(KeptReport.self, from: JSONEncoder().encode(old))
        XCTAssertNil(again.when)
        XCTAssertEqual(again.request, "Orion")
        again.when = ReportTimes(days: [2], minute: 480)
        XCTAssertEqual(try JSONDecoder().decode(KeptReport.self, from: JSONEncoder().encode(again)).when, again.when)
    }

    func testWorthKnowingNeedsItsSources() throws {
        var f = StoryFacts()
        let a = UUID(), b = UUID()
        f.add("Cutover is January 27", from: "Orion sync", meeting: a)
        f.add("Cutover is January 21", from: "Vega sync", meeting: b)
        let r = #"{"worth":[{"kind":"differs","title":"Two dates","text":"One said January 27, one said January 21.","who":"Ravi S.","ask":"which is right?","from":["S1","S2"]},{"kind":"differs","title":"One meeting","text":"x","from":["S1"]},{"kind":"term","title":"dry run","text":"Practicing the move.","from":["S1"]},{"kind":"term","title":"made up","text":"On January 30.","from":["S1"]}],"stories":[]}"#
        let s = try XCTUnwrap(StoryPrompt.read(r, facts: f, day: "d"))
        XCTAssertEqual(s.worth?.map(\.title), ["Two dates", "dry run"])
    }

    func testAnEditOnOneDeviceAndAReportOnAnotherBothStay() {
        var a = KeptReport(title: "Weekly", ask: "All", everyWeeks: nil, now: at(1, 4, 9)), b = a
        a.changedAt = at(1, 4, 9); b.changedAt = at(1, 4, 9)
        a.title = "Weekly for Dana"; a.changedAt = at(1, 8, 16)
        b.cameAt = at(1, 8, 15)
        var x = WorkBook(), y = WorkBook()
        x.reports = [a]; y.reports = [b]
        for m in [WorkBook.merge(mine: x, theirs: y, base: nil), WorkBook.merge(mine: y, theirs: x, base: nil)] {
            XCTAssertEqual(m.reports.map(\.title), ["Weekly for Dana"])
            XCTAssertEqual(m.reports.first?.cameAt, at(1, 8, 15))
        }
    }

    /// 0.80: any report can be deleted, the ready-made ones too, and brought back.
    @MainActor func testAnyReportCanBeDeletedAndBroughtBack() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true), s = MeetingStore(directory: dir)
        let all = ReportStarters.all.count, first = ReportStarters.all[0], second = ReportStarters.all[1]
        s.dropStarter(first)
        XCTAssertEqual(ReportStarters.left(s.work.reports, s.work).count, all - 1)
        UndoCenter.shared.undoLatest()
        XCTAssertEqual(ReportStarters.left(s.work.reports, s.work).count, all)
        // A kept one that came ready-made doesn't come back to the list when it's deleted.
        var kept = second; kept.id = UUID(); kept.title = "Weekly for Dana"
        s.keepReport(kept)
        s.dropReport(kept.id)
        XCTAssertTrue(s.work.reports.isEmpty)
        XCTAssertFalse(ReportStarters.left([], s.work).contains { $0.title == second.title })
        let back = try JSONDecoder().decode(WorkBook.self, from: JSONEncoder().encode(s.work))
        XCTAssertTrue(ReportStarters.isGone(second, WorkBook.merge(mine: WorkBook(), theirs: back, base: nil)), "gone on every device")
        s.bringBackStarters()
        XCTAssertEqual(ReportStarters.left([], s.work).count, all)
    }
}

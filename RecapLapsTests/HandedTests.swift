import XCTest
@testable import RecapLaps

/// 0.76: what the user takes to do outside the app, and how it's known that it happened. Made-up work.
final class HandedTests: XCTestCase {
    private func ticket(_ t: String, at: Date = Date(timeIntervalSince1970: 1000)) -> Handed { var h = Handed(title: "Put the ticket in Jira: \(t)", kind: .ticket); h.jira = t; h.at = at; return h }
    private func item(_ key: String, _ s: String) -> JiraItem { JiraItem(key: key, summary: s, type: "Story", status: "To Do") }

    func testKeptReadAndMerged() throws {
        var b = WorkBook()
        b.handed = [ticket("Better boards")]
        var back = try JSONDecoder().decode(WorkBook.self, from: JSONEncoder().encode(b))
        XCTAssertEqual(back.handed, b.handed)
        XCTAssertTrue(try JSONDecoder().decode(WorkBook.self, from: Data("{}".utf8)).handed.isEmpty)
        back.handed[0].state = "did"; back.handed[0].changedAt = Date().addingTimeInterval(60)
        XCTAssertEqual(WorkBook.merge(mine: b, theirs: back, base: b).handed.first?.state, "did")
        XCTAssertEqual(WorkBook.merge(mine: back, theirs: b, base: b).handed.first?.state, "did")
    }

    func testAMeetingDeletedForGoodTakesItsWordsAlong() {
        let m = UUID()
        var b = WorkBook(), mine = ticket("A"), heard = ticket("B")
        mine.meeting = m
        heard.state = "did"; heard.heardIn = m; heard.quote = "it is in"; heard.how = "Heard in Orion sync"
        b.handed = [mine, heard]
        b.forget(m)
        XCTAssertEqual(b.handed.map(\.id), [heard.id])
        XCTAssertNil(b.handed[0].quote)
        XCTAssertFalse(b.handed[0].how?.contains("Orion") ?? false)
    }

    func testJiraShowsIt() {
        var book = JiraBook()
        _ = book.take([item("ORION-1", "Old boards")], source: "a", now: Date(timeIntervalSince1970: 500))
        let h = ticket("Better boards")
        XCTAssertFalse(Handed.inJira(h, book), "An export from before proves nothing")
        _ = book.take([item("ORION-1", "Old boards")], source: "b", now: Date(timeIntervalSince1970: 2000))
        XCTAssertFalse(Handed.inJira(h, book))
        _ = book.take([item("ORION-1", "Old boards"), item("ORION-2", "Better boards")], source: "c", now: Date(timeIntervalSince1970: 3000))
        XCTAssertTrue(Handed.inJira(h, book))
        var change = Handed(title: "Change ORION-1 in Jira: New boards", kind: .ticket); change.jira = "ORION-1"; change.at = h.at
        XCTAssertFalse(Handed.inJira(change, book))
        _ = book.take([item("ORION-1", "New boards")], source: "d", now: Date(timeIntervalSince1970: 4000))
        XCTAssertTrue(Handed.inJira(change, book))
    }

    func testTheSameThingGivenAgainTakesItsPlace() {
        let a = UUID()
        var one = ticket("Better boards"), two = ticket("Better boards"), done = ticket("Better boards")
        XCTAssertTrue(two.replaces(one))
        done.state = "did"
        XCTAssertFalse(two.replaces(done))
        one.action = a; two.action = UUID(); two.jira = nil; one.jira = nil; one.title = "Copy"; two.title = "Something else"
        XCTAssertFalse(two.replaces(one))
        XCTAssertFalse(Handed(title: "Send Dana the message about laptops", kind: .message, who: "Dana Reyes").replaces(Handed(title: "Send Kim the message about laptops", kind: .message, who: "Kim Park")))
    }

    func testWhatAnEmailToYourselfIsFor() {
        XCTAssertEqual(Handed.toMe(subject: "New boards", body: "## Change Details\nAdds the boards").known, .request)
        XCTAssertEqual(Handed.toMe(subject: "New ticket: boards", body: "Summary").known, .ticket)
        XCTAssertEqual(Handed.toMe(subject: "Notes for Monday", body: "Three things").known, .other)
    }

    func testDatesAtTheTurnOfTheYear() {
        var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "America/New_York")!
        func day(_ y: Int, _ m: Int, _ d: Int) -> Date { c.date(from: DateComponents(year: y, month: m, day: d))! }
        XCTAssertEqual(ActionDue.date(from: "Dec 28", meetingDate: day(2027, 1, 2), calendar: c), day(2026, 12, 28))
        XCTAssertEqual(ActionDue.date(from: "Jan 5", meetingDate: day(2026, 12, 28), calendar: c), day(2027, 1, 5))
        XCTAssertEqual(ActionDue.date(from: "Dec 1", meetingDate: day(2027, 1, 2), calendar: c), day(2027, 12, 1))
        XCTAssertEqual(ActionDue.date(from: "Nov 30", meetingDate: day(2026, 12, 20), calendar: c), day(2026, 11, 30))
    }
}

/// 0.76: a meeting about every project, and what someone said outside one. Made-up work.
final class AllProjectsTests: XCTestCase {
    func testTheContextNamesEachProject() {
        var p = ProjectStatus(name: "ORION", level: .atRisk, updatedAt: Date()); p.note = "The copy test failed."
        let t = MeetingFocus.allText([p, ProjectStatus(name: "VEGA", updatedAt: Date())])
        XCTAssertTrue(t.contains("ORION: At risk. The copy test failed."))
        XCTAssertTrue(t.contains("VEGA"))
        XCTAssertTrue(MeetingFocus.allText([]).isEmpty)
    }

    func testSomeoneToldMe() {
        var d = GiveDraft(); d.byWord = true
        XCTAssertTrue(d.isEmpty)
        var photo = GiveDraft(); photo.photos = [Data([1])]
        d.others = [photo]
        XCTAssertFalse(d.isEmpty, "A screenshot alone is enough")
        d.text = "The list is ready"
        XCTAssertEqual(d.name, "What was said")
        XCTAssertTrue(GivenPrompt.summaryIntro(Given(kind: .words, from: "Ravi Shah", told: true)).contains("TOLD THE READER"))
    }
}

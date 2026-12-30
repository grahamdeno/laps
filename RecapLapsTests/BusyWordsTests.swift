import XCTest
@testable import RecapLaps

/// What he says while Today refreshes. Made-up meetings only.
final class BusyWordsTests: XCTestCase {
    func testEveryWordHasATurnBeforeOneComesBack() {
        var w = BusyWords()
        XCTAssertEqual(Set(BusyWords.all.map { _ in w.next() }), Set(BusyWords.all))
        XCTAssertEqual(Set(BusyWords.all).count, BusyWords.all.count)
    }

    func testSaysOnlyWhatItReads() {
        var f = DayFacts()
        XCTAssertEqual(RefreshWords.thinking(f, meetings: [], jiraIsNew: true, hour: 9), ["Writing your morning brief"], "No Jira, so Jira isn't named")
        _ = f.add("Q", .init(kind: "question", id: "q", project: "Orion", was: "Who signs?"))
        f.refs["ORN-1"] = .init(kind: "ticket", id: "ORN-1", project: "Orion", was: "Copy test")
        XCTAssertEqual(RefreshWords.thinking(f, meetings: ["Orion sync"], jiraIsNew: true, hour: 17),
                       ["Comparing notes from Orion sync", "Reviewing Jira tickets for changes", "Compiling answers to your open questions", "Writing your evening brief"])
        XCTAssertEqual(RefreshWords.thinking(f, meetings: ["a", "b"], jiraIsNew: false, hour: 13),
                       ["Comparing notes from 2 meetings", "Checking 1 Jira ticket", "Compiling answers to your open questions", "Working out what needs you"])
    }

    func testAnOwedSummaryIsNamed() {
        XCTAssertEqual(RefreshWords.gathering(synced: true, summary: "Orion sync"), "Writing the summary of Orion sync")
        XCTAssertEqual(RefreshWords.gathering(synced: false, summary: nil), "Reading your meetings")
    }

    func testWhatItCameTo() {
        XCTAssertEqual(RefreshWords.result(0), "You\u{2019}re caught up")
        XCTAssertEqual(RefreshWords.result(1), "1 new thing")
        XCTAssertEqual(RefreshWords.result(3), "3 new things")
    }
}

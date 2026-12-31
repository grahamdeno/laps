import XCTest
@testable import RecapLaps

/// What a Jira import does to the threads (0.70). Made-up tickets only.
final class ThreadImportTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    private func at(_ d: Double) -> Date { t0.addingTimeInterval(d * 86_400) }
    private func item(_ key: String, _ type: String = "Story", status: String = "In Progress", end: Double? = nil, parent: String? = nil, links: [JiraLink] = []) -> JiraItem {
        var i = JiraItem(key: key, summary: key, type: type, status: status)
        i.targetEnd = end.map(at)
        i.parent = parent
        i.links = links
        return i
    }
    private let m = ThingRef.line(UUID()), n = ThingRef.line(UUID()), a = ThingRef.action(UUID())
    private func followed(_ key: String = "ORN-12", day: Double = 10, how: KnownDate.How = .jira) -> ThreadBook {
        var b = ThreadBook()
        b.join(m, .jira(key), at: at(0))
        b.setDate(m, at(day), how: how, follows: how == .jira ? key : nil, at: at(0))
        return b
    }
    private func news(_ b: ThreadBook, _ items: [JiraItem], done: Set<ThingRef> = [], at e: Double = 5) -> [ImportNews] { ThreadImport.news(b, items: items, exportedAt: at(e), isDone: { done.contains($0) }) }

    func testADateFollowsItsTicketAndSaysWhatWaits() {
        var b = followed()
        b.link(m, n, .blocks, state: .confirmed, at: at(0))
        let got = news(b, [item("ORN-12", end: 14)])
        XCTAssertEqual(got.map(\.what), [.moved(from: at(10), to: at(14))])
        XCTAssertEqual(got[0].waiting, [n])
        let after = ThreadImport.approve(got, in: b, at: at(5))
        XCTAssertEqual(after.date(of: m)?.day, at(14))
        XCTAssertEqual(after.date(of: m)?.words, "From Jira")
        XCTAssertEqual(news(after, [item("ORN-12", end: 14)]), [])
    }

    func testTheUsersDateIsAskedAboutNotMoved() {
        let b = followed(how: .setByUser)
        let got = news(b, [item("ORN-12", end: 14)])
        XCTAssertEqual(got.map(\.what), [.differs(mine: at(10), jira: at(14))])
        XCTAssertEqual(ThreadImport.approve(got, in: b, at: at(5)).date(of: m)?.day, at(10))
        let kept = ThreadImport.keepMine(got[0], in: b, why: "Agreed at planning", at: at(5))
        XCTAssertEqual(kept.owed.map(\.now), [ThreadImport.day(at(10))])
        XCTAssertEqual(news(kept, [item("ORN-12", end: 14)]), [], "not asked again while Jira is owed the change")
        guard case .landed = news(kept, [item("ORN-12", end: 10)]).first?.what else { return XCTFail("the change came in") }
        let took = ThreadImport.takeJiras(got[0], in: b, at: at(5))
        XCTAssertEqual(took.date(of: m)?.day, at(14))
        XCTAssertEqual(took.date(of: m)?.follows, "ORN-12")
    }

    func testADateTakenOutOfJiraIsAskedAbout() {
        XCTAssertEqual(news(followed(), [item("ORN-12")]).map(\.what), [.dateGone(was: at(10))])
    }

    func testSeveralTicketsMeanTheLastOne() {
        var b = followed()
        b.join(m, .jira("ORN-13"), at: at(0)); b.join(m, .jira("ORN-5"), at: at(0))
        // The epic above them isn't counted.
        let got = news(b, [item("ORN-12", end: 10, parent: "ORN-5"), item("ORN-13", end: 20, parent: "ORN-5"), item("ORN-5", "Epic", end: 40)])
        XCTAssertEqual(got.map(\.what), [.moved(from: at(10), to: at(20))])
        XCTAssertEqual(got[0].ticket, "ORN-13")
    }

    func testAMissingTicketIsNeverFinished() {
        XCTAssertEqual(news(followed(), [item("ORN-99")]).map(\.what), [.missing])
        XCTAssertEqual(news(followed(), [item("VGA-1")]), [], "a project left out of the export says nothing")
    }

    func testFinishedOnOneSideIsAsked() {
        XCTAssertEqual(news(followed(), [item("ORN-12", status: "Done", end: 10)]).map(\.what), [.finishedThere])
        XCTAssertEqual(news(followed(), [item("ORN-12", end: 10)], done: [m]).map(\.what), [.openThere])
        var b = followed()
        b.join(m, .jira("ORN-13"), at: at(0))
        XCTAssertEqual(news(b, [item("ORN-12", status: "Done", end: 10), item("ORN-13")]), [], "one of two isn't all of it")
    }

    func testWorkDueAfterItsParent() {
        var b = followed()
        b.setDate(m, at(10), how: .jira, follows: "ORN-12", at: at(0))
        let got = news(b, [item("ORN-12", end: 10, parent: "ORN-5"), item("ORN-5", "Epic", end: 8), item("ORN-30", end: 50, parent: "ORN-5")])
        XCTAssertEqual(got.filter { $0.id.hasPrefix("after") }.map(\.ticket), ["ORN-12"].sorted())
    }

    func testAnActionComesBackWhenJiraNeverChanged() {
        var b = ThreadBook()
        b.owed = [JiraOwed(ticket: "ORN-12", field: "Status", was: "Draft", now: "Done", why: "", action: a, askedAt: at(1), updatedAt: at(1))]
        let still = [item("ORN-12", status: "Draft")]
        guard case .notThere = news(b, still, done: [a]).first?.what else { return XCTFail("it comes back") }
        XCTAssertEqual(news(b, still, done: [a], at: 0), [], "the export is older than the change")
        XCTAssertEqual(news(b, still), [], "still open, so nothing to bring back")
        // "It is done": once more, then left alone.
        b.owed[0].userSaysDone = at(6)
        XCTAssertEqual(news(b, still, done: [a], at: 9).count, 1)
        b = ThreadImport.looked(b, exportedAt: at(9))
        XCTAssertEqual(news(b, still, done: [a], at: 12), [])
        guard case .landed = news(b, [item("ORN-12", status: "done")], done: [a]).first?.what else { return XCTFail("it's in") }
    }

    func testJirasLinksComeAndGo() {
        var b = ThreadBook()
        let one = [item("ORN-12", links: [JiraLink(relation: "is blocked by", key: "ORN-3")]), item("ORN-3")]
        b = ThreadImport.links(b, from: one, at: at(0))
        XCTAssertEqual(b.waitsOn(.jira("ORN-12")), [.jira("ORN-3")])
        XCTAssertEqual(ThreadImport.links(b, from: [item("ORN-12")], at: at(1)).links.count, 1, "the other end wasn't in the export")
        XCTAssertEqual(ThreadImport.links(b, from: [item("ORN-12"), item("ORN-3")], at: at(1)).links.count, 0)
    }

    func testAnOlderExportIsNoticed() {
        XCTAssertTrue(ThreadImport.isOlder(at(1), than: at(2)))
        XCTAssertFalse(ThreadImport.isOlder(at(3), than: at(2)))
        XCTAssertFalse(ThreadImport.isOlder(nil, than: at(2)))
    }
}

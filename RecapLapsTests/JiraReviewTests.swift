import XCTest
@testable import RecapLaps

final class JiraReviewTests: XCTestCase {
    private let cal = Calendar.current
    private func day(_ n: Int) -> Date { cal.date(byAdding: .day, value: n, to: cal.startOfDay(for: Date()))! }
    private func item(_ k: String, _ t: String, due: Date? = nil, type: String = "Epic", status: String = "To Do") -> JiraItem {
        var i = JiraItem(key: k, summary: t, type: type, status: status)
        i.targetEnd = due
        i.assignee = "Dana Reyes"
        i.priority = "Medium"
        i.components = ["Operations"]
        return i
    }
    private func book(_ items: [JiraItem]) -> JiraBook { var b = JiraBook(); b.items = items; b.importedAt = Date(); return b }
    private func change(_ k: String, _ f: String, _ to: String, from: String = "") -> JiraChange { JiraChange(kind: .update, key: k, field: f, from: from, to: to) }

    func testASharedDayIsOneCardWithTheDatesMeetingsGave() {
        let b = book((1...5).map { item("ORI-\($0)", "Piece \($0)", due: day(20)) })
        let cards = JiraReview.cards(b, heard: ["ORI-2": day(30), "ORI-4": day(35)])
        let c = cards.first { $0.id.hasPrefix("same-") }
        XCTAssertEqual(c?.title, "5 items are due the same day")
        XCTAssertEqual(c?.choices.first?.answer, .dates(["ORI-2": day(30), "ORI-4": day(35)]))
        XCTAssertFalse(cards.contains { $0.id == "date-ORI-2" }, "a date comes up once")
    }

    @MainActor func testAnAnsweredOrSkippedCardIsGone() {
        var b = book([item("ORI-1", "Cutover", due: day(-5))])
        XCTAssertTrue(JiraReview.cards(b).contains { $0.id == "date-ORI-1" })
        MeetingStore.jiraSet(&b, "ORI-1", [JiraBook.targetEnd: JiraBook.dayText(day(9))], why: "")
        XCTAssertFalse(JiraReview.cards(b).contains { $0.id == "date-ORI-1" })
        XCTAssertEqual(b.items[0].targetEnd, day(9))
        XCTAssertEqual(b.changes.first?.from, JiraBook.dayText(day(-5)))
        b = book([item("ORI-1", "Cutover", due: day(-5))])
        b.snoozed = ["date-ORI-1", "skip:date-ORI-1"]
        XCTAssertFalse(JiraReview.cards(b).contains { $0.id == "date-ORI-1" })
        XCTAssertEqual(b.skipped, 1)
    }

    /// One row per item, with what Jira has now in every column it carries, so nothing is reset.
    func testTheFileCarriesWhatEachItemHasNow() {
        var b = book([item("ORI-1", "Cutover, phase \"one\"", due: day(9)), item("ORI-2", "Training", due: day(12)), item("ORI-3", "Left alone")])
        b.changes = [change("ORI-1", JiraBook.targetEnd, JiraBook.dayText(day(9))), change("ORI-2", "Priority", "High"), change("ORI-2", "Assignee", "Sam Ortiz"), change("ORI-2", "Status", "Closed", from: "In Progress")]
        b.items[1].priority = "High"
        b.items[1].status = "Closed"
        let rows = (JiraMail.updates(b) ?? "").components(separatedBy: "\r\n")
        XCTAssertEqual(rows.count, 3)
        XCTAssertEqual(rows[0], #""Issue Key","Project Key","Project Name","Summary","Issue Type","Status","Priority","Component/s","Target end""#)
        XCTAssertTrue(rows[1].hasPrefix(#""ORI-1","ORI","ORI","Cutover, phase ""one""","Epic","To Do","Medium","Operations""#))
        XCTAssertTrue(rows[2].contains("\"In Progress\",\"High\""), "closing is done by hand, so the file keeps Jira's status")
        XCTAssertTrue(rows[2].hasSuffix("\"\(JiraBook.dayText(day(12)))\""), "an unchanged date goes along")
        XCTAssertFalse(rows.joined().contains("Sam"), "a person's name isn't what Jira imports by")
    }

    func testTheEmailFitsWhatTheUserMayDo() {
        var b = book((1...4).map { item("ORI-\($0)", "Piece \($0)", due: day($0)) })
        b.changes = (1...4).map { change("ORI-\($0)", "Priority", "High") } + [change("ORI-1", "Assignee", "Sam Ortiz")]
        let yes = JiraMail.files(b, admin: true), no = JiraMail.files(b, admin: false)
        XCTAssertEqual((yes.trial ?? "").components(separatedBy: "\r\n").count, 3, "two to try, and the headings")
        XCTAssertNotNil(yes.updates)
        XCTAssertNil(no.updates)
        XCTAssertNotNil(no.checklist)
        let a = JiraMail.body(b, admin: true), n = JiraMail.body(b, admin: false)
        XCTAssertTrue(a.contains("External System Import") && a.contains(JiraMail.Name.trial) && a.contains("yyyy-MM-dd") && a.contains("Assignee to Sam Ortiz: ORI-1"))
        XCTAssertTrue(n.contains("key in (ORI-1, ORI-2, ORI-3, ORI-4)") && !n.contains("External System Import"))
        b.changes = [change("ORI-1", "Priority", "High")]
        XCTAssertNil(JiraMail.files(b, admin: true).trial, "one change needs no trial")
    }

    func testTheNextExportSaysWhatTook() {
        var b = book([item("ORI-1", "Cutover", due: day(9)), item("ORI-2", "Training", due: day(12))])
        b.changes = [change("ORI-1", JiraBook.targetEnd, JiraBook.dayText(day(9))), change("ORI-2", "Priority", "High"), change("ORI-2", "Summary", "Training for sites")]
        for i in 0..<2 { b.changes[i].sentAt = Date() }
        let diff = b.take([item("ORI-1", "Cutover", due: day(9)), item("ORI-2", "Training", due: day(12))], source: "x.csv")
        XCTAssertEqual(diff.proof?.sent, 2)
        XCTAssertEqual(diff.proof?.landed, 1)
        XCTAssertEqual(diff.proof?.missing, [b.changes.first { $0.field == "Priority" }!.id])
        XCTAssertNil(b.take([item("ZED-1", "Other project")], source: "y.csv").proof, "an export of something else proves nothing")
    }

    func testOlderListsLoad() throws {
        let old = #"{"items":[],"changes":[{"id":"6B1F0C50-0B0B-4E8E-9C1E-0A0A0A0A0A0A","kind":"update","key":"A-1","field":"Priority","from":"","to":"High","why":"","at":"2026-12-20T00:00:00Z"}],"lastDiff":{"added":[],"closed":[],"moved":[],"slipped":[],"gone":[],"landed":[]}}"#
        let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601
        let b = try d.decode(JiraBook.self, from: Data(old.utf8))
        XCTAssertEqual(b.changes.count, 1)
        XCTAssertNil(b.changes[0].sentAt)
        XCTAssertNotNil(b.lastDiff)
    }
}

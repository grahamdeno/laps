import XCTest
@testable import RecapLaps

/// 0.83: the one thing an answer is about. Everything here is made up.
final class TalkItemTests: XCTestCase {
    private let id = "0A1B2C3D-0000-0000-0000-000000000001"

    func testTheLineIsReadAndNeverShown() {
        let r = TalkItem.read("It waits on Ravi since Monday.\n\nITEM: \(id)")
        XCTAssertEqual(r, .init(text: "It waits on Ravi since Monday.", item: id))
        XCTAssertEqual(TalkItem.read("**ITEM:** ORN-12\nIt waits.").item, "ORN-12")
        XCTAssertEqual(TalkItem.read("- ITEM: ORN-12").item, "ORN-12")
        XCTAssertEqual(TalkItem.read("MAYBE: [id \(id)], ORN-12").maybe, [id, "ORN-12"])
        XCTAssertEqual(TalkItem.read("Maybe: it depends."), .init(text: "Maybe: it depends."), "ordinary words stay")
        XCTAssertEqual(LiveAnswer.shown("It waits on Ravi.\nITEM: \(id)"), "It waits on Ravi.")
        XCTAssertEqual(LiveAnswer.shown("It waits on Ravi.\nITE"), "It waits on Ravi.")
    }

    func testATicketInTheUsersOrder() {
        var i = JiraItem(key: "ORN-12", summary: "Access to the test database", type: "Story", status: "In Progress")
        XCTAssertEqual(TicketFact.top(i, now: Date()).map(\.name), ["Status", "Assignee", "Target end", "Sprint", "Epic Link"], "no epic: it moves up")
        XCTAssertEqual(TicketFact.top(i, now: Date()).filter(\.warn).map(\.words), ["Nobody yet", "No date", "None"])
        i.assignee = "Ravi Shah"; i.targetEnd = Calendar.current.date(byAdding: .day, value: -2, to: Date()); i.priority = "High"; i.points = "3"; i.sprint = "Sprint 4"; i.labels = ["access"]; i.components = ["Data"]; i.parent = "ORN-1"
        XCTAssertEqual(TicketFact.top(i, now: Date()).map(\.name), ["Status", "Assignee", "Target end", "Sprint"])
        XCTAssertTrue(TicketFact.top(i, now: Date())[2].warn && TicketFact.top(i, now: Date())[2].words.hasSuffix(", late"))
        XCTAssertEqual(TicketFact.rest(i).map(\.name), ["Priority", "Story Points", "Component/s", "Labels"])
        i.status = "Done"
        XCTAssertFalse(TicketFact.top(i, now: Date()).contains(where: \.warn), "nothing to worry about once it's done")
        XCTAssertTrue(TicketFact.holds(.init(relation: "is blocked by", key: "ORN-2")))
        XCTAssertFalse(TicketFact.holds(.init(relation: "relates to", key: "ORN-2")))
    }

    func testTheEmailHoldsOnlyWhatToChange() {
        let a = JiraChange(kind: .update, key: "ORN-12", field: "Acceptance Criteria", from: "[ ] One", to: "[ ] One\n[ ] Two <soon>")
        let b = JiraChange(kind: .update, key: "ORN-12", field: "Status", from: "To Do", to: "Blocked")
        XCTAssertEqual(TicketMail.steps([a, b]), [.init(what: "Status", paste: "Blocked"), .init(what: "Acceptance Criteria, replace it all", paste: "* One\n* Two <soon>")])
        XCTAssertEqual(TicketMail.subject("ORN-12", [a, b]), "ORN-12: 2 changes to make")
        let h = TicketMail.html([a, b]) { _ in "Access" }
        XCTAssertTrue(h.contains(">Blocked</td>"), "nothing else in the box")
        XCTAssertTrue(h.contains("* One<br>* Two &lt;soon&gt;</td>"))
        XCTAssertFalse(h.contains("Access"), "one ticket: the subject names it")
        XCTAssertTrue(TicketMail.html([b, JiraChange(kind: .update, key: "ORN-9", field: "Sprint", to: "Sprint 5")]) { _ in "Access" }.contains("<b>ORN-9</b>, Access"))
    }

    func testATicketSaysWhatChanged() {
        var d = JiraDiff()
        XCTAssertEqual(TicketFact.moved("ORN-12", in: d, due: nil, was: nil), [])
        d.slipped = ["ORN-12"]; d.moved = ["ORN-12", "ORN-9"]
        XCTAssertEqual(TicketFact.moved("ORN-12", in: d, due: nil, was: nil), ["Due date moved later", "Moved under something else"])
        XCTAssertEqual(TicketFact.moved("ORN-9", in: d, due: nil, was: nil), ["Moved under something else"])
        XCTAssertEqual(TicketFact.moved("ORN-1", in: d, due: nil, was: nil), [])
    }

    func testATicketSaysWhatWasSentAndWhatIsSuggested() {
        var b = JiraBook(), c = JiraChange(kind: .update, key: "ORN-12", field: "Priority", from: "High", to: "Highest")
        XCTAssertEqual(TicketFact.sent(c, in: b), "")
        c.sentAt = Date()
        XCTAssertTrue(TicketFact.sent(c, in: b).hasSuffix("The next import will say if Jira has it."))
        b.lastDiff = JiraDiff(); b.lastDiff?.proof = JiraProof(sent: 1, missing: [c.id])
        XCTAssertTrue(TicketFact.sent(c, in: b).contains("doesn\u{2019}t have it"))
        var done = JiraFix(id: "b", kind: "dates", keys: ["ORN-12"], title: "No due date"); done.state = "done"
        b.fixes = [JiraFix(id: "a", kind: "criteria", keys: ["ORN-12"], title: "No acceptance criteria"), done, JiraFix(id: "c", kind: "dates", keys: ["ORN-9"], title: "Other")]
        XCTAssertEqual(TicketFact.suggested("ORN-12", in: b).map(\.id), ["a"])
        b.snoozed = ["a"]
        XCTAssertTrue(TicketFact.suggested("ORN-12", in: b).isEmpty, "put off")
    }

    func testAShortNameForTheTop() {
        XCTAssertEqual(TalkItem.short("Work with Dana R. to flesh out the tickets for the new team"), "Work with Dana R.")
        XCTAssertEqual(TalkItem.short("Send Priya the vendor list."), "Send Priya the vendor list")
        XCTAssertEqual(TalkItem.short("Pick a new cutover date for the Orion move"), "Pick a new cutover date")
        XCTAssertLessThanOrEqual(TalkItem.short("Supercalifragilisticexpialidocious-and-more words").count, 31)
    }

    func testAThingHasItsOwnPart() {
        var t = Discussion.Turn(id: UUID(), askedAt: Date(), question: "Who has it?", scopeWords: nil)
        t.aboutKey = "action:" + id; t.aboutTitle = "Send the list"; t.aboutScope = DiscussionScope.project("Orion").raw
        XCTAssertEqual(t.subject(in: "all"), .init(key: "action:" + id, title: "Send the list"))
        XCTAssertEqual(OneTalk.Subject.thing("action:" + id), ThingRef(kind: "action", id: id))
        XCTAssertNil(OneTalk.Subject.thing("project:orion"))
        XCTAssertEqual(OneTalk.Subject.fromToday("m-action-" + id), "action:" + id)
        let part = OneTalk.Part(turn: t, from: UUID(), subject: t.subject(in: "all"))
        XCTAssertEqual(OneTalk.shown([part], only: "action:" + id).count, 1)
        XCTAssertEqual(OneTalk.shown([part], only: "project:" + MeetingLibrary.key("Orion")).count, 1, "its project's page has it too")
        XCTAssertEqual(OneTalk.shown([part], only: "project:" + MeetingLibrary.key("Vega")).count, 0)
    }
}

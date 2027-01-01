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

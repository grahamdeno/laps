import XCTest
@testable import RecapLaps

/// A yes said out loud (0.37). Made-up words.
final class SpokenYesTests: XCTestCase {
    func testOnlyAPlainYesOrNoCounts() {
        for s in ["Yes.", "Yeah", "Yes, do it", "Okay", "Yes please", "That\u{2019}s right"] { XCTAssertEqual(SpokenYes.read(s), .yes, s) }
        for s in ["No.", "No, don't", "Never mind"] { XCTAssertEqual(SpokenYes.read(s), .no, s) }
        for s in ["", "Yes, and move it to Friday", "Yesterday", "I said yes to Dana", "Done", "Not yet", "What's next?"] { XCTAssertNil(SpokenYes.read(s), s) }
    }

    func testOnlyOneChangeInTheRecordsOwnWordsCanBeMeant() {
        var t = Discussion.Turn(id: UUID(), askedAt: Date(), question: "q")
        let done = ChatChange(kind: "done", item: "Paint the door"), note = ChatChange(kind: "note", item: "We paint on Fridays")
        XCTAssertNil(SpokenYes.meant(t, now: { $0 }))
        t.changes = [done]
        XCTAssertEqual(SpokenYes.meant(t, now: { $0 })?.id, done.id)
        t.changes = [done, ChatChange(kind: "done", item: "Order the paint")]
        XCTAssertNil(SpokenYes.meant(t, now: { $0 }))
        t.changes = [note]
        XCTAssertNil(SpokenYes.meant(t, now: { $0 }))
    }

    @MainActor func testSiriSaysTheTopThree() {
        XCTAssertEqual(SiriTalk.top([]), "Nothing needs you right now.")
        let t = SiriTalk.top([("Paint the door.", nil), ("Order paint", nil), ("Fix the gate", nil), ("Mow", nil)])
        XCTAssertEqual(t, "4 things need you. The first three: Paint the door. Order paint. Fix the gate.")
    }

    func testReturnSendsAndPastedLinesStay() {
        XCTAssertEqual(ReturnKey.sent(from: "Who owns it?", to: "Who owns it?\n"), "Who owns it?")
        XCTAssertEqual(ReturnKey.sent(from: "Who owns it?", to: "Who\n owns it?"), "Who owns it?")
        XCTAssertEqual(ReturnKey.sent(from: "", to: "\n"), "")
        XCTAssertNil(ReturnKey.sent(from: "a", to: "ab"))
        XCTAssertNil(ReturnKey.sent(from: "", to: "one\ntwo"))
    }
}

import XCTest
@testable import RecapLaps

@MainActor
final class OneTalkTests: XCTestCase {
    private func turn(_ q: String, _ at: Date, scope: String? = nil, device: String? = nil) -> Discussion.Turn {
        var t = Discussion.Turn(id: UUID(), askedAt: at, question: q, answer: "Yes")
        t.aboutScope = scope; t.device = device
        return t
    }

    func testTheDaysReadAsOne() {
        let now = Date(), before = Calendar.current.date(byAdding: .day, value: -1, to: Calendar.current.startOfDay(for: now))!.addingTimeInterval(3600)
        var yesterday = Discussion(id: TodayThread.shared(TodayLog.day(before)))
        yesterday.turns = [turn("Who owes me?", before, scope: "project:ORION", device: "Mac")]
        var today = Discussion(id: TodayThread.shared(TodayLog.day(now)))
        today.turns = [turn("Is the data ready?", now, scope: "project:LYRA", device: "iPhone")]
        var old = Discussion(scope: .project("ORION"))
        old.turns = [turn("From long ago", before.addingTimeInterval(-9_000_000))]
        let parts = OneTalk.parts([old, yesterday, today], today: today, now: now)
        XCTAssertEqual(OneTalk.shown(parts, only: nil).map(\.turn.question), ["Who owes me?", "Is the data ready?"])
        let orion = parts.first { $0.subject?.title == "ORION" }!.subject!
        XCTAssertEqual(OneTalk.shown(parts, only: orion.key).map(\.turn.question), ["From long ago", "Who owes me?"])
        XCTAssertEqual(OneTalk.subjects(parts, here: orion).map(\.title), ["ORION", "LYRA"])
        XCTAssertEqual(OneTalk.subjects(parts, here: nil).map(\.title), ["LYRA", "ORION"])
        let all = OneTalk.shown(parts, only: nil)
        XCTAssertTrue(OneTalk.mark(all[0], after: nil, on: "iPhone", now: now)!.hasPrefix("ORION. FROM YOUR MAC"))
        XCTAssertFalse(OneTalk.mark(all[1], after: all[0], on: "iPhone", now: now)!.contains("FROM"))
        XCTAssertNil(OneTalk.mark(all[1], after: all[1], on: "iPhone", now: now))
    }

    func testOlderConversationsStillOpen() throws {
        let json = #"{"id":"6F1B7A5E-0C55-4C1E-9B51-0C1B1E0A0001","scope":"all","turns":[{"id":"6F1B7A5E-0C55-4C1E-9B51-0C1B1E0A0002","askedAt":0,"question":"Q"}]}"#
        let d = try JSONDecoder().decode(Discussion.self, from: Data(json.utf8))
        XCTAssertEqual(d.turns.count, 1)
        XCTAssertNil(d.turns[0].aboutKey)
    }

    func testWhereAnActionCameFromSaysNothingTwice() {
        XCTAssertEqual(ActionOrigin.words(reason: "For Dana \u{00B7} overdue", due: "by Monday"), "For Dana. They said: \u{201C}by Monday\u{201D}")
        XCTAssertEqual(ActionOrigin.words(reason: "Overdue", due: nil), "")
    }

    func testEveryMessageAskedForHasItsOwnCard() {
        let r = ActionChatReply.parseAll("Two are ready.\n\nDRAFT EMAIL\nTO: Ravi S.\nSUBJECT: Access\nBODY:\nRavi, where is it?\nEND DRAFT\n\nDRAFT EMAIL\nTO: Dana R.\nSUBJECT: Copy plan\nBODY:\nDana, when?\nEND DRAFT\n\nI couldn't find Kim's address.")
        XCTAssertEqual(r.drafts.map(\.to), [["Ravi S."], ["Dana R."]])
        XCTAssertEqual(r.drafts[1].body, "Dana, when?")
        XCTAssertEqual(r.answer, "Two are ready.\n\nI couldn't find Kim's address.")
        XCTAssertFalse(r.answer.contains("DRAFT"))
        XCTAssertEqual(ActionChatReply.parseAll("Just an answer.").answer, "Just an answer.")
    }
}

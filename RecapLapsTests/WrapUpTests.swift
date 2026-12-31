import XCTest
@testable import RecapLaps

final class WrapUpTests: XCTestCase {
    private let t = Date(timeIntervalSince1970: 1_798_000_000)
    private func heard(_ l: [WrapUp.Heard.Line], gone: [Int] = [], _ h: String = "The cutover moves.") -> WrapUp.Heard { .init(headline: h, lines: l, gone: gone) }
    private func act(_ text: String, _ owner: String?, _ due: String?, ref: Int? = nil, sure: Bool = true) -> WrapUp.Heard.Line { .init(ref: ref, kind: .action, text: text, owner: owner, due: due, ticket: nil, sure: sure) }

    func testBeforeWrappingUpItJustStaysCurrent() {
        var w = WrapUp()
        w.take(heard([act("Finish the copy test", "Ravi Shah", "Thursday"), act("Name who approves the rollback", nil, nil)]), refs: [], at: t)
        XCTAssertEqual(w.shown(.action).first?.who, "No owner. No date")
        w.take(heard([act("Finish the copy test", "Ravi Shah", "Friday", ref: 1)]), refs: w.lines.map(\.id), at: t)
        XCTAssertEqual(w.lines[0].due, "Friday")
        XCTAssertTrue(w.changes.isEmpty)
        w.take(heard([], gone: [2]), refs: w.lines.map(\.id), at: t)
        XCTAssertEqual(w.lines.count, 1)
    }

    func testAfterItEveryRealChangeIsMarkedAndRewordingIsnt() {
        var w = WrapUp()
        w.take(heard([act("Finish the copy test", "Ravi Shah", "Thursday"), .init(ref: nil, kind: .open, text: "What is the training date?", owner: nil, due: nil, ticket: nil, sure: false)]), refs: [], at: t)
        w.wrappedAt = t
        let refs = w.lines.map(\.id)
        w.take(heard([act("Finish running the copy test", "Ravi Shah", "Thursday", ref: 1)]), refs: refs, at: t)
        XCTAssertTrue(w.changes.isEmpty)
        XCTAssertEqual(w.lines[0].text, "Finish the copy test")
        w.take(heard([act("Finish the copy test", "Ravi Shah", "Friday", ref: 1), act("Tell Kim the new date", "Dana Reyes", "today")], gone: [2]), refs: refs, at: t)
        XCTAssertEqual(w.lines[0].was, "Ravi Shah. Thursday")
        XCTAssertNotNil(w.lines[1].goneAt)
        XCTAssertNotNil(w.lines[2].addedAt)
        // Changed twice: still compared with what was read out.
        w.take(heard([act("Finish the copy test", "Ravi Shah", "Monday", ref: 1)]), refs: refs, at: t)
        XCTAssertEqual(w.lines[0].was, "Ravi Shah. Thursday")
        XCTAssertEqual(w.lines[0].due, "Monday")
        XCTAssertEqual(w.changesAloud.count, 3)
        XCTAssertFalse(w.text(title: "Orion", day: "Today").contains("training date"))
        XCTAssertTrue(w.text(title: "Orion", day: "Today", marked: true).contains("[was: Ravi Shah. Thursday]"))
    }

    func testTheUsersOwnFixWins() {
        var w = WrapUp()
        w.take(heard([act("Roll the old password", "Thomas Wells", "Friday")]), refs: [], at: t)
        w.fix(w.lines[0].id, text: "Roll the old password", owner: "Thomas Reed", due: "Friday", kind: .action, at: t)
        w.take(heard([act("Roll the old password", "Thomas Wells", "Friday", ref: 1)], gone: [1]), refs: w.lines.map(\.id), at: t)
        XCTAssertEqual(w.lines[0].owner, "Thomas Reed")
        XCTAssertEqual(w.lines[0].heard, "Thomas Wells, Friday")
        let a = ActionItem(id: UUID(), text: "Roll the old password soon", done: false, owner: "Thomas Wells", due: "Monday", mine: false)
        let s = w.settle([a], isMe: { _ in false })
        XCTAssertEqual(s[0].owner, "Thomas Reed")
        XCTAssertEqual(s[0].due, "Friday")
        XCTAssertTrue(w.forTheSummary.contains("Thomas R."))
    }

    func testReadAloudAsksWhenItIsntSure() {
        var w = WrapUp()
        w.take(heard([act("Finish the copy test", "Ravi Shah", "Thursday"), act("Name an approver", "Marcus Hill", "Friday", sure: false), act("Book the room", nil, nil)]), refs: [], at: t)
        let a = w.aloud(isMe: { _ in false })
        XCTAssertTrue(a.contains { $0.hasPrefix("Ravi, you have this") })
        XCTAssertTrue(a.contains { $0.hasPrefix("Marcus, can you take this") })
        XCTAssertTrue(a.contains { $0.contains("Who can take it?") })
    }

    func testReadsTheReplyAndSendsOnlyWhatsNew() throws {
        let h = try XCTUnwrap(WrapPrompt.parse(#"ok {"headline":"It moves.","lines":[{"n":null,"kind":"decided","text":"Cutover is Jan 26","owner":"null","due":null,"ticket":"OR-1","sure":true},{"kind":"gossip","text":"x"}],"gone":[2]}"#))
        XCTAssertEqual(h.lines.count, 1)
        XCTAssertNil(h.lines[0].owner)
        XCTAssertEqual(h.gone, [2])
        XCTAssertNil(WrapPrompt.parse("no"))
        XCTAssertEqual(WrapPrompt.since(0, in: "abc"), "abc")
        XCTAssertEqual(WrapPrompt.since(3, in: "abc"), "")
        XCTAssertEqual(WrapPrompt.since(1000, in: String(repeating: "a", count: 1100)).count, 600)
        var m = Meeting.new()
        m.wrap = WrapUp(headline: "x", lines: [.init(kind: .action, text: "y")])
        XCTAssertEqual(try JSONDecoder().decode(Meeting.self, from: JSONEncoder().encode(m)).wrap?.lines.first?.text, "y")
        XCTAssertNil(try JSONDecoder().decode(Meeting.self, from: JSONEncoder().encode(Meeting.new())).wrap)
    }
}

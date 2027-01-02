import XCTest
@testable import RecapLaps

/// 0.84: the next move on each page, and a call with Jonas. Everyone and everything here is made up.
@MainActor
final class PageMoveTests: XCTestCase {
    private let cal = Calendar.current
    private var now: Date { cal.date(from: DateComponents(year: 2027, month: 1, day: 4, hour: 9))! }
    private func day(_ n: Int, _ h: Int = 10) -> Date { cal.date(bySettingHour: h, minute: 0, second: 0, of: cal.date(byAdding: .day, value: n, to: now)!)! }

    func testTheButtonSaysWhen() {
        XCTAssertEqual(MoveWords.askButton("Ravi", day(0, 14), now: now), "Ask Ravi at \(day(0, 14).clock)")
        XCTAssertEqual(MoveWords.askButton("Ravi", day(1), now: now), "Ask Ravi tomorrow")
        XCTAssertEqual(MoveWords.askButton("Ravi", day(3), now: now), "Ask Ravi on Thursday")
        XCTAssertEqual(MoveWords.away(day(-3), now: now), "3 days ago")
        XCTAssertEqual(MoveWords.away(day(17), now: now), "17 days away")
        XCTAssertEqual(MoveWords.ago(day(-28), now: now), "4 weeks ago")
    }

    func testWillADateHold() {
        let heard = day(-5)
        XCTAssertEqual(MoveWords.hold(late: ["The rollback plan"], open: ["The rollback plan"], risks: [], yourWord: nil, newest: heard, anything: true), .trouble(["The rollback plan is late"]))
        XCTAssertEqual(MoveWords.hold(late: [], open: [], risks: [], yourWord: nil, newest: heard, anything: true), .fine)
        XCTAssertEqual(MoveWords.hold(late: [], open: [], risks: [], yourWord: nil, newest: heard, anything: false), .cantTell, "nothing known is never fine")
        XCTAssertEqual(MoveWords.hold(late: ["X"], open: ["X"], risks: [], yourWord: day(-1), newest: heard, anything: true), .yourWord(day(-1)), "the user's word stands")
        XCTAssertEqual(MoveWords.hold(late: ["X"], open: ["X"], risks: [], yourWord: day(-9), newest: heard, anything: true), .trouble(["X is late"]), "until something newer")
    }

    func testADayInAReport() {
        let d = cal.date(from: DateComponents(year: 2027, month: 1, day: 21))!
        XCTAssertTrue(MoveWords.says(d, in: "The cutover is Jan 21."))
        XCTAssertTrue(MoveWords.says(d, in: "The cutover is January 21, we think."))
        XCTAssertFalse(MoveWords.says(d, in: "Jan 210 tickets"))
        XCTAssertTrue(MoveWords.names("Orion cutover", in: "The Orion cutover moved"))
        XCTAssertFalse(MoveWords.names("Orion cutover", in: "Training moved"))
    }

    func testNewFieldsLoadAndMerge() throws {
        var a = ProjectStatus(name: "Orion", updatedAt: now), b = a
        let old = try JSONDecoder().decode(ProjectStatus.self, from: JSONEncoder().encode(a))
        XCTAssertNil(old.rest)
        let i = ProjectStatus.Item(id: UUID(), kind: .decision, text: "Use the second vendor", heardCount: 1, confirmed: false, closed: false, sources: [], updatedAt: now)
        a.items = [i]; b.items = [i]
        let base = a
        a.items[0].knows = ["Ravi Shah"]; b.items[0].knows = ["Kim Park"]; b.items[0].holdsAt = now
        b.rest = "hold"; b.restAt = now
        let m = ProjectStatus.merge(mine: a, theirs: b, base: base)
        XCTAssertEqual(Set(m.items[0].knows ?? []), ["Ravi Shah", "Kim Park"], "told on either device")
        XCTAssertEqual(m.items[0].holdsAt, now)
        XCTAssertTrue(m.isResting)
        var f = PersonFacts("Kim Park"); f.awayUntil = day(7)
        XCTAssertTrue(f.isAway(now)); XCTAssertFalse(f.isAway(day(7)))
        XCTAssertEqual(try JSONDecoder().decode(PersonFacts.self, from: JSONEncoder().encode(f)).isAway(now), true)
    }

    func testTheSummaryGivesItAName() {
        let r = BriefParser.parseSummary("TITLE: Orion sync\nREMEMBERED AS: \"The week the cutover moved\"\nSUMMARY:\nThe cutover moved.\nDECISIONS:\n- none")
        XCTAssertEqual(r.record.known, "The week the cutover moved")
        XCTAssertEqual(r.summary, "The cutover moved.")
        XCTAssertNil(BriefParser.parseSummary("TITLE: A\nREMEMBERED AS: none\nSUMMARY:\nB").record.known)
        XCTAssertNil(try JSONDecoder().decode(MeetingRecord.self, from: Data(#"{"decisions":[],"openQuestions":[],"risks":[],"projects":[]}"#.utf8)).known)
    }

    // MARK: The call

    func testWhatEndsACallAndWhatTakesItBack() {
        XCTAssertTrue(CallWords.isOver("Okay, that\u{2019}s all."))
        XCTAssertTrue(CallWords.isOver("Bye, Jonas"))
        XCTAssertFalse(CallWords.isOver("No"), "no is an answer")
        XCTAssertFalse(CallWords.isOver("Stop the cutover work"))
        XCTAssertTrue(CallWords.isUndo("Undo that, please."))
        XCTAssertFalse(CallWords.isUndo("Undo the change to the cutover"))
    }

    func testOneClearChangeIsDoneAtOnce() {
        func c(_ k: ChatChange.Kind) -> ChatChange { ChatChange(kind: k.rawValue, item: "The cutover") }
        XCTAssertNotNil(CallWords.doNow([c(.due)], said: "Move it to the 28th"))
        XCTAssertNil(CallWords.doNow([c(.due), c(.owner)], said: "Move it and give it to Kim"), "several are read back")
        XCTAssertNil(CallWords.doNow([c(.due)], said: "Should we move it to the 28th"), "a question is never an order")
        XCTAssertNil(CallWords.doNow([c(.due)], said: "Move it to the 28th?"))
        XCTAssertNil(CallWords.doNow([c(.notAction)], said: "That isn\u{2019}t an action"), "what takes something away is read back")
        XCTAssertNil(CallWords.doNow([c(.close)], said: "Close it"))
        XCTAssertNil(CallWords.doNow([c(.addAction)], said: "Add an action"), "words the AI wrote are read back")
        XCTAssertNil(CallWords.doNow([c(.mergeProjects)], said: "Merge them"))
    }
}

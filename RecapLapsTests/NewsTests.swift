import XCTest
@testable import RecapLaps

/// How Jonas speaks up (0.62). All names and projects are made up.
@MainActor
final class NewsTests: XCTestCase {
    private let now = Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: Date())!
    private func day(_ n: Double) -> Date { now.addingTimeInterval(n * 86_400) }

    func testEveryKindOfNews() {
        func of(_ kind: String, _ change: (inout News.Facts) -> Void = { _ in }) -> News { var f = News.Facts(kind: kind); change(&f); return News.of(f, now: now) }
        XCTAssertEqual(of("date") { $0.due = self.day(-1); $0.choices = true }, .datePassed)
        XCTAssertEqual(of("date") { $0.due = self.day(2) }, .comingUp)
        XCTAssertEqual(of("date") { $0.due = self.day(9); $0.choices = true }, .decide)
        XCTAssertEqual(of("action") { $0.mine = true }, .promise)
        XCTAssertEqual(of("action") { $0.mine = true; $0.words = true }, .readyToSend)
        // Not certain: it isn't called ready.
        XCTAssertEqual(of("action") { $0.mine = true; $0.words = true; $0.doubt = true }, .promise)
        XCTAssertEqual(of("action") { $0.held = false; $0.choices = true }, .nobodyHas)
        XCTAssertEqual(of("action") { $0.due = self.day(-2) }, .quiet)
        XCTAssertEqual(of("risk") { $0.held = false }, .nobodyHas)
        XCTAssertEqual(of("question"), .ask)
        XCTAssertEqual(of("ticket") { $0.choices = true }, .disagree)
        XCTAssertEqual(of("date") { $0.settled = true; $0.words = true }, .someoneToTell)
    }

    func testNamesAreWholeAndNeverMonthsOrWords() {
        let p = NameMarks.pattern(["Ravi Shah", "Dana Reyes", "May Ortiz", "Kim", "The vendor", "data team"])
        func found(_ s: String) -> [String] { NameMarks.ranges(s, p).map { String(s[$0]) } }
        XCTAssertEqual(found("Ravi Shah has it. Ask Ravi or Dana\u{2019}s team."), ["Ravi Shah", "Ravi", "Dana"])
        XCTAssertEqual(found("It moves to May 5. May Ortiz knows."), ["May Ortiz"])
        XCTAssertEqual(found("Kimberly and the vendor"), [])
        XCTAssertEqual(NameMarks.ranges("Ravi", NameMarks.pattern([])).count, 0)
    }

    func testAskingComesBeforeAShakyDraft() {
        var m = Matter(id: "m-1", project: "Orion", title: "Tell Kim the training date", line: "Training moved.")
        m.refs = [.init(kind: "risk", id: "r")]
        m.unknown = "is January 6 right?"; m.askWho = "Dana Reyes"
        m.tell = [.init(who: "Kim Park", words: "Kim, training is January 6.")]
        func moves(_ m: Matter) -> [NextMove] { NextMove.moves(m, left: m.tell, settled: false, mine: false, knows: { _ in true }, meeting: nil) }
        XCTAssertEqual(moves(m).first?.words, "Ask Dana")
        XCTAssertEqual(moves(m).first?.draft(nil)?.hasPrefix("Dana, is January 6 right?"), true)
        m.unknown = ""
        XCTAssertEqual(moves(m).first?.button, "Open message to Kim")
        XCTAssertEqual(moves(m).first?.started, "I\u{2019}ve written to Kim.")
        XCTAssertEqual(moves(m).first?.draft(nil), "Kim, training is January 6.")
    }

    func testTheFinishLineAndTheLineUnderTheDay() {
        XCTAssertEqual(FinishLine.title(until: nil), "Nothing needs you.")
        XCTAssertEqual(FinishLine.title(until: now), "You\u{2019}re clear until \(now.clock).")
        XCTAssertEqual(FinishLine.line(settled: 5, waiting: ["Ravi", "Kim"]), "You settled 5 things today. Still waiting on Ravi and Kim.")
        XCTAssertEqual(FinishLine.line(settled: 0, waiting: []), "I\u{2019}ll bring up anything that changes.")
        XCTAssertEqual(NeedLine.words(1, at: now, now: now), "1 needs you. Worked out \(now.clock)")
        XCTAssertEqual(NeedLine.words(0, at: nil, now: now), "")
        XCTAssertEqual(UnderWay.link(6, due: 1), "Under way, 6, 1 due today")
        XCTAssertEqual(UnderWay.link(0, due: 0), "Under way")
        XCTAssertTrue(NewsLine.stands(Matter(id: "a", title: "Move the Orion cutover", line: "The copy test failed, so the cutover can\u{2019}t hold.")))
        XCTAssertFalse(NewsLine.stands(Matter(id: "a", title: "Send Priya the vendor list", line: "She\u{2019}s waiting for it.")))
    }

    func testApprovingWhatAMeetingChangedIsOneUndoAndLeavesTheRest() throws {
        let s = MeetingStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        UserDefaults.standard.removeObject(forKey: "endedLater")
        var m = Meeting.new(startedAt: Date().addingTimeInterval(-3000))
        m.title = "Orion sync"; m.endedAt = Date().addingTimeInterval(-600); m.summary = "- Two things to do"
        let a = ActionItem(id: UUID(), text: "Send the list", done: false, mine: true), b = ActionItem(id: UUID(), text: "Book the room", done: false, mine: true)
        m.actions = [a, b]
        s.save(m)
        var step = try XCTUnwrap(s.justEnded(Date())?.steps.first)
        XCTAssertEqual(step.actions.count, 2)
        step.actions.removeAll { $0.id == b.id }
        s.settle(step, lines: [], dropping: [])
        // The one not ticked is still there to come back to.
        XCTAssertEqual(s.justEnded(Date())?.steps.first?.actions.map(\.id), [b.id])
        UndoCenter.shared.undoLatest()
        XCTAssertEqual(s.justEnded(Date())?.steps.first?.actions.count, 2)
        XCTAssertNil(s.justEnded(Date().addingTimeInterval(3 * 3600)))
    }
}

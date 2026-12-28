import XCTest
@testable import RecapLaps

/// Cleaning up on a meeting's own page (0.36). Everything here is made up.
@MainActor final class MeetingPageTests: XCTestCase {
    private func store() -> (MeetingStore, [Meeting]) {
        let s = MeetingStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        var a = Meeting(title: "Stand-up", startedAt: Date(timeIntervalSinceNow: -5 * 86_400)), b = Meeting(title: "Stand-up", startedAt: Date(timeIntervalSinceNow: -2 * 86_400))
        a.record = MeetingRecord(decisions: ["Kim takes over onboarding"], openQuestions: ["Does the shed need a permit?", "Who has the key?"], risks: [], projects: [])
        b.record = MeetingRecord(decisions: ["One database for both teams"], openQuestions: ["Who has the key?"], risks: [], projects: [])
        b.actions = [ActionItem(id: UUID(), text: "Paint the door", done: false)]
        s.save(a); s.save(b)
        return (s, [b, a])
    }
    private func now(_ s: MeetingStore, _ m: [Meeting]) -> [Meeting] { m.compactMap { s.meeting($0.id) } }

    func testAQuestionSettledLeavesAndUndoBringsItBack() {
        let (s, m) = store()
        XCTAssertEqual(MeetingLibrary.openAsks(m).count, 2)
        s.settleQuestion("Who has the key?", in: m, answer: nil)
        XCTAssertEqual(MeetingLibrary.openAsks(now(s, m)).map(\.text), ["Does the shed need a permit?"])
        if let u = UndoCenter.shared.recent.first { UndoCenter.shared.undo(u.id) }
        XCTAssertEqual(MeetingLibrary.openAsks(now(s, m)).count, 2)
        XCTAssertEqual(MeetingLibrary.openActions(m).map(\.item.text), ["Paint the door"])
    }

    func testADecisionNoLongerTrueLeavesTheListAndStaysInTheRecord() {
        let (s, m) = store()
        s.noLongerTrue("Kim takes over onboarding", in: m)
        let after = now(s, m)
        XCTAssertEqual(MeetingLibrary.decided(after).map(\.text), ["One database for both teams"])
        XCTAssertEqual(after.last?.record?.decisions, ["Kim takes over onboarding"])
        XCTAssertEqual(after.last?.standingDecisions, [])
        XCTAssertEqual(MeetingLibrary.openAsks(after).count, 2)
    }

    func testAGroupOrAnUnnamedVoiceIsNobodyToTell() {
        for n in ["Voice", "voice 2", "Contractors", "the security team", "speaker b"] { XCTAssertFalse(TellAfter.isSomeone(KnowHow.plain(n)), n) }
        for n in ["Dana Reyes", "Ravi", "Priya Shah"] { XCTAssertTrue(TellAfter.isSomeone(KnowHow.plain(n)), n) }
    }

    func testWhySaysWhereAQuestionCameFromAndWhatDependsOnIt() {
        var m = Meeting(title: "Orion sync", startedAt: Date())
        let at = m.startedAt
        m.laps = [Lap(id: UUID(), number: 1, startedAt: at, endedAt: at.addingTimeInterval(60), transcript: "Good morning. Nobody has said whether the vendor needs a second license for staging. Dana will check.")]
        var p = ProjectStatus(name: "Orion", updatedAt: Date())
        p.items = [ProjectStatus.Item(id: UUID(), kind: .risk, text: "The staging license could run out before the copy test", heardCount: 1, confirmed: true, closed: false, sources: [], updatedAt: Date())]
        let w = WhyAsk.work(OpenQuestion(text: "Does the vendor need a second license for staging?", projects: ["Orion"]), pages: [p], meetings: [m])
        XCTAssertEqual(w.said?.title, "Orion sync")
        XCTAssertTrue(w.said?.words?.contains("second license") == true)
        XCTAssertEqual(w.ties.map(\.detail), ["A risk on Orion"])
        XCTAssertEqual(WhyAsk.work(OpenQuestion(text: "Who paints the fence?", projects: ["Orion"]), pages: [p], meetings: [m]), WhyAsk())
    }

    func testAMessageInADiscussionIsReadApartFromTheAnswer() {
        let m = ActionChatReply.parse("Here it is.\n\nDRAFT EMAIL\nTO: Dana R.\nSUBJECT: The copy test\nBODY:\nDana, did the copy test pass?\nEND DRAFT\n\nFOLLOW-UPS:\n- Who else needs this?")
        XCTAssertEqual(m.draft?.body, "Dana, did the copy test pass?")
        let p = DiscussionReply.parse(m.answer)
        XCTAssertEqual(p.answer, "Here it is.")
        XCTAssertEqual(p.followUps, ["Who else needs this?"])
    }

    func testAQuestionKeepsItsReason() throws {
        let u = BriefParser.parseStatus(#"{"status":"on_track","gaps":["Who approves the fence?"],"gap_whys":["The paint order waits on it."]}"#)
        XCTAssertEqual(u?.gapWhys.values.first, "The paint order waits on it.")
        var p = ProjectStatus(name: "Orion", updatedAt: Date())
        p.gaps = ["Who approves the fence?"]; p.gapWhys = u?.gapWhys ?? [:]
        let back = try JSONDecoder().decode(ProjectStatus.self, from: JSONEncoder().encode(p))
        XCTAssertEqual(WhyAsk.work(OpenQuestion(text: "Who approves the fence?", projects: ["Orion"]), pages: [back], meetings: []).reason, "The paint order waits on it.")
    }

    func testFixingADecisionsWordsAndUndo() {
        let (s, m) = store()
        s.reword(decision: "One database for both teams", to: "One database for each team", in: m)
        XCTAssertEqual(now(s, m).first?.record?.decisions, ["One database for each team"])
        if let u = UndoCenter.shared.recent.first { UndoCenter.shared.undo(u.id) }
        XCTAssertEqual(now(s, m).first?.record?.decisions, ["One database for both teams"])
    }
}

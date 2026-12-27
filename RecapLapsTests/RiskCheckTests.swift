import XCTest
@testable import RecapLaps

final class RiskCheckTests: XCTestCase {
    private let src = ProjectStatus.Source(meetingID: UUID(), meetingTitle: "Standup", date: Date(), heard: "the copy test failed last night")

    private func page() -> (ProjectStatus, ProjectStatus.Item, ProjectStatus.Item) {
        let risk = ProjectStatus.Item(id: UUID(), kind: .risk, text: "The copy test failed", heardCount: 1, confirmed: false, closed: false, sources: [src], updatedAt: Date(), area: "Database")
        let date = ProjectStatus.Item(id: UUID(), kind: .milestone, text: "Cutover Jan 9", heardCount: 1, confirmed: true, closed: false, sources: [], updatedAt: Date())
        var p = ProjectStatus(name: "ORION", updatedAt: Date())
        p.items = [risk, date]
        return (p, risk, date)
    }

    func testAnIssueLeavesTheRisksAndIsRemembered() {
        let (p, r, _) = page()
        let after = StatusBook.notARisk(r.id, is: .issue, text: "Find out why", leaves: "If the copy fails again, the cutover slips past Jan 9", in: p)
        XCTAssertEqual(after.open(.risk).map(\.text), ["If the copy fails again, the cutover slips past Jan 9"])
        XCTAssertEqual(after.movedAway.first?.became, "issue")
        XCTAssertEqual(after.movedAway.first?.was?.sources.first?.heard, "the copy test failed last night")
        // A later meeting saying it again doesn't bring it back.
        let again = StatusBook.apply(StatusBook.Update(level: .atRisk, note: "", changes: [.init(action: .add, ref: nil, kind: .risk, text: "The copy test failed", heard: nil)], gaps: []),
                                     to: after, meetingID: UUID(), meetingTitle: "Standup", date: Date().addingTimeInterval(60))
        XCTAssertEqual(again.open(.risk).count, 1)
    }

    func testAQuestionAndADependencyGoWhereTheyBelong() {
        let (p, r, date) = page()
        let q = StatusBook.notARisk(r.id, is: .question, text: "Why did the copy test fail?", in: p)
        XCTAssertEqual(q.openGaps, ["Why did the copy test fail?"])
        XCTAssertEqual(q.gapAreas[MeetingLibrary.key("Why did the copy test fail?")], "Database")
        let d = StatusBook.notARisk(r.id, is: .dependency, text: "Security signs off", holds: date.id, in: p)
        let new = d.open(.milestone).first { $0.text == "Security signs off" }
        XCTAssertNotNil(new)
        XCTAssertEqual(d.needs.first?.to, WorkStep.ref(date.id))
        XCTAssertEqual(d.needs.first?.from, new.map { WorkStep.ref($0.id) })
        XCTAssertTrue(StatusBook.notARisk(r.id, is: .worry, text: "", in: p).open(.risk).isEmpty)
        // Only a risk can stop being one.
        XCTAssertEqual(StatusBook.notARisk(date.id, is: .worry, text: "", in: p), p)
    }

    func testUndoPutsTheRiskBackAndKeepsWhatCameAfter() {
        let (p, r, _) = page()
        let after = StatusBook.notARisk(r.id, is: .worry, text: "", in: p)
        var later = after
        later.gaps.append("When is the review?")
        let back = later.takingOut(from: p, to: after)
        XCTAssertEqual(back.open(.risk).map(\.id), [r.id])
        XCTAssertTrue(back.movedAway.isEmpty)
        XCTAssertEqual(back.gaps, ["When is the review?"])
    }

    func testReadsTheSuggestions() {
        let a = UUID(), b = UUID(), c = UUID()
        let out = RiskCheckPrompt.parse("""
        {"checks": [{"id": "R1", "is": "Issue", "why": "It already happened.", "text": "Find out why", "leaves": "It could fail again"},
        {"id": "R2", "is": "risk", "why": "", "text": "x", "leaves": "y"}, {"id": "R3", "is": "banana"}, {"id": "R9", "is": "worry"}]}
        """, ["R1": a, "R2": b, "R3": c])
        XCTAssertEqual(out?.count, 3)
        XCTAssertEqual(out?[a], RiskAdvice(kind: .issue, why: "It already happened.", text: "Find out why", leaves: "It could fail again"))
        XCTAssertEqual(out?[b], RiskAdvice(kind: nil, why: ""))
        XCTAssertNil(out?[c]?.kind)
        XCTAssertNil(RiskCheckPrompt.parse("no", [:]))
    }

    func testWhatGoesToTheAI() {
        var (p, r, _) = page()
        r.roamOwner = "Dana Reyes"
        let q = RiskCheckPrompt.request([.init(item: r, project: "ORION")], dates: ["ORION": ["Cutover Jan 9"]], examples: [])
        XCTAssertEqual(q.handles["R1"], r.id)
        XCTAssertTrue(q.request.meetingSoFar.contains("Dana R."))
        XCTAssertFalse(q.request.meetingSoFar.contains("Reyes"))
        p = StatusBook.notARisk(r.id, is: .issue, text: "", in: p)
        XCTAssertEqual(StatusBook.notRiskExamples([p]), ["\u{201C}The copy test failed\u{201D} is an issue that already happened"])
        var m = Meeting.new(startedAt: Date())
        m.summary = "- The copy test ran"
        let on = BriefPrompt.statusUpdate(project: p, meeting: m, riskTest: true), off = BriefPrompt.statusUpdate(project: p, meeting: m)
        XCTAssertTrue(on?.instructions.contains("THE READER'S TEST FOR A RISK") == true)
        XCTAssertFalse(off?.instructions.contains("THE READER'S TEST FOR A RISK") == true)
        XCTAssertTrue(off?.meetingSoFar.contains("aren't risks") == true)
    }

    func testOlderPagesLoad() throws {
        let (p, r, _) = page()
        let after = StatusBook.notARisk(r.id, is: .issue, text: "", in: p)
        let back = try JSONDecoder().decode(ProjectStatus.self, from: JSONEncoder().encode(after))
        XCTAssertEqual(back.movedAway.first?.was?.text, "The copy test failed")
        let old = try JSONDecoder().decode(ProjectStatus.Moved.self, from: Data(#"{"id":"\#(UUID().uuidString)","text":"x","to":"LYRA","at":0}"#.utf8))
        XCTAssertNil(old.became)
    }
}

import XCTest
@testable import RecapLaps

final class MorningTests: XCTestCase {
    private func show(_ sizes: [Int]) -> MorningShow {
        MorningShow(day: "2026-12-27", length: 5, chapters: sizes.enumerated().map { n, c in
            .init(title: "Part \(n)", lines: (0..<c).map { _ in .init(text: "one two three four five six seven eight nine ten eleven twelve thirteen") }) })
    }

    func testReadsTheTalkAndDropsEverythingElse() {
        let c = MorningPrompt.parse("Here it is:\n## Orion and the January 9th date\nOrion is at risk.\n**It still needs a test.**\n\n## Empty\n## What went quiet\nA: The vendor demo.")
        XCTAssertEqual(c.map(\.title), ["Orion and the January 9th date", "What went quiet"])
        XCTAssertEqual(c[0].lines, [.init(text: "Orion is at risk."), .init(text: "It still needs a test.")])
        XCTAssertEqual(c[1].lines, [.init(text: "The vendor demo.")])
        XCTAssertTrue(MorningPrompt.parse("I can't do that.").isEmpty)
    }

    func testOneVoiceAndNoQuestionsAreAskedFor() {
        XCTAssertTrue(MorningPrompt.rules.contains("Never ask a question"))
        XCTAssertFalse(MorningShow.lines(["One.", "Two."]).contains(where: \.second))
    }

    func testBackAndSkip() {
        // Each line takes 5.4 seconds.
        let cues = show([4, 2]).cues()
        XCTAssertEqual(cues.map(\.chapter), [0, 0, 0, 0, 1, 1])
        XCTAssertEqual(cues[1].start, 5.4, accuracy: 0.01)
        XCTAssertEqual(MorningShow.back(4, in: cues), 1)
        XCTAssertEqual(MorningShow.back(1, in: cues), 0)
        XCTAssertEqual(MorningShow.back(0, in: cues), 0)
        XCTAssertEqual(MorningShow.skip(1, in: cues), 4)
        XCTAssertNil(MorningShow.skip(5, in: cues))
        XCTAssertEqual(MorningShow.clock(125), "2:05")
    }

    /// A long line right before never makes Back stay where it is.
    func testBackAlwaysMoves() {
        var s = show([3])
        s.chapters[0].lines[0].text = String(repeating: "word ", count: 90)
        XCTAssertEqual(MorningShow.back(1, in: s.cues()), 0)
        XCTAssertEqual(MorningShow.back(2, by: 1, in: s.cues()), 1)
    }

    func testFactsKeepNamesShortAndSayWhatIsntConfirmed() {
        let now = Date()
        var p = ProjectStatus(name: "ORION", updatedAt: now)
        p.level = .atRisk
        p = StatusBook.apply(StatusBook.Update(level: .atRisk, note: "", changes: [.init(action: .add, ref: nil, kind: .risk, text: "Copy test failed", heard: nil)], gaps: []),
                             to: p, meetingID: UUID(), meetingTitle: "Standup", date: now)
        var calm = ProjectStatus(name: "VEGA", updatedAt: now.addingTimeInterval(-9 * 86_400))
        calm.level = .onTrack
        let q = QuietItem(kind: .waiting, who: "Dana Reyes", text: "Send the vendor list", since: now.addingTimeInterval(-9 * 86_400), days: 9)
        let f = MorningFacts.build(pages: [calm, p], reason: { _ in "the copy failed" }, mine: ["Book the room"], quiet: [q], since: now.addingTimeInterval(-86_400), now: now)
        XCTAssertTrue(f.text.contains("Copy test failed (heard once, not confirmed)"))
        XCTAssertFalse(f.text.contains("VEGA"))
        XCTAssertTrue(f.text.contains("Dana R."))
        XCTAssertFalse(f.text.contains("Reyes"))
        XCTAssertEqual(f.plain.map(\.title), ["ORION", "What you owe", "What went quiet"])
        XCTAssertTrue(MorningFacts.build(pages: [calm], reason: { _ in nil }, mine: [], quiet: [], since: now).text.isEmpty)
    }

    func testMeetingsAreSaidOnTheDevice() {
        XCTAssertNil(MorningShow.meetings([]))
        var b = MeetingBrief(title: "Sprint review", start: Date(), projects: [], room: [])
        b.asks = [.init(id: "1", text: "When does the board meet?", detail: "For Priya. You said you'd ask this.")]
        let c = MorningShow.meetings([b])
        XCTAssertEqual(c?.lines.count, 3)
        XCTAssertEqual(c?.lines.last?.text, "Worth asking there: When does the board meet? For Priya.")
    }
}

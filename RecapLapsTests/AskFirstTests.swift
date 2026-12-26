import XCTest
@testable import RecapLaps

/// 0.15: which questions come first, and why. Made-up people and work.
final class AskFirstTests: XCTestCase {
    private var cal: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "America/New_York")!; return c }
    private var now: Date { cal.date(from: DateComponents(year: 2026, month: 12, day: 28, hour: 12))! }

    private func question(_ text: String, _ projects: [String] = ["Orion"]) -> OpenQuestion { OpenQuestion(text: text, projects: projects) }

    private func page(_ level: ProjectStatus.Level = .onTrack, note: String = "") -> ProjectStatus {
        StatusBook.apply(.init(level: level, note: note, changes: [.init(action: .add, ref: nil, kind: .milestone, text: "Database cutover; Jan 9", heard: nil)], gaps: []),
                         to: ProjectStatus(name: "Orion", updatedAt: now), meetingID: UUID(), meetingTitle: "Sync", date: now.addingTimeInterval(-86_400))
    }

    private func picks(_ q: [OpenQuestion], _ page: ProjectStatus, today: [UpcomingMeeting] = [], waiting: Set<String> = [], who: [String] = []) -> [AskFirst.Pick] {
        AskFirst.picks(q, pages: [page], today: today, waiting: { waiting.contains($0.text) }, answers: { _ in who }, now: now, calendar: cal)
    }

    func testAQuestionNeedsAReason() {
        let got = picks([question("Which reports can be retired?"), question("Who owns the database cutover?")], page())
        XCTAssertEqual(got.map(\.question.text), ["Who owns the database cutover?"])
        XCTAssertEqual(got.first?.urgent, true)
        XCTAssertEqual(got.first?.reasons.count, 1)
        XCTAssertTrue(got[0].reasons[0].contains("Jan 9"), got[0].reasons[0])
    }

    func testTroubleCountsOnlyWhenItIsAboutTheSameThing() {
        let p = page(.atRisk, note: "The security review has no end date.")
        let got = picks([question("When does the security review finish?"), question("Is the holiday cover agreed?")], p)
        XCTAssertEqual(got.map(\.reasons), [["Part of why Orion is at risk"]])
        XCTAssertTrue(picks([question("When does the security review finish?")], page(.onTrack, note: "The security review has no end date.")).isEmpty)
    }

    func testSomeoneInAMeetingTodayIsNamed() {
        let m = UpcomingMeeting(title: "Orion planning", start: now.addingTimeInterval(7200), end: nil, people: 2, attendees: ["Lee, Marcus"])
        let got = picks([question("What downtime is acceptable?")], page(), today: [m], who: ["Dana Reyes", "Marcus Lee"])
        XCTAssertEqual(got.first?.who, "Marcus Lee")
        XCTAssertEqual(got.first?.meeting, m)
        XCTAssertEqual(got.first?.urgent, false)
        XCTAssertTrue(picks([question("What downtime is acceptable?")], page(), who: ["Marcus Lee"]).isEmpty, "knowing who isn't a reason by itself")
    }

    func testFiveAtMostAndNeverOnesAlreadyAsked() {
        let many = (1...8).map { question("Question number \($0) for both", ["Orion", "Lyra"]) }
        XCTAssertEqual(picks(many, page()).count, AskFirst.most)
        XCTAssertFalse(picks(many, page(), waiting: [many[0].text]).contains { $0.question.text == many[0].text })
        XCTAssertEqual(picks(many, page()).first?.reasons, ["Orion and Lyra both need this"])
    }

    func testAskingInAMeetingPutsItFirstInTheBrief() {
        let start = Date().addingTimeInterval(3600), id = MeetingBrief.id("Orion planning", start)
        AskAt.set("Is the holiday cover agreed?", id, true)
        AskAt.set("Is the holiday cover agreed?", id, true)
        XCTAssertEqual(AskAt.questions(id), ["Is the holiday cover agreed?"])
        var p = page()
        p.gaps = ["Who owns the database cutover?"]
        let prep = PrepSheet.build(title: "Orion planning", attendees: ["Marcus Lee"], meetings: [], projects: [p], glossary: [], chosen: "Orion")
        let b = MeetingBrief.build(title: "Orion planning", start: start, attendees: ["Marcus Lee"], prep: prep, pages: [p], meetings: [], jira: { _ in [] },
                                   asked: AskAt.questions(id))
        XCTAssertEqual(b.asks.first?.text, "Is the holiday cover agreed?")
        XCTAssertEqual(b.asks.count, 2)
        AskAt.set("Is the holiday cover agreed?", id, false)
        XCTAssertTrue(AskAt.questions(id).isEmpty)
    }
}

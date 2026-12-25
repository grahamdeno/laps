import XCTest
@testable import RecapLaps

/// 0.11: Today as a conversation. Made-up people and work.
final class TodayTalkTests: XCTestCase {
    private var cal: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "America/New_York")!; return c }
    /// Friday, December 25, 2026, 10:30 in the morning.
    private var now: Date { cal.date(from: DateComponents(year: 2026, month: 12, day: 25, hour: 10, minute: 30))! }

    private func action(_ text: String, owner: String? = nil, mine: Bool? = nil, dueIn days: Int?) -> TodayTalk.Action {
        TodayTalk.Action(item: ActionItem(id: UUID(), text: text, done: false, owner: owner, mine: mine), meetingID: UUID(), meetingTitle: "Orion standup",
                         meetingDate: now.addingTimeInterval(-3 * 86_400), due: days.map { cal.date(byAdding: .day, value: $0, to: now)! }, reason: "For Priya")
    }

    private func topics(_ a: [TodayTalk.Action], _ ahead: [TodayTalk.Ahead] = [], left: Set<String> = []) -> [TodayTalk.Topic] {
        TodayTalk.topics(actions: a, ahead: ahead, left: left, now: now, calendar: cal)
    }

    func testWhatTheUserOwesComesBeforeOtherPeoplesLateWork() {
        let list = topics([action("Get the form approved", owner: "Dana Reyes", dueIn: -1), action("Send the list", mine: true, dueIn: 0),
                           action("Plan the review", mine: true, dueIn: 9)])
        XCTAssertEqual(list.map(\.subject), ["Send the list", "Get the form approved"], "one due later isn't raised while another is due")
        XCTAssertTrue(list[0].say.contains("is due today"))
        XCTAssertTrue(list[1].say.hasPrefix("Dana has"))
    }

    func testWithNothingDueItRaisesTheFirstOnTheList() {
        let list = topics([action("Plan the review", mine: true, dueIn: nil), action("Book a room", mine: true, dueIn: 9)])
        XCTAssertEqual(list.map(\.subject), ["Plan the review"])
        XCTAssertTrue(list[0].say.contains("first on your list"))
        XCTAssertTrue(topics([]).isEmpty)
    }

    func testLateWorkNobodyOwnsIsNeverPinnedOnSomeone() {
        XCTAssertTrue(topics([action("Fix the access", owner: " ", dueIn: -2)]).isEmpty)
    }

    func testAQuestionForAMeetingWithinTheHourComesFirst() {
        let soon = TodayTalk.Ahead(title: "Orion sync", start: now.addingTimeInterval(1800), project: "ORION", questions: ["How much downtime?", "Who approves?"])
        let mine = action("Send the list", mine: true, dueIn: 0)
        XCTAssertEqual(topics([mine], [soon]).map(\.subject), ["How much downtime?", "Send the list"])
        var later = soon
        later.start = now.addingTimeInterval(3 * 3600)
        XCTAssertEqual(topics([mine], [later]).map(\.subject), ["Send the list", "How much downtime?"])
        // Left for tomorrow: the next question takes its place, and a meeting that began asks nothing.
        XCTAssertEqual(topics([mine], [later], left: [TodayTalk.questionID("How much downtime?", "ORION")]).map(\.subject), ["Send the list", "Who approves?"])
        later.start = now.addingTimeInterval(-60)
        XCTAssertEqual(topics([mine], [later]).map(\.subject), ["Send the list"])
    }

    func testTheOpeningSaysOnlyWhatTheRecordsSay() {
        var orion = ProjectStatus(name: "Orion", level: .atRisk, updatedAt: now)
        orion.levelChangedAt = now.addingTimeInterval(-3600)
        let lyra = ProjectStatus(name: "Lyra", level: .offTrack, updatedAt: now)
        let said = TodayTalk.opening(projects: [orion, lyra], why: { $0.name == "Orion" ? "The form is late" : nil }, now: now, calendar: cal)
        XCTAssertEqual(said, "Good morning. Lyra is still off track. Orion is now at risk. The form is late.")
        XCTAssertEqual(TodayTalk.opening(projects: [], why: { _ in nil }, now: now, calendar: cal),
                       "Good morning. Nothing has moved on your projects since yesterday.")
    }

    func testMovingItSkipsTheWeekendAndReadsBackAsThatDay() {
        let next = TodayTalk.nextWorkday(after: now, calendar: cal)
        XCTAssertEqual(next.name, "Monday")
        let read = ActionDue.date(from: next.due, meetingDate: now.addingTimeInterval(-20 * 86_400), calendar: cal)
        XCTAssertEqual(read, cal.date(from: DateComponents(year: 2026, month: 12, day: 28)))
    }

    func testWhatIsSaidCarriesWhatItsAbout() {
        let t = topics([action("Send the list.", mine: true, dueIn: 0)])[0]
        XCTAssertEqual(TodayTalk.question("she has it", about: t), "About \u{201C}Send the list\u{201D}: she has it")
        XCTAssertEqual(TodayTalk.question("what's next?", about: nil), "what's next?")
    }

    @MainActor func testLeftForTomorrowCanBeTakenBackAndEndsWithTheDay() {
        let log = TodayLog()
        log.leave("a-test", "Left", now: now)
        XCTAssertTrue(log.left(now).contains("a-test"))
        XCTAssertFalse(log.left(now.addingTimeInterval(86_400)).contains("a-test"))
        log.undo(log.lines[0])
        XCTAssertTrue(log.lines.isEmpty)
        XCTAssertFalse(log.left(now).contains("a-test"))
        log.did("Nothing changed") {}
        XCTAssertTrue(log.lines.isEmpty, "no line for a change that didn't happen")
    }
}

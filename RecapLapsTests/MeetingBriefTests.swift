import XCTest
@testable import RecapLaps

/// 0.11: the brief going into a meeting. Made-up people and work.
final class MeetingBriefTests: XCTestCase {
    private var cal: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "America/New_York")!; return c }
    private var now: Date { cal.date(from: DateComponents(year: 2026, month: 12, day: 28, hour: 12, minute: 35))! }
    private let room = ["Reyes, Dana", "Marcus Lee", "Priya Shah"]

    private func meeting(_ title: String, daysAgo: Double, actions: [ActionItem] = []) -> Meeting {
        var m = Meeting.new(startedAt: now.addingTimeInterval(-daysAgo * 86_400))
        m.title = title
        m.record = MeetingRecord(decisions: [], openQuestions: [], risks: [], projects: ["Orion"])
        m.actions = actions
        return m
    }

    private func page() -> ProjectStatus {
        var p = ProjectStatus(name: "Orion", updatedAt: now)
        p.gaps = ["When does legal finish the form?"]
        p = StatusBook.apply(.init(level: .atRisk, note: "", changes: [
            .init(action: .add, ref: nil, kind: .milestone, text: "Cutover; Jan 9", heard: nil),
            .init(action: .add, ref: nil, kind: .decision, text: "Copy test moves to January 5", heard: nil)], gaps: p.gaps),
            to: p, meetingID: UUID(), meetingTitle: "Platform sync", date: now.addingTimeInterval(-86_400))
        return p
    }

    private func brief(_ actions: [ActionItem], jira: [JiraItem] = []) -> MeetingBrief {
        let last = meeting("Orion sync", daysAgo: 5, actions: actions)
        let prep = PrepSheet.build(title: "Orion sync", attendees: room, meetings: [last], projects: [page()], glossary: [])
        return MeetingBrief.build(title: "Orion sync", start: now.addingTimeInterval(1500), attendees: room, prep: prep, pages: [page()], meetings: [last],
                                  jira: { _ in jira }, answers: { _, _ in ["Owen Clark", "Dana Reyes"] }, now: now, calendar: cal)
    }

    private func item(_ text: String, owner: String? = nil, due: String? = nil, mine: Bool? = nil) -> ActionItem {
        ActionItem(id: UUID(), text: text, done: false, owner: owner, due: due, mine: mine)
    }

    @MainActor func testEveryTickedQuestionAnswersTheTapAndCanBeTakenBack() {
        let store = MeetingStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        store.saveProject(page())
        var b = MeetingBrief(title: "Orion sync", start: Date().addingTimeInterval(600), projects: ["Orion"], room: room)
        let onPage = MeetingBrief.Line(id: "1", text: "When does legal finish the form?", detail: ""), loose = MeetingBrief.Line(id: "2", text: "Is the room booked for the demo?", detail: "")
        b.asks = [onPage, loose]
        for l in b.asks {
            XCTAssertFalse(store.wasAsked(l, b))
            store.setAsked(l, b, true)
            XCTAssertTrue(store.wasAsked(l, b), l.text)
            UndoCenter.shared.undoLatest()
            XCTAssertFalse(store.wasAsked(l, b), "Undo takes the tick off")
            store.setAsked(l, b, true)
            store.setAsked(l, b, false)
            XCTAssertFalse(store.wasAsked(l, b), "so does a second tap")
        }
        XCTAssertEqual(store.project(named: "Orion")?.gapState("When does legal finish the form?"), nil)
        // A tick belongs to its own meeting; the next one the same day says when it was asked.
        let later = MeetingBrief(title: "Orion review", start: Date().addingTimeInterval(9000), projects: ["Orion"], room: room)
        store.setAsked(onPage, b, true)
        XCTAssertFalse(store.wasAsked(onPage, later))
        XCTAssertTrue(store.askedEarlier(onPage, later)?.hasPrefix("Asked at ") == true)
        XCTAssertNil(store.askedEarlier(onPage, b))
        UndoCenter.shared.undoLatest()
        XCTAssertFalse(store.wasAsked(onPage, b))
        XCTAssertNil(store.askedEarlier(onPage, later))
    }

    func testTeamsOrMailIsKeptForEachPerson() {
        let saved = UserDefaults(suiteName: UUID().uuidString)!
        TellWay.set("Dana Reyes", byTeams: false, saved: saved)
        XCTAssertFalse(TellWay.byTeams("Reyes, Dana", saved: saved))
        XCTAssertTrue(TellWay.byTeams("Ravi Shah", saved: saved))
        TellWay.set("Dana Reyes", byTeams: true, saved: saved)
        XCTAssertTrue(TellWay.byTeams("Dana Reyes", saved: saved))
    }

    func testItHoldsOnlyWhatFitsTheMeeting() {
        let b = brief([item("Send Priya the vendor list", due: "Dec 28", mine: true), item("Get the form approved", owner: "Dana R.", due: "Dec 24"),
                       item("Book a room", mine: true), item("Tune the search", owner: "Ravi Patel")])
        XCTAssertEqual(b.between.map(\.text), ["Get the form approved", "Send Priya the vendor list"], "late first; nothing about people who aren't coming")
        XCTAssertTrue(b.between[0].late)
        XCTAssertEqual(b.between[1].detail, "You owe this to Priya. Due today.")
        XCTAssertEqual(b.asks.map(\.text), ["When does legal finish the form?"])
        XCTAssertTrue(b.asks[0].detail.hasPrefix("For Dana."), "the one who can answer and is coming, not the one who isn't")
        XCTAssertTrue(b.plan.contains { $0.text.hasPrefix("Cutover") && !$0.late })
        XCTAssertTrue(b.since.contains { $0.detail.contains("Decided in Platform sync") })
        XCTAssertEqual(b.opening, "Ask: When does legal finish the form?")
        XCTAssertTrue(b.spoken(b.opening).contains("Get the form approved. Dana owes this."))
        XCTAssertGreaterThan(b.spoken(b.opening).components(separatedBy: "\n\n").count, 1, "each part is a topic of its own")
    }

    func testJiraShowsLateWorkWithItsTypeAndLeavesOutWhatIsDone() {
        let late = JiraItem(key: "ORI-37", summary: "Copy test", type: "Task", status: "To Do", targetEnd: now.addingTimeInterval(-3 * 86_400))
        let done = JiraItem(key: "ORI-38", summary: "Old test", type: "Task", status: "Done", targetEnd: now.addingTimeInterval(-3 * 86_400))
        let far = JiraItem(key: "ORI-39", summary: "Training", type: "Epic", status: "To Do", targetEnd: now.addingTimeInterval(60 * 86_400))
        let lines = brief([], jira: [late, done, far]).plan.filter { $0.id.hasPrefix("j-") }
        XCTAssertEqual(lines.map(\.key), ["ORI-37"])
        XCTAssertEqual(lines.first?.type, "Task")
        XCTAssertEqual(lines.first?.late, true)
    }

    func testAnotherPersonWithTheSameFirstNameIsNotInTheRoom() {
        XCTAssertTrue(MeetingBrief.isHere("Dana", room))
        XCTAssertTrue(MeetingBrief.isHere("Dana R.", room))
        XCTAssertFalse(MeetingBrief.isHere("Dana Cole", room))
        XCTAssertFalse(MeetingBrief.isHere("Dana", room + ["Dana Cole"]), "two Danas: a first name alone can't say which")
    }

    func testTodayTurnsToTheMeetingHalfAnHourBefore() {
        func at(_ minutes: Double) -> UpcomingMeeting { UpcomingMeeting(title: "M\(Int(minutes))", start: now.addingTimeInterval(minutes * 60), end: nil, people: 2) }
        XCTAssertNil(MeetingBrief.focus([at(31)], now: now))
        XCTAssertEqual(MeetingBrief.focus([at(30), at(200)], now: now)?.title, "M30")
        XCTAssertEqual(MeetingBrief.focus([at(-5), at(25)], now: now)?.title, "M25", "the one still ahead")
        XCTAssertNil(MeetingBrief.focus([at(-10)], now: now))
    }

    func testTheRequestSendsShortNamesOnlyWhenAllowed() {
        let b = brief([])
        let on = MeetingBriefPrompt.request(b, sendNames: true).ask
        XCTAssertTrue(on.contains("Dana R.") && on.contains("Marcus L."))
        XCTAssertFalse(on.contains("Reyes") || on.contains("Shah"))
        XCTAssertFalse(MeetingBriefPrompt.request(b, sendNames: false).ask.contains("COMING"))
        XCTAssertNil(MeetingBriefPrompt.parse(" NONE. "))
        XCTAssertEqual(MeetingBriefPrompt.parse("\"Leave with a date.\"\n"), "Leave with a date.")
    }

    func testAfterItEndsTheDayStartsWithWhatItChanged() {
        var m = meeting("Orion sync", daysAgo: 0, actions: [item("A", mine: true), item("B"), item("C")])
        m.summary = "- Done"
        m.endedAt = now.addingTimeInterval(-600)
        m.record = MeetingRecord(decisions: ["One", "Two"], openQuestions: [], risks: [], projects: ["Orion"])
        XCTAssertEqual(TodayTalk.justEnded([m], now: now), "Orion sync left 2 decisions and 3 actions, 1 of them yours.")
        m.endedAt = now.addingTimeInterval(-3 * 3600)
        XCTAssertNil(TodayTalk.justEnded([m], now: now))
    }
}

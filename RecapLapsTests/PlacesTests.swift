import XCTest
@testable import RecapLaps

/// 0.12: the new layout's parts, and the fixes that came with it. Made-up people and work.
final class PlacesTests: XCTestCase {
    private var cal: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "America/New_York")!; return c }
    private func day(_ m: Int, _ d: Int, _ y: Int = 2026, hour: Int = 9) -> Date { cal.date(from: DateComponents(year: y, month: m, day: d, hour: hour))! }

    // MARK: Dates

    func testNextWeekIsTheFridayOfTheWeekAfterThisOne() {
        XCTAssertEqual(ActionDue.date(from: "next week", meetingDate: day(12, 22), calendar: cal), cal.startOfDay(for: day(1, 1, 2027)), "said on a Tuesday")
        XCTAssertEqual(ActionDue.date(from: "next week", meetingDate: day(12, 21), calendar: cal), cal.startOfDay(for: day(1, 1, 2027)), "said on a Monday")
        XCTAssertEqual(ActionDue.date(from: "next week", meetingDate: day(12, 27), calendar: cal), cal.startOfDay(for: day(1, 1, 2027)), "said on a Sunday")
        XCTAssertEqual(ActionDue.date(from: "next week if not solved today", meetingDate: day(12, 22), calendar: cal), cal.startOfDay(for: day(1, 1, 2027)))
        XCTAssertEqual(ActionDue.date(from: "Tuesday next week", meetingDate: day(12, 22), calendar: cal), cal.startOfDay(for: day(12, 29)))
        XCTAssertEqual(ActionDue.typed("next week", now: day(12, 28), meetingDate: day(12, 23), calendar: cal), "Jan 8", "typed words count from today")
        XCTAssertEqual(ActionDue.typed("Jan 5", now: day(12, 28), meetingDate: day(12, 23), calendar: cal), "Jan 5")
        XCTAssertEqual(ActionDue.typed("after the draft", now: day(12, 28), meetingDate: day(12, 23), calendar: cal), "after the draft")
    }

    func testAWrittenDateCountsWithoutASemicolon() {
        XCTAssertEqual(MilestoneOrder.dateWords("Database cutover Jan 9"), "Jan 9")
        XCTAssertEqual(MilestoneOrder.dateWords("Cutover on January 9th"), "January 9th")
        XCTAssertEqual(MilestoneOrder.dateWords("Demo; no date"), nil)
        XCTAssertNil(MilestoneOrder.dateWords("Decommission 2 servers"))
        XCTAssertNil(MilestoneOrder.dateWords("We may 2 more"))
        XCTAssertNil(MilestoneOrder.dateWords("Mar 10:30 check"), "a time isn't a day")
        XCTAssertEqual(ProjectLine.title("Database cutover Jan 9"), "Database cutover")
        XCTAssertEqual(ProjectLine.title("Cutover on January 9."), "Cutover")
        XCTAssertEqual(ProjectLine.title("Pilot; Feb 3"), "Pilot")
        XCTAssertEqual(ProjectLine.title("Jan 9"), "Jan 9", "never empty")
    }

    // MARK: Whose work

    func testWorkByPerson() {
        func a(_ owner: String?, mine: Bool? = nil) -> ActionItem { ActionItem(id: UUID(), text: "x", done: false, owner: owner, mine: mine) }
        let dana = WorkFilter(who: .person("Dana Reyes"))
        XCTAssertTrue(dana.includes(a("dana reyes"), area: nil))
        XCTAssertFalse(dana.includes(a("Marcus"), area: nil))
        XCTAssertTrue(WorkFilter(who: .noOne).includes(a(" "), area: nil))
        XCTAssertFalse(WorkFilter(who: .noOne).includes(a(nil, mine: true), area: nil))
        XCTAssertFalse(WorkFilter(who: .everyone, area: "security").includes(a("Dana"), area: nil))
        let people = WorkFilter.people([("Dana Reyes", false), ("dana reyes", false), ("Marcus", false), ("Pat", true), (nil, false), ("you", false)])
        XCTAssertEqual(people.map(\.name), ["Dana Reyes", "Marcus"])
        XCTAssertEqual(people.map(\.count), [2, 1])
    }

    // MARK: The line

    private func page(_ changes: [StatusBook.Update.Change], on date: Date) -> ProjectStatus {
        StatusBook.apply(.init(level: .onTrack, note: "", changes: changes, gaps: []), to: ProjectStatus(name: "Orion", updatedAt: date),
                         meetingID: UUID(), meetingTitle: "Standup", date: date)
    }
    private func add(_ kind: ProjectStatus.Kind, _ text: String) -> StatusBook.Update.Change { .init(action: .add, ref: nil, kind: kind, text: text, heard: nil) }

    func testTheLineKeepsOneLateDateAndWhatsNext() {
        let now = day(12, 25)
        let p = page([add(.milestone, "Old one Dec 1"), add(.milestone, "Older one Nov 20"), add(.milestone, "Cutover Jan 9"), add(.milestone, "Copy test Jan 5"),
                      add(.milestone, "Someday")], on: day(11, 15))
        var meetings: [Meeting] = []
        for d in [1, 3, 5, 7, 9] { var m = Meeting.new(startedAt: day(12, d)); m.title = "M\(d)"; meetings.append(m) }
        let line = ProjectLine.build(p, meetings: meetings, jira: [], now: now, calendar: cal)
        XCTAssertEqual(line.past.map(\.title), ["M3", "M5", "M7", "M9"], "the last four, oldest first")
        XCTAssertEqual(line.ahead.map(\.text), ["Old one", "Copy test", "Cutover"])
        XCTAssertEqual(line.ahead.map(\.late), [true, false, false])
    }

    func testJiraDatesFillTheLine() {
        let now = day(12, 25)
        let soon = JiraItem(key: "ORI-60", summary: "Training", type: "Epic", status: "To Do", targetEnd: day(1, 20, 2027))
        let old = JiraItem(key: "ORI-61", summary: "Old epic", type: "Epic", status: "To Do", targetEnd: day(10, 1))
        let story = JiraItem(key: "ORI-62", summary: "A story", type: "Story", status: "To Do", targetEnd: day(1, 3, 2027))
        let line = ProjectLine.build(nil, meetings: [], jira: [soon, old, story], now: now, calendar: cal)
        XCTAssertEqual(line.ahead.map(\.key), ["ORI-60"])
    }

    // MARK: Updates

    func testTheMorningCoversTheLastWorkday() {
        XCTAssertEqual(DailyUpdate.start(.morning, now: day(12, 28), calendar: cal), cal.startOfDay(for: day(12, 25)), "Monday looks back to Friday")
        XCTAssertEqual(DailyUpdate.start(.evening, now: day(12, 28), calendar: cal), cal.startOfDay(for: day(12, 28)))
    }

    func testAnUpdateByProjectAndByPerson() {
        let now = day(12, 28, hour: 16)
        let p = page([add(.decision, "Two hours of downtime is fine"), add(.milestone, "Cutover Jan 9")], on: day(12, 28))
        let quiet = ProjectStatus(name: "Vega", updatedAt: now)
        let list = [DailyUpdate.Action(text: "Send the list", owner: "You", due: nil, done: true, projects: ["Orion"]),
                    DailyUpdate.Action(text: "Get a date", owner: "Dana", due: day(12, 30), done: false, projects: ["Orion"]),
                    DailyUpdate.Action(text: "The form", owner: "Dana", due: day(12, 24), done: false, projects: ["Orion"]),
                    DailyUpdate.Action(text: "Own the fix", owner: "", due: nil, done: false, projects: ["Vega"])]
        let parts = DailyUpdate.byProject(.evening, pages: [p, quiet], actions: list, now: now, calendar: cal)
        XCTAssertEqual(parts[0].rows.filter { $0.head == .done }.map(\.text), ["Send the list", "Decided: Two hours of downtime is fine"])
        XCTAssertEqual(parts[0].rows.filter { $0.head == .now }.map(\.text), ["Get a date"])
        XCTAssertEqual(parts[0].rows.filter { $0.head == .blocked }.map { "\($0.text): \($0.note)" }, ["The form: Dana, 4 days late"])
        XCTAssertEqual(parts[1].rows.map(\.head), [.undated], "work with no date isn't said to be under way")
        XCTAssertEqual(parts[0].unconfirmed, 2, "heard once isn't confirmed")
        let text = DailyUpdate.text(.evening, parts: parts + [.init(name: "Altair", rows: [])], now: now)
        XCTAssertTrue(text.contains("Decided: Two hours of downtime is fine (not confirmed)"))
        XCTAssertTrue(text.contains("Altair\n- Nothing heard"))
        XCTAssertEqual(DailyUpdate.byPerson(.evening, actions: list, now: now, calendar: cal).map(\.name), ["You", "Dana", "Nobody yet"])
    }

    // MARK: New action

    func testANewActionReadsWhoWhenAndWhichProject() {
        let orion = ProjectStatus(name: "Orion", updatedAt: day(12, 1))
        let people = ["Dana Reyes", "Marcus Lee", "Sam Ortiz", "Sam Cole"]
        XCTAssertEqual(NewActionDraft.read("Ask Dana for a date on Orion by Wednesday", people: people, projects: [orion]),
                       NewActionDraft(owner: "Dana Reyes", due: "Wednesday", project: "Orion"))
        XCTAssertNil(NewActionDraft.read("Ask Sam for the list", people: people, projects: []).owner, "two Sams: it doesn't guess")
        XCTAssertEqual(NewActionDraft.read("Ask Sam Cole for the list Jan 5", people: people, projects: []), NewActionDraft(owner: "Sam Cole", due: "Jan 5", project: nil))
        XCTAssertTrue(NewActionDraft.message("Ask Dana to confirm the review date.", to: "Dana Reyes", due: "Friday").contains("Hi Dana,\n\nCould you confirm the review date by Friday?"))
        XCTAssertFalse(NewActionDraft.message("Confirm it by Friday", to: nil, due: "Friday").contains("Friday by Friday"))
    }

    // MARK: Deciding once

    @MainActor func testKeepingWhenAMeetingEndsIsTheOnlyTimeItsAsked() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = MeetingStore(directory: dir)
        var m = Meeting.new()
        m.title = "Standup"
        let kept = ActionItem(id: UUID(), text: "Send the list", done: false, mine: true), no = ActionItem(id: UUID(), text: "Lunch", done: false, mine: true)
        m.actions = [kept, no]
        store.save(m)
        XCTAssertEqual(Inbox.needYou(store.inbox), 2)
        store.keepActions(m.id, dropping: [no.id])
        XCTAssertEqual(Inbox.needYou(store.inbox), 0)
        XCTAssertEqual(store.meeting(m.id)?.actions?.count, 2, "dropped, not deleted")
        UndoCenter.shared.undoLatest()
        XCTAssertEqual(Inbox.needYou(store.inbox), 2)
        XCTAssertNil(store.meeting(m.id)?.actions?[1].dismissed)
    }

    // MARK: The settling

    func testSettlingGoesOneProjectAtATimeWithTheStatusApart() {
        var orion = page([add(.decision, "Two hours of downtime is fine")], on: day(12, 28))
        orion.proposals.removeAll { $0.action == .status }
        var vega = ProjectStatus(name: "Vega", updatedAt: day(12, 1))
        vega.level = .onTrack
        let meetingID = UUID()
        vega = StatusBook.apply(.init(level: .atRisk, note: "The copy failed.", changes: [add(.risk, "Copy failed")], gaps: []), to: vega,
                                meetingID: meetingID, meetingTitle: "Review", date: day(12, 28))
        var m = Meeting.new(startedAt: day(12, 28))
        m.id = meetingID
        m.record = MeetingRecord(decisions: [], openQuestions: [], risks: [], projects: ["Vega"])
        let onVega = ActionItem(id: UUID(), text: "Find the cause", done: false, mine: true)
        var other = ActionItem(id: UUID(), text: "Book a room", done: false, mine: true)
        other.project = "Nowhere"
        let acts = [(meeting: m, item: onVega), (meeting: m, item: other)]
        let all = Settle.steps(.all, projects: [orion, vega], actions: acts)
        XCTAssertEqual(all.map(\.project), ["Vega", "Orion", nil], "a project whose status may move comes first; the rest last")
        XCTAssertNotNil(all[0].status)
        XCTAssertFalse(all[0].others.contains { $0.action == .status })
        XCTAssertEqual(all[0].actions.map(\.item.text), ["Find the cause"])
        XCTAssertEqual(Settle.steps(.meeting(meetingID), projects: [orion, vega], actions: acts).map(\.project), ["Vega", nil])
        XCTAssertEqual(Settle.steps(.project("Orion"), projects: [orion, vega], actions: acts).map(\.project), ["Orion"])
    }

    @MainActor func testSeveralChangesFromOneTapAreOneUndo() {
        var log: [String] = []
        let c = UndoCenter()
        c.record("Before") { log.append("before") }
        c.together("Both") {
            c.record("A") { log.append("a") }
            c.record("B") { log.append("b") }
        }
        XCTAssertEqual(c.recent.map(\.label), ["Both", "Before"])
        c.undoLatest()
        XCTAssertEqual(log, ["b", "a"], "the latest first")
        c.together("Nothing") {}
        XCTAssertEqual(c.recent.map(\.label), ["Before"])
    }

    func testTheTeamsLinkKeepsTheWords() {
        let url = TeamsLink.chat(to: "dana@example.com", message: "Hi Dana,\n\n1 + 1 & more?")
        XCTAssertEqual(url?.host, "teams.microsoft.com")
        XCTAssertTrue(url?.absoluteString.contains("1%20%2B%201%20%26%20more") == true, url?.absoluteString ?? "")
        XCTAssertNil(TeamsLink.chat(to: "Dana", message: "x"))
    }

    // MARK: Finding

    func testFindShowsTheSentenceThatMatches() {
        XCTAssertEqual(Finder.sentence("We looked at the plan. Legal wants the form first. Then we left.", for: "form"), "Legal wants the form first.")
        XCTAssertEqual(Finder.sentence("- The form needs approval\n- Lunch", for: "form"), "The form needs approval", "no list mark")
        XCTAssertNil(Finder.sentence("Nothing here.", for: "form"))
        XCTAssertNil(Finder.sentence("anything", for: "  "))
    }
}

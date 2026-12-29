import XCTest
@testable import RecapLaps

/// An action, talked through (0.50). All names and projects are made up.
@MainActor
final class WorkSheetTests: XCTestCase {
    private func store() -> (MeetingStore, ActionItem, ActionItem) {
        let s = MeetingStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        s.setPeople([Person(name: "Ravi Shah", role: ""), Person(name: "Kim Park", role: "")])
        var p = ProjectStatus(name: "Orion", updatedAt: Date())
        p.gaps = ["How long does going back take?"]
        s.saveProject(p)
        var m = Meeting.new(startedAt: Date().addingTimeInterval(-3600))
        m.title = "Orion sync"; m.endedAt = Date().addingTimeInterval(-1800); m.summary = "- The copy test failed"
        m.record = MeetingRecord(decisions: [], openQuestions: [], risks: [], projects: ["Orion"])
        let mine = ActionItem(id: UUID(), text: "Write the rollback plan", done: false, mine: true)
        var his = ActionItem(id: UUID(), text: "Run the copy test again", done: false); his.owner = "Ravi Shah"
        m.actions = [mine, his]
        s.save(m)
        s.importJira([JiraItem(key: "ORION-44", summary: "Rollback plan", type: "Story", status: "To Do")], source: "Sample")
        return (s, mine, his)
    }
    private func sheet(_ a: ActionItem, _ s: MeetingStore) -> TalkSheet {
        var w = TalkSheet(id: a.id, meetingID: s.keptMeetings[0].id, project: "Orion", title: a.text)
        w.known = [.init(text: "Kim did the last one", from: "Orion sync")]
        w.open = [.init(text: "We go back the same day", who: "Ravi Shah", assumed: true), .init(text: "How long does going back take?", who: "Ravi Shah")]
        return w
    }
    private let body = """
        "known": [{"text": "Kim did the last one", "from": "Orion sync"}, {"text": ""}], "open": [{"text": "How long does it take to go back?", "who": "Ravi", "assumed": false}, {"text": "Who decides?", "who": "Somebody Else"}],
        "days": [{"date": "2027-01-19", "text": "Cutover"}, {"date": "soon", "text": "No"}], "done_when": ["Kim has practiced it"], "edits": [{"set": "ORION-44", "field": "Target end", "to": "2027-01-12"}, {"set": "NOPE-1", "field": "Status", "to": "Done"}]
        """

    func testReadsOnlyWhatIsInTheRecords() throws {
        let (s, mine, _) = store()
        let r = s.sheetRecords([(item: mine, meeting: s.keptMeetings[0])])
        XCTAssertTrue(r.text.contains("Write the rollback plan"))
        XCTAssertTrue(r.keys.contains("ORION-44"))
        let made = try XCTUnwrap(WorkSheetPrompt.read("{\"sheets\": [{\"action\": \"A1\", \(body)}, {\"action\": \"A7\", \(body)}]}", sheets: r.sheets, book: s.jira, keys: r.keys, person: s.sheetPerson, now: JiraBook.day("2027-01-04")!))
        XCTAssertEqual(made.count, 1)
        XCTAssertEqual(made[0].id, mine.id)
        XCTAssertEqual(made[0].known.count, 1)
        XCTAssertEqual(made[0].open.map(\.who), ["Ravi Shah", ""])
        XCTAssertEqual(made[0].days.map(\.date), ["2027-01-19"])
        XCTAssertEqual(made[0].edits.map(\.key), ["ORION-44"])
        XCTAssertNil(WorkSheetPrompt.read("Sorry", sheets: r.sheets, book: s.jira, keys: r.keys, person: s.sheetPerson))
    }

    func testTalkAddsAndUndoTakesOnlyThatBack() throws {
        let (s, mine, _) = store()
        var was = sheet(mine, s); was.open[1].askIn = "x|1"
        s.keepSheets([was])
        let made = try XCTUnwrap(WorkSheetPrompt.readTalk("{\"say\": \"Good.\", \"ask\": \"Who decides?\", \"answers\": [\"Kim\", \"Me\"], \"sheet\": {\(body)}}", you: "Kim practices it", was: was, book: s.jira, keys: ["ORION-44"], person: s.sheetPerson))
        XCTAssertEqual(made.talk.count, 1)
        XCTAssertTrue(made.talk[0].added.contains("Done when: Kim has practiced it"))
        XCTAssertEqual(made.open.first?.askIn, "x|1", "Who was asked is kept when the words change a little")
        s.changeSheet(made, "Added")
        let undo = try XCTUnwrap(UndoCenter.shared.recent.first)
        s.editSheet(mine.id, "Later") { $0.known.append(.init(text: "Said later", from: "You")) }
        UndoCenter.shared.undo(undo.id)
        let now = try XCTUnwrap(s.sheet(mine.id))
        XCTAssertTrue(now.doneWhen.isEmpty)
        XCTAssertTrue(now.known.contains { $0.text == "Said later" })
        XCTAssertTrue(now.open.contains { $0.text == "We go back the same day" })
        XCTAssertEqual(now.talk.count, 1)
    }

    func testAReplyWithoutASheetNeverEmptiesIt() throws {
        let (s, mine, _) = store()
        let was = sheet(mine, s)
        for r in ["{\"say\": \"Fine.\"}", "{\"say\": \"Fine.\", \"sheet\": {}}"] {
            let made = try XCTUnwrap(WorkSheetPrompt.readTalk(r, you: "Hi", was: was, book: s.jira, keys: [], person: s.sheetPerson))
            XCTAssertEqual(made.known, was.known)
            XCTAssertEqual(made.open, was.open)
        }
    }

    func testAPartialReplyChangesOnlyWhatItHas() throws {
        let (s, mine, _) = store()
        let was = sheet(mine, s)
        let made = try XCTUnwrap(WorkSheetPrompt.readTalk("{\"say\": \"Fine.\", \"sheet\": {\"known\": [{\"text\": \"One new thing\"}]}}", you: "Hi", was: was, book: s.jira, keys: [], person: s.sheetPerson))
        XCTAssertEqual(made.known.map(\.text), ["One new thing"])
        XCTAssertEqual(made.open, was.open)
    }

    func testTwoQuestionsAlikeStayTwo() throws {
        let (s, mine, _) = store()
        var was = sheet(mine, s)
        was.open = [.init(text: "How long does going back take?", who: "Ravi Shah")]
        let made = try XCTUnwrap(WorkSheetPrompt.readTalk("{\"say\": \"Fine.\", \"sheet\": {\"open\": [{\"text\": \"How long does the copy take?\"}, {\"text\": \"How long does going back take?\"}]}}", you: "Hi", was: was, book: s.jira, keys: [], person: s.sheetPerson))
        XCTAssertEqual(Set(made.open.map(\.id)).count, 2)
        XCTAssertEqual(made.open[1].id, was.open[0].id)
        XCTAssertEqual(made.waiting(for: "How long does going back take?")?.id, was.open[0].id)
    }

    func testWhatWasAnsweredMeanwhileStays() throws {
        let (s, mine, _) = store()
        let was = sheet(mine, s)
        var made = was; made.doneWhen = ["Kim has practiced it"]
        var now = was; now.answer(was.open[1].id, "About four hours", from: "You")
        let out = now.taking(made, from: was)
        XCTAssertEqual(out.doneWhen, ["Kim has practiced it"])
        XCTAssertTrue(out.known.contains { $0.text == "About four hours" })
        XCTAssertEqual(out.missing.count, 0)
        // The same between two devices.
        made.changedAt = Date().addingTimeInterval(60)
        let both = TalkSheet.both(now, made, base: was)
        XCTAssertEqual(both.missing.count, 0)
        XCTAssertEqual(both.doneWhen, ["Kim has practiced it"])
    }

    func testWhatToAskOnePerson() {
        let (s, mine, his) = store()
        s.keepSheets([sheet(mine, s)])
        XCTAssertEqual(s.toAsk("Ravi Shah").map(\.open.count), [2])
        XCTAssertTrue(s.toAsk("Kim Park").isEmpty)
        XCTAssertEqual(s.unworked("Ravi Shah").map(\.item.id), [his.id])
        s.setAction(meetingID: s.keptMeetings[0].id, actionID: mine.id, done: true)
        XCTAssertTrue(s.toAsk("Ravi Shah").isEmpty, "Nothing to ask for something done")
    }

    func testAnAnswerFillsTheSheetAndTheProject() {
        let (s, mine, _) = store()
        s.keepSheets([sheet(mine, s)])
        let a = HeardAnswer(meetingID: s.keptMeetings[0].id, meetingTitle: "Orion sync", question: "How long does going back take?", project: "Orion", answered: true, answer: "About four hours")
        s.changeWork { $0.answers = [a] }
        XCTAssertEqual(s.answers(from: "Ravi Shah").count, 1)
        s.keepAnswer(a)
        XCTAssertTrue(s.sheet(mine.id)?.known.contains { $0.text == "About four hours" } ?? false)
        XCTAssertEqual(s.sheet(mine.id)?.missing.count, 0)
        XCTAssertTrue(s.project(named: "Orion")?.openGaps.isEmpty ?? false)
        UndoCenter.shared.undoLatest()
        XCTAssertEqual(s.sheet(mine.id)?.missing.count, 1)
    }

    func testAskedInAMeetingOnAnyDevice() throws {
        let (s, mine, _) = store()
        s.keepSheets([sheet(mine, s)])
        let start = Date().addingTimeInterval(3600), up = UpcomingMeeting(title: "Orion sync", start: start, end: nil, people: 2, attendees: ["Ravi Shah"])
        s.askThere(s.toAsk("Ravi Shah"), at: up)
        XCTAssertEqual(s.sheet(mine.id)?.open.compactMap(\.askIn).count, 2)
        // Another device knows only the sheet.
        for q in AskAt.questions(MeetingBrief.id(up.title, up.start)) { AskAt.set(q, MeetingBrief.id(up.title, up.start), false) }
        var m = Meeting.new(startedAt: start.addingTimeInterval(120)); m.title = "Orion sync"
        XCTAssertTrue(s.questionsFor(m).contains { $0.text == "We go back the same day" })
    }

    func testKeptMergedAndForgotten() throws {
        let (s, mine, _) = store()
        let a = sheet(mine, s)
        let back = try JSONDecoder().decode(TalkSheet.self, from: JSONEncoder().encode(a))
        XCTAssertEqual(back.known, a.known); XCTAssertEqual(back.open, a.open)
        let odd = try JSONDecoder().decode(TalkSheet.self, from: Data("{\"id\": \"\(UUID())\", \"meetingID\": \"\(UUID())\", \"known\": [{\"text\": \"One\"}, 4], \"open\": \"no\"}".utf8))
        XCTAssertEqual(odd.known.map(\.text), ["One"])
        var b = a; b.changedAt = a.changedAt.addingTimeInterval(-60); b.talk = [.init(you: "Hi")]; b.known.append(.init(text: "Only here"))
        XCTAssertTrue(TalkSheet.both(a, b).known.contains { $0.text == "Only here" })
        s.keepSheets([a])
        var w = s.work; w.forget(a.meetingID)
        XCTAssertTrue(w.sheets.isEmpty)
    }
}

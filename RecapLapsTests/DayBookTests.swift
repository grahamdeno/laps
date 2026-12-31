import XCTest
@testable import RecapLaps

/// Today, worked through (0.49). All names and projects are made up.
@MainActor
final class DayBookTests: XCTestCase {
    private let cal = Calendar.current
    private func at(_ h: Int, _ day: Int = 0) -> Date { cal.date(bySettingHour: h, minute: 0, second: 0, of: Date().addingTimeInterval(Double(day) * 86_400))! }

    private func store() -> MeetingStore {
        let s = MeetingStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        s.setPeople([Person(name: "Ravi Shah", role: ""), Person(name: "Dana Reyes", role: ""), Person(name: "Kim Park", role: "")])
        var p = ProjectStatus(name: "Orion", updatedAt: Date())
        p.level = .atRisk
        p.items = [.init(id: UUID(), kind: .milestone, text: "Cutover Jan 8", heardCount: 1, confirmed: true, closed: false, sources: [], updatedAt: Date(), roamOwner: "Ravi Shah")]
        p.gaps = ["Did the copy test pass?"]
        s.saveProject(p)
        s.saveProject(ProjectStatus(name: "Lyra", updatedAt: Date()))
        var m = Meeting.new(startedAt: Date().addingTimeInterval(-3600))
        m.title = "Orion sync"; m.endedAt = Date().addingTimeInterval(-1800); m.summary = "- The copy test failed"
        m.record = MeetingRecord(decisions: [], openQuestions: [], risks: [], projects: ["Orion"])
        m.actions = [ActionItem(id: UUID(), text: "Send Dana the vendor list", done: false, mine: true)]
        s.save(m)
        var j = JiraItem(key: "ORION-31", summary: "Copy test", type: "Story", status: "To Do")
        j.targetEnd = Date().addingTimeInterval(5 * 86_400)
        s.importJira([j], source: "Sample")
        return s
    }

    private func reply(_ day: String, _ more: String = "") -> String {
        """
        {"changed": ["Ravi said the copy test failed."], "known": [], "plan": "", "say": [{"project": "Orion", "line": "It moves."}, {"project": "Made up", "line": "No."}],
         "matters": [{"refs": ["M1", "ORION-31", "M9"], "title": "Pick a new cutover date", "line": "It can't hold", "choices": [
           {"label": "wrong words", "date": "\(day)", "why": "free then", "best": true, "edits": [{"set": "ORION-31", "field": "Target end", "to": "\(day)"}, {"set": "NOPE-1", "field": "Status", "to": "Done"}]},
           {"label": "Too early", "date": "2020-01-01"}, {"label": "Somebody", "who": "Nobody Known"}], "unknown": "Did it pass?", "ask_who": "ravi", "minutes": 4,
           "how": [{"label": "HEARD", "text": "It failed", "from": "Ravi", "meeting": "N1"}], "tell": [{"who": "Leaders", "words": "It is {date} now."}, {"who": "Dana", "words": "Hi"}], "same": null, "team": ["Sprint 5"]},
           {"refs": ["A1"], "title": "Send Dana the vendor list", "line": "She waits"}, {"refs": ["M1"], "title": "Taken already", "line": ""}, {"refs": ["Z4"], "title": "Not in the records", "line": ""}]}\(more)
        """
    }

    private func run(_ s: MeetingStore) throws -> (DayRun, Date) {
        let day = BackPlan.workday(Date(), 8, cal)
        let r = try XCTUnwrap(DayPrompt.read(reply(JiraBook.dayText(day)), facts: s.dayFacts(), book: s.jira, known: s.dayPeople))
        s.changeWork { $0.days = [r] }
        return (r, day)
    }

    func testOnlyWhatTheRecordsHoldComesThrough() throws {
        let s = store(), (r, day) = try run(s)
        XCTAssertEqual(r.matters.map(\.title), ["Pick a new cutover date", "Send Dana the vendor list"])
        XCTAssertEqual(r.say.map(\.project), ["Orion"])
        let m = r.matters[0]
        XCTAssertEqual(m.refs.map(\.kind), ["date", "ticket"])
        // The past date and the unknown person are gone, the day's words are its own, and so is a ticket nobody gave it.
        XCTAssertEqual(m.choices.map(\.label), [day.formatted(.dateTime.month(.wide).day())])
        XCTAssertEqual(m.choices[0].edits.map(\.key), ["ORION-31"])
        XCTAssertEqual(m.askWho, "Ravi Shah")
        XCTAssertEqual(m.tell.map(\.who), ["Leaders", "Dana Reyes"])
        XCTAssertNotNil(m.how[0].meeting)
        XCTAssertNil(DayPrompt.read("Sorry, no.", facts: s.dayFacts(), book: s.jira, known: []))
    }

    func testTheFactsHoldHandlesAndShortNamesOnly() {
        let s = store(), f = s.dayFacts()
        XCTAssertEqual(f.refs["M1"]?.kind, "date")
        XCTAssertEqual(f.refs["A1"]?.kind, "action")
        XCTAssertEqual(f.refs["Q1"]?.id, "Did the copy test pass?")
        XCTAssertTrue(f.text.contains("Ravi S."))
        XCTAssertFalse(f.text.contains("Ravi Shah"))
    }

    func testWhatIsNotFollowedStaysOut() throws {
        let s = store()
        _ = try run(s)
        XCTAssertEqual(s.liveMatters().count, 2)
        s.setFollow(.nothing, for: "Orion")
        XCTAssertTrue(s.dayFacts().projects.values.allSatisfy { $0 != "Orion" })
        XCTAssertTrue(s.liveMatters().allSatisfy { $0.project != "Orion" })
        XCTAssertTrue(s.sayable().allSatisfy { $0.project != "Orion" })
    }

    func testChoosingADateMovesItAndStaysUntilPeopleKnow() throws {
        let s = store(), (r, day) = try run(s), m = r.matters[0]
        s.settle(m, m.choices[0])
        XCTAssertTrue(s.project(named: "Orion")?.items[0].text.contains(ActionDue.words(day)) ?? false)
        XCTAssertEqual(s.work.matterMark(m.id)?.state, "settled")
        // Jira isn't touched by it.
        XCTAssertTrue(s.jira.changes.isEmpty)
        XCTAssertTrue(s.liveMatters().contains { $0.id == m.id })
        s.toldThem(m, m.tell[0], words: "It moved.")
        XCTAssertEqual(s.work.told.map(\.to), ["Leaders"])
        XCTAssertTrue(s.liveMatters().contains { $0.id == m.id })
        s.toldThem(m, m.tell[1], words: "Hi")
        XCTAssertFalse(s.liveMatters().contains { $0.id == m.id })
        UndoCenter.shared.undo(UndoCenter.shared.recent[0].id)
        XCTAssertTrue(s.liveMatters().contains { $0.id == m.id })
        XCTAssertEqual(s.work.told.count, 1)
    }

    func testOneUndoTakesBackAChoice() throws {
        let s = store(), (r, _) = try run(s), m = r.matters[0]
        s.settle(m, m.choices[0])
        UndoCenter.shared.undo(UndoCenter.shared.recent[0].id)
        XCTAssertEqual(s.project(named: "Orion")?.items[0].text, "Cutover Jan 8")
        XCTAssertEqual(s.work.matterMark(m.id)?.state ?? "", "")
        XCTAssertTrue(s.liveMatters().contains { $0.id == m.id })
    }

    func testDoneElsewhereIsDoneHereAndNotTodayComesBack() throws {
        let s = store(), (r, _) = try run(s), m = r.matters[1]
        s.putOff(m)
        XCTAssertFalse(s.liveMatters().contains { $0.id == m.id })
        XCTAssertTrue(DayRules.live(s.dayRun, marks: s.work.matters, today: TodayLog.day(at(9, 1)), open: { _ in true }).contains { $0.id == m.id })
        var k = MatterMark(id: "x"); k.putOff = ["1", "2", "2"]
        XCTAssertFalse(k.isStuck)
        k.putOff.append("3")
        XCTAssertTrue(k.isStuck)
        UndoCenter.shared.undo(UndoCenter.shared.recent[0].id)
        let a = try XCTUnwrap(m.ref("action")), id = try XCTUnwrap(UUID(uuidString: a.id))
        s.setAction(meetingID: try XCTUnwrap(a.meeting), actionID: id, done: true)
        XCTAssertFalse(s.liveMatters().contains { $0.id == m.id })
    }

    func testAChoiceChangesOnlyWhatItNames() throws {
        let s = store(), day = JiraBook.dayText(BackPlan.workday(Date(), 8, cal))
        func one(_ f: String) -> DayRun? { DayPrompt.read("{\"matters\": [{\"refs\": [\"M1\", \"A1\"], \"title\": \"Send it\", \"choices\": [{\"label\": \"x\", \"date\": \"\(day)\"\(f)}]}]}", facts: s.dayFacts(), book: s.jira, known: s.dayPeople) }
        XCTAssertEqual(one("")?.matters[0].choices.count, 0)
        let r = try XCTUnwrap(one(", \"for\": \"A1\""))
        XCTAssertEqual(r.matters[0].choices[0].ref?.kind, "action")
        s.changeWork { $0.days = [r] }
        s.settle(r.matters[0], r.matters[0].choices[0])
        XCTAssertEqual(s.project(named: "Orion")?.items[0].text, "Cutover Jan 8")
        XCTAssertNotNil(s.keptMeetings[0].actions?[0].due)
    }

    func testDecideLaterComesBackTheSameDayAndDoesNotCount() throws {
        let s = store(), (r, _) = try run(s), m = r.matters[0]
        s.hide(m, until: Date().addingTimeInterval(1800))
        XCTAssertFalse(s.liveMatters().contains { $0.id == m.id })
        XCTAssertTrue(DayRules.live(s.dayRun, marks: s.work.matters, today: "x", now: Date().addingTimeInterval(3600), open: { _ in true }).contains { $0.id == m.id })
        XCTAssertEqual(s.work.matterMark(m.id)?.putOff, [])
    }

    func testAnOldAnswerDoesNotStickToANewerRun() throws {
        let s = store(), (r, _) = try run(s), m = r.matters[0]
        s.changeWork { $0.mark(m) { $0.state = "settled"; $0.told = ["Leaders"]; $0.date = "2020-01-01" } }
        XCTAssertEqual(s.work.matterMark(m.id)?.state, "settled")
        var n = r; n.id = UUID(); n.madeAt = Date().addingTimeInterval(60)
        s.changeWork { $0.days.append(n) }
        XCTAssertEqual(s.work.matterMark(m.id)?.state, "")
        XCTAssertEqual(s.work.matterMark(m.id)?.told, [])
    }

    func testTwoDevicesKeepEveryoneTold() {
        var a = MatterMark(id: "m", state: "settled"), b = a
        a.told = ["Leaders"]; b.told = ["Dana Reyes"]; b.putOff = ["1"]
        XCTAssertEqual(Set(MatterMark.both(a, b).told), ["Leaders", "Dana Reyes"])
        XCTAssertEqual(MatterMark.both(a, b).putOff, ["1"])
    }

    func testNoAddressOrWholeNameGoes() {
        XCTAssertEqual(store().shortNames("Dana Reyes, dana@example.com"), "Dana R., (address)")
    }

    func testDroppedStaysDroppedUntilItIsBroughtUpAgain() {
        let m = Matter(id: "m-a", refs: [.init(kind: "risk", id: "a")])
        var r = DayRun(); r.madeAt = Date().addingTimeInterval(-60); r.matters = [m]
        let k = MatterMark(id: "m-a", state: "dropped")
        XCTAssertTrue(DayRules.live(r, marks: [k], today: "x", open: { _ in true }).isEmpty)
        r.madeAt = Date().addingTimeInterval(60)
        XCTAssertEqual(DayRules.live(r, marks: [k], today: "x", open: { _ in true }).count, 1)
    }

    func testWhenItWorksThingsThrough() {
        XCTAssertTrue(DayRules.isDue(last: nil, tried: nil, fresh: true, today: 0, now: at(9)))
        // A try that failed waits like any other, and four a day is the most.
        XCTAssertFalse(DayRules.isDue(last: nil, tried: at(9).addingTimeInterval(-60), fresh: true, today: 1, now: at(9)))
        XCTAssertFalse(DayRules.isDue(last: nil, tried: at(8), fresh: true, today: 4, now: at(10)))
        // Last evening's work opens the morning when nothing is new.
        XCTAssertTrue(DayRules.isDue(last: at(18, -1), tried: at(18, -1), fresh: false, today: 0, now: at(8)))
        XCTAssertFalse(DayRules.isDue(last: at(6), tried: at(6), fresh: false, today: 1, now: at(10)))
        XCTAssertFalse(DayRules.isDue(last: at(18, -1), tried: at(18, -1), fresh: false, today: 0, now: at(8), onlyNew: true))
        XCTAssertTrue(DayRules.isDue(last: at(18, -1), tried: at(18, -1), fresh: true, today: 0, now: at(8)))
        XCTAssertFalse(DayRules.isDue(last: at(8), tried: at(8), fresh: true, today: 1, now: at(14)))
        XCTAssertTrue(DayRules.isDue(last: at(8), tried: at(8), fresh: true, today: 1, now: at(17)))
        XCTAssertEqual(DayMoment.now(at(8), had: false, next: at(10)), .morning)
        XCTAssertEqual(DayMoment.now(at(11), had: true, next: at(14)), .between)
        XCTAssertEqual(DayMoment.now(at(17), had: true, next: nil), .evening)
        XCTAssertEqual(DayMoment.now(at(17), had: true, next: at(18)), .between)
    }

    func testWhatAMeetingAnswered() {
        let s = store(), m = s.keptMeetings[0]
        let list = DayPrompt.readAnswers("{\"answers\": [{\"q\": 1, \"answered\": true, \"answer\": \"Ravi: it passed\", \"quote\": \"it passed\"}, {\"q\": 2, \"answered\": false, \"answer\": \"\", \"quote\": \"\"}, {\"q\": 7, \"answered\": true, \"answer\": \"x\"}]}",
                                         questions: [("Did the copy test pass?", "Orion"), ("Who can undo it?", "Orion")], meeting: m)
        XCTAssertEqual(list.map(\.answered), [true, false])
        s.changeWork { $0.answers = list }
        XCTAssertEqual(s.openAnswers().count, 2)
        s.keepAnswer(list[0])
        XCTAssertEqual(s.project(named: "Orion")?.gapState("Did the copy test pass?")?.answer, "Ravi: it passed")
        s.dropAnswer(list[1])
        XCTAssertTrue(s.openAnswers().isEmpty)
        UndoCenter.shared.undo(UndoCenter.shared.recent[0].id)
        XCTAssertEqual(s.openAnswers().count, 1)
    }

    func testItIsKeptMergedAndForgotten() throws {
        let s = store(), (r, _) = try run(s)
        s.putOff(r.matters[1])
        let back = try MeetingStore.decoder.decode(WorkBook.self, from: MeetingStore.encoder.encode(s.work))
        XCTAssertEqual(back.days.first?.matters.map(\.id), r.matters.map(\.id))
        XCTAssertEqual(back.matters.count, 1)
        XCTAssertTrue(try MeetingStore.decoder.decode(WorkBook.self, from: Data("{\"runs\": []}".utf8)).days.isEmpty)
        var other = WorkBook(); other.days = [DayRun()]; other.updatedAt = Date()
        XCTAssertEqual(WorkBook.merge(mine: s.work, theirs: other, base: nil).days.count, 2)
        var w = s.work
        w.forget(s.keptMeetings[0].id)
        XCTAssertTrue(w.days.isEmpty)
        XCTAssertTrue(w.matters.isEmpty)
    }

    func testNowAndNew() {
        XCTAssertEqual(NowNew.make("Assignee", from: "", to: "Ravi Shah"), NowNew(field: "Who has it", now: [], new: ["Ravi Shah"]))
        let c = NowNew.make("Acceptance Criteria", from: "[ ] It works", to: "[ ] It works twice\n[ ] Dana says yes")
        XCTAssertEqual(c.now, ["It works"]); XCTAssertEqual(c.new, ["It works twice", "Dana says yes"])
        XCTAssertTrue(NowNew.make("Status", from: "", to: "Done").spoken.contains("blank"))
        XCTAssertEqual(NowNew.make("Epic Link", from: "ORION-1", to: "ORION-2") { $0 == "ORION-2" ? "Sign in" : nil }.new, ["Sign in, ORION-2"])
    }
}

import XCTest
@testable import RecapLaps

/// 0.46: end of sprint reports. Everything here is made up.
@MainActor
final class SprintTests: XCTestCase {
    private let cal = Calendar.current
    private func day(_ y: Int, _ m: Int, _ d: Int) -> Date { cal.date(from: DateComponents(year: y, month: m, day: d)) ?? Date() }
    private func item(_ key: String, _ sprint: String?, _ status: String = "To Do") -> JiraItem { var i = JiraItem(key: key, summary: "Work \(key)", type: "Story", status: status); i.sprint = sprint; return i }

    func testWhichSprintADayIsIn() throws {
        var s = SprintSetup()
        XCTAssertNil(SprintCalendar.sprint(s, on: Date()))
        s.firstDay = day(2027, 1, 4)
        let a = try XCTUnwrap(SprintCalendar.sprint(s, on: day(2027, 1, 20)))
        XCTAssertEqual(SprintCalendar.id(a.start), "2027-01-04")
        XCTAssertEqual(SprintCalendar.id(a.end), "2027-01-22", "the last working day, not the Sunday")
        XCTAssertEqual(SprintCalendar.id(try XCTUnwrap(SprintCalendar.sprint(s, on: day(2027, 1, 25))).start), "2027-01-25")
        XCTAssertEqual(SprintCalendar.id(try XCTUnwrap(SprintCalendar.sprint(s, on: day(2027, 1, 1))).start), "2026-12-14", "counted back too")
        XCTAssertTrue(SprintCalendar.isEnding(a.end, now: day(2027, 1, 22)))
        XCTAssertFalse(SprintCalendar.isEnding(a.end, now: day(2027, 1, 21)))
        XCTAssertFalse(SprintCalendar.isStarting(a.start, now: day(2027, 1, 12)))
    }

    func testWhatJiraCallsIt() {
        let items = [item("ORION-1", "Orion Sprint 3", "Done"), item("ORION-2", "Orion Sprint 4", "In Progress"), item("VEGA-1", "VEG Sprint 4"), item("VEGA-2", "VEG Sprint 5")]
        XCTAssertEqual(SprintCalendar.guess(items, after: nil), ["Orion Sprint 4", "VEG Sprint 4"])
        XCTAssertEqual(SprintCalendar.name(["Orion Sprint 4", "VEG Sprint 4"]), "Sprint 4")
        let last = SprintList(name: "Sprint 4", names: ["VEG Sprint 4"], start: Date(), end: Date(), planned: nil)
        XCTAssertEqual(SprintCalendar.guess(items, after: last), ["VEG Sprint 5"])
    }

    func testPlannedFinishedCarriedAndAdded() {
        var s = SprintList(name: "Sprint 4", names: ["Sprint 4"], start: Date(), end: Date(), planned: ["ORION-1", "ORION-2", "ORION-3"].map { SprintTicket(key: $0, summary: $0, project: "ORION") } + [SprintTicket(key: "VEGA-1", summary: "v", project: "VEGA")])
        // 2 finished, 3 moved to the next sprint, 4 came in midway.
        s.closing = [SprintTicket(item("ORION-1", "Sprint 4")), SprintTicket(item("ORION-2", "Sprint 4", "Done")), SprintTicket(item("ORION-3", "Sprint 5")), SprintTicket(item("ORION-4", "Sprint 4", "Done"))]
        let c = s.counts("ORION", now: [])
        XCTAssertEqual(c.planned.count, 3)
        XCTAssertEqual(c.finished.map(\.key), ["ORION-2"])
        XCTAssertEqual(c.carried.map(\.key), ["ORION-1", "ORION-3"])
        XCTAssertEqual(c.addedDone.map(\.key), ["ORION-4"])
        s.planned = nil
        XCTAssertFalse(s.counts("ORION", now: []).known)
        XCTAssertEqual(SprintReport.numbers(s.counts("ORION", now: [])).map(\.words), ["finished", "still open"])
    }

    func testTheReplyIsReadAndTheUsersLinesStay() throws {
        var setup = SprintSetup()
        setup.sections.append(.init(id: "own-1", title: "Costs", on: true))
        let reply = "{\"goal\": \"Sign in the new way\", \"serves\": \"\", \"met\": \"mostly\", \"met_why\": \"Visitors wait.\", \"sections\": [{\"id\": \"new\", \"lines\": [{\"text\": \"Staff sign in\", \"note\": \"4 tickets\"}, {\"text\": \"\"}]}, {\"id\": \"made up\", \"lines\": [{\"text\": \"x\"}]}, {\"id\": \"own-1\", \"lines\": [{\"text\": \"Nothing spent\"}]}], \"questions\": [{\"text\": \"Accepted?\", \"why\": \"\", \"answers\": [{\"label\": \"Yes\", \"line\": \"It was accepted\"}]}, {\"text\": \"No answers\"}]}"
        var r = try XCTUnwrap(SprintPrompt.read(reply, sprint: "s", project: "Orion", setup: setup, full: { $0 }))
        XCTAssertEqual(r.met, .mostly)
        XCTAssertEqual(r.sections.map(\.id), ["new", "carried", "decided", "next", "own-1"])
        XCTAssertEqual(r.sections[0].lines.map(\.text), ["Staff sign in"])
        XCTAssertEqual(r.questions.count, 1)
        XCTAssertNil(SprintPrompt.read("sorry", sprint: "s", project: "Orion", setup: setup, full: { $0 }))
        var old = r
        old.sections[0].lines = [.init(text: "My own words", mine: true), .init(text: "Gone")]
        r.keepMine(from: old)
        XCTAssertEqual(r.sections[0].lines.map(\.text), ["My own words", "Staff sign in"])
        let t = r.text(setup, SprintList.Counts(), sprint: SprintList(name: "Sprint 4", names: [], start: day(2027, 1, 4), end: day(2027, 1, 22), planned: nil))
        XCTAssertTrue(t.contains("Mostly met. Visitors wait."))
        XCTAssertTrue(t.contains("Costs\n- Nothing spent"))
        XCTAssertFalse(t.contains("Who did what"), "left out by the user")
    }

    func testAListIsKeptMergedAndUndone() throws {
        let store = MeetingStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        store.importJira([item("ORION-1", "Sprint 4"), item("ORION-2", "Sprint 4", "Done"), item("ORION-3", "Sprint 5")], source: "Sample")
        XCTAssertTrue(store.sprintCards(Date()).isEmpty, "nothing asked until the user says when sprints start")
        let today = cal.startOfDay(for: Date())
        store.setSprint("Your sprints") { $0.firstDay = today }
        XCTAssertEqual(store.sprintCards(Date()), [.sprintStart("Sprint 4", 2, 1)])
        store.keepSprint()
        XCTAssertEqual(store.work.sprints.first?.planned?.map(\.key), ["ORION-1", "ORION-2"])
        XCTAssertTrue(store.sprintCards(Date()).isEmpty)
        let back = try MeetingStore.decoder.decode(WorkBook.self, from: MeetingStore.encoder.encode(store.work))
        XCTAssertEqual(back.sprints.first?.planned?.count, 2)
        XCTAssertEqual(back.sprintSetup?.weeks, 3)
        XCTAssertTrue(try MeetingStore.decoder.decode(WorkBook.self, from: Data("{\"runs\": []}".utf8)).sprints.isEmpty, "an older file opens")
        // One device kept the list, the other the ending.
        var a = store.work, b = store.work
        a.sprints[0].planned = nil
        a.sprints[0].closing = [SprintTicket(item("ORION-1", "Sprint 4", "Done"))]
        a.sprints[0].changedAt = Date().addingTimeInterval(60)
        b.updatedAt = Date()
        let both = WorkBook.merge(mine: a, theirs: b, base: nil)
        XCTAssertEqual(both.sprints.count, 1)
        XCTAssertEqual(both.sprints[0].planned?.count, 2)
        XCTAssertEqual(both.sprints[0].closing?.count, 1)
        UndoCenter.shared.undo(UndoCenter.shared.recent[0].id)
        XCTAssertNil(store.work.sprints.first?.planned)
    }

    func testTheWordFileHoldsTheWords() {
        let d = WordFile.make([(title: "Orion & co", under: "Sprint 4", parts: [(head: "Goal", lines: ["Sign in < 3 tries"])])])
        XCTAssertEqual(Array(d.prefix(4)), [0x50, 0x4B, 3, 4])
        let s = String(decoding: d, as: UTF8.self)
        XCTAssertTrue(s.contains("Orion &amp; co"))
        XCTAssertTrue(s.contains("Sign in &lt; 3 tries"))
    }
}

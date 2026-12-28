import XCTest
@testable import RecapLaps

/// Finished work instead of questions, and what can close (0.38). Every name and item is made up.
final class StartedTests: XCTestCase {
    private func book() -> JiraBook {
        var b = JiraBook()
        func item(_ k: String, _ t: String, _ s: String, parent: String? = nil) -> JiraItem { var i = JiraItem(key: k, summary: s, type: t, status: "To Do"); i.components = ["Observability"]; i.parent = parent; return i }
        b.items = [item("ORION-12", "Epic", "Watch the mobile app"), item("ORION-31", "Story", "Plan how the old database is put back", parent: "ORION-12"), item("ORION-40", "Story", "Order badges")]
        return b
    }
    private func one(_ json: String) -> Started? {
        StartPrompt.items(json)?.first.flatMap { StartPrompt.checked($0, book: book(), name: { $0 == "Ravi S." ? "Ravi Shah" : $0 }) }
    }

    func testATicketKeepsOnlyWhatTheExportHas() throws {
        let s = try XCTUnwrap(one(#"Here: {"items": [{"kind": "ticket", "title": "Observability plan", "why": "Dana asked.", "jira_project": "orion", "type": "Story", "parent": "ORION-12", "component": "observability", "story": "As a lead, I can see it.", "done_when": ["Alerts work", ""]}]}"#))
        XCTAssertEqual(s.parent, "ORION-12"); XCTAssertEqual(s.jiraProject, "ORION"); XCTAssertEqual(s.component, "Observability"); XCTAssertEqual(s.doneWhen, ["Alerts work"])
        XCTAssertEqual(s.place, "Story in ORION-12, Observability")
        let made = try XCTUnwrap(one(#"{"items": [{"kind": "ticket", "title": "T", "story": "S", "parent": "ORION-99", "component": "Made up"}]}"#))
        XCTAssertNil(made.parent, "an epic that isn't in the export"); XCTAssertNil(made.component)
        XCTAssertNil(one(#"{"items": [{"kind": "ticket", "title": "Too thin"}]}"#))
        XCTAssertNil(one(#"{"items": [{"kind": "there", "key": "ORION-99", "title": "x"}]}"#), "an item that isn't in the export")
        XCTAssertEqual(one(#"{"items": [{"kind": "there", "key": "orion-31", "title": "x"}]}"#)?.title, "Plan how the old database is put back")
        XCTAssertEqual(StartPrompt.items(#"{"items": []}"#)?.count, 0)
        XCTAssertNil(StartPrompt.items("Sorry"))
    }

    func testAMessageAndAMeeting() throws {
        let m = try XCTUnwrap(one(#"{"items": [{"kind": "message", "title": "Ask Ravi", "to": ["Ravi S."], "subject": "Plan", "body": "Can you send it by Friday?"}]}"#))
        XCTAssertEqual(m.draft?.to, ["Ravi Shah"])
        let g = try XCTUnwrap(one(#"{"items": [{"kind": "meeting", "title": "Copy test", "with": ["Ravi S."], "purpose": "Choose", "agenda": ["What failed"]}]}"#))
        XCTAssertEqual(g.draft?.length, "30 minutes")
        XCTAssertNil(one(#"{"items": [{"kind": "message", "title": "Empty"}]}"#))
    }

    func testTheEmailNeverSaysWhatWroteIt() throws {
        let s = try XCTUnwrap(one(#"{"items": [{"kind": "ticket", "title": "Observability plan", "parent": "ORION-12", "story": "S", "done_when": ["A"]}]}"#))
        let mail = s.ticketMail
        XCTAssertTrue(mail.body.contains("Epic: ORION-12")); XCTAssertTrue(mail.body.contains("- A")); XCTAssertFalse((mail.subject + mail.body).contains("Jonas"))
    }

    func testTheClosestItemsComeFirst() {
        XCTAssertEqual(JiraFit.near("Write the plan to put the old database back", in: book(), most: 5).first?.key, "ORION-31")
        XCTAssertTrue(JiraFit.near("Lunch", in: book(), most: 5).isEmpty)
    }

    func testTwoDevicesKeepTheLaterAnswer() throws {
        var s = Started(kind: .ticket, title: "T", why: ""), mine = WorkBook(), theirs = WorkBook()
        mine.started = [s]
        s.state = .dropped; s.changedAt = s.changedAt.addingTimeInterval(5)
        theirs.started = [s]
        XCTAssertEqual(WorkBook.merge(mine: mine, theirs: theirs, base: nil).started.map(\.state), [.dropped])
        let back = try JSONDecoder().decode(WorkBook.self, from: JSONEncoder().encode(theirs))
        XCTAssertEqual(back.started.first?.title, "T")
        XCTAssertEqual(try JSONDecoder().decode(WorkBook.self, from: Data(#"{"runs": []}"#.utf8)).started, [], "a file from before 0.38")
    }

    func testClosingNeedsProof() throws {
        let day = Date(timeIntervalSince1970: 1_800_000_000), m = UUID()
        func open(_ h: String, _ r: CloseOut.Ref, _ t: String) -> ClosePrompt.Open { .init(handle: h, ref: r, text: t, line: "") }
        let a1 = CloseOut.Ref.action(meeting: m, id: UUID()), a2 = CloseOut.Ref.action(meeting: m, id: UUID()), a3 = CloseOut.Ref.action(meeting: m, id: UUID())
        let r1 = CloseOut.Ref.risk(project: "Orion", id: UUID()), r2 = CloseOut.Ref.risk(project: "Lyra", id: UUID())
        let items = [open("A1", a1, "Open the test database"), open("A2", a2, "Write the plan"), open("A3", a3, "Draft the plan"), open("R1", r1, "One admin"), open("R2", r2, "One admin")]
        let said = ["M1": (title: "Orion sync", day: "Dec 23", at: day, text: "Ravi said it\u{2019}s up, use it."), "M2": (title: "Early", day: "Dec 1", at: day.addingTimeInterval(-90 * 86_400), text: "It is done now")]
        let reply = #"{"done": [{"id": "A1", "meeting": "M1", "quote": "it’s up, use it"}, {"id": "A2", "meeting": "M2", "quote": "It is done now"}, {"id": "A3", "meeting": "M9", "why": "x"}], "old": [{"id": "A1", "why": "again"}], "same": [{"id": "A2", "also": ["A3"], "text": "Write the plan"}, {"id": "R1", "also": ["R2"]}], "stuck": []}"#
        let out = try XCTUnwrap(ClosePrompt.read(reply, open: items, meetings: said, heard: ["A1": day, "A2": day, "A3": day])).out
        XCTAssertEqual(out.done.map(\.ref), [a1], "said before it was open, or in no meeting: not done")
        XCTAssertTrue(out.done[0].why.contains("Dec 23"))
        XCTAssertTrue(out.old.isEmpty, "each item once")
        XCTAssertEqual(out.same.map(\.ref), [a2]); XCTAssertEqual(out.same.first?.also, [a3], "risks on different projects aren't the same")
        let invented = try XCTUnwrap(ClosePrompt.read(#"{"done": [{"id": "A1", "meeting": "M1", "quote": "we finished everything yesterday"}]}"#, open: items, meetings: said, heard: [:])).out
        XCTAssertTrue(invented.done.isEmpty, "a quote that isn't in the record")
    }

    func testTwoPeopleArentOneName() {
        XCTAssertTrue(Tell.several("Rowan and Dana")); XCTAssertFalse(Tell.several("Brandy Anders")); XCTAssertFalse(Tell.several("Dana Reyes"))
    }

    func testAChatAboutOneActionCanFinishAnother() {
        let m: Meeting = { var m = Meeting.new(startedAt: Date()); m.summary = "- x"; return m }()
        let a = ActionItem(id: UUID(), text: "Find out why the node fails", done: false)
        let r = ActionChatPrompt.request(action: a, meeting: m, question: "It's a bug now", earlier: [], glossary: [], people: [], readerName: "", others: "- Create a bug ticket for the node [id X]")
        XCTAssertTrue(r.ask.contains("Create a bug ticket")); XCTAssertTrue(r.instructions.contains("Never send the reader to another screen"))
    }
}

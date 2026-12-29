import XCTest
@testable import RecapLaps

/// 0.45: Jira, with the answer worked out. Every item, name and team is made up.
@MainActor
final class JiraFixTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_798_000_000)

    private func item(_ key: String, _ type: String = "Story", _ summary: String = "Something to do", _ change: (inout JiraItem) -> Void = { _ in }) -> JiraItem {
        var i = JiraItem(key: key, summary: summary, type: type, status: "To Do"); change(&i); return i
    }
    private func book(_ items: [JiraItem]) -> JiraBook { var b = JiraBook(); b.items = items; b.importedAt = now; return b }
    private func store(_ items: [JiraItem]) -> MeetingStore {
        let s = MeetingStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        s.importJira(items, source: "Sample")
        return s
    }
    private var sample: [JiraItem] {
        [item("ORION-1", "Epic", "Sign people in") { $0.components = ["Operations"] },
         item("ORION-2", "Story", "Fix the sign-in rule") { $0.components = ["Operations"]; $0.sprint = "Sprint 4"; $0.parent = "ORION-1"; $0.links = [JiraLink(relation: "is blocked by", key: "CYB-1")] },
         item("CYB-1", "Story", "Check the rule") { $0.components = ["Cyber"]; $0.status = "Done" }]
    }
    private func gap(_ k: JiraGap.Kind, _ keys: [String]) -> JiraGap { JiraGap(kind: k, keys: keys, title: "T", detail: "", weight: 50) }

    func testTheGapsAreFound() {
        let old = now.addingTimeInterval(-200 * 86_400)
        var items = sample
        items += [item("ORION-5", "Story", "Copy the customer table over") { $0.targetEnd = self.now.addingTimeInterval(10 * 86_400); $0.links = [JiraLink(relation: "depends on", key: "ORION-6")]; $0.acceptance = "[ ] a" },
                  item("ORION-6", "Story", "Open the new database") { $0.targetEnd = self.now.addingTimeInterval(20 * 86_400); $0.priority = "Low"; $0.acceptance = "[ ] a" },
                  item("ORION-7", "Story", "Copy the customer table over again") { $0.created = old }, item("ORION-8", "Story", "Unrelated early idea") { $0.created = old },
                  item("ORION-9", "Epic", "All finished here") { $0.parent = "ORION-20" }, item("ORION-10", "Story", "Its only part") { $0.parent = "ORION-9"; $0.status = "Done" },
                  item("ORION-11", "Story", "A very big one") { $0.points = "21"; $0.acceptance = "[ ] a" }, item("ORION-20", "Initiative", "The whole thing")]
        let g = JiraGaps.find(book(items), risks: [("r", "Orion", "The site may close")], now: now)
        func has(_ k: JiraGap.Kind, _ keys: [String]) -> Bool { g.contains { $0.kind == k && $0.keys == keys } }
        XCTAssertTrue(has(.criteria, ["ORION-2"]))
        XCTAssertTrue(has(.initiatives, ["ORION-1"]))
        XCTAssertTrue(has(.sprint, ["ORION-5", "ORION-6"]), "due before what it waits on")
        XCTAssertTrue(has(.priority, ["ORION-6", "ORION-5"]))
        XCTAssertTrue(has(.finished, ["ORION-9"]))
        XCTAssertTrue(has(.split, ["ORION-11"]))
        XCTAssertTrue(has(.old, ["ORION-7", "ORION-8"]))
        XCTAssertTrue(g.contains { $0.kind == .risk && $0.about == "risk-r" })
        XCTAssertTrue(has(.twice, ["ORION-5", "ORION-7"]))
        XCTAssertEqual(Set(g.map(\.id)).count, g.count)
        XCTAssertFalse(JiraGaps.isWaiting("is depended on by"))
        XCTAssertTrue(JiraGaps.isBlocking("is depended on by"))
    }

    func testOnlyWhatTheExportKnowsComesThrough() throws {
        let b = book(sample)
        let reply = """
        Here: {"title": "", "options": [
         {"label": "Split it", "best": true, "edits": [{"create": "T1", "project": "cyb", "type": "story", "summary": "Check the new rule", "component": "Cyber", "criteria": ["[ ] Cyber says yes"]},
           {"link": "ORION-2", "relation": "is blocked by", "to": "T1"}, {"link": "ORION-2", "relation": "haunts", "to": "T1"}, {"set": "ORION-2", "field": "Component/s", "to": "Nobody"},
           {"set": "ORION-99", "field": "Status", "to": "Done"}, {"set": "ORION-2", "field": "Status", "to": "Flying"}]},
         {"label": "Nothing real", "edits": [{"set": "ORION-2", "field": "Status", "to": "To Do"}]}],
         "questions": [{"text": "How long?", "who": "Ravi S.", "why": "Nobody gave a number"}], "evidence": ["ORION-2 says so"]}
        """
        let f = try XCTUnwrap(JiraFixPrompt.read(reply, gap: gap(.otherTeam, ["ORION-2"]), book: b, now: now, full: { WholeNames(["Ravi Shah"]).whole($0) }))
        XCTAssertEqual(f.options.map(\.label), ["Split it"])
        XCTAssertEqual(f.options[0].edits.map(\.act), ["create", "link"])
        XCTAssertEqual(f.options[0].edits[0].project, "CYB")
        XCTAssertEqual(f.options[0].edits[0].criteria, ["Cyber says yes"])
        XCTAssertEqual(f.questions.first?.who, "Ravi Shah")
        XCTAssertEqual(JiraFixPrompt.read("{\"fine\": true}", gap: gap(.otherTeam, ["ORION-2"]), book: b)?.state, "fine")
        XCTAssertNil(JiraFixPrompt.read("no", gap: gap(.dates, ["ORION-2"]), book: b))
        // A start after its end, and a day gone by, aren't dates anyone can use.
        let bad = "{\"detail\": \"d\", \"options\": [{\"label\": \"x\", \"edits\": [{\"set\": \"ORION-2\", \"field\": \"Target start\", \"to\": \"2027-03-10\"}, {\"set\": \"ORION-2\", \"field\": \"Target end\", \"to\": \"2027-03-01\"}]}, {\"label\": \"y\", \"edits\": [{\"set\": \"ORION-2\", \"field\": \"Target end\", \"to\": \"2020-01-01\"}]}]}"
        XCTAssertEqual(JiraFixPrompt.read(bad, gap: gap(.dates, ["ORION-2"]), book: b, now: now)?.options.count, 0)
    }

    func testUsingOneIsOneUndo() throws {
        let s = store(sample)
        let g = gap(.otherTeam, ["ORION-2"])
        let reply = "{\"options\": [{\"label\": \"Split it\", \"edits\": [{\"create\": \"T1\", \"project\": \"CYB\", \"type\": \"Story\", \"summary\": \"Check the new rule\", \"component\": \"Cyber\"}, {\"link\": \"ORION-2\", \"relation\": \"is blocked by\", \"to\": \"T1\"}, {\"set\": \"ORION-2\", \"field\": \"Acceptance Criteria\", \"to\": \"[ ] one\\n[ ] two\"}]}]}"
        let f = try XCTUnwrap(JiraFixPrompt.read(reply, gap: g, book: s.jira))
        s.keepFixes([f])
        XCTAssertEqual(s.jiraFix(g)?.options.count, 1)
        s.useFix(f, f.options[0], lines: ["two"])
        XCTAssertEqual(s.jira.item("NEW-1")?.project, "CYB")
        XCTAssertTrue(s.jira.item("ORION-2")?.links.contains(JiraLink(relation: "is blocked by", key: "NEW-1")) ?? false)
        XCTAssertEqual(s.jira.item("ORION-2")?.acceptanceLines, ["two"])
        XCTAssertEqual(s.jiraFix(g)?.state, "done")
        // One worked out since doesn't stop the Undo, and stays.
        s.keepFixes([JiraFix(id: "other", kind: "dates", keys: ["CYB-1"], title: "x")])
        UndoCenter.shared.undo(UndoCenter.shared.recent[0].id)
        XCTAssertNil(s.jira.item("NEW-1"))
        XCTAssertEqual(s.jira.item("ORION-2")?.acceptanceLines, [])
        XCTAssertEqual(s.jiraFix(g)?.state, "ready")
        XCTAssertTrue(s.jira.fixes.contains { $0.id == "other" })
    }

    func testFineStaysFineUntilTheItemChanges() {
        let s = store(sample)
        let g = gap(.criteria, ["ORION-2"])
        XCTAssertTrue(s.jiraGaps.contains { $0.id == g.id })
        s.jiraFine(g)
        XCTAssertFalse(s.jiraGaps.contains { $0.id == g.id })
        try? s.jiraUpdate("ORION-2", ["Summary": "Fix the sign-in rule for everyone"], why: "")
        XCTAssertTrue(s.jiraGaps.contains { $0.id == g.id })
    }

    func testWhatAMeetingChangedIsKeptAndShown() throws {
        let s = store(sample)
        let reply = "{\"fixes\": [{\"kind\": \"status\", \"keys\": [\"orion-2\"], \"title\": \"Ravi said it is finished\", \"options\": [{\"label\": \"Mark it done\", \"edits\": [{\"set\": \"ORION-2\", \"field\": \"Status\", \"to\": \"done\"}]}], \"evidence\": [\"said\"]}, {\"kind\": \"status\", \"keys\": [\"NOPE-1\"], \"options\": []}]}"
        let found = try XCTUnwrap(JiraFixPrompt.readHeard(reply, meeting: "Orion sync", book: s.jira))
        XCTAssertEqual(found.map(\.keys), [["ORION-2"]])
        XCTAssertEqual(found[0].options[0].edits[0].to, "Done")
        let m = UUID()
        s.keepFixes(found, looked: [m])
        XCTAssertEqual(s.newJiraFixes.count, 1)
        XCTAssertEqual(s.jiraGaps.first?.kind, .status)
        s.sawJiraFixes()
        XCTAssertTrue(s.newJiraFixes.isEmpty)
        XCTAssertEqual(s.jira.heardFrom, [m])
        // Kept in the file, and an older file still opens.
        let back = try MeetingStore.decoder.decode(JiraBook.self, from: MeetingStore.encoder.encode(s.jira))
        XCTAssertEqual(back.fixes.map(\.id), s.jira.fixes.map(\.id))
        XCTAssertEqual(try MeetingStore.decoder.decode(JiraBook.self, from: Data("{\"items\": []}".utf8)).fixes, [])
    }
}

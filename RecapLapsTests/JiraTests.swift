import XCTest
@testable import RecapLaps

// Jira (0.9). Every item, key, name and component here is made up.

private func item(_ key: String, _ type: String, _ summary: String, status: String = "To Do", parent: String? = nil,
                  component: String? = nil, sprint: String? = nil, ac: String = "", description: String = "",
                  assignee: String? = "Pat", target: Date? = nil) -> JiraItem {
    var i = JiraItem(key: key, summary: summary, type: type, status: status)
    i.parent = parent
    i.components = component.map { [$0] } ?? []
    i.sprint = sprint
    i.acceptance = ac
    i.description = description
    i.assignee = assignee
    i.targetEnd = target
    return i
}

final class JiraImportTests: XCTestCase {
    private let html = """
    <html><body>
    <table class="tableBorder"><tr><td><h3 class="formtitle">[ACME-1] <a href="https://jira.example.test/browse/ACME-1">Grow the garden</a></h3></td></tr>
    <tr><td><b>Type:</b></td><td>Initiative</td></tr>
    <tr><td><b>Status:</b></td><td>In Progress</td></tr>
    <tr><td><b>Assignee:</b></td><td>Unassigned</td></tr>
    </table>
    <table class="tableBorder"><tr><td><h3 class="formtitle">[ACME-2] <a href="https://jira.example.test/browse/ACME-2">Plant &amp; water</a></h3></td></tr>
    <tr><td><b>Type:</b></td><td>Epic</td></tr>
    <tr><td><b>Status:</b></td><td>To Do</td></tr>
    <tr><td><b>Component/s:</b></td><td><a title="Watering" href="x">Watering</a>, <a title="Soil" href="y">Soil</a></td></tr>
    <tr><td><b>Parent Link:</b></td><td><a href="https://jira.example.test/browse/ACME-1">ACME-1 Grow the garden</a></td></tr>
    <tr><td><b>Target end:</b></td><td>15/Jan/27</td></tr>
    <tr><td><b>Target start:</b></td><td>04/Jan/27</td></tr>
    <tr><td id="descriptionArea">Line one<br/>Line two</td></tr>
    </table>
    <table class="tableBorder"><tr><td><h3 class="formtitle">[ACME-3] <a href="https://jira.example.test/browse/ACME-3">Water the beds</a></h3></td></tr>
    <tr><td><b>Type:</b></td><td>Story</td></tr>
    <tr><td><b>Status:</b></td><td>Done</td></tr>
    <tr><td><b>Epic Link:</b></td><td><a href="https://jira.example.test/browse/ACME-2">Plant &amp; water</a></td></tr>
    <tr><td><b>Acceptance Criteria:</b></td><td>[ ] Beds are wet [ ] Hose is put away</td></tr>
    <tr><td><b>Issue Links:</b></td><td><table><tr><td>relates to</td><td><a href="https://jira.example.test/browse/ACME-2">ACME-2</a></td></tr></table></td></tr>
    </table>
    </body></html>
    """

    func testWordExport() throws {
        let items = try JiraImport.parse(Data(html.utf8))
        XCTAssertEqual(items.map(\.key), ["ACME-1", "ACME-2", "ACME-3"])
        let epic = items[1]
        XCTAssertEqual(epic.summary, "Plant & water")
        XCTAssertEqual(epic.type, "Epic")
        XCTAssertEqual(epic.components, ["Watering", "Soil"])
        XCTAssertEqual(epic.parent, "ACME-1")
        XCTAssertNotNil(epic.targetEnd)
        XCTAssertEqual(JiraBook.dayText(epic.targetStart), "2027-01-04")
        XCTAssertEqual(epic.description, "Line one\nLine two")
        XCTAssertNil(items[0].assignee, "Unassigned reads as no owner")
        let story = items[2]
        XCTAssertEqual(story.parent, "ACME-2")
        XCTAssertTrue(story.isDone)
        XCTAssertEqual(story.acceptanceLines, ["Beds are wet", "Hose is put away"])
        XCTAssertEqual(story.links, [JiraLink(relation: "relates to", key: "ACME-2")])
    }

    func testCSVExportWithEpicName() throws {
        let csv = """
        Summary,Issue key,Issue Type,Status,Component/s,Component/s,Custom field (Epic Name),Custom field (Epic Link),Custom field (Acceptance Criteria),Description
        Tidy the shed,ZED-1,Epic,To Do,Tools,,Shed work,,,
        "Sort the ""big"" tools",ZED-2,Story,In Progress,Tools,Storage,,Shed work,"[ ] Tools hang on the wall","Two
        lines"
        """
        let items = try JiraImport.parse(Data(csv.utf8))
        XCTAssertEqual(items.count, 2)
        XCTAssertEqual(items[1].summary, "Sort the \"big\" tools")
        XCTAssertEqual(items[1].components, ["Tools", "Storage"])
        XCTAssertEqual(items[1].parent, "ZED-1", "An Epic Link by name finds the epic")
        XCTAssertEqual(items[1].description, "Two\nlines")
    }

    func testCSVDatesWithTimesLabelsLinksAndDoubleEncoding() throws {
        // A made-up export written as UTF-8, read as Windows-1252 and saved again.
        let original = """
        Summary,Issue key,Issue Type,Status,Labels,Labels,Custom field (Target end),Outward issue link (Child),Inward issue link (Dependency)
        Window 02–13NOV,ZED-5,Milestone,Draft,Fencing,Gate,11/24/2026 0:00,ZED-6,ZED-7
        """
        let garbled = String(data: Data(original.utf8), encoding: .windowsCP1252)!
        XCTAssertTrue(garbled.contains("â€"))
        let it = try XCTUnwrap(JiraImport.parse(Data(garbled.utf8)).first)
        XCTAssertEqual(it.summary, "Window 02–13NOV")
        XCTAssertEqual(it.labels, ["Fencing", "Gate"])
        XCTAssertNotNil(it.targetEnd)
        XCTAssertEqual(it.links, [JiraLink(relation: "parent of", key: "ZED-6"), JiraLink(relation: "is depended on by", key: "ZED-7")])
    }

    /// A date in an export is the same day everywhere: shown, and written back.
    func testADayStaysThatDayWestOfGreenwich() throws {
        let was = NSTimeZone.default
        defer { NSTimeZone.default = was }
        for zone in ["America/New_York", "America/Anchorage", "Asia/Tokyo", "UTC"] {
            NSTimeZone.default = try XCTUnwrap(TimeZone(identifier: zone))
            let it = try XCTUnwrap(JiraImport.parse(Data("Summary,Issue key,Issue Type,Status,Custom field (Target end)\nGate,ZED-5,Epic,To Do,15/Jan/27".utf8)).first)
            XCTAssertEqual(JiraBook.dayText(it.targetEnd), "2027-01-15", zone)
            // One stored by an earlier version, and read again after that.
            var old = it
            old.targetEnd = Date(timeIntervalSince1970: 1_800_000_000 - 1_800_000_000.truncatingRemainder(dividingBy: 86_400))
            let once = try JSONDecoder().decode(JiraItem.self, from: JSONEncoder().encode(old)), twice = try JSONDecoder().decode(JiraItem.self, from: JSONEncoder().encode(once))
            XCTAssertEqual(JiraBook.dayText(once.targetEnd), "2027-01-15", zone)
            XCTAssertEqual(once, twice, zone)
        }
    }

    func testNotAnExport() {
        XCTAssertThrowsError(try JiraImport.parse(Data("hello, world\n1,2".utf8))) { e in
            XCTAssertEqual(e as? JiraImportError, .notAnExport)
        }
    }

    func testTasksReadAsTasks() {
        XCTAssertTrue(item("A-1", "Story", "x", ac: "[ ] Deploy the thing").acceptanceReadsAsTasks)
        XCTAssertFalse(item("A-1", "Story", "x", ac: "[ ] The thing is running").acceptanceReadsAsTasks)
    }
}

final class JiraBookTests: XCTestCase {
    func testDiffSinceLastImport() {
        var b = JiraBook()
        let jan = Date(timeIntervalSince1970: 1_800_000_000)
        _ = b.take([item("ACME-1", "Epic", "E"), item("ACME-2", "Story", "S", parent: "ACME-1", target: jan),
                    item("ACME-3", "Story", "T")], source: "one")
        XCTAssertNil(b.lastDiff, "The first import has nothing to compare with")
        let d = b.take([item("ACME-1", "Epic", "E"), item("ACME-2", "Story", "S", status: "Done", target: jan.addingTimeInterval(86400)),
                        item("ACME-4", "Story", "New")], source: "two")
        XCTAssertEqual(d.added, ["ACME-4"])
        XCTAssertEqual(d.closed, ["ACME-2"])
        XCTAssertEqual(d.moved, ["ACME-2"])
        XCTAssertEqual(d.slipped, ["ACME-2"])
        XCTAssertEqual(d.gone, ["ACME-3"])
    }

    func testProposalsLandAndChangesKeepUntilInJira() {
        var b = JiraBook()
        _ = b.take([item("ACME-1", "Story", "Old name")], source: "one")
        var p = item("NEW-1", "Epic", "Compost", status: "Proposed")
        p.proposed = true
        p.projectKey = "ACME"
        var child = item("NEW-2", "Story", "Turn the heap", status: "Proposed", parent: "NEW-1")
        child.proposed = true
        child.projectKey = "ACME"
        b.items += [p, child]
        b.changes = [JiraChange(kind: .create, key: "NEW-1", field: "ACME", to: "Compost"),
                     JiraChange(kind: .create, key: "NEW-2", field: "ACME", to: "Turn the heap"),
                     JiraChange(kind: .update, key: "ACME-1", field: "Summary", from: "Old name", to: "New name")]
        // Jira has the epic now, but not the rename or the story.
        let d = b.take([item("ACME-1", "Story", "Old name"), item("ACME-9", "Epic", "compost")], source: "two")
        XCTAssertEqual(d.landed, ["NEW-1"])
        XCTAssertNil(b.item("NEW-1"))
        XCTAssertEqual(b.item("NEW-2")?.parent, "ACME-9", "A proposal follows its parent to the real key")
        XCTAssertEqual(b.item("ACME-1")?.summary, "New name", "The app's change stays on top until Jira has it")
        _ = b.take([item("ACME-1", "Story", "New name"), item("ACME-9", "Epic", "compost")], source: "three")
        XCTAssertFalse(b.changes.contains { $0.kind == .update }, "Done in Jira, so off the list")
    }

    func testImportingOneProjectKeepsTheOthers() {
        var b = JiraBook()
        _ = b.take([item("ACME-1", "Story", "A"), item("ACME-2", "Story", "Old done one", status: "Done"), item("ZED-1", "Story", "Z")], source: "all")
        let d = b.take([item("ACME-1", "Story", "A")], source: "one project")
        XCTAssertEqual(Set(b.items.map(\.key)), ["ACME-1", "ACME-2", "ZED-1"], "Nothing in the app is deleted")
        XCTAssertEqual(d.gone, ["ACME-2"], "Only the exported project's missing items are listed")
    }

    func testProposedEpicUnderNewInitiativeGetsItsLinkAfterLanding() {
        var b = JiraBook()
        var ini = item("NEW-1", "Initiative", "Big goal", status: "Proposed")
        var epic = item("NEW-2", "Epic", "First step", status: "Proposed", parent: "NEW-1")
        ini.proposed = true; ini.projectKey = "ACME"
        epic.proposed = true; epic.projectKey = "ACME"
        b.items = [ini, epic]
        _ = b.take([item("ACME-10", "Initiative", "Big goal"), item("ACME-11", "Epic", "First step")], source: "round one")
        XCTAssertTrue(b.changes.contains { $0.key == "ACME-11" && $0.field == "Parent Link" && $0.to == "ACME-10" })
        XCTAssertEqual(b.item("ACME-11")?.parent, "ACME-10", "Shown under it until Jira has it")
    }

    func testRollupAndProjects() {
        var b = JiraBook()
        b.items = [item("ACME-1", "Initiative", "I"), item("ACME-2", "Epic", "E", parent: "ACME-1"),
                   item("ACME-3", "Story", "S", status: "Done", parent: "ACME-2"), item("ACME-4", "Milestone", "M", parent: "ACME-2"),
                   item("ZED-1", "Epic", "Z")]
        b.emptyProjects = ["NEWP"]
        XCTAssertEqual(b.rollup("ACME-1").done, 1)
        XCTAssertEqual(b.rollup("ACME-1").total, 2)
        XCTAssertEqual(b.projects, ["ACME", "ZED", "NEWP"])
    }

    func testCreateFileOrderAndLinks() {
        var b = JiraBook()
        b.items = [item("ACME-1", "Initiative", "Existing")]
        func proposed(_ k: String, _ t: String, _ s: String, parent: String?) -> JiraItem {
            var i = item(k, t, s, status: "Proposed", parent: parent)
            i.proposed = true
            i.projectKey = "ACME"
            if i.isEpic { i.epicName = s }
            return i
        }
        b.items += [proposed("NEW-3", "Story", "First, \"quoted\"", parent: "NEW-2"),
                    proposed("NEW-2", "Epic", "New epic", parent: "ACME-1"),
                    proposed("NEW-1", "Initiative", "New initiative", parent: nil),
                    proposed("NEW-4", "Epic", "Under new", parent: "NEW-1")]
        let rows = JiraExport.createCSV(b).components(separatedBy: "\r\n")
        XCTAssertEqual(rows.count, 5)
        XCTAssertTrue(rows[0].hasPrefix("\"Issue Id\",\"Project Key\""))
        XCTAssertTrue(rows[1].contains("\"Initiative\""))
        XCTAssertTrue(rows[2].contains("\"ACME-1\""), "An existing Initiative is the new epic's Parent Link")
        XCTAssertTrue(rows[2].contains("\"ACME\""), "A proposed item names its target project, not NEW")
        XCTAssertFalse(rows[3].contains("NEW-1"), "A new Initiative can't be a Parent Link yet")
        XCTAssertTrue(rows[4].contains("\"New epic\"") && rows[4].contains("\"First, \"\"quoted\"\"\""), "A story links to a new epic by its name")
    }

    func testOldFileLoadsLossy() throws {
        let json = #"{"items":[{"key":"ACME-1","summary":"A","type":"Story","status":"To Do"},{"broken":true}],"nextNew":4}"#
        let b = try JSONDecoder().decode(JiraBook.self, from: Data(json.utf8))
        XCTAssertEqual(b.items.map(\.key), ["ACME-1"])
        XCTAssertEqual(b.nextNew, 4)
    }
}

final class JiraAdviceTests: XCTestCase {
    func testComponentAdviceFromTheItemsOwnWords() {
        var b = JiraBook()
        b.items = [item("ACME-1", "Story", "Set up sprinklers", component: "Watering", description: "The Fencing team signs off the posts."),
                   item("ACME-2", "Story", "Fix the gate", component: "Fencing")]
        let a = JiraAdvisor.advice(b)
        XCTAssertEqual(a.first?.id, "comp-Fencing")
        XCTAssertEqual(a.first?.actions.first?.action, .open("ACME-1"))
    }

    func testLabelNamesAnotherTeamAndCopiedDescriptions() {
        var b = JiraBook()
        b.items = [item("ACME-1", "Story", "Rotate the beds", component: "Watering"), item("ACME-2", "Story", "Fix the gate", component: "Fencing")]
        b.items[0].labels = ["fencing"]
        XCTAssertEqual(JiraAdvisor.advice(b).first?.id, "comp-Fencing")
        let text = "Set up the drip line on the east beds, check every emitter runs, and write down which beds still need hand watering after the first week of use."
        let short = "Reuse the hose kit with a new fitting."
        b.items = [item("ACME-5", "Story", "C", description: short), item("ACME-6", "Story", "D", description: short)]
        XCTAssertFalse(JiraAdvisor.advice(b).contains { $0.id.hasPrefix("twins") }, "Short shared lines are normal for siblings")
        b.items = [item("ACME-3", "Story", "A", description: text), item("ACME-4", "Story", "B", description: text)]
        XCTAssertTrue(JiraAdvisor.advice(b).contains { $0.id == "twins-ACME-3,ACME-4" })
    }

    func testGenericFirstWordsDontMatch() {
        XCTAssertTrue(JiraAdvisor.mentions("the network team", component: "Network Services"))
        XCTAssertFalse(JiraAdvisor.mentions("our data is clean", component: "Data Platform"))
    }

    func testLooseEpicsByInitiativeCount() {
        var b = JiraBook()
        b.items = [item("ACME-1", "Initiative", "Only one"), item("ACME-2", "Epic", "Loose")]
        XCTAssertTrue(JiraAdvisor.advice(b).contains { $0.actions.first?.action == .linkAll(["ACME-2"], to: "ACME-1") })
        b.items = [item("ZED-2", "Epic", "Loose", component: "Tools")]
        XCTAssertTrue(JiraAdvisor.advice(b).contains { $0.id == "ini-ZED|Tools" })
        b.items += [item("ZED-1", "Initiative", "One"), item("ZED-3", "Initiative", "Two")]
        XCTAssertTrue(JiraAdvisor.advice(b).contains { $0.id == "ask-ZED|Tools" })
    }

    func testSprintACsLateMilestonesOwnersAndSnooze() {
        var b = JiraBook()
        let past = Date().addingTimeInterval(-86400 * 10)
        b.items = [item("ACME-1", "Epic", "E"), item("ACME-2", "Story", "S", parent: "ACME-1", sprint: "Sprint 1", assignee: nil),
                   item("ACME-3", "Milestone", "M", status: "Draft", parent: "ACME-1", assignee: nil, target: past)]
        let ids = JiraAdvisor.advice(b).map(\.id)
        XCTAssertEqual(Array(ids.prefix(1)), ["acs"])
        XCTAssertTrue(ids.contains("late"))
        XCTAssertTrue(ids.contains("owners"))
        b.snoozed = ["acs"]
        XCTAssertFalse(JiraAdvisor.advice(b).map(\.id).contains("acs"))
        _ = b.take(b.items, source: "again")
        XCTAssertTrue(JiraAdvisor.advice(b).map(\.id).contains("acs"), "Not now lasts until the next import")
    }

    func testEmptyProjectSkeleton() {
        var b = JiraBook()
        b.emptyProjects = ["NEWP"]
        XCTAssertEqual(JiraAdvisor.advice(b).first?.actions.first?.action, .skeleton(project: "NEWP"))
    }

    func testDraftsAndGapsParse() {
        XCTAssertEqual(JiraPrompt.parseDrafts("Here: {\"A-1\": [\"[ ] Beds are wet\", \"\"]}"), ["A-1": ["Beds are wet"]])
        let g = JiraPrompt.parseGaps("[{\"kind\":\"decision\",\"text\":\"Pick a hose\",\"project\":null,\"why\":\"Nobody owns it\"}]")
        XCTAssertEqual(g.first?.kind, .decision)
        XCTAssertEqual(g.first?.text, "Pick a hose")
        XCTAssertTrue(JiraPrompt.parseGaps("nothing").isEmpty)
    }
}

@MainActor
final class JiraStoreTests: XCTestCase {
    private func store() -> MeetingStore {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return MeetingStore(directory: dir)
    }

    func testChangesProposalsLinksAndUndo() throws {
        let s = store()
        s.importJira([item("ACME-1", "Epic", "E", component: "Watering"), item("ACME-2", "Story", "S", parent: "ACME-1", component: "Watering"),
                      item("ACME-3", "Story", "T", component: "Fencing")], source: "made-up")
        XCTAssertThrowsError(try s.jiraUpdate("ACME-2", ["Component/s": "Not a team"], why: "x"))
        try s.jiraUpdate("ACME-2", ["Summary": "S, watering part"], why: "split")
        try s.jiraUpdate("ACME-2", ["Summary": "S, watering only"], why: "split")
        XCTAssertEqual(s.jira.changes.filter { $0.kind == .update }.count, 1, "A later change to the same field replaces the earlier one")
        XCTAssertEqual(s.jira.changes.first?.from, "S")
        let new = try s.jiraCreate(project: "ACME", type: "Story", summary: "Fencing part", component: "Fencing", parent: "ACME-1")
        XCTAssertEqual(s.jira.item(new)?.project, "ACME")
        try s.jiraLink("ACME-2", "depends on", new)
        XCTAssertEqual(s.jira.item("ACME-2")?.links.last, JiraLink(relation: "depends on", key: new))
        // Taking back the update puts the summary back.
        s.jiraUndoChange(s.jira.changes.first { $0.kind == .update }!.id)
        XCTAssertEqual(s.jira.item("ACME-2")?.summary, "S")
        // The app-wide Undo takes back the last change (the link was before it).
        UndoCenter.shared.undoLatest()
        XCTAssertEqual(s.jira.item("ACME-2")?.summary, "S, watering only")
        XCTAssertThrowsError(try s.jiraCreate(project: "ACME", type: "Story", summary: "x", parent: "ACME-99"))
        XCTAssertThrowsError(try s.jiraUpdate("ACME-2", ["Epic Link": "ACME-99"], why: "x"))
    }

    func testTakingBackPutsBackNoParentAndTheRightLink() throws {
        let s = store()
        s.importJira([item("ACME-1", "Epic", "E"), item("ACME-2", "Story", "S"), item("ACME-3", "Story", "T")], source: "made-up")
        try s.jiraUpdate("ACME-2", ["Epic Link": "ACME-1"], why: "x")
        s.jiraUndoChange(s.jira.changes.first { $0.kind == .update }!.id)
        XCTAssertNil(s.jira.item("ACME-2")?.parent)
        try s.jiraLink("ACME-2", "depends on", "ACME-3")
        try s.jiraLink("ACME-2", "relates to", "ACME-1")
        s.jiraUndoChange(s.jira.changes.first { $0.kind == .link && $0.to.hasSuffix("ACME-3") }!.id)
        XCTAssertEqual(s.jira.item("ACME-2")?.links, [JiraLink(relation: "relates to", key: "ACME-1")])
        // A newer change means an older whole-book Undo is refused rather than rolling it back.
        try s.jiraUpdate("ACME-3", ["Summary": "T2"], why: "x")
        let summary = s.jira.item("ACME-3")?.summary
        s.importJira([item("ACME-1", "Epic", "E")], source: "again")
        UndoCenter.shared.undo(UndoCenter.shared.recent.first { $0.label == "Changed ACME-3" }!.id)
        XCTAssertEqual(s.jira.item("ACME-3")?.summary, summary)
    }

    func testSkeletonTakeBackRemovesEverythingUnderIt() throws {
        let s = store()
        s.jiraSkeleton("NEWP")
        let ini = s.jira.changes.first { $0.kind == .create }!.id
        s.jiraUndoChange(ini)
        XCTAssertTrue(s.jira.items.isEmpty)
        XCTAssertTrue(s.jira.changes.isEmpty)
    }

    func testSkeletonAndReload() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let s = MeetingStore(directory: dir)
        s.jiraSetEmptyProjects(["newp"])
        s.jiraSkeleton("NEWP")
        XCTAssertEqual(s.jira.items.filter { $0.project == "NEWP" }.map(\.type), ["Initiative", "Epic", "Story", "Epic", "Epic"])
        XCTAssertTrue(s.jira.items.allSatisfy(\.proposed))
        let again = MeetingStore(directory: dir)
        XCTAssertEqual(again.jira.items.count, 5)
        XCTAssertEqual(again.jira.emptyProjects, ["NEWP"])
    }

    func testUnreadableFileIsNeverWrittenOver() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: dir.appendingPathComponent("jira.json"))
        let s = MeetingStore(directory: dir)
        s.jiraSetEmptyProjects(["X"])
        XCTAssertEqual(try String(contentsOf: dir.appendingPathComponent("jira.json")), "not json")
    }

    /// 0.11: a mark for each issue type beside its key; one the team made up gets the plain one.
    func testEveryIssueTypeHasItsOwnMark() {
        let known = ["Initiative", "Epic", "Story", "Task", "Sub-task", "Bug", "Milestone"]
        XCTAssertEqual(Set(known.map(JiraIcon.symbol)).count, known.count)
        XCTAssertEqual(JiraIcon.symbol(" epic "), JiraIcon.symbol("Epic"))
        XCTAssertEqual(JiraIcon.symbol("Paperwork"), JiraIcon.symbol(""))
    }
}

import XCTest
@testable import RecapLaps

/// 0.13: products by functional area, what waits on what, and a team that was listed as a project. Made-up people and work.
final class ProductWorkTests: XCTestCase {
    private var cal: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "America/New_York")!; return c }
    private func day(_ m: Int, _ d: Int, _ y: Int = 2026) -> Date { cal.date(from: DateComponents(year: y, month: m, day: d, hour: 9))! }
    private var now: Date { day(12, 25) }

    private var org: KnowHow {
        var k = KnowHow()
        k.areas = [FunctionalArea(name: "Operations", lead: "Marcus Lee", members: ["Sam Ortiz"]),
                   FunctionalArea(name: "Infrastructure", lead: "Luis Vega", members: []),
                   FunctionalArea(name: "Data Engineering", lead: "Ravi Shah", members: [])]
        return k
    }
    private func add(_ kind: ProjectStatus.Kind, _ t: String, area: String? = nil, ref: String? = nil) -> StatusBook.Update.Change {
        var c = StatusBook.Update.Change(action: .add, ref: ref, kind: kind, text: t, heard: nil)
        c.area = area
        return c
    }
    private func page(named name: String = "Orion", _ changes: [StatusBook.Update.Change], waits: [StatusBook.Update.WaitsOn] = [], meeting: UUID = UUID()) -> ProjectStatus {
        StatusBook.apply(.init(level: .atRisk, note: "", changes: changes, gaps: [], waits: waits), to: ProjectStatus(name: name, updatedAt: day(12, 20)),
                         meetingID: meeting, meetingTitle: "Standup", date: day(12, 20))
    }
    private var chain: ProjectStatus {
        page([add(.milestone, "Copy test Dec 23", area: "Data Engineering", ref: "new1"), add(.milestone, "Cutover Dec 30", area: "Infrastructure", ref: "new2"),
              add(.milestone, "Runbook Dec 31", area: "Operations", ref: "new3")],
             waits: [.init(ref: "new2", on: "new1", heard: "not until the copy works", agreed: true), .init(ref: "new3", on: "new2")])
    }
    private func work(_ p: ProjectStatus, _ actions: [ActionItem] = [], jira: [JiraItem] = [], org k: KnowHow? = nil) -> ProductWork {
        let m = Meeting.new(startedAt: day(12, 20))
        return ProductWork.build(project: p.name, page: p, actions: actions.map { .init(meeting: m, item: $0) }, jira: jira, knowHow: k ?? org, me: "Pat Doe", now: now, calendar: cal)
    }
    private func item(_ key: String, _ type: String = "Epic", _ summary: String, end: Date? = nil, components: [String] = [], links: [JiraLink] = [], parent: String? = nil, status: String = "In Progress") -> JiraItem {
        var i = JiraItem(key: key, summary: summary, type: type, status: status)
        i.targetEnd = end; i.components = components; i.links = links; i.parent = parent
        return i
    }

    /// A list never leaves a late one out, though a track has room for three.
    func testEveryLateDateIsCounted() {
        let w = work(page((1...5).map { add(.milestone, "Copy test \($0) Dec 2\($0 - 1)", area: "Operations") }))
        XCTAssertEqual(w.steps.filter { $0.state == .late }.count, 3)
        XCTAssertEqual(StepRun.order(w.whole).filter { $0.state == .late }.count, 5)
    }

    // MARK: Areas

    func testWorkIsSplitByAreaInTheUsersOrder() {
        let w = work(chain)
        XCTAssertEqual(w.areas.map(\.name), ["Operations", "Infrastructure", "Data Engineering"])
        XCTAssertEqual(w.areas[2].steps.first?.title, "Copy test")
        XCTAssertEqual(w.areas[2].steps.first?.state, .late)
    }

    func testAJiraComponentIsAnArea() {
        let jira = [item("OR-1", "Epic", "Network rules", end: day(1, 5, 2027), components: ["infra-structure"]),
                    item("OR-2", "Epic", "Alert rules", end: day(1, 6, 2027)), item("OR-3", "Story", "One alert", components: ["DevOps"], parent: "OR-2")]
        let w = work(ProjectStatus(name: "Orion", updatedAt: now), jira: jira)
        XCTAssertEqual(w.areas.map(\.name), ["Infrastructure", "DevOps"], "spelled differently is the same area; an epic takes its stories' component")
        XCTAssertEqual(org.missing(components: ["Infrastructure", "DevOps", "devops"]), ["DevOps"])
    }

    func testSomeoneFromAnotherAreaIsHelping() {
        func a(_ t: String, _ who: String, _ area: String?) -> ActionItem { ActionItem(id: UUID(), text: t, done: false, owner: who, area: area) }
        let w = work(ProjectStatus(name: "Orion", updatedAt: now), [a("Check it", "Sam Ortiz", "Infrastructure"), a("Move it", "Luis Vega", "Infrastructure"), a("Write it up", "Sam Ortiz", nil)])
        let infra = w.areas.first { $0.name == "Infrastructure" }!
        XCTAssertEqual(infra.people.first { $0.name == "Sam Ortiz" }?.helping, true)
        XCTAssertEqual(infra.people.first { $0.name == "Luis Vega" }?.helping, false)
        XCTAssertEqual(w.areas.first { $0.name == "Operations" }?.actions.count, 1, "untagged work is their own area's")
    }

    // MARK: Waits

    func testAMeetingSuggestsAndTheUserDecides() {
        var p = chain
        XCTAssertEqual(p.needs.map(\.state), [.suggested, .suggested])
        XCTAssertNil(work(p).headline, "nothing counts until the user says so")
        XCTAssertEqual(work(p).toCheck.count, 2)
        for i in p.needs.indices { p.needs[i].state = .yes }
        let w = work(p)
        XCTAssertEqual(w.headline, "Copy test is late. It holds up Infrastructure, then Operations.")
        let copy = w.steps.first { $0.title == "Copy test" }!, run = w.steps.first { $0.title == "Runbook" }!
        XCTAssertTrue(w.goesInCircles(from: run.id, to: copy.id))
        XCTAssertFalse(w.goesInCircles(from: copy.id, to: run.id))
        XCTAssertEqual(w.line(w.areas[1], now: now, calendar: cal).text, "Waiting on Copy test")
        p.needs[0].state = .no
        XCTAssertEqual(work(p).waits.count, 1)
    }

    func testJiraLinksCountForTheEpicTheyAreUnder() {
        let jira = [item("OR-1", "Epic", "Alpha", end: day(1, 5, 2027)), item("OR-2", "Epic", "Beta", end: day(1, 9, 2027)),
                    item("OR-3", "Story", "s", links: [JiraLink(relation: "is blocked by", key: "OR-4")], parent: "OR-2"), item("OR-4", "Story", "t", parent: "OR-1")]
        var p = ProjectStatus(name: "Orion", updatedAt: now)
        let w = work(p, jira: jira)
        XCTAssertEqual(w.waits.map(\.id), ["jira:OR-1>jira:OR-2"])
        XCTAssertEqual(w.waits.first?.confirmed, false)
        p.needs = [.init(from: "jira:OR-1", to: "jira:OR-2", state: .no, at: now)]
        XCTAssertTrue(work(p, jira: jira).waits.isEmpty, "no stays no at the next import")
        XCTAssertEqual(ProductWork.comesFirst("blocks"), true)
        XCTAssertEqual(ProductWork.comesFirst("blocks (inward)"), false)
        XCTAssertEqual(ProductWork.comesFirst("depends on"), false)
        XCTAssertEqual(ProductWork.comesFirst("is depended on by"), true)
        XCTAssertNil(ProductWork.comesFirst("relates to"))
    }

    func testDatesThatDontFit() {
        var p = page([add(.milestone, "Cutover Jan 9", ref: "new1"), add(.milestone, "Runbook Jan 6", ref: "new2")], waits: [.init(ref: "new2", on: "new1")])
        p.needs[0].state = .yes
        XCTAssertEqual(work(p).clashes(calendar: cal).map(\.step.title), ["Runbook"])
    }

    func testTracksRunInTimeOrder() {
        var p = chain
        for i in p.needs.indices { p.needs[i].state = .yes }
        let w = work(p), t = TrackLayout.make(w.steps, waits: w.waits)
        func col(_ n: String) -> Int { t.column[w.steps.first { $0.title == n }!.id]! }
        XCTAssertEqual(col("Copy test"), 0)
        XCTAssertEqual(t.now, 1)
        XCTAssertTrue(col("Cutover") >= t.now && col("Runbook") > col("Cutover"))
        XCTAssertEqual(TrackLayout.make([], waits: []).count, 0)
    }

    func testTheReplySaysWhatWaits() {
        let reply = #"{"status":"at_risk","changes":[{"action":"add","id":"new1","kind":"milestone","text":"A Jan 5","area":"Operations"},{"action":"add","id":"new2","kind":"milestone","text":"B Jan 9"}],"gaps":[],"waits":[{"id":"new2","on":"new1","heard":"after A","agreed":"false"},{"id":"new2"},{"id":"m9","on":"new1"}]}"#
        let u = BriefParser.parseStatus(reply)!
        XCTAssertEqual(u.waits.count, 2)
        let p = StatusBook.apply(u, to: ProjectStatus(name: "Orion", updatedAt: now), meetingID: UUID(), meetingTitle: "x", date: now)
        XCTAssertEqual(p.items[0].area, "Operations", "milestones get an area too")
        XCTAssertEqual(p.needs.count, 1, "an unknown line is left out")
        XCTAssertEqual(p.needs[0].agreed, false)
        XCTAssertNil(p.items[0].roamSuggested)
    }

    // MARK: Stored

    func testWaitsAreKeptMergedAndOlderPagesLoad() throws {
        let old = #"{"name":"Orion","updatedAt":"2026-12-20T00:00:00Z"}"#
        let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601
        XCTAssertTrue(try d.decode(ProjectStatus.self, from: Data(old.utf8)).needs.isEmpty)
        let base = SyncMerge.asStored(chain)
        XCTAssertEqual(base.needs.count, 2)
        var mine = base, theirs = base
        mine.needs[0].state = .yes; mine.needs[0].at = day(12, 24)
        theirs.needs[1].state = .no; theirs.needs[1].at = day(12, 25); theirs.updatedAt = day(12, 25)
        XCTAssertEqual(ProjectStatus.merge(mine: mine, theirs: theirs, base: base).needs.map(\.state), [.yes, .no])
        XCTAssertEqual(ProjectStatus.merge(mine: mine, theirs: base, base: nil).needs[0].state, .yes, "an answer beats a suggestion")
        let odd = #"{"name":"Orion","updatedAt":"2026-12-20T00:00:00Z","needs":[{"from":"a","to":"b","state":"later on","at":"2026-12-20T00:00:00Z"},{"from":1}]}"#
        XCTAssertEqual(try d.decode(ProjectStatus.self, from: Data(odd.utf8)).needs.map(\.state), [.other])
    }

    func testADeletedMeetingTakesItsSuggestions() {
        let id = UUID()
        var p = page([add(.milestone, "A Jan 5", ref: "new1"), add(.milestone, "B Jan 9", ref: "new2"), add(.milestone, "C Jan 12", ref: "new3")],
                     waits: [.init(ref: "new2", on: "new1", heard: "after A"), .init(ref: "new3", on: "new2")], meeting: id)
        p.needs[0].state = .yes
        let f = StatusBook.forget(id, in: p)
        XCTAssertEqual(f.needs.count, 1)
        XCTAssertNil(f.needs[0].heard)
    }

    // MARK: A team that was a project

    func testATeamsWorkGoesToTheProductsItIsFor() {
        var team = page(named: "Ops Team", [add(.milestone, "Dashboards for Lyra Jan 7"), add(.risk, "On-call is thin"), add(.decision, "Weekly handover"), add(.milestone, "Old thing Dec 1")])
        team.items[3].closed = true
        team.gaps = ["Who covers weekends?"]
        let orion = ProjectStatus(name: "Orion", updatedAt: now), lyra = ProjectStatus(name: "Lyra", updatedAt: now)
        var lines = TeamMove.lines(team, actions: [], main: "Orion", others: [orion, lyra])
        XCTAssertEqual(lines.map(\.goal), [.project("Lyra"), .project("Orion"), .project("Orion")])

        let after = TeamMove.pages([orion, lyra, team], moving: team, lines: lines, main: "Orion", area: "Operations", now: now)
        XCTAssertEqual(Set(after.map(\.name)), ["Orion", "Lyra"])
        let o = after.first { $0.name == "Orion" }!, l = after.first { $0.name == "Lyra" }!
        XCTAssertEqual(o.items.count, 3, "with what's closed")
        XCTAssertEqual(l.items.map(\.area), ["Operations"])
        XCTAssertTrue(o.matches("Ops Team"))
        XCTAssertFalse(l.matches("Ops Team"))
        XCTAssertEqual(o.gapAreas[ProjectStatus.key("Who covers weekends?")], "Operations")
        XCTAssertEqual(o.level, orion.level, "the product's own status stands")

        lines[1].goal = .team
        let kept = TeamMove.pages([orion, lyra, team], moving: team, lines: lines, main: "Orion", area: "Operations", now: now)
        let t = kept.first { $0.name == "Operations" }!
        XCTAssertEqual(t.items.map(\.text), ["On-call is thin"])
        XCTAssertTrue(org.isTeam(t))
        XCTAssertTrue(t.matches("Ops Team"))
        XCTAssertFalse(kept.first { $0.name == "Orion" }!.matches("Ops Team"))
        XCTAssertEqual(kept.count, 3)
    }

    @MainActor func testMovingATeamIsOneUndo() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = MeetingStore(directory: dir)
        store.saveProject(ProjectStatus(name: "Orion", updatedAt: now))
        let team = page(named: "Ops Team", [add(.risk, "On-call is thin")])
        store.saveProject(team)
        var m = Meeting.new(startedAt: day(12, 20))
        m.record = MeetingRecord(decisions: [], openQuestions: [], risks: [], projects: ["Ops Team"])
        m.actions = [ActionItem(id: UUID(), text: "Write the guide", done: false, owner: "Sam")]
        store.save(m)
        let lines = TeamMove.lines(store.project(named: "Ops Team")!, actions: store.work(for: "Ops Team").areas.flatMap(\.actions), main: "Orion", others: store.products.filter { $0.name == "Orion" })
        XCTAssertEqual(lines.count, 2)
        store.moveTeam("Ops Team", lines: lines, main: "Orion", area: "Operations")
        XCTAssertEqual(store.projects.map(\.name), ["Orion"])
        XCTAssertEqual(store.meeting(m.id)?.actions?.first?.area, "Operations")
        XCTAssertEqual(store.knowHow.areas.map(\.name), ["Operations"])
        XCTAssertEqual(store.work(for: "Orion").areas.first { $0.name == "Operations" }?.open, 2)
        UndoCenter.shared.undoLatest()
        XCTAssertEqual(Set(store.projects.map(\.name)), ["Orion", "Ops Team"])
        XCTAssertNil(store.meeting(m.id)?.actions?.first?.area)
        XCTAssertTrue(store.knowHow.areas.isEmpty)
    }

    @MainActor func testRenamingKeepsTheOldName() {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = MeetingStore(directory: dir)
        store.saveProject(page([add(.risk, "Rain")]))
        store.saveProject(ProjectStatus(name: "Lyra", updatedAt: now))
        store.setCover("Dana Reyes", area: "Operations", project: "Orion", true)
        XCTAssertFalse(store.canRename("Orion", to: "lyra"))
        XCTAssertFalse(store.canRename("Orion", to: "  "))
        store.renameProject("Orion", to: "Nova")
        XCTAssertEqual(store.project(named: "Orion")?.name, "Nova")
        XCTAssertEqual(store.project(named: "Nova")?.items.count, 1)
        XCTAssertEqual(store.projects.count, 2)
        XCTAssertEqual(store.knowHow.covers.first?.project, "Nova")
        UndoCenter.shared.undoLatest()
        XCTAssertEqual(store.project(named: "Orion")?.name, "Orion")
        XCTAssertNil(store.project(named: "Nova"))
        XCTAssertEqual(store.knowHow.covers.first?.project, "Orion")
        store.renameProject("Orion", to: "ORION")
        XCTAssertEqual(store.project(named: "orion")?.aliases, [])
    }

    @MainActor func testOnlyTheUserMakesAProject() {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = MeetingStore(directory: dir)
        var m = Meeting.new(startedAt: day(12, 20))
        m.record = MeetingRecord(decisions: [], openQuestions: [], risks: [], projects: ["Cutover plan", "Operations"])
        store.save(m)
        store.addArea("Operations")
        XCTAssertEqual(store.newProjectNames.map(\.name), ["Cutover plan"], "an area isn't asked about")
        XCTAssertTrue(store.projects.isEmpty)
        store.addProject("Orion", heardAs: "Cutover plan")
        XCTAssertTrue(store.newProjectNames.isEmpty)
        XCTAssertEqual(store.projectMeetings("Orion").count, 1)
        store.addProject("Lyra")
        store.linkMeeting(m.id, to: "Lyra", true)
        XCTAssertEqual(store.projectMeetings("Lyra").count, 1)
        XCTAssertEqual(store.projectMeetings("Orion").count, 1, "a meeting can be about several")
        store.linkMeeting(m.id, to: "Orion", false)
        XCTAssertEqual(store.projectMeetings("Orion").count, 0)
        for _ in 0..<4 { UndoCenter.shared.undoLatest() }
        XCTAssertEqual(store.newProjectNames.count, 1)
        store.notAProject("Cutover plan")
        XCTAssertTrue(store.newProjectNames.isEmpty)
        UndoCenter.shared.undoLatest()
        XCTAssertEqual(store.newProjectNames.count, 1)
    }

    @MainActor func testChangingALinesWords() {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = MeetingStore(directory: dir)
        let p = page([add(.risk, "Rain")])
        store.saveProject(p)
        store.editLine(p.items[0].id, text: "  Heavy rain ", in: "Orion")
        XCTAssertEqual(store.project(named: "Orion")?.items[0].text, "Heavy rain")
        XCTAssertEqual(store.project(named: "Orion")?.items[0].confirmed, true)
        XCTAssertTrue(store.project(named: "Orion")?.proposals.contains { $0.itemID == p.items[0].id } == false)
        store.editLine(p.items[0].id, text: " ", in: "Orion")
        UndoCenter.shared.undoLatest()
        XCTAssertEqual(store.project(named: "Orion")?.items[0].text, "Rain")
    }

    func testThreeAreasAtOnceIsStretched() {
        let s = Stretched.find([("Operations", day(12, 28)), ("DevOps", day(12, 30)), ("Infrastructure", day(1, 3, 2027)), ("operations", day(12, 29))], now: now, calendar: cal)
        XCTAssertEqual(s?.areas.count, 3)
        XCTAssertNil(Stretched.find([("Operations", day(12, 28)), ("DevOps", day(12, 30)), ("Infrastructure", day(2, 3, 2027))], now: now, calendar: cal))
    }

    /// The later one waits on the first. The AI got it the other way round until 0.55.
    func testAWaitIsSaidTheRightWayRound() {
        let n = ProjectStatus.Need(from: "item:a", to: "item:b", state: .yes, at: Date())
        XCTAssertEqual(n.words(from: "Test access", to: "Copy test"), "\u{201C}Copy test\u{201D} waits on \u{201C}Test access\u{201D}")
    }
}

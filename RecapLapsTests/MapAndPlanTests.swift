import XCTest
@testable import RecapLaps

/// 0.15: maps, the Jira plan and Across projects. Made-up people and work.
final class MapAndPlanTests: XCTestCase {
    private var cal: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "America/New_York")!; return c }
    private func day(_ m: Int, _ d: Int, _ y: Int = 2026) -> Date { cal.date(from: DateComponents(year: y, month: m, day: d, hour: 9))! }
    private var now: Date { day(12, 25) }

    private func map(_ kind: WorkMap.Kind, _ names: [String], _ links: [(String, String)] = []) -> WorkMap {
        var m = WorkMap(kind: kind, title: "Sample")
        m.boxes = names.map { WorkMap.Box(id: $0, title: $0) }
        for l in links { m.link(l.0, l.1, sure: true) }
        return m
    }

    // MARK: Changing a map

    func testSomeoneWorksForOnePersonAndNeverInACircle() {
        var m = map(.organization, ["Ana", "Bo", "Cy"], [("Ana", "Bo"), ("Bo", "Cy")])
        m.link("Ana", "Cy", sure: true)
        XCTAssertEqual(m.before("Cy").map(\.from), ["Ana"])
        m.link("Cy", "Ana", sure: true)
        XCTAssertTrue(m.before("Ana").isEmpty)
    }

    func testRemovingAStepJoinsTheOnesAroundIt() {
        var m = map(.process, ["a", "b", "c"], [("a", "b"), ("b", "c")])
        m.remove("b")
        XCTAssertEqual(m.links.map(\.id), ["a>c"])
    }

    func testAReplyChangesTheMapAndAGuessNeverMovesSomeonePlaced() throws {
        let reply = """
            Here: {"say":"Added Ravi.","question":"Does Ravi work for Luis?","choices":["Yes","No"],"changes":[
            {"op":"link","from":"Luis","to":"new1","sure":false},{"op":"add","id":"new1","title":"Ravi S.","area":"Data","sure":false},
            {"op":"link","from":"Luis","to":"Owen","sure":false},{"op":"link","from":"nobody","to":"Owen","sure":true},{"op":7}]}
            """
        let r = try XCTUnwrap(MapPrompt.parse(reply))
        XCTAssertEqual(r.changes.count, 4)
        let m = MapPrompt.apply(r, to: map(.organization, ["Luis", "Dana", "Owen"], [("Dana", "Owen")]), people: [Person(name: "Ravi Shah", role: "")])
        let ravi = try XCTUnwrap(m.boxes.last)
        XCTAssertFalse(ravi.sure)
        XCTAssertEqual(m.before(ravi.id).first?.from, "Luis")
        XCTAssertEqual(m.before("Owen").map(\.from), ["Dana"])
    }

    func testAddingSomeoneAlreadyThereChangesThem() {
        var r = MapPrompt.Reply()
        r.changes = [.init(op: "add", id: "new1", title: "Dana R.", area: "Cyber Security", sure: true)]
        var m = map(.organization, ["Dana Reyes"])
        m.boxes[0].sure = false
        let out = MapPrompt.apply(r, to: m)
        XCTAssertEqual(out.boxes.count, 1)
        XCTAssertEqual(out.boxes[0].title, "Dana Reyes")
        XCTAssertEqual(out.boxes[0].area, "Cyber Security")
        XCTAssertTrue(out.boxes[0].sure)
    }

    func testNamesGoToTheAIShort() {
        XCTAssertTrue(MapPrompt.text(map(.organization, ["Dana Reyes"])).contains("Dana R."))
        XCTAssertFalse(MapPrompt.text(map(.organization, ["Dana Reyes"])).contains("Reyes,"))
    }

    // MARK: Two devices, and Undo

    func testBothDevicesChangesAreKept() {
        let base = map(.process, ["a", "b"], [("a", "b")])
        var mine = base, theirs = base
        mine.boxes[0].title = "First"
        theirs.boxes.append(.init(id: "c", title: "Third")); theirs.link("b", "c", sure: true)
        let out = WorkMap.merge(mine: mine, theirs: theirs, base: base)
        XCTAssertEqual(Set(out.boxes.map(\.title)), ["First", "b", "Third"])
        XCTAssertEqual(out.links.count, 2)
    }

    func testUndoTakesOutOnlyItsOwnChange() {
        let was = map(.process, ["a"])
        var saved = was
        saved.boxes.append(.init(id: "b", title: "Second"))
        var later = saved
        later.boxes[0].title = "Renamed since"
        let back = WorkMap.merge(mine: later, theirs: was, base: saved, preferMine: true)
        XCTAssertEqual(back.boxes.map(\.title), ["Renamed since"])
    }

    func testABookFromALaterVersionStillLoads() throws {
        let json = #"{"maps":[{"id":"00000000-0000-0000-0000-000000000001","kind":"network","title":"T","boxes":[{"id":"a","title":"A","asks":false,"sure":true,"new":1},{"odd":true}]}],"extra":2}"#
        let b = try JSONDecoder().decode(MapBook.self, from: Data(json.utf8))
        XCTAssertEqual(b.maps.first?.boxes.map(\.id), ["a"])
        XCTAssertEqual(b.maps.first?.kind, .process)
    }

    @MainActor func testMapsAreSavedAndAFileThatCantBeReadIsNeverWrittenOver() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = MeetingStore(directory: dir)
        let id = try XCTUnwrap(store.startMap(.process, title: "Releasing"))
        XCTAssertEqual(MeetingStore(directory: dir).map(id)?.title, "Releasing")
        try Data("not json".utf8).write(to: dir.appendingPathComponent("maps.json"))
        let other = MeetingStore(directory: dir)
        _ = other.startMap(.process, title: "Another")
        XCTAssertEqual(try String(contentsOf: dir.appendingPathComponent("maps.json"), encoding: .utf8), "not json")
    }

    // MARK: Drawing

    func testNothingOverlaps() {
        var big = map(.organization, ["a", "b", "c", "d"] + (1...9).map { "p\($0)" }, [("a", "b"), ("a", "c"), ("c", "d")])
        for i in 1...7 { big.link("b", "p\(i)", sure: true) }
        var flow = map(.process, ["a", "b", "c", "d", "e"], [("a", "b"), ("b", "c"), ("c", "d"), ("d", "b"), ("b", "e")])
        flow.boxes[0].area = "One"; flow.boxes[1].area = "Two"; flow.boxes[2].area = "One"
        for m in [big, flow] {
            let l = MapLayout.build(m)
            XCTAssertEqual(l.spots.count, m.boxes.count)
            let all = Array(l.spots.values)
            for i in all.indices { for j in all.indices where j > i { XCTAssertFalse(all[i].intersects(all[j])) } }
            for r in all { XCTAssertGreaterThanOrEqual(r.minX, 0); XCTAssertLessThanOrEqual(r.maxX, l.size.width); XCTAssertLessThanOrEqual(r.maxY, l.size.height) }
        }
    }

    func testArrowsNeverCrossAStep() {
        var m = map(.process, ["a", "b", "c", "d", "e"], [("a", "b"), ("b", "c"), ("c", "d"), ("d", "b"), ("a", "d"), ("d", "e"), ("e", "a")])
        for (i, n) in ["One", "Two", "One", "Two", "Three"].enumerated() { m.boxes[i].area = n }
        let l = MapLayout.build(m)
        for link in m.links {
            let p = l.route(link, .process)
            XCTAssertGreaterThan(p.count, 1)
            for (x, y) in zip(p, p.dropFirst()) {
                let line = CGRect(x: min(x.x, y.x), y: min(x.y, y.y), width: abs(x.x - y.x), height: abs(x.y - y.y)).insetBy(dx: -0.1, dy: -0.1)
                for (id, s) in l.spots where id != link.from && id != link.to { XCTAssertFalse(line.intersects(s.insetBy(dx: 1, dy: 1)), "\(link.id) crosses \(id)") }
            }
        }
    }

    func testStepsAreInOrderAndACheckCanGoBack() {
        let m = map(.process, ["c", "a", "b"], [("a", "b"), ("b", "c"), ("c", "b")])
        XCTAssertEqual(MapLayout.inOrder(m).map(\.id), ["a", "b", "c"])
        XCTAssertEqual(MapLayout.backward(m), ["c>b"])
    }

    func testMermaidIsSafeAndMarksWhatIsNotConfirmed() {
        var m = map(.process, ["a", "b"], [])
        m.boxes[0].title = "Say \"go\" <now>"; m.boxes[0].asks = true; m.boxes[1].sure = false
        m.link("a", "b", label: "Yes", sure: false)
        let t = m.mermaid
        XCTAssertTrue(t.hasPrefix("flowchart LR"))
        XCTAssertTrue(t.contains("b1{\"Say #quot;go#quot; #lt;now#gt;\"}"))
        XCTAssertTrue(t.contains("b1 -.->|\"Yes\"| b2"))
        XCTAssertTrue(t.contains("class b2 open"))
    }

    // MARK: Jira's plan

    private func item(_ n: Int, _ type: String, _ t: String, _ due: Date? = nil, under: Int? = nil, status: String = "To Do") -> JiraItem {
        var j = JiraItem(key: "ORI-\(n)", summary: t, type: type, status: status)
        j.targetEnd = due
        j.parent = under.map { "ORI-\($0)" }
        return j
    }

    func testDatesTooCloseAreOneMarkAndLateStaysApart() throws {
        var b = JiraBook()
        b.items = [item(1, "Initiative", "Release"), item(2, "Initiative", "MILESTONE - Release"), item(3, "Milestone", "One", day(12, 24), under: 2), item(4, "Epic", "Two", day(12, 26), under: 1)]
            + (10..<15).map { item($0, "Milestone", "Step \($0)", day(12, 31), under: 2) }
        let road = JiraPlan.road(b, project: "ORI", now: now, calendar: cal)
        XCTAssertEqual(road.lanes.map(\.name), ["Release"])
        let marks = try XCTUnwrap(road.lanes.first?.marks)
        XCTAssertEqual(marks.map(\.late), [true, false])
        XCTAssertEqual(marks.last?.items.count, 6)
        XCTAssertEqual(road.months.count, 5)
        XCTAssertTrue(road.undated.isEmpty)
    }

    func testWhatToFixIsSaidFirst() {
        var b = JiraBook()
        b.items = [item(3, "Milestone", "One", day(12, 1), under: 1), item(9, "Epic", "Loose")] + (10..<14).map { item($0, "Milestone", "Step \($0)", day(12, 31), under: 1) }
        let f = JiraPlan.fixes(b, project: "ORI", now: now, calendar: cal)
        XCTAssertEqual(f.map(\.kind), [.sameDate, .late, .loose])
        XCTAssertEqual(f[1].title, "1 is late and not started")
        XCTAssertTrue(JiraPlan.words(f, dated: 5, project: "ORI").hasPrefix("1 is late and not started."))
        XCTAssertEqual(JiraPlan.words([], dated: 3, project: "ORI"), "Nothing is late, and no date looks wrong.")
        XCTAssertNil(JiraPlan.ask(f[1], project: "ORI"))
        XCTAssertNotNil(JiraPlan.ask(f[2], project: "ORI"))
    }

    // MARK: Across projects

    func testPulledTwoWaysNeedsTwoProjectsCloseTogether() {
        let w: [AcrossProjects.Wanted] = [
            .init(name: "Sam Ortiz", project: "Orion", what: "Runbook", date: day(1, 5, 2027)), .init(name: "Sam Ortiz", project: "Lyra", what: "Alerts", date: day(1, 6, 2027)),
            .init(name: "Priya Shah", project: "Orion", what: "Copy", date: day(12, 28)), .init(name: "Priya Shah", project: "Lyra", what: "Clean-up", date: day(1, 6, 2027)),
            .init(name: "Owen Clark", project: "Orion", what: "A", date: day(12, 28)), .init(name: "Owen Clark", project: "Orion", what: "B", date: day(12, 28))]
        let p = AcrossProjects.pulls(w, now: now, calendar: cal)
        XCTAssertEqual(p.map(\.name), ["Sam Ortiz"])
        XCTAssertEqual(Set(p[0].items.map(\.project)), ["Orion", "Lyra"])
    }

    func testACombinedMeetingIsSortedByProject() {
        var m = Meeting.new(startedAt: day(12, 23))
        m.summary = "- Short standup\n- Orion: the copy test is late"
        m.record = MeetingRecord(decisions: [], openQuestions: [], risks: [], projects: ["Orion", "Lyra"])
        m.actions = [ActionItem(id: UUID(), text: "Send the Lyra test plan", done: false), ActionItem(id: UUID(), text: "Review the slides", done: false, mine: true)]
        let parts = AcrossProjects.split(m, pages: [], now: now)
        XCTAssertEqual(parts.map(\.project), ["Orion", "Lyra", ""])
        XCTAssertEqual(parts[0].lines.map(\.text), ["the copy test is late"])
        XCTAssertEqual(parts[1].lines.map(\.text), ["Send the Lyra test plan"])
        XCTAssertEqual(parts[2].lines.map(\.text), ["Review the slides", "Short standup"])
        XCTAssertEqual(AcrossProjects.loose([m], pages: [], now: now).map(\.item.text), ["Review the slides"])
    }

    // MARK: Updates by team, and names

    private var teams: KnowHow {
        var k = KnowHow()
        k.areas = [FunctionalArea(name: "Infrastructure", lead: "Luis Vega", members: ["Sam Ortiz"]), FunctionalArea(name: "Cyber Security", lead: nil, members: [])]
        return k
    }

    func testWhoseWorkItIs() {
        func read(_ s: String) -> OwnerNames.Who { OwnerNames.read(s, knowHow: teams, me: "Pat Doe") }
        XCTAssertEqual(read("Ana Diaz and Bo Park").people, ["Ana Diaz", "Bo Park"])
        XCTAssertEqual(read("Tom (logs and support)").people, ["Tom (logs and support)"])
        XCTAssertEqual(read("you (Pat)").people, ["Pat Doe"])
        XCTAssertEqual(read("Ana / Cyber"), .init(people: ["Ana"], group: "Cyber"))
        XCTAssertEqual(read("Infrastructure team"), .init(people: [], group: "Infrastructure team"))
        XCTAssertEqual(read("Diaz, Ana").people, ["Diaz, Ana"])
        XCTAssertTrue(read("someone").isNobody)
    }

    func testNamesAreAskedAboutNeverGuessed() {
        let work: [(people: [String], team: String?)] = [(["Tom Wheelan"], nil), (["Tom Wheelan"], nil), (["Tom Wheelen"], nil), (["Rich"], nil), (["Richard Bell"], nil), (["Kim Park"], "Infrastructure"), (["Sam Ortiz"], "Infrastructure")]
        let c = OwnerNames.checks(work, known: [], teams: teams.areas)
        XCTAssertEqual(c.map(\.kind), [.spelling("Tom Wheelan", "Tom Wheelen"), .team("Kim Park", "Infrastructure"), .short("Rich", ["Richard Bell"])])
        XCTAssertFalse(OwnerNames.checks(work, known: [], teams: teams.areas, settled: [c[0].id]).contains { $0.kind == c[0].kind })
        XCTAssertFalse(OwnerNames.close("dana", "darah"))
        XCTAssertFalse(OwnerNames.close("lee", "lew"))
    }

    func testRenamingLeavesTheOthersAlone() {
        XCTAssertEqual(OwnerNames.renamed("Rich and Ana Diaz", from: "Rich", to: "Richard Bell"), "Richard Bell and Ana Diaz")
        XCTAssertEqual(OwnerNames.renamed("Richard Bell and Rich", from: "Rich", to: "Richard Bell"), "Richard Bell")
        XCTAssertEqual(OwnerNames.renamed("Richie", from: "Rich", to: "Richard Bell"), "Richie")
    }

    func testAnUpdateByTeamAndOneTeamsPeople() {
        func act(_ t: String, _ who: [String], team: String?, due: Date? = nil, group: String? = nil) -> DailyUpdate.Action {
            .init(text: t, owner: "", due: due, done: false, projects: ["Orion"], people: who, group: group, team: team)
        }
        let list = [act("Rules", ["Sam Ortiz"], team: "Infrastructure", due: day(12, 28)), act("Alerts", ["Sam Ortiz", "Owen Clark"], team: "DevOps"), act("Slides", [], team: nil),
                    act("Cover", [], team: "Infrastructure", group: "Infrastructure team")]
        let t = DailyUpdate.byTeam(list, teams: teams.areas, now: now, calendar: cal)
        XCTAssertEqual(t.map(\.name), ["Infrastructure", "DevOps", DailyUpdate.noTeam])
        XCTAssertEqual(t[0].rows.first?.note, "Orion, Sam Ortiz, Dec 28")
        let home: (String) -> [String] = { $0 == "Sam Ortiz" ? ["Infrastructure"] : ["DevOps"] }
        let p = DailyUpdate.byPerson(.weekly, actions: list, team: Subject.key("Infrastructure"), home: home, now: now, calendar: cal)
        XCTAssertEqual(p.map(\.name), ["Sam Ortiz", "Infrastructure team"])
        XCTAssertEqual(p[0].rows.map(\.note), ["Orion, Dec 28", "Orion, with Owen, helping DevOps"])
        XCTAssertEqual(DailyUpdate.byPerson(.evening, actions: list, home: home, now: now, calendar: cal).map(\.name), ["Owen Clark", "Sam Ortiz", "Infrastructure team", "Nobody yet"])
        XCTAssertEqual(DailyUpdate.start(.weekly, now: now, calendar: cal), cal.startOfDay(for: day(12, 18)))
    }

    @MainActor func testOneAnswerCorrectsEveryActionAndUndoPutsItBack() {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = MeetingStore(directory: dir)
        var m = Meeting.new(startedAt: Date())
        m.actions = (0..<35).map { ActionItem(id: UUID(), text: "Item \($0)", done: false, owner: $0 == 0 ? "Rich and Ana Diaz" : "Rich") }
        store.save(m)
        store.sameName("Rich", "Richard Bell")
        XCTAssertEqual(Set(store.meeting(m.id)?.actions?.compactMap(\.owner) ?? []), ["Richard Bell and Ana Diaz", "Richard Bell"])
        XCTAssertEqual(store.people.map(\.name), ["Richard Bell"])
        UndoCenter.shared.undoLatest()
        XCTAssertEqual(Set(store.meeting(m.id)?.actions?.compactMap(\.owner) ?? []), ["Rich and Ana Diaz", "Rich"])
        XCTAssertTrue(store.people.isEmpty)
    }

    /// 0.75: once two names are one person, an invite with the old name isn't somebody new.
    @MainActor func testTheOldNameStaysAsAnotherWayTheyreWritten() {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = MeetingStore(directory: dir)
        store.setPeople([Person(name: "Rich Bell", role: "Leads Database"), Person(name: "Richard Bell", role: "", also: ["R Alan Bell"])])
        store.sameName("Richard Bell", "Rich Bell")
        XCTAssertEqual(store.people.map(\.name), ["Rich Bell"])
        XCTAssertEqual(store.people.first?.also, ["Richard Bell", "R Alan Bell"])
        XCTAssertEqual(PeopleBook(people: store.people, met: ["Richard Bell"]).list().map(\.name), ["Rich Bell"])
    }

    /// 0.75: renaming a repeat to somebody already on a team used to take them off it.
    @MainActor func testRenamingToSomeoneAlreadyHereKeepsTheirTeamAndJob() {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = MeetingStore(directory: dir)
        store.setPeople([Person(name: "Rich Bell", role: "Leads Database"), Person(name: "Richard Bell", role: "")])
        store.addArea("Database")
        store.changeArea(Subject.key("Database"), label: "") { $0.lead = "Rich Bell" }
        guard let e = store.peopleBook().person("Richard Bell") else { return XCTFail("listed") }
        store.editPerson(e, name: "Rich Bell", role: "", emails: [], teams: [])
        XCTAssertEqual(store.people.map(\.role), ["Leads Database"])
        XCTAssertEqual(store.knowHow.area(named: "Database")?.lead, "Rich Bell")
    }
}

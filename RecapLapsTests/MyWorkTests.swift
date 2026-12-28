import XCTest
@testable import RecapLaps

/// Explain my work (0.32): what it asks, what an answer changes, and what's drawn. Everyone here is made up.
final class MyWorkTests: XCTestCase {
    private let teams = [FunctionalArea(name: "Database", lead: "Ravi Shah", members: ["Kim Park"]), FunctionalArea(name: "Security", lead: "Marcus Lee", members: [])]

    private func work(_ projects: [MyWork.Project] = []) -> MyWork {
        MyWork(org: WorkMap(kind: .organization, title: "Org").filled(teams, people: []), teams: teams, projects: projects)
    }

    func testItStartsFromTheTeamsAndAsksOnlyWhatsMissing() {
        var w = work([.init(name: "Orion", lead: nil, people: ["Kim Park", "Ravi Shah"]), .init(name: "Lyra", lead: "Kim Park", people: ["Kim Park"])])
        let q = w.questions
        XCTAssertEqual(q.filter { $0.about == .projects }.map(\.words), ["Who leads Orion?"], "Lyra has a lead already")
        XCTAssertEqual(q.first { $0.id.hasPrefix("project:") }?.choices.map(\.words), ["Ravi Shah", "Kim Park", "Nobody yet"], "whoever leads a team comes first")
        XCTAssertTrue(q.contains { $0.words == "Does Kim work for Ravi?" }, "being on a team isn't working for its lead until the user says so")
        w.projects[0].lead = ""
        XCTAssertFalse(w.questions.contains { $0.id.hasPrefix("project:") }, "nobody yet is an answer")
        XCTAssertEqual(w.progress(.projects, w.questions).words, "Orion has nobody leading it")
        w.aside = Set(w.questions.map(\.id))
        XCTAssertTrue(w.questions.isEmpty, "put aside isn't asked again")
    }

    func testNobodyIsPlacedTwiceAndSomeoneTakenOffStaysOff() {
        let once = WorkMap(kind: .organization, title: "Org").filled(teams, people: [])
        XCTAssertEqual(once.boxes.count, 3)
        XCTAssertEqual(once.filled(teams, people: []), once, "filling again changes nothing")
        var m = once
        m.link(m.boxes.first { $0.title == "Marcus Lee" }!.id, m.boxes.first { $0.title == "Kim Park" }!.id, sure: true)
        XCTAssertEqual(m.filled(teams, people: []), m, "someone the user placed isn't moved back under the team's lead")
    }

    func testFirstNamesOnlyGetAnInitialWhenTwoShareOne() {
        var w = work()
        XCTAssertEqual(w.first("Ravi Shah"), "Ravi")
        w.people = [Person(name: "Ravi Moss", role: "")]
        XCTAssertEqual(w.first("Ravi Shah"), "Ravi S.")
    }

    func testTheReplyIsReadAndOddLinesAreLeftOut() {
        let r = ExplainPrompt.parse("""
            Here: {"facts": [{"kind": "team", "person": "Ravi S.", "team": "Database", "leads": true}, {"kind": 5}, {"kind": "on_project", "person": "Ravi S.", "project": "Orion"}], "say": "", "ask": "Which Dana?", "choices": ["Dana R.", "Dana P."]}
            """)
        XCTAssertEqual(r?.facts.count, 2)
        XCTAssertEqual(r?.choices.count, 2)
        XCTAssertNil(ExplainPrompt.parse("I can't"))
    }

    func testNamesGoToTheAIShort() {
        var w = work([.init(name: "Orion", lead: "Ravi Shah", people: ["Kim Park"])])
        w.people = [Person(name: "Dana Reyes", role: "")]
        let t = ExplainPrompt.request(w, asked: "Who leads Orion?", said: "Kim", before: []).background
        XCTAssertTrue(t.contains("Ravi S. leads"))
        for full in ["Shah", "Park", "Reyes", "Lee"] { XCTAssertFalse(t.contains(full), full) }
    }

    @MainActor
    func testAnAnswerLandsWhereItBelongsAndOneUndoTakesItBack() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir); UserDefaults.standard.removeObject(forKey: MeetingStore.workAsideKey) }
        let store = MeetingStore(directory: dir)
        store.saveOrg(OrgDraft(areas: teams))
        store.addProject("Orion")
        let before = store.knowHow, w = store.myWork()
        let r = ExplainPrompt.Reply(facts: [.init(kind: "works_for", person: "Ravi S.", boss: "Lena Ortiz"), .init(kind: "leads_project", person: "Ravi S.", project: "orion"),
                                            .init(kind: "on_project", person: "Kim P.", project: "Orion"), .init(kind: "on_project", person: "Dana Reyes", project: "Orion"),
                                            .init(kind: "leads_project", person: "Ravi S.", project: "Nothing like this")])
        let f = store.workFacts(r, w)
        XCTAssertEqual(f.facts, [.worksFor("Ravi Shah", "Lena Ortiz"), .leads(project: "Orion", "Ravi Shah"), .on("Kim Park", "Orion")])
        XCTAssertEqual(f.later, [.on("Dana Reyes", "Orion")], "her team is asked first")
        XCTAssertEqual(store.apply(f.facts, to: w), f.facts)
        XCTAssertEqual(store.project(named: "Orion")?.lead, "Ravi Shah")
        XCTAssertEqual(store.myWork().boss(of: "Ravi Shah")?.name, "Lena Ortiz")
        XCTAssertTrue(store.myWork().projects(of: "Kim Park").contains("Orion"))
        XCTAssertTrue(store.people.contains { $0.name == "Lena Ortiz" })
        UndoCenter.shared.undoLatest()
        XCTAssertNil(store.project(named: "Orion")?.lead)
        XCTAssertEqual(store.knowHow.covers, before.covers)
        XCTAssertNil(store.myWork().boss(of: "Ravi Shah"))
        XCTAssertFalse(store.people.contains { $0.name == "Lena Ortiz" })
    }

    @MainActor
    func testTakingSomeoneOffKeepsThemOnThePeopleList() {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = MeetingStore(directory: dir)
        store.saveOrg(OrgDraft(areas: teams))
        store.keepOrgMap()
        store.apply([.left("Kim Park")], to: store.myWork())
        XCTAssertNil(store.myWork().box("Kim Park"))
        XCTAssertTrue(store.people.contains { $0.name == "Kim Park" })
        store.startWorkOver()
        XCTAssertEqual(store.knowHow.areas.count, 2, "starting over never touches the teams")
    }

    func testALeadIsKeptReadFromOlderFilesAndMerged() throws {
        var p = ProjectStatus(name: "Orion", updatedAt: Date(timeIntervalSince1970: 100))
        var o = try JSONSerialization.jsonObject(with: JSONEncoder().encode(p)) as! [String: Any]
        XCTAssertNil(try JSONDecoder().decode(ProjectStatus.self, from: JSONSerialization.data(withJSONObject: o)).lead)
        o["lead"] = "Ravi Shah"
        XCTAssertEqual(try JSONDecoder().decode(ProjectStatus.self, from: JSONSerialization.data(withJSONObject: o)).lead, "Ravi Shah")
        o["lead"] = 5
        XCTAssertNil(try JSONDecoder().decode(ProjectStatus.self, from: JSONSerialization.data(withJSONObject: o)).lead, "an odd value never loses the page")
        let base = p
        p.lead = "Ravi Shah"
        var other = base
        other.updatedAt = Date(timeIntervalSince1970: 200)
        other.note = "Moved"
        XCTAssertEqual(ProjectStatus.merge(mine: p, theirs: other, base: base).lead, "Ravi Shah")
        XCTAssertEqual(ProjectStatus.merge(mine: p, theirs: other, base: nil).lead, "Ravi Shah")
        XCTAssertEqual(p.leadText, "Ravi S. leads Orion (the reader said so).\n")
    }

    func testTheThreeDrawingsKeepBoxesApartAndTheSlideTiesLinesToThem() {
        var w = work([.init(name: "Orion", lead: "Ravi Shah", cells: [.init(team: "Database", title: "Copy test", who: "Ravi Shah"), .init(team: "Security", title: "Cutover", who: "Marcus Lee")],
                            people: ["Ravi Shah", "Marcus Lee"], waits: [.init(from: "a", to: "b", fromTitle: "Copy test", toTitle: "Cutover", fromTeam: "Database", toTeam: "Security", sure: true)]),
                      .init(name: "R&D <new>", lead: "", cells: [], people: [])])
        w.org.link(w.org.boxes.first { $0.title == "Marcus Lee" }!.id, w.org.boxes.first { $0.title == "Ravi Shah" }!.id, sure: true)
        for d in [WorkDrawing.organization(w), .teams(w), .projects(w)] {
            for (i, a) in d.boxes.enumerated() {
                for b in d.boxes[(i + 1)...] { XCTAssertFalse(a.rect.intersects(b.rect), "\(d.title): \(a.title) and \(b.title)") }
                XCTAssertTrue(CGRect(origin: .zero, size: d.size).insetBy(dx: -1, dy: -1).contains(a.rect), "\(d.title): \(a.title) is inside")
            }
            let xml = SlideFile.page(d, number: 1, footer: "Sample")
            XCTAssertTrue(XMLParser(data: Data(xml.utf8)).parse(), d.title)
            XCTAssertEqual(xml.components(separatedBy: "<a:stCxn").count - 1, d.lines.count, "every line is tied to its boxes")
            XCTAssertFalse(d.mermaid.contains("<new>"))
        }
        XCTAssertEqual(WorkDrawing.projects(w).lines.count, 1)
        XCTAssertEqual(WorkDrawing.arrowWords(w), "The arrow: Cutover waits on Copy test.")
    }

    // MARK: Two names, one person (0.35)

    @MainActor private func mixed() -> MeetingStore {
        let store = MeetingStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        UserDefaults.standard.removeObject(forKey: MeetingStore.workAsideKey)
        store.saveOrg(OrgDraft(areas: [FunctionalArea(name: "Database", lead: "Ravi Shah", members: ["Kim", "Chris Vale", "Christopher Vale"]), FunctionalArea(name: "Testing", lead: "Kim Park", members: [])]))
        var m = Meeting(title: "Orion sync", startedAt: Date().addingTimeInterval(-86_400))
        m.actions = [ActionItem(id: UUID(), text: "Count the printers", done: false, owner: "Kim")]
        store.save(m)
        return store
    }

    @MainActor func testItAsksWhoIsWhoFirstAndSaysWhereANameCameFrom() {
        let q = mixed().myWork().questions
        XCTAssertEqual(q[0].words, "Is Kim Kim Park?")
        XCTAssertTrue(q[0].hint.contains("Orion sync") && q[0].hint.contains("Count the printers"), q[0].hint)
        XCTAssertEqual(q[0].choices.first?.facts, [.same("Kim", "Kim Park")])
        XCTAssertEqual(q[1].words, "Are Chris Vale and Christopher Vale the same person?")
        XCTAssertEqual(q[1].choices.map(\.words), ["Yes, Christopher Vale", "Yes, Chris Vale", "No, two people"])
    }

    @MainActor func testOnePersonIsOnePersonEverywhereAndOneUndoTakesItBack() {
        let store = mixed()
        store.addProject("Orion")
        store.editProject("Orion", label: "x") { $0.lead = "Kim" }
        store.keepOrgMap()
        store.apply([.same("Kim", "Kim Park")], to: store.myWork())
        XCTAssertEqual(store.project(named: "Orion")?.lead, "Kim Park")
        XCTAssertEqual(store.meetings.first { $0.title == "Orion sync" }?.actions?.first?.owner, "Kim Park")
        XCTAssertFalse(store.orgMap?.boxes.contains { $0.title == "Kim" } ?? true)
        XCTAssertFalse(store.myWork().questions.contains { $0.words.contains("Is Kim") })
        UndoCenter.shared.undoLatest()
        XCTAssertEqual(store.project(named: "Orion")?.lead, "Kim")
        XCTAssertTrue(store.orgMap?.boxes.contains { $0.title == "Kim" } ?? false)
    }

    func testTheOneThatStaysTakesOverWhoWorksForThem() {
        var m = WorkMap(kind: .organization, title: "x")
        m.boxes = [.init(id: "a", title: "Lena Ortiz"), .init(id: "b", title: "Chris Vale"), .init(id: "c", title: "Christopher Vale"), .init(id: "d", title: "Sam Ortiz")]
        m.link("a", "b", sure: true); m.link("b", "d", sure: true)
        m.join("Chris Vale", into: "Christopher Vale")
        XCTAssertEqual(m.boxes.map(\.id), ["a", "c", "d"])
        XCTAssertEqual(Set(m.links.map(\.id)), ["a>c", "c>d"].reduce(into: Set<String>()) { $0.insert($1) })
    }

    @MainActor func testPeopleAreMergedByTalking() {
        let store = mixed()
        let r = ChatProposal.read("Those are one person.\nCHANGE {\"do\": \"merge_people\", \"name\": \"Chris Vale\", \"value\": \"Christopher Vale\"}", in: store.chatRecords())
        XCTAssertEqual(r.changes.first?.value, "Christopher Vale")
        guard let c = r.changes.first else { return }
        ChatChanges.apply(c, store: store) { _ in }
        XCTAssertEqual(store.knowHow.areas.first { $0.name == "Database" }?.members, ["Kim", "Christopher Vale"])
        XCTAssertTrue(ChatProposal.read("CHANGE {\"do\": \"merge_people\", \"name\": \"Nobody Known\", \"value\": \"Christopher Vale\"}", in: store.chatRecords()).changes.isEmpty)
    }
}

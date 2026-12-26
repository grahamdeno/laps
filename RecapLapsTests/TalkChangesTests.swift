import XCTest
@testable import RecapLaps

/// 0.17: changing anything by talking. Everything here is made up.
final class TalkChangesTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_798_000_000)
    private let a = UUID(), b = UUID(), c = UUID(), stone = UUID(), act1 = UUID(), act2 = UUID(), sync = UUID()

    private func item(_ id: UUID, _ text: String, _ kind: ProjectStatus.Kind = .risk, owner: String? = nil, likelihood: Int? = nil) -> ProjectStatus.Item {
        var i = ProjectStatus.Item(id: id, kind: kind, text: text, heardCount: 1, confirmed: false, closed: false,
                                   sources: [.init(meetingID: UUID(), meetingTitle: "Sync", date: t0, heard: text)], updatedAt: t0)
        i.roamOwner = owner
        i.likelihood = likelihood
        return i
    }

    private func page() -> ProjectStatus {
        var p = ProjectStatus(name: "ORION", level: .atRisk, updatedAt: t0)
        p.items = [item(a, "One tester", likelihood: 2), item(b, "No backup tester", owner: "Dana Reyes", likelihood: 3), item(c, "Vendor may be late"), item(stone, "Launch; Jan 9", .milestone)]
        p.gaps = ["Who tests?", "Who is the tester?", "When is launch?"]
        p.needs = [.init(from: WorkStep.ref(stone), to: WorkStep.ref(b), state: .yes, at: t0)]
        return p
    }

    private func meeting() -> Meeting {
        var m = Meeting.new(startedAt: t0)
        m.id = sync
        m.title = "Vendor sync"
        m.endedAt = t0 + 1800
        m.summary = "S"
        m.actions = [ActionItem(id: act1, text: "Send the list", done: false), ActionItem(id: act2, text: "Send the vendor list to Dana", done: false, owner: "Ravi Shah", due: "Friday")]
        return m
    }

    private func records() -> ChatProposal.Records {
        .init(meetings: [meeting()], projects: [page(), ProjectStatus(name: "LYRA", updatedAt: t0)], people: [Person(name: "Dana Reyes", role: "Security")], readerName: "Pat Morgan",
              teams: [FunctionalArea(name: "Operations", lead: nil, members: [])], terms: [GlossaryTerm(term: "CAB", meaning: "A board")])
    }

    private func change(_ raw: [String: String]) -> ChatChange? {
        if case .change(let c) = ChatProposal.resolve(raw, in: records()) { return c }
        return nil
    }

    @MainActor private func store() -> MeetingStore {
        let s = MeetingStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        s.save(meeting())
        s.saveProject(page())
        s.saveProject(ProjectStatus(name: "LYRA", updatedAt: t0))
        s.setPeople([Person(name: "Dana Reyes", role: "Security")])
        return s
    }

    @MainActor private func make(_ raw: [String: String], in s: MeetingStore) -> ChatChange? {
        guard case .change(let one) = ChatProposal.resolve(raw, in: s.chatRecords()) else { return nil }
        var last: ChatChange?
        ChatChanges.apply(one, store: s) { last = $0 }
        return last
    }

    func testAListOfIdsAndNumbersIsRead() {
        let r = ChatProposal.split("Same thing.\nCHANGE {\"do\": \"merge_lines\", \"ids\": [\"\(a.uuidString)\", \"\(b.uuidString)\"], \"value\": \"One tester, no backup\"}\n"
            + "CHANGE {\"do\": \"risk_score\", \"id\": \"\(c.uuidString)\", \"likelihood\": 3, \"impact\": 1}")
        XCTAssertEqual(r.text, "Same thing.")
        let found = ChatProposal.changes(r.raw, in: records())
        XCTAssertEqual(found.changes.map(\.kind), ["merge_lines", "risk_score"], "\(found.problems)")
        XCTAssertEqual(found.changes.first?.also, ["No backup tester"])
        XCTAssertEqual(found.changes.first?.owner, "Dana Reyes", "whoever has one of them has it")
        XCTAssertEqual(found.changes.last?.detail, "Not scored → Likely, low impact")
    }

    func testOnlyWhatMakesSenseIsProposed() {
        XCTAssertNil(change(["do": "merge_lines", "ids": "\(a)\n\(stone)", "value": "x"]), "a risk and a milestone")
        XCTAssertNil(change(["do": "merge_lines", "ids": "\(a)", "value": "x"]), "one isn't a merge")
        XCTAssertNil(change(["do": "risk_owner", "id": stone.uuidString, "value": "Dana"]), "a milestone isn't a risk")
        XCTAssertNil(change(["do": "rename_project", "project": "ORION", "value": "LYRA"]), "that name is taken")
        XCTAssertNil(change(["do": "person", "name": "dana@example.com", "role": "x"]))
        XCTAssertNil(change(["do": "delete_project", "project": "ORION"]))
        XCTAssertEqual(change(["do": "risk_owner", "id": a.uuidString, "value": "Dana"])?.value, "Dana Reyes")
        XCTAssertEqual(change(["do": "person", "name": "Dana Ruiz", "role": "Design"])?.item, "Dana Ruiz", "another Dana is another person")
    }

    @MainActor func testAMergeLosesNothingAndUndoPutsItAllBack() throws {
        let s = store()
        let done = try XCTUnwrap(make(["do": "merge_lines", "ids": "\(a)\n\(b)", "value": "One tester, no backup"], in: s))
        XCTAssertEqual(done.state, "done", done.note ?? "")
        var p = try XCTUnwrap(s.project(named: "ORION"))
        XCTAssertEqual(p.open(.risk).map(\.text).sorted(), ["One tester, no backup", "Vendor may be late"])
        let one = try XCTUnwrap(p.items.first { $0.id == a })
        XCTAssertEqual(one.sources.count, 2, "what was said about both")
        XCTAssertEqual(one.likelihood, 3, "the worst score")
        XCTAssertEqual(one.roamOwner, "Dana Reyes")
        XCTAssertEqual(RiskBoard.Column(stored: one.roam), .owned)
        XCTAssertEqual(p.needs.map(\.to), [WorkStep.ref(a)])
        // A later meeting saying it the old way doesn't bring it back.
        p = StatusBook.apply(.init(level: .atRisk, note: "", changes: [.init(action: .add, ref: nil, kind: .risk, text: "No backup tester", heard: nil)], gaps: []),
                             to: p, meetingID: UUID(), meetingTitle: "Later", date: t0 + 9000)
        XCTAssertEqual(p.open(.risk).count, 2)
        if let e = ChatChanges.undoEntry(done.id) { UndoCenter.shared.undo(e) }
        XCTAssertEqual(Set(s.project(named: "ORION")?.open(.risk).map(\.text) ?? []), ["One tester", "No backup tester", "Vendor may be late"])
    }

    @MainActor func testRisksQuestionsActionsPeopleAndNames() throws {
        let s = store()
        XCTAssertEqual(make(["do": "risk_owner", "id": c.uuidString, "value": "you"], in: s)?.state, "done")
        XCTAssertEqual(make(["do": "risk_board", "id": c.uuidString, "value": "mitigated"], in: s)?.state, "done")
        XCTAssertEqual(s.project(named: "ORION")?.items.first { $0.id == c }?.roam, "mitigated")
        XCTAssertEqual(make(["do": "risk_move", "id": c.uuidString, "value": "LYRA"], in: s)?.state, "done")
        XCTAssertEqual(s.project(named: "LYRA")?.open(.risk).map(\.text), ["Vendor may be late"])
        XCTAssertEqual(make(["do": "merge_questions", "project": "ORION", "questions": "Who tests?\nWho is the tester?", "value": "Who tests it?"], in: s)?.state, "done")
        XCTAssertEqual(s.project(named: "ORION")?.gaps, ["Who tests it?", "When is launch?"])
        XCTAssertEqual(make(["do": "merge_actions", "ids": "\(act1)\n\(act2)", "value": "Send Dana the vendor list"], in: s)?.state, "done")
        let acts = s.meeting(sync)?.actions ?? []
        XCTAssertEqual(acts.first?.text, "Send Dana the vendor list")
        XCTAssertEqual(acts.first?.owner, "Ravi Shah")
        XCTAssertEqual(acts.first?.due, "Friday")
        XCTAssertEqual(acts.last?.dismissed, "duplicate", "kept, not deleted")
        XCTAssertEqual(make(["do": "person", "name": "Dana Reyes", "role": "Security lead"], in: s)?.state, "done")
        XCTAssertEqual(s.people.first?.role, "Security lead")
        XCTAssertEqual(make(["do": "term", "term": "CAB", "value": "The board that approves changes"], in: s)?.state, "done")
        XCTAssertEqual(make(["do": "note", "value": "The partner decides"], in: s)?.state, "done")
        XCTAssertEqual(s.knowHow.notes.map(\.text), ["The partner decides"])
        XCTAssertEqual(make(["do": "meeting_name", "id": sync.uuidString, "value": "Vendor weekly"], in: s)?.state, "done")
        XCTAssertEqual(make(["do": "rename_project", "project": "ORION", "value": "Orion Two"], in: s)?.state, "done")
        XCTAssertNotNil(s.project(named: "Orion Two"))
        XCTAssertEqual(make(["do": "merge_projects", "project": "LYRA", "value": "Orion Two"], in: s)?.state, "done")
        XCTAssertEqual(s.projects.count, 1)
    }

    @MainActor func testSomethingChangedSinceIsLeftAlone() throws {
        let s = store()
        let one = try XCTUnwrap(change(["do": "merge_lines", "ids": "\(a)\n\(b)", "value": "Both"]))
        s.editLine(b, text: "Another tester found", in: "ORION")
        var last: ChatChange?
        ChatChanges.apply(one, store: s) { last = $0 }
        XCTAssertEqual(last?.state, "failed")
        XCTAssertEqual(s.project(named: "ORION")?.open(.risk).count, 3)
    }

    func testOlderAndNewerFilesLoad() throws {
        let old = Data(#"{"id":"\#(UUID().uuidString)","kind":"done","item":"Send it","state":"done"}"#.utf8)
        XCTAssertNil(try JSONDecoder().decode(ChatChange.self, from: old).with)
        var new = ChatChange(kind: "merge_lines", item: "One")
        new.with = [a]; new.also = ["Two"]; new.owner = "Dana"; new.column = "owned"
        XCTAssertEqual(try JSONDecoder().decode(ChatChange.self, from: JSONEncoder().encode(new)), new)
    }
}

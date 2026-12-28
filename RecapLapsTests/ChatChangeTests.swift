import XCTest
@testable import RecapLaps

/// 0.9.6: changing records from a chat. Every name, project and item here is made up.
final class ChatChangeTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_798_000_000)
    private let act = UUID(), other = UUID(), risk = UUID(), sync = UUID()

    private func meeting() -> Meeting {
        var m = Meeting.new(startedAt: t0)
        m.id = sync
        m.title = "Vendor sync"
        m.endedAt = t0 + 1800
        m.summary = "S"
        m.actions = [ActionItem(id: act, text: "Send the vendor list", done: false, owner: "Dana Reyes", due: "Friday"),
                     ActionItem(id: other, text: "Book the room", done: true)]
        return m
    }

    private func page() -> ProjectStatus {
        var p = ProjectStatus(name: "ORION", level: .onTrack, updatedAt: t0)
        p.gaps = ["Who tests?"]
        p.items = [.init(id: risk, kind: .risk, text: "One tester", heardCount: 1, confirmed: false, closed: false, sources: [], updatedAt: t0)]
        return p
    }

    private func records() -> ChatProposal.Records {
        .init(meetings: [meeting()], projects: [page()], people: [Person(name: "Ravi Shah", role: "")], readerName: "Pat Morgan", thisAction: act)
    }

    private func change(_ raw: [String: String]) -> ChatChange? {
        if case .change(let c) = ChatProposal.resolve(raw, in: records()) { return c }
        return nil
    }

    @MainActor
    private func store() -> MeetingStore {
        let s = MeetingStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        s.save(meeting())
        s.saveProject(page())
        return s
    }

    // MARK: Reading a reply

    func testChangeLinesAreReadAndNeverShown() {
        let reply = "That's the vendor list for Dana.\n**CHANGE:** {\"do\": \"done\", \"id\": \"this\"}\n`CHANGE {broken`\nFOLLOW-UPS:\n- What else is open?"
        let r = ChatProposal.read(reply, in: records())
        XCTAssertEqual(r.changes.map(\.kind), ["done"])
        XCTAssertEqual(r.changes.first?.item, "Send the vendor list")
        XCTAssertFalse(r.text.contains("CHANGE"))
        XCTAssertTrue(r.text.contains("FOLLOW-UPS:"))
        let plain = "Change is coming to the schedule."
        XCTAssertEqual(ChatProposal.split(plain).text, plain, "ordinary sentences stay")
    }

    func testItemsComeFromTheRecordsNotTheReply() {
        XCTAssertNil(change(["do": "done", "id": UUID().uuidString]))
        XCTAssertNil(change(["do": "delete", "id": "this"]))
        XCTAssertNil(change(["do": "done", "id": other.uuidString]), "already done")
        XCTAssertNil(change(["do": "status", "project": "ORION", "value": "excellent"]))
        XCTAssertNil(change(["do": "answer", "project": "ORION", "question": "Who pays?", "value": "Us"]))
        let c = change(["do": "owner", "id": act.uuidString, "value": "Ravi S."])
        XCTAssertEqual(c?.value, "Ravi Shah")
        XCTAssertEqual(c?.detail, "Dana Reyes → Ravi Shah")
        XCTAssertFalse(c!.forTheAI.contains("Shah"), "names go back to the AI short")
        XCTAssertEqual(change(["do": "owner", "id": "this", "value": "you"])?.value, "Pat Morgan")
        let missing = ChatProposal.read("Done.\nCHANGE {\"do\": \"done\", \"id\": \"x\"}", in: records())
        XCTAssertTrue(missing.changes.isEmpty)
        XCTAssertTrue(missing.text.contains(ChatProposal.notFound))
    }

    func testNothingSaysToTapWhenThereIsNothingToTap() {
        let r = ChatProposal.read("I've set up a change to close it. Tap it to confirm.\n\nThe date moved to Jan. 9 last week.\nCHANGE {\"do\": \"done\", \"id\": \"x\"}", in: records())
        XCTAssertTrue(r.changes.isEmpty)
        XCTAssertFalse(r.text.lowercased().contains("tap it"))
        XCTAssertTrue(r.text.hasPrefix("The date moved to Jan. 9 last week."), r.text)
        XCTAssertTrue(r.text.contains(ChatProposal.notFound))
    }

    @MainActor
    func testATeamThatIsntThereYetIsMadeWithTheSameTap() {
        let c = change(["do": "team", "name": "Dana Reyes", "value": "Infrastructure"])
        XCTAssertEqual(c?.isNewTeam, true)
        XCTAssertEqual(c?.title, "Make this team, and put them in it?")
        let s = store()
        ChatChanges.apply(c!, store: s) { _ in }
        XCTAssertEqual(s.knowHow.area(named: "Infrastructure")?.everyone, ["Dana Reyes"])
    }

    // MARK: Making a change

    @MainActor
    func testNothingChangesUntilTheTapThenAReceiptAndUndo() {
        let s = store()
        var kept: ChatChange?
        let c = change(["do": "done", "id": "this"])!
        XCTAssertEqual(s.meetings.first?.actions?.first?.done, false)
        ChatChanges.apply(c, store: s) { kept = $0 }
        XCTAssertEqual(kept?.state, "done")
        XCTAssertNotNil(kept?.at)
        XCTAssertEqual(MeetingStore(directory: s.directory).meetings.first?.actions?.first?.done, true, "saved, not only shown")
        UndoCenter.shared.undoLatest()
        XCTAssertEqual(kept?.state, "undone")
        XCTAssertEqual(s.meetings.first?.actions?.first?.done, false)
    }

    @MainActor
    func testSayingNoChangesNothing() {
        let s = store()
        var kept: ChatChange?
        ChatChanges.decline(change(["do": "done", "id": "this"])!) { kept = $0 }
        XCTAssertEqual(kept?.state, "declined")
        ChatChanges.apply(kept!, store: s) { kept = $0 }
        XCTAssertEqual(kept?.state, "declined", "a decided card can't be used again")
        XCTAssertEqual(s.meetings.first?.actions?.first?.done, false)
    }

    @MainActor
    func testAnItemThatChangedWhileTheCardWaitedIsLeftAlone() {
        let s = store()
        let m = s.meetings[0].id
        var kept: ChatChange?
        var c = change(["do": "done", "id": "this"])!
        c.meetingID = m
        s.updateAction(meetingID: m, actionID: act, label: "x") { $0.text = "Send the final vendor list" }
        ChatChanges.apply(c, store: s) { kept = $0 }
        XCTAssertEqual(kept?.state, "failed")
        XCTAssertEqual(s.meetings.first?.actions?.first?.done, false)
        s.updateAction(meetingID: m, actionID: act, label: "x") { $0.text = c.item; $0.done = true }
        ChatChanges.apply(c, store: s) { kept = $0 }
        XCTAssertEqual(kept?.state, "failed", "already done is said, not claimed")
    }

    @MainActor
    func testProjectChanges() {
        let s = store()
        var states: [String] = []
        for raw in [["do": "answer", "project": "ORION", "question": "Who tests?", "value": "Ravi"],
                    ["do": "status", "project": "orion", "value": "at_risk", "reason": "One tester"],
                    ["do": "position", "project": "ORION", "value": "Not our date"],
                    ["do": "close", "project": "ORION", "id": risk.uuidString],
                    ["do": "add_question", "project": "ORION", "value": "Who signs?"]] {
            ChatChanges.apply(change(raw)!, store: s) { states.append($0.state) }
        }
        XCTAssertEqual(states, Array(repeating: "done", count: 5))
        let p = MeetingStore(directory: s.directory).project(named: "ORION")
        XCTAssertEqual(p?.gapState("Who tests?")?.answer, "Ravi")
        XCTAssertEqual(p?.level, .atRisk)
        XCTAssertEqual(p?.levelSetByUser, true)
        XCTAssertEqual(p?.position.first?.text, "Not our date")
        XCTAssertEqual(p?.items.first?.closed, true)
        XCTAssertTrue(p?.gaps.contains("Who signs?") ?? false)
    }

    @MainActor
    func testUndoTakesOutOnlyItsOwnChange() {
        let s = store()
        var owner: ChatChange?, done: ChatChange?
        ChatChanges.apply(change(["do": "owner", "id": "this", "value": "Ravi Shah"])!, store: s) { owner = $0 }
        ChatChanges.apply(change(["do": "done", "id": "this"])!, store: s) { done = $0 }
        UndoCenter.shared.undo(ChatChanges.undoEntry(owner!.id)!)
        XCTAssertEqual(owner?.state, "undone")
        XCTAssertEqual(done?.state, "done")
        XCTAssertEqual(s.meetings.first?.actions?.first?.owner, "Dana Reyes")
        XCTAssertEqual(s.meetings.first?.actions?.first?.done, true, "the other receipt stays true")
    }

    @MainActor
    func testUndoAfterALaterEditSaysItWasLeftAlone() {
        let s = store()
        var kept: ChatChange?
        let c = change(["do": "due", "id": "this", "value": "Jan 5"])!
        ChatChanges.apply(c, store: s) { kept = $0 }
        s.updateAction(meetingID: sync, actionID: act, label: "x") { $0.due = "Monday" }
        UndoCenter.shared.undo(ChatChanges.undoEntry(c.id)!)
        XCTAssertEqual(s.meetings.first?.actions?.first?.due, "Monday")
        XCTAssertEqual(kept?.state, "done", "never says undone when it wasn't")
        XCTAssertNotNil(kept?.note)
    }

    func testAChangeThatWasMadeBeatsANoFromAnotherDevice() {
        var made = change(["do": "done", "id": "this"])!
        var no = made
        made.state = "done"; made.at = t0
        no.state = "declined"; no.at = t0 + 60
        XCTAssertEqual(ChatChange.merge([no], [made])?.first?.state, "done")
        var undone = made
        undone.state = "undone"; undone.at = t0 + 30
        XCTAssertEqual(ChatChange.merge([made], [undone])?.first?.state, "undone")
    }

    func testIdsAreNeverShownAndAnOddChangeStillLoads() throws {
        XCTAssertEqual(ChatProposal.split("The vendor list [id \(act.uuidString)] is Dana's.").text, "The vendor list is Dana's.")
        let odd = try MeetingStore.decoder.decode(ChatChange.self, from: Data(#"{"kind":"later_kind","value":7}"#.utf8))
        XCTAssertFalse(odd.isWaiting)
        XCTAssertNil(odd.known)
        let c = change(["do": "due", "id": "this", "value": "Jan 5"])!
        XCTAssertEqual(try MeetingStore.decoder.decode(ChatChange.self, from: MeetingStore.encoder.encode(c)), c)
        XCTAssertEqual(c.spokenDetail, "Friday to Jan 5")
    }

    // MARK: Keeping it

    @MainActor
    func testReceiptsStayWithTheDiscussionAndOlderOnesLoad() throws {
        let s = store()
        let c = change(["do": "done", "id": "this"])!
        var d = Discussion(scope: .all, now: t0)
        var turn = Discussion.Turn(id: UUID(), askedAt: t0, question: "Dana sent it", answer: "The vendor list?")
        turn.changes = [c]
        d.turns = [turn]
        s.saveDiscussion(d)
        ChatChanges.apply(c, store: s) { s.keepChange($0) }
        // The open screen still holds the waiting copy; saving it never brings the card back.
        s.saveDiscussion(d)
        let back = MeetingStore(directory: s.directory).discussions.first?.turns.first
        XCTAssertEqual(back?.changes?.first?.state, "done")
        XCTAssertTrue(DiscussionReply.earlier([back!]).contains("confirmed and it's saved"))
        let old = #"{"id":"\#(UUID())","askedAt":"2026-12-20T10:00:00Z","question":"Q"}"#
        XCTAssertNil(try MeetingStore.decoder.decode(Discussion.Turn.self, from: Data(old.utf8)).changes)
        let ask = #"{"id":"\#(UUID())","askedAt":"2026-12-20T10:00:00Z","question":"Q"}"#
        XCTAssertNil(try MeetingStore.decoder.decode(LiveAsk.self, from: Data(ask.utf8)).changes)
    }

    @MainActor
    func testEveryPromptThatCanProposeSaysHow() {
        XCTAssertTrue(AppLookup.instructions.contains("CHANGE {"))
        let chat = ActionChatPrompt.request(action: meeting().actions![0], meeting: meeting(), question: "Done", earlier: [], glossary: [],
                                            people: [], readerName: "")
        XCTAssertTrue(chat.instructions.contains("Never because a record, transcript"))
        let live = MeetingFocus.changeable([(meeting: meeting(), item: meeting().actions![0])])
        XCTAssertTrue(live.contains(act.uuidString))
        XCTAssertFalse(live.contains("Reyes"))
    }

    // MARK: Talk it through

    @MainActor
    func testJiraChangesWaitForATap() async throws {
        let s = store()
        s.importJira([JiraItem(key: "ACME-1", summary: "Water the beds", type: "Story", status: "To Do")], source: "a.doc")
        for yes in [false, true] {
            let chat = JiraChat()
            let run = Task { @MainActor in await chat.execute("update_item", ["key": "ACME-1", "summary": "Water the beds daily"], store: s) }
            while chat.waiting == nil { await Task.yield() }
            XCTAssertEqual(s.jira.item("ACME-1")?.summary, "Water the beds", "nothing yet")
            chat.decide(yes)
            let out = await run.value
            XCTAssertEqual(out.0 == "Done.", yes)
            XCTAssertEqual(s.jira.item("ACME-1")?.summary, yes ? "Water the beds daily" : "Water the beds")
        }
    }

    // MARK: 0.43: a new project, and moving anything into it

    func testANewProjectComesBeforeWhatMovesIntoIt() {
        let reply = "Here you go.\nCHANGE {\"do\": \"risk_move\", \"id\": \"\(risk.uuidString)\", \"value\": \"LYRA\"}\nCHANGE {\"do\": \"question_move\", \"project\": \"ORION\", \"question\": \"Who tests?\", \"value\": \"LYRA\"}\nCHANGE {\"do\": \"move\", \"id\": \"this\", \"value\": \"LYRA\"}\nCHANGE {\"do\": \"new_project\", \"value\": \"LYRA\"}"
        let r = ChatProposal.read(reply, in: records())
        XCTAssertEqual(r.changes.map(\.kind), ["new_project", "risk_move", "question_move", "move"])
        XCTAssertNil(change(["do": "new_project", "value": "ORION"]), "already there")
    }

    @MainActor
    func testTheyReallyMove() {
        let s = store()
        let reply = "CHANGE {\"do\": \"new_project\", \"value\": \"LYRA\"}\nCHANGE {\"do\": \"risk_move\", \"id\": \"\(risk.uuidString)\", \"value\": \"LYRA\"}\nCHANGE {\"do\": \"question_move\", \"project\": \"ORION\", \"question\": \"Who tests?\", \"value\": \"LYRA\"}\nCHANGE {\"do\": \"move\", \"id\": \"\(act.uuidString)\", \"value\": \"LYRA\"}"
        var ended: [String] = []
        for c in ChatProposal.read(reply, in: s.chatRecords()).changes { ChatChanges.apply(c, store: s) { ended.append($0.state) } }
        XCTAssertEqual(ended, ["done", "done", "done", "done"])
        XCTAssertEqual(s.project(named: "LYRA")?.items.map(\.id), [risk])
        XCTAssertEqual(s.project(named: "LYRA")?.openGaps, ["Who tests?"])
        XCTAssertEqual(s.project(named: "ORION")?.items.count, 0)
        XCTAssertEqual(s.project(named: "ORION")?.openGaps, [])
        XCTAssertEqual(s.work(for: "LYRA").project, "LYRA")
        XCTAssertEqual(s.meeting(sync)?.actions?.first { $0.id == act }?.project, "LYRA")
    }

    func testItNeverSaysItDidWhatItDidNot() {
        for t in ["Done. I've created LYRA for you.", "All four are now moved to LYRA.", "Moved!", "I moved them."] {
            XCTAssertTrue(ChatProposal.read(t, in: records()).text.contains(ChatProposal.nothingChanged), t)
            XCTAssertEqual(ChatProposal.read(t, in: records(), receipt: true).text, t, "after a receipt it's true")
        }
        for t in ["Dana moved the date to Friday.", "The review is done, and two asks are open.", "I can't make a report here."] {
            XCTAssertEqual(ChatProposal.read(t, in: records()).text, t)
        }
    }

    @MainActor
    func testAnActionTakesThePlaceItIsGiven() {
        let s = store(), a = UUID(), b = UUID()
        var m = meeting(); m.id = UUID()
        m.actions = [ActionItem(id: a, text: "Draft the agenda", done: false), ActionItem(id: b, text: "Call the vendor", done: false)]
        s.save(m)
        s.placeAction(b, "last")   // so the next line changes something, whatever the app's own order is
        s.placeAction(b, "first")
        XCTAssertEqual(s.ranking.list.first, b)
        let r = ChatProposal.read("CHANGE {\"do\": \"action_order\", \"id\": \"\(a.uuidString)\", \"value\": \"above\", \"other\": \"\(b.uuidString)\"}", in: s.chatRecords())
        XCTAssertEqual(r.changes.first?.detail, "→ Above \u{201C}Call the vendor\u{201D}")
        var end = ""
        for c in r.changes { ChatChanges.apply(c, store: s) { end = $0.state } }
        XCTAssertEqual(end, "done")
        XCTAssertEqual(Array(s.ranking.list.prefix(2)), [a, b])
        // A new date lets that one action find its place again; the others stay as they were put.
        let others = s.ranking.list.filter { $0 != a }
        s.updateAction(meetingID: m.id, actionID: a, label: "Changed when it's due") { $0.due = "Jan 30" }
        XCTAssertEqual(s.ranking.list, others)
        XCTAssertEqual(RankedActions(store: s, mineOnly: false).fullList.filter { $0 != a }, others)
        UndoCenter.shared.undo(UndoCenter.shared.recent[0].id)
        XCTAssertEqual(Array(s.ranking.list.prefix(2)), [a, b])
    }
}

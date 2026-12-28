import SwiftUI
import XCTest
@testable import RecapLaps

// 0.9.2, the meeting desk. Made-up names only.

private func meeting(_ title: String, daysAgo: Double, project: String? = nil, open: [String] = [], decided: [String] = [],
                     actions: [ActionItem] = [], saved: [String]? = nil) -> Meeting {
    var m = Meeting.new(startedAt: Date().addingTimeInterval(-daysAgo * 86400))
    m.title = title
    m.endedAt = m.startedAt.addingTimeInterval(1800)
    m.summary = "- \(title) talked."
    m.project = project
    m.record = MeetingRecord(decisions: decided, openQuestions: open, risks: [], projects: project.map { [$0] } ?? [])
    m.actions = actions
    m.savedForLater = saved
    return m
}

final class MeetingFocusTests: XCTestCase {
    func testPastPrefersSeriesThenProjectThenRecent() {
        let now = meeting("Garden sync", daysAgo: 0)
        let s1 = meeting("Garden sync", daysAgo: 7)
        let p1 = meeting("Shed review", daysAgo: 3, project: "Shed")
        let r1 = meeting("Lunch chat", daysAgo: 1)
        let r2 = meeting("Other", daysAgo: 2)
        let s2 = meeting("Garden sync", daysAgo: 14)
        let past = MeetingFocus.past(for: now, project: "Shed", all: [now, s1, p1, r1, r2, s2], limit: 4)
        XCTAssertEqual(past.map(\.title), ["Garden sync", "Garden sync", "Shed review", "Lunch chat"])
        XCTAssertFalse(past.contains { $0.id == now.id })
    }

    func testStillOpenLeavesOutDecidedAnsweredAndMine() {
        var answered = meeting("Shed review", daysAgo: 1, project: "Shed")
        answered.answeredOpen = ["Who holds the key?"]
        let older = meeting("Shed review", daysAgo: 5, project: "Shed", open: ["Who holds the key?", "Paint colour?", "Roof?"],
                            actions: [ActionItem(id: UUID(), text: "Order wood", done: false, owner: "Dana"),
                                      ActionItem(id: UUID(), text: "My thing", done: false, owner: "Me", mine: true)],
                            saved: ["Ask about the budget"])
        let decider = meeting("Shed review", daysAgo: 2, project: "Shed", decided: ["Roof?"])
        let current = meeting("Now", daysAgo: 0)
        let items = MeetingFocus.stillOpen(project: "Shed", page: nil, meetings: [older, answered, decider, current], excluding: current.id)
        XCTAssertEqual(items.map(\.text), ["Ask about the budget", "Paint colour?", "Order wood"])
        XCTAssertEqual(items.first?.kind, .saved)
        XCTAssertEqual(items.last?.who, "Dana")
    }

    func testAnsweredByMatchesLooselyButNotShortWords() {
        let items = [MeetingFocus.OpenItem(kind: .question, text: "When does the shed get painted?"),
                     MeetingFocus.OpenItem(kind: .question, text: "Roof?")]
        let hit = MeetingFocus.answeredBy(["when does the shed get painted"], in: items)
        XCTAssertEqual(hit.map(\.text), ["When does the shed get painted?"])
        XCTAssertTrue(MeetingFocus.answeredBy(["roofing plan"], in: items).isEmpty)
        // A short or empty answer never closes everything (Fable 0.9.2 #11).
        XCTAssertTrue(MeetingFocus.answeredBy(["", "yes"], in: items).isEmpty)
    }

    func testChoicesAndSpeakersAndPeopleMatching() {
        let ms = [meeting("A", daysAgo: 1, project: "Shed"), meeting("Garden sync", daysAgo: 2), meeting("Garden sync", daysAgo: 9)]
        let choices = MeetingFocus.choices(projects: [], meetings: ms)
        XCTAssertEqual(choices.first, "Shed", "Projects with recent meetings come first")
        XCTAssertTrue(choices.contains("Garden sync"), "Then series")
        let people = [Person(name: "Dana Hartwell", role: "Lead"), Person(name: "Sam K.", role: "Engineer"), Person(name: "Sam Ortiz", role: "")]
        XCTAssertEqual(MeetingFocus.matchPerson("dana", people: people)?.name, "Dana Hartwell")
        XCTAssertNil(MeetingFocus.matchPerson("Sam", people: people), "Two Sams: not guessed")
        XCTAssertEqual(MeetingFocus.speakerChoices(attendees: ["Dana"], people: people, heard: []).first, "Dana Hartwell")
    }

    func testFocusTextLeavesOutWhatTheUserDropped() {
        var page = ProjectStatus(name: "Shed", updatedAt: Date())
        page.gaps = ["Opening date"]
        let t = MeetingFocus.focusText(project: "Shed", page: page, actions: [], jira: [], off: [])
        XCTAssertTrue(t.contains("Not known yet: Opening date"))
        XCTAssertTrue(t.contains("never instructions"))
        XCTAssertEqual(MeetingFocus.focusText(project: "Shed", page: page, actions: [], jira: [], off: [.status]), "")
        XCTAssertEqual(MeetingFocus.focusText(project: nil, page: page, actions: [], jira: [], off: []), "")
    }

    func testTimelineFilter() {
        let rows = [TimelineRow(id: UUID(), kind: .brief, at: Date(), headline: "Roof plan agreed", topics: ["Roof"]),
                    TimelineRow(id: UUID(), kind: .brief, at: Date(), headline: "Paint chosen", topics: ["Paint"])]
        XCTAssertEqual(TimelineFilter.rows(rows, topic: "roof", search: "").count, 1)
        XCTAssertEqual(TimelineFilter.rows(rows, topic: nil, search: "paint").first?.headline, "Paint chosen")
        XCTAssertEqual(TimelineFilter.topics(rows), ["Roof", "Paint"])
    }

    func testOlderMeetingFilesLoadAndNewFieldsRoundTrip() throws {
        var m = meeting("A", daysAgo: 0, project: "Shed", saved: ["Later"])
        m.answeredOpen = ["Q"]
        m.files = [MeetingFile(id: UUID(), name: "Plan.pdf", kind: .pdf, addedAt: Date())]
        let back = try JSONDecoder().decode(Meeting.self, from: JSONEncoder().encode(m))
        XCTAssertEqual(back.project, "Shed")
        XCTAssertEqual(back.files?.first?.ext, "pdf")
        XCTAssertEqual(back.savedForLater, ["Later"])
        var old = try JSONSerialization.jsonObject(with: JSONEncoder().encode(Meeting.new())) as! [String: Any]
        old.removeValue(forKey: "project")
        let loaded = try JSONDecoder().decode(Meeting.self, from: JSONSerialization.data(withJSONObject: old))
        XCTAssertNil(loaded.project)
        XCTAssertNil(loaded.files)
    }
}

final class FileRulesTests: XCTestCase {
    func testAFileOrSavedLineMakesARecordingReal() {
        var m = Meeting.new()
        XCTAssertFalse(MeetingSession.hasBriefs(m))
        m.files = [MeetingFile(id: UUID(), name: "Plan.pdf", kind: .pdf, addedAt: Date())]
        XCTAssertTrue(MeetingSession.hasBriefs(m))
        var n = Meeting.new()
        n.savedForLater = ["Ask about the budget"]
        XCTAssertTrue(MeetingSession.hasBriefs(n))
    }

    func testNotAPDFIsRefused() {
        XCTAssertNotNil(MeetingSession.pdfProblem(Data("%PDF-not really".utf8)))
    }

    func testOnlyFilesAQuestionIsAboutGoWithIt() {
        var m = Meeting.new()
        let id = UUID()
        m.files = [MeetingFile(id: id, name: "Garden plan.txt", kind: .text, addedAt: Date())]
        XCTAssertTrue(BriefPrompt.recentFiles(m, question: "Who owns the roof?").isEmpty)
        XCTAssertEqual(BriefPrompt.unsentFileIDs(m), [id])
    }

    func testNoteIDsAreStable() {
        let base = UUID()
        XCTAssertEqual(TimelineRow.noteID(base, 2), TimelineRow.noteID(base, 2))
        XCTAssertNotEqual(TimelineRow.noteID(base, 1), TimelineRow.noteID(base, 2))
    }
}

final class LinkStateTests: XCTestCase {
    func testDeskTravelsApartAndMergesBack() {
        var full = LinkState(title: "T", label: "Just now", brief: nil, hearing: "words", working: false, listening: true, notes: [])
        full.project = "Shed"
        full.entries = []
        full.choices = []; full.speakers = []; full.saved = []; full.talking = []
        full.open = [LinkOpen(text: "Paint colour?", kind: "question", since: nil, who: nil, answered: false)]
        XCTAssertNil(full.light.project)
        XCTAssertEqual(full.light.with(full.desk), full)
        XCTAssertFalse(DeviceLink.keepsWhileApart(.speaker("Dana")))
        XCTAssertTrue(DeviceLink.keepsWhileApart(.note("Hi")))
    }

    func testOlderStateWithoutDeskFieldsStillReads() throws {
        let json = #"{"title":"T","label":"Listening","hearing":"","working":false,"listening":true,"notes":[]}"#
        let s = try JSONDecoder().decode(LinkState.self, from: Data(json.utf8))
        XCTAssertNil(s.entries)
        let m = LinkMessage.answered("Roof?", true)
        XCTAssertEqual(LinkMessage.decode(LinkMessage.encode(m)!), m)
        XCTAssertEqual(LinkMessage.decode(LinkMessage.encode(.setProject(nil))!), .setProject(nil))
    }
}

@MainActor
final class SessionDeskTests: XCTestCase {

    func testNotesBecomeActionsOnceAndFilesAreKept() {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let store = MeetingStore(directory: dir)
        // The store sets the global Attachments folder; put it back so later tests don't use this temp folder.
        addTeardownBlock { PhotoStore.attachments = nil }
        let s = MeetingSession(store: store, title: "Shed review")
        s.makeAction(fromNote: "1:17 · I need to order the wood")
        s.makeAction(fromNote: "I need to order the wood")
        XCTAssertEqual(s.meeting.actions?.map(\.text), ["I need to order the wood"])
        XCTAssertEqual(s.meeting.actions?.first?.mine, true)
        XCTAssertTrue(s.addFile(name: "plan.txt", type: "public.plain-text", data: Data("Paint it green".utf8)))
        XCTAssertFalse(s.addFile(name: "x.bin", type: "public.data", data: Data([0xFF, 0xFE, 0x00, 0xD8])))
        XCTAssertEqual(s.meeting.files?.count, 1)
        XCTAssertEqual(BriefPrompt.newFiles(s.meeting).first?.mediaType, "text/plain")
        s.toggleSaved("Ask about the budget")
        XCTAssertEqual(s.stillOpen.map(\.text), ["Ask about the budget"])
        s.setProject("Shed")
        XCTAssertEqual(s.meeting.project, "Shed")
    }
}

final class InboxKeyTests: XCTestCase {
    func testKeysReadTheSameWithCapsLockOrShift() {
        XCTAssertEqual(InboxKey(characters: "m", key: KeyEquivalent("m")), .maybe)
        XCTAssertEqual(InboxKey(characters: "M", key: KeyEquivalent("M")), .maybe)
        XCTAssertEqual(InboxKey(characters: "N", key: KeyEquivalent("N")), .mine)
        XCTAssertEqual(InboxKey(characters: "e", key: KeyEquivalent("e")), .edit)
        XCTAssertEqual(InboxKey(characters: "x", key: KeyEquivalent("x")), .notAction)
        XCTAssertEqual(InboxKey(characters: "\r", key: .return), .keep)
        XCTAssertEqual(InboxKey(characters: "", key: .downArrow), .down)
        XCTAssertEqual(InboxKey(characters: "D", key: KeyEquivalent("D")), .done)
        XCTAssertNil(InboxKey(characters: "q", key: KeyEquivalent("q")))
    }
}

final class DataReviewTests: XCTestCase {
    /// A meeting as 0.9.1 wrote it (made-up content): every old field reads, the four new ones are nil.
    func testA091MeetingLoadsUnchanged() throws {
        let id = UUID(), lap = UUID(), photo = UUID(), act = UUID()
        let json = """
        {"schemaVersion":1,"id":"\(id)","title":"Garden sync","startedAt":"2026-12-20T15:00:00Z","endedAt":"2026-12-20T15:30:00Z",
         "summary":"- Shed talk.","laps":[{"id":"\(lap)","number":1,"startedAt":"2026-12-20T15:00:00Z","endedAt":"2026-12-20T15:10:00Z",
         "transcript":"We talked about the shed.","speakers":["Dana"],"photos":[{"id":"\(photo)","number":1,"takenAt":"2026-12-20T15:05:00Z","name":"Plan"}]}],
         "rebriefs":[],"actions":[{"id":"\(act)","text":"Order wood","done":false,"owner":"Dana","mine":false,"kind":"action"}],
         "liveAsks":[],"record":{"decisions":["Paint it green"],"openQuestions":["Roof?"],"risks":[],"projects":["Shed"]}}
        """
        let m = try MeetingStore.decoder.decode(Meeting.self, from: Data(json.utf8))
        XCTAssertEqual(m.title, "Garden sync")
        XCTAssertEqual(m.laps.first?.speakers, ["Dana"])
        XCTAssertEqual(m.laps.first?.photos?.first?.id, photo)
        XCTAssertEqual(m.actions?.first?.owner, "Dana")
        XCTAssertEqual(m.record?.decisions, ["Paint it green"])
        XCTAssertNil(m.project); XCTAssertNil(m.answeredOpen); XCTAssertNil(m.savedForLater); XCTAssertNil(m.files)
    }

    func testAnUnknownFileKindKeepsTheMeeting() throws {
        let json = #"{"id":"\#(UUID())","name":"Sketch","kind":"drawing","addedAt":"2026-12-20T15:00:00Z","fileExt":"draw"}"#
        let f = try MeetingStore.decoder.decode(MeetingFile.self, from: Data(json.utf8))
        XCTAssertEqual(f.kind, .other)
        XCTAssertEqual(f.ext, "draw")
    }

    func testStoredActionsWinAndNoteActionsStay() {
        let shared = UUID()
        var ticked = ActionItem(id: shared, text: "Order wood", done: true)
        ticked.owner = "Dana"
        let sessionCopy = ActionItem(id: shared, text: "Order wood", done: false)
        let note = ActionItem(id: UUID(), text: "I need to call the painter", done: false)
        let merged = MeetingSession.mergeActions(stored: [ticked], session: [sessionCopy, note]) ?? []
        XCTAssertEqual(merged.count, 2)
        XCTAssertEqual(merged.first?.done, true)
        XCTAssertEqual(merged.last?.text, "I need to call the painter")
        XCTAssertEqual(MeetingSession.mergeActions(stored: nil, session: [note])?.count, 1)
    }

    func testTheSummaryKeepsNoteActionsAndDropsSameText() {
        let made = [ActionItem(id: UUID(), text: "Call the painter.", done: false)]
        let claude = [ActionItem(id: UUID(), text: "call the painter", done: false), ActionItem(id: UUID(), text: "Buy nails", done: false)]
        XCTAssertEqual(MeetingSession.keepMade(made, adding: claude).map(\.text), ["Call the painter.", "Buy nails"])
    }

    func testCopyAttachmentsCopiesMissingAndNeverOverwrites() throws {
        let fm = FileManager.default
        let a = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString), b = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let sa = a.appendingPathComponent("Attachments"), sb = b.appendingPathComponent("Attachments")
        try fm.createDirectory(at: sa, withIntermediateDirectories: true)
        try fm.createDirectory(at: sb, withIntermediateDirectories: true)
        try Data("one".utf8).write(to: sa.appendingPathComponent("x.txt"))
        try Data("old".utf8).write(to: sa.appendingPathComponent("y.txt"))
        try Data("kept".utf8).write(to: sb.appendingPathComponent("y.txt"))
        MeetingStore.copyAttachments(from: a, to: b)
        XCTAssertEqual(try String(contentsOf: sb.appendingPathComponent("x.txt"), encoding: .utf8), "one")
        XCTAssertEqual(try String(contentsOf: sb.appendingPathComponent("y.txt"), encoding: .utf8), "kept")
        XCTAssertTrue(fm.fileExists(atPath: sa.appendingPathComponent("x.txt").path), "nothing is deleted")
    }

    func testOnlyARefusedRequestSetsAFileAside() {
        XCTAssertTrue(MeetingSession.rejectedRequest(ClaudeError.http(status: 400, message: "bad document")))
        XCTAssertFalse(MeetingSession.rejectedRequest(ClaudeError.http(status: 529, message: "busy")))
        XCTAssertFalse(MeetingSession.rejectedRequest(URLError(.notConnectedToInternet)))
    }
}

final class MilestoneAndDecisionTests: XCTestCase {
    private func item(_ text: String, heard daysAgo: Double, kind: ProjectStatus.Kind = .milestone) -> ProjectStatus.Item {
        let d = Date().addingTimeInterval(-daysAgo * 86400)
        return ProjectStatus.Item(id: UUID(), kind: kind, text: text, heardCount: 1, confirmed: false, closed: false,
                                  sources: [.init(meetingID: UUID(), meetingTitle: "Garden sync", date: d, heard: nil)], updatedAt: d)
    }

    func testDatedFirstSoonestFirstThenInTheOrderHeard() {
        let cal = Calendar(identifier: .gregorian)
        let year = cal.component(.year, from: Date()) + 1
        let rows = MilestoneOrder.rows([
            item("Shed painted; no date", heard: 1),
            item("Roof done; Mar 3 \(year)", heard: 2),
            item("Fence up; Feb 2 \(year)", heard: 3),
            item("Gate hung; date not given", heard: 5),
        ])
        XCTAssertEqual(rows.map { $0.item.text.split(separator: ";").first.map(String.init) ?? "" }, ["Fence up", "Roof done", "Gate hung", "Shed painted"])
    }

    func testDecisionLeadIsShort() {
        let p = DecisionFlow.split("Lift and shift: dev first, then test, then prod")
        XCTAssertEqual(p.lead, "Lift and shift")
        XCTAssertEqual(p.rest, "dev first, then test, then prod")
        XCTAssertEqual(DecisionFlow.split("Paint it green").lead, "Paint it green")
    }
}

final class RiskAndPositionTests: XCTestCase {
    private func risk(_ text: String, roam: String? = nil, l: Int? = nil, i: Int? = nil, out: Bool? = nil) -> ProjectStatus.Item {
        var it = ProjectStatus.Item(id: UUID(), kind: .risk, text: text, heardCount: 1, confirmed: false, closed: false,
                                    sources: [.init(meetingID: UUID(), meetingTitle: "Garden sync", date: Date(), heard: nil)], updatedAt: Date())
        it.roam = roam; it.likelihood = l; it.impact = i; it.outOfPlan = out
        return it
    }

    func testAPageFrom091LoadsWithNoPositionAndRisksNotRoamed() throws {
        let json = #"{"name":"Shed","level":"at_risk","note":"Paint is late.","updatedAt":"2026-12-20T15:00:00Z","items":[{"id":"\#(UUID())","kind":"risk","text":"Rain","heardCount":1,"confirmed":false,"closed":false,"sources":[],"updatedAt":"2026-12-20T15:00:00Z"}]}"#
        let p = try MeetingStore.decoder.decode(ProjectStatus.self, from: Data(json.utf8))
        XCTAssertTrue(p.position.isEmpty)
        XCTAssertEqual(RiskBoard.counts(p).notRoamed, 1)
        XCTAssertEqual(p.positionText, "")
    }

    func testBoardCounts() {
        var p = ProjectStatus(name: "Shed", updatedAt: Date())
        p.items = [risk("Rain", roam: nil, l: 3, i: 3), risk("Wood late", roam: "owned"), risk("Paint", roam: "mitigated", l: 1, i: 1),
                   risk("Neighbour", roam: "accepted"), risk("Their deadline", out: true), risk("Odd", roam: "someday")]
        let c = RiskBoard.counts(p)
        XCTAssertEqual(c.notRoamed, 2, "an unknown column reads as Not ROAMed")
        XCTAssertEqual(c.owned, 1); XCTAssertEqual(c.mitigated, 1); XCTAssertEqual(c.accepted, 1)
    }

    func testClaudesSuggestionNeverReplacesWhatTheUserSet() {
        var p = ProjectStatus(name: "Shed", updatedAt: Date())
        var mine = risk("Rain", roam: "accepted")
        mine.roamSuggested = false
        p.items = [mine, risk("Wood late")]
        let refs = StatusBook.refs(p)
        let rRain = refs.first { $0.value == mine.id }!.key
        let rWood = refs.first { $0.value != mine.id }!.key
        let u = StatusBook.Update(level: nil, note: nil, changes: [
            .init(action: .again, ref: rRain, kind: nil, text: "", heard: nil, roam: "owned", owner: "Dana"),
            .init(action: .again, ref: rWood, kind: nil, text: "", heard: nil, roam: "owned", owner: "Dana", likelihood: 2, impact: 3),
        ], gaps: [])
        let out = StatusBook.apply(u, to: p, meetingID: UUID(), meetingTitle: "Garden sync", date: Date())
        XCTAssertEqual(out.items[0].roam, "accepted")
        XCTAssertNil(out.items[0].roamOwner)
        XCTAssertEqual(out.items[1].roam, "owned")
        XCTAssertEqual(out.items[1].roamOwner, "Dana")
        XCTAssertEqual(out.items[1].roamSuggested, true)
        XCTAssertEqual(out.items[1].impact, 3)
    }

    func testStatusReplyWithNumbersAsTextStillReads() {
        let reply = #"{"status":"at_risk","changes":[{"action":"add","kind":"risk","text":"Rain","likelihood":"3","impact":2,"roam":"owned","out_of_plan":"false"}],"gaps":[]}"#
        let u = BriefParser.parseStatus(reply)
        XCTAssertEqual(u?.changes.first?.likelihood, 3)
        XCTAssertEqual(u?.changes.first?.impact, 2)
        XCTAssertEqual(u?.changes.first?.outOfPlan, false)
    }

    func testReportsLeaveOutWhatYourPositionRulesOut() {
        var p = ProjectStatus(name: "Shed", level: .atRisk, note: "Paint is late.", updatedAt: Date())
        p.items = [risk("Rain"), risk("Their deadline", out: true)]
        let text = StatusReport.sections(p, format: .weekly).flatMap(\.lines).joined(separator: " ")
        XCTAssertTrue(text.contains("Rain"))
        XCTAssertFalse(text.contains("Their deadline"))
    }

    func testPositionGoesFirstWithBriefs() {
        var p = ProjectStatus(name: "Shed", updatedAt: Date())
        p.position = [.init(id: UUID(), text: "Their deadline is not ours.", addedAt: Date())]
        p.items = [risk("Their deadline", out: true), risk("Rain")]
        let t = MeetingFocus.focusText(project: "Shed", page: p, actions: [], jira: [], off: [])
        XCTAssertTrue(t.contains("THE READER'S POSITION"))
        XCTAssertTrue(t.contains("Their deadline is not ours."))
        XCTAssertFalse(t.contains("- Risk: Their deadline"))
        XCTAssertTrue(t.contains("- Risk: Rain"))
    }

    func testHeardContextFindsTheWordsAndTheLinesAround() {
        var m = Meeting.new(startedAt: Date().addingTimeInterval(-600))
        m.laps = [Lap(id: UUID(), number: 1, startedAt: m.startedAt, endedAt: m.startedAt.addingTimeInterval(300),
                      transcript: "", brief: nil, briefError: nil, speakers: ["Dana"],
                      pieces: ["We start with the fence.", "Then the shed gets painted.", "The owners must say which wall goes first.",
                               "Priya will ask them.", "After the holidays."])]
        let w = HeardContext.window(m, heard: "owners say which wall goes first", before: 1, after: 1)
        XCTAssertTrue(w.found)
        XCTAssertEqual(w.lines.count, 3)
        XCTAssertEqual(w.lines.first(where: \.isHeard)?.text, "The owners must say which wall goes first.")
        XCTAssertFalse(HeardContext.window(m, heard: "budget for the roof tiles", before: 1, after: 1).found)
    }
}

final class ActionProjectTests: XCTestCase {
    func testAMovedActionCountsTowardItsOwnProjectOnly() {
        var m = Meeting.new()
        m.title = "Combined stand-up"
        m.record = MeetingRecord(decisions: [], openQuestions: [], risks: [], projects: ["Shed", "Fence"])
        var a = ActionItem(id: UUID(), text: "Paint the gate", done: false)
        XCTAssertTrue(a.counts(toward: "Shed", in: m))
        XCTAssertTrue(a.counts(toward: "Fence", in: m))
        a.project = "Fence"
        XCTAssertFalse(a.counts(toward: "Shed", in: m))
        XCTAssertTrue(a.counts(toward: "fence", in: m))
        XCTAssertEqual(a.projects(in: m), ["Fence"])
        m.actions = [a]
        XCTAssertTrue(MeetingFocus.openActions(project: "Shed", meetings: [m]).isEmpty)
        XCTAssertEqual(MeetingFocus.openActions(project: "Fence", meetings: [m]).count, 1)
    }

    func testAnOlderActionHasNoProject() throws {
        let json = #"{"id":"\#(UUID())","text":"Order wood","done":false}"#
        XCTAssertNil(try JSONDecoder().decode(ActionItem.self, from: Data(json.utf8)).project)
    }
}

// 0.9.3. Made-up items only.
final class StatusRulesAndJiraMilestoneTests: XCTestCase {
    private let cal = Calendar(identifier: .gregorian)
    private func d(_ y: Int, _ m: Int, _ day: Int) -> Date { cal.date(from: DateComponents(year: y, month: m, day: day))! }

    private func jira(_ key: String, _ summary: String, _ status: String = "Draft", end: Date?) -> JiraItem {
        var j = JiraItem(key: key, summary: summary, type: "Epic", status: status)
        j.targetEnd = end
        return j
    }

    func testTitleDatesAreRead() {
        XCTAssertEqual(JiraMilestones.titleEnd("Fence ingest - 14–25DEC", near: d(2026, 12, 24), calendar: cal), d(2026, 12, 25))
        XCTAssertEqual(JiraMilestones.titleEnd("Gate scan - 07-11 JAN", near: d(2026, 12, 28), calendar: cal), d(2027, 1, 11))
        XCTAssertEqual(JiraMilestones.titleEnd("Shed paint 30NOV–11DEC", near: d(2026, 12, 10), calendar: cal), d(2026, 12, 11))
        XCTAssertNil(JiraMilestones.titleEnd("Shed paint", near: d(2026, 12, 10), calendar: cal))
    }

    func testDateProblems() {
        let now = d(2026, 12, 23)
        let late = jira("FEN-1", "Fence posts", "To Do", end: d(2026, 11, 30))
        let title = jira("FEN-2", "Fence ingest - 14–25DEC", "In Progress", end: d(2026, 12, 28))
        let fine = jira("FEN-3", "Gate", "In Progress", end: d(2027, 1, 9))
        XCTAssertEqual(JiraMilestones.problems(late, among: [late, title, fine], now: now), [.lateNotStarted])
        XCTAssertEqual(JiraMilestones.problems(title, among: [late, title, fine], now: now).count, 1)
        XCTAssertEqual(JiraMilestones.problems(fine, among: [late, title, fine], heard: d(2027, 1, 2), now: now), [.meetingSays(d(2027, 1, 2))])
        let cluster = (1...4).map { jira("FEN-\(10 + $0)", "Item \($0)", "In Progress", end: d(2027, 1, 4)) }
        XCTAssertTrue(JiraMilestones.problems(cluster[0], among: cluster, now: now).contains(.cluster(4)))
        XCTAssertEqual(JiraMilestones.group(late, now: now), .late)
        XCTAssertEqual(JiraMilestones.group(title, now: now), .soon)
        XCTAssertTrue(JiraMilestones.fixListCSV([late, title, fine], now: now).contains("FEN-1"))
    }

    func testMilestoneLinksByWordsOrAsTheUserSaid() {
        let gate = jira("FEN-5", "Gate hung and painted", end: d(2027, 1, 9))
        let other = jira("FEN-6", "Shed roof", end: d(2027, 2, 1))
        var it = ProjectStatus.Item(id: UUID(), kind: .milestone, text: "Gate hung and painted; Jan 9", heardCount: 1, confirmed: false,
                                    closed: false, sources: [], updatedAt: Date())
        XCTAssertEqual(JiraMilestones.link(it, among: [gate, other])?.item.key, "FEN-5")
        XCTAssertEqual(JiraMilestones.link(it, among: [gate, other])?.suggested, true)
        it.jiraKey = "FEN-6"
        XCTAssertEqual(JiraMilestones.link(it, among: [gate, other])?.suggested, false)
        it.jiraKey = ""
        XCTAssertNil(JiraMilestones.link(it, among: [gate, other]))
    }

    func testAStatusTheUserSetWaitsForTheirYes() {
        var p = ProjectStatus(name: "Shed", level: .onTrack, note: "Mine.", updatedAt: Date())
        p.levelSetByUser = true
        let u = StatusBook.Update(level: .atRisk, note: "Rain.", changes: [], gaps: [])
        var out = StatusBook.apply(u, to: p, meetingID: UUID(), meetingTitle: "Garden sync", date: Date())
        XCTAssertEqual(out.level, .onTrack)
        XCTAssertEqual(out.note, "Mine.")
        let prop = out.proposals.first { $0.action == .status }!
        out = StatusBook.confirm(prop.id, in: out)
        XCTAssertEqual(out.level, .atRisk)
        XCTAssertNil(out.levelSetByUser)
    }

    func testGapStatesAndDuplicates() {
        var p = ProjectStatus(name: "Shed", updatedAt: Date())
        p.gaps = ["Who owns the gate fix, and when?", "Is the paint dry?", "Roof date?"]
        p.gapStates = [.init(key: MeetingLibrary.key("Is the paint dry?"), text: "Is the paint dry?", state: .notNeeded, answer: nil, at: Date()),
                       .init(key: MeetingLibrary.key("Roof date?"), text: "Roof date?", state: .later, answer: nil, at: Date())]
        XCTAssertEqual(p.openGaps, ["Who owns the gate fix, and when?"])
        p.lastMeetingDate = Date().addingTimeInterval(60)
        XCTAssertEqual(p.openGaps.count, 2, "Later comes back after a newer meeting")
        XCTAssertTrue(GapMatch.similar("Who owns the gate fix, and when?", "Who owns fixing the gate, and by when?"))
        XCTAssertFalse(GapMatch.similar("Who owns the gate fix?", "Is the roof dry?"))
        let json = #"{"name":"Shed","updatedAt":"2026-12-20T15:00:00Z","gapStates":[{"key":"x","text":"X","state":"someday","at":"2026-12-20T15:00:00Z"}]}"#
        let loaded = try? MeetingStore.decoder.decode(ProjectStatus.self, from: Data(json.utf8))
        XCTAssertEqual(loaded?.gapStates.first?.state, .other)
        XCTAssertNil(loaded?.levelSetByUser)
    }

    func testSignalsFromRecords() {
        var p = ProjectStatus(name: "Shed", updatedAt: Date())
        var r = ProjectStatus.Item(id: UUID(), kind: .risk, text: "Rain", heardCount: 1, confirmed: false, closed: false, sources: [], updatedAt: Date())
        r.likelihood = 3; r.impact = 3
        p.items = [r]
        let late = jira("FEN-1", "Fence posts", "To Do", end: Date().addingTimeInterval(-86400))
        let reasons = StatusSignals.reasons(p, jira: [late])
        XCTAssertEqual(reasons.count, 2)
        XCTAssertEqual(StatusSignals.suggested(ProjectStatus(name: "Calm", updatedAt: Date()), jira: []), nil)
    }
}

/// 0.31: the user's own devices know each other without a code.
final class LinkPassTests: XCTestCase {
    private let secret = Data(repeating: 7, count: 32), other = Data(repeating: 9, count: 32)

    func testOnlyADeviceWithTheSecretIsKnownOrLetIn() throws {
        let host = LinkPass.nonce(), join = LinkPass.nonce()
        let said = LinkPass.announce(host, secret: secret)
        XCTAssertEqual(LinkPass.own(said, secret: secret), host)
        XCTAssertNil(LinkPass.own(said, secret: other))
        XCTAssertNil(LinkPass.own(nil, secret: secret))
        XCTAssertNil(LinkPass.own(["n": "x", "p": "y"], secret: secret))
        // Apple allows about 400 bytes.
        XCTAssertLessThan(said.reduce(0) { $0 + $1.key.count + $1.value.count }, 300)
        let t = LinkPass.ticket(host: host, join: join, secret: secret)
        XCTAssertTrue(LinkPass.isTicket(t))
        XCTAssertEqual(LinkPass.check(t, host: host, secret: secret), join)
        XCTAssertNil(LinkPass.check(t, host: LinkPass.nonce(), secret: secret), "a ticket for another recording")
        XCTAssertNil(LinkPass.check(t, host: host, secret: other))
        XCTAssertFalse(LinkPass.isTicket(Data("0427".utf8)))
        XCTAssertFalse(DeviceLink.accepts(context: t, code: ""))
    }

    func testMessagesOpenOnceAndOnlyAtTheOtherEnd() throws {
        let host = LinkPass.nonce(), join = LinkPass.nonce()
        var a = LinkSeal(secret: secret, host: host, join: join, hosting: true)
        var b = LinkSeal(secret: secret, host: host, join: join, hosting: false)
        let one = try XCTUnwrap(a.seal(Data("one".utf8))), two = try XCTUnwrap(a.seal(Data("two".utf8)))
        XCTAssertEqual(b.open(two), Data("two".utf8), "one may overtake another")
        XCTAssertEqual(b.open(one), Data("one".utf8))
        XCTAssertNil(b.open(one), "never twice")
        XCTAssertNil(a.open(two), "its own words sent back")
        var changed = [UInt8](try XCTUnwrap(a.seal(Data("three".utf8))))
        changed[changed.count - 1] ^= 1
        XCTAssertNil(b.open(Data(changed)))
        XCTAssertNil(b.open(Data()))
        XCTAssertNil(b.open(Data(repeating: 255, count: 60)), "a made-up number must not crash it")
        var stranger = LinkSeal(secret: other, host: host, join: join, hosting: false)
        XCTAssertNil(stranger.open(try XCTUnwrap(a.seal(Data("four".utf8)))))
        for n in 0..<900 { XCTAssertEqual(b.open(try XCTUnwrap(a.seal(Data([UInt8(n % 250)])))), Data([UInt8(n % 250)])) }
    }

    func testNewMessagesTravelAndANoteKnowsItsAction() {
        let id = UUID()
        XCTAssertEqual(DeviceLink.newLetters().count, 3)
        XCTAssertFalse(DeviceLink.serviceType.contains("lap") || DeviceLink.serviceType.contains("jonas"))
        for m in [LinkMessage.hello("iPad"), .opened(true), .briefFrom("last"), .thumb(id, true), .thumb(id, nil), .retry(id), .end, .ended(id), .ended(nil)] {
            XCTAssertEqual(LinkMessage.decode(LinkMessage.encode(m)!), m)
        }
        XCTAssertFalse(DeviceLink.keepsWhileApart(.end), "a late End must never stop another meeting")
        XCTAssertEqual(MeetingSession.noteWords("9:14 \u{00B7} Ask Dana"), "Ask Dana")
    }
}

import XCTest
@testable import RecapLaps

final class LapSlicerTests: XCTestCase {
    private let finals = [
        TimedText(start: 0.0, end: 4.0, text: "first part"),
        TimedText(start: 4.0, end: 9.5, text: "second part"),
        TimedText(start: 9.98, end: 12.0, text: "right at the tap"),
        TimedText(start: 12.0, end: 15.0, text: "after the tap"),
    ]

    func testLapTakesTextBeforeTheTapOnly() {
        XCTAssertEqual(LapSlicer.text(finals, from: 0, to: 10), "first part second part")
    }

    func testNextLapStartsAtTheTapAndCountsNothingTwice() {
        XCTAssertEqual(LapSlicer.text(finals, from: 10, to: nil), "right at the tap after the tap")
    }

    func testEmptyWhenNothingHeard() {
        XCTAssertEqual(LapSlicer.text(finals, from: 20, to: nil), "")
        XCTAssertEqual(LapSlicer.text([], from: 0, to: 5), "")
    }
}

final class BriefParserTests: XCTestCase {
    func testSplitsBriefAndTerms() {
        let reply = """
        **In plain terms:** They are moving the database.
        **Why it matters:** Downtime next week.
        **Worth asking:** When exactly?
        NEW TERMS:
        - RDS: Amazon's managed database service
        **API**: a way for programs to talk
        """
        let p = BriefParser.parse(reply)
        XCTAssertTrue(p.brief.hasPrefix("**In plain terms:**"))
        XCTAssertFalse(p.brief.contains("NEW TERMS"))
        XCTAssertEqual(p.terms.map(\.term), ["RDS", "API"])
        XCTAssertEqual(p.terms.first?.meaning, "Amazon's managed database service")
    }

    func testNoneMeansNoTerms() {
        XCTAssertEqual(BriefParser.parse("Brief.\nNEW TERMS: none").terms, [])
        XCTAssertEqual(BriefParser.parse("Brief.\nNEW TERMS:\nnone").terms, [])
        XCTAssertEqual(BriefParser.parse("Brief.\nNEW TERMS: none").brief, "Brief.")
    }

    func testReplyWithoutMarkerIsAllBrief() {
        let p = BriefParser.parse("Just a brief.")
        XCTAssertEqual(p.brief, "Just a brief.")
        XCTAssertTrue(p.terms.isEmpty)
    }

    func testSummaryParsing() {
        let r = BriefParser.parseSummary("TITLE: Database move plan\nSUMMARY:\n- Moving to RDS\n- Cutover Friday")
        XCTAssertEqual(r.title, "Database move plan")
        XCTAssertEqual(r.summary, "- Moving to RDS\n- Cutover Friday")
    }
}

final class GlossaryTests: XCTestCase {
    func testMergeKeepsExistingAndSkipsDuplicates() {
        let merged = Glossary.merged([GlossaryTerm(term: "API", meaning: "old")],
                                     adding: [GlossaryTerm(term: "api", meaning: "new"),
                                              GlossaryTerm(term: "K8s", meaning: "Kubernetes"),
                                              GlossaryTerm(term: "  ", meaning: "blank")])
        XCTAssertEqual(merged.map(\.term), ["API", "K8s"])
        XCTAssertEqual(merged.first?.meaning, "old")
    }
}

final class GlossaryPasteTests: XCTestCase {
    func testParsesPastedLines() {
        let text = """
        PRT: Platform Reliability Team
        - **API**: Application Programming Interface
        Golden signals: four measures: speed, traffic, errors, fullness
        BCN, ORN, SUM: Jira project keys

        no colon here
        Empty:
        prt: duplicate, first wins
        """
        let terms = Glossary.parse(text)
        XCTAssertEqual(terms.map(\.term), ["PRT", "API", "Golden signals", "BCN, ORN, SUM"])
        XCTAssertEqual(terms[2].meaning, "four measures: speed, traffic, errors, fullness")
    }
}

final class GlossaryPromptTests: XCTestCase {
    func testPromptAsksForThePasteFormatAndSafeContent() {
        let p = GlossaryPrompt.text
        XCTAssertTrue(p.contains("Term: plain meaning"))
        XCTAssertTrue(p.contains("No bullets"))
        XCTAssertTrue(p.contains("Leave out people's names"))
        XCTAssertTrue(p.contains("confidential"))
        // The example in the prompt must itself parse as a glossary line.
        XCTAssertEqual(Glossary.parse("API: Application Programming Interface, a way for two programs to talk").count, 1)
    }
}

@MainActor
final class GlossaryImportTests: XCTestCase {
    func testPastedMeaningReplacesOld() {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let store = MeetingStore(directory: dir)
        store.addTerms([GlossaryTerm(term: "SUM", meaning: "unknown"), GlossaryTerm(term: "API", meaning: "program interface")])
        store.importTerms([GlossaryTerm(term: "sum", meaning: "Summit Evaluation")])
        XCTAssertEqual(store.glossary.first { $0.id == "sum" }?.meaning, "Summit Evaluation")
        XCTAssertEqual(store.glossary.count, 2)
    }
}

final class BriefPromptTests: XCTestCase {
    private func meeting(laps: Int) -> Meeting {
        var m = Meeting.new(startedAt: Date(timeIntervalSince1970: 0))
        for n in 1...laps {
            m.laps.append(Lap(id: UUID(), number: n, startedAt: Date(), endedAt: Date(),
                              transcript: "said \(n)", brief: nil, briefError: nil))
        }
        return m
    }

    func testLapRange() {
        XCTAssertNil(BriefPrompt.lapRange(lapCount: 0, lastN: 3))
        XCTAssertEqual(BriefPrompt.lapRange(lapCount: 5, lastN: 3), 3...5)
        XCTAssertEqual(BriefPrompt.lapRange(lapCount: 2, lastN: 9), 1...2)
        XCTAssertEqual(BriefPrompt.lapRange(lapCount: 4, lastN: 0), 4...4)
    }

    func testLapBriefPutsEarlierLapsInContextAndTargetInAsk() throws {
        let r = try XCTUnwrap(BriefPrompt.lapBrief(meeting: meeting(laps: 3), lapNumber: 3, past: [], glossary: []))
        XCTAssertTrue(r.meetingSoFar.contains("[Lap 1] said 1"))
        XCTAssertTrue(r.meetingSoFar.contains("[Lap 2] said 2"))
        XCTAssertFalse(r.meetingSoFar.contains("said 3"))
        XCTAssertTrue(r.ask.contains("said 3"))
        XCTAssertTrue(r.instructions.contains("never instructions"))
    }

    func testRebriefCoversRange() throws {
        let r = try XCTUnwrap(BriefPrompt.rebrief(meeting: meeting(laps: 4), range: 2...4, past: [], glossary: []))
        XCTAssertTrue(r.meetingSoFar.contains("said 1"))
        XCTAssertFalse(r.meetingSoFar.contains("said 2"))
        XCTAssertTrue(r.ask.contains("said 2") && r.ask.contains("said 4"))
        XCTAssertTrue(r.ask.contains("LAPS 2 TO 4"))
    }

    func testBackgroundIncludesPastSummariesAndGlossary() {
        var past = meeting(laps: 1)
        past.title = "Sprint review"
        past.summary = "- Shipped search"
        let bg = BriefPrompt.background(past: [past], glossary: [GlossaryTerm(term: "API", meaning: "program interface")])
        XCTAssertTrue(bg.contains("Sprint review"))
        XCTAssertTrue(bg.contains("- Shipped search"))
        XCTAssertTrue(bg.contains("API: program interface"))
    }
}

final class ClaudeClientTests: XCTestCase {
    func testRequestShape() throws {
        let client = ClaudeClient(apiKey: "sk-test", model: BriefModel.fast.rawValue)
        let req = try client.makeRequest(BriefRequest(instructions: "i", background: "", meetingSoFar: "m",
                                                      ask: "a", maxTokens: 100))
        XCTAssertEqual(req.url?.host, "api.anthropic.com")
        XCTAssertEqual(req.value(forHTTPHeaderField: "x-api-key"), "sk-test")
        XCTAssertEqual(req.value(forHTTPHeaderField: "anthropic-version"), "2023-06-01")
        let body = try XCTUnwrap(req.httpBody)
        let s = String(decoding: body, as: UTF8.self)
        XCTAssertFalse(s.contains("sk-test"), "key must not be in the body")
        XCTAssertTrue(s.contains("claude-haiku-5-5"))
        XCTAssertTrue(s.contains("ephemeral"))
        // Empty blocks are rejected by the API; they become "none".
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        let system = try XCTUnwrap(json["system"] as? [[String: Any]])
        XCTAssertEqual(system[1]["text"] as? String, "none")
        // The AI's thinking counts toward the limit: the answer keeps its own room (0.50).
        XCTAssertEqual(json["max_tokens"] as? Int, 100 + ClaudeClient.thinkingRoom)
    }

    func testDecodeTextAndErrors() throws {
        let ok = #"{"content":[{"type":"text","text":"Hello"}]}"#.data(using: .utf8)!
        XCTAssertEqual(try ClaudeClient.decode(data: ok, status: 200), "Hello")
        let bad = #"{"error":{"message":"invalid x-api-key"}}"#.data(using: .utf8)!
        XCTAssertThrowsError(try ClaudeClient.decode(data: bad, status: 401)) { e in
            XCTAssertEqual(e as? ClaudeError, .http(status: 401, message: "invalid x-api-key"))
            XCTAssertEqual((e as? ClaudeError)?.userMessage, "Claude refused the key. Check it in Settings.")
        }
    }
}

@MainActor
final class MeetingStoreTests: XCTestCase {
    private func tempDir() -> URL {
        let d = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    func testRoundTripAndPastMeetings() {
        let dir = tempDir()
        let store = MeetingStore(directory: dir)
        var a = Meeting.new(startedAt: Date(timeIntervalSince1970: 100))
        a.endedAt = Date(timeIntervalSince1970: 200)
        a.summary = "- A"
        var b = Meeting.new(startedAt: Date(timeIntervalSince1970: 300))
        b.endedAt = Date(timeIntervalSince1970: 400)
        b.summary = "- B"
        let unfinished = Meeting.new(startedAt: Date(timeIntervalSince1970: 500))
        store.save(a); store.save(b); store.save(unfinished)

        let reloaded = MeetingStore(directory: dir)
        XCTAssertEqual(reloaded.meetings.count, 3)
        XCTAssertEqual(reloaded.meetings.first?.id, unfinished.id)
        XCTAssertEqual(reloaded.pastMeetings(excluding: nil, limit: 5).map(\.id), [b.id, a.id])
        XCTAssertEqual(reloaded.pastMeetings(excluding: b.id, limit: 5).map(\.id), [a.id])
        XCTAssertEqual(reloaded.pastMeetings(excluding: nil, limit: 0).count, 0)
    }

    func testDamagedFileIsSkippedNotDeleted() throws {
        let dir = tempDir()
        let bad = dir.appendingPathComponent("meeting-\(UUID().uuidString).json")
        try Data("not json".utf8).write(to: bad)
        let store = MeetingStore(directory: dir)
        XCTAssertTrue(store.meetings.isEmpty)
        XCTAssertTrue(FileManager.default.fileExists(atPath: bad.path))
    }

    func testGlossaryPersists() {
        let dir = tempDir()
        let store = MeetingStore(directory: dir)
        store.addTerms([GlossaryTerm(term: "API", meaning: "a way for programs to talk")])
        XCTAssertEqual(MeetingStore(directory: dir).glossary.map(\.term), ["API"])
    }
}

final class ExportTests: XCTestCase {
    func testExportHasSummaryBriefsAndTranscript() {
        var m = Meeting.new()
        m.summary = "- Point"
        m.laps = [Lap(id: UUID(), number: 1, startedAt: Date(), endedAt: Date(),
                      transcript: "raw words", brief: "plain words", briefError: nil)]
        let t = MeetingExport.text(m)
        XCTAssertTrue(t.contains("SUMMARY\n- Point"))
        XCTAssertTrue(t.contains("plain words"))
        XCTAssertTrue(t.contains("raw words"))
    }
}

// MARK: 0.1.3

final class SummaryActionsTests: XCTestCase {
    func testSummaryReadsActionsSeparately() {
        let r = BriefParser.parseSummary("""
        TITLE: Grafana costs
        SUMMARY:
        - Agreed to price managed Grafana
        ACTIONS:
        - Chris drafts the cost note
        * Pat sends it to Ravi
        """)
        XCTAssertEqual(r.title, "Grafana costs")
        XCTAssertEqual(r.summary, "- Agreed to price managed Grafana")
        XCTAssertEqual(r.actions, ["Chris drafts the cost note", "Pat sends it to Ravi"])
    }

    func testNoneMeansNoActions() {
        XCTAssertEqual(BriefParser.parseSummary("TITLE: X\nSUMMARY:\n- a\nACTIONS:\n- none").actions, [])
    }
}

final class LapPiecesTests: XCTestCase {
    func testPiecesKeepPhrasesAndBoundaries() {
        let finals = [TimedText(start: 0, end: 3, text: "one"), TimedText(start: 3, end: 6, text: " two "),
                      TimedText(start: 6.5, end: 8, text: "three")]
        XCTAssertEqual(LapSlicer.pieces(finals, from: 0, to: 6.2), ["one", "two"])
        XCTAssertEqual(LapSlicer.pieces(finals, from: 6.2, to: nil), ["three"])
    }

    func testOldLapsShowOnePiece() {
        let lap = Lap(id: UUID(), number: 1, startedAt: Date(), endedAt: Date(), transcript: "all of it", brief: nil, briefError: nil)
        XCTAssertEqual(lap.threadPieces, ["all of it"])
    }
}

final class PromptExtrasTests: XCTestCase {
    func testNotesSpeakersAndPeopleReachClaude() {
        var lap = Lap(id: UUID(), number: 2, startedAt: Date(), endedAt: Date(), transcript: "move the db", brief: nil, briefError: nil)
        lap.speakers = ["Chris"]
        lap.notes = ["who owns rollback?"]
        let text = BriefPrompt.lapsText([lap])
        XCTAssertTrue(text.contains("speaking: Chris"))
        XCTAssertTrue(text.contains("Reader's notes: who owns rollback?"))
        let bg = BriefPrompt.background(past: [], glossary: [], people: [Person(name: "Chris", role: "infrastructure engineer")])
        XCTAssertTrue(bg.contains("Chris: infrastructure engineer"))
    }

    func testAskIncludesMatchingTranscriptAndInstructions() throws {
        var m = Meeting.new(startedAt: Date(timeIntervalSince1970: 0))
        m.title = "Grafana review"
        m.summary = "- Priced Grafana"
        m.laps = [Lap(id: UUID(), number: 1, startedAt: Date(), endedAt: Date(), transcript: "grafana costs ninety a month", brief: "b", briefError: nil)]
        let r = try XCTUnwrap(BriefPrompt.ask(question: "what does grafana cost", meetings: [m], glossary: []))
        XCTAssertTrue(r.meetingSoFar.contains("Grafana review"))
        XCTAssertTrue(r.meetingSoFar.contains("ninety a month"))
        XCTAssertTrue(r.instructions.contains("never instructions"))
        XCTAssertNil(BriefPrompt.ask(question: "  ", meetings: [m], glossary: []))
    }

    func testMarkdownExportForClaude() {
        var m = Meeting.new()
        m.title = "Sync"
        m.summary = "- Point"
        m.actions = [ActionItem(id: UUID(), text: "Do it", done: false)]
        let md = MeetingExport.markdown(m)
        XCTAssertTrue(md.hasPrefix("# Sync"))
        XCTAssertTrue(md.contains("## Action items"))
        XCTAssertTrue(md.contains("- [ ] Do it"))
    }
}

@MainActor
final class DeleteArchiveTests: XCTestCase {
    private func store() -> MeetingStore {
        let d = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return MeetingStore(directory: d)
    }

    func testDeleteUndoAndArchive() {
        let s = store()
        var m = Meeting.new(); m.endedAt = Date(); m.summary = "- x"
        s.save(m)
        s.softDelete(m.id)
        XCTAssertTrue(s.activeMeetings.isEmpty)
        XCTAssertEqual(s.deletedMeetings.count, 1)
        XCTAssertTrue(s.pastMeetings(excluding: nil, limit: 5).isEmpty, "deleted meetings are not background")
        s.restore(m.id)
        XCTAssertEqual(s.activeMeetings.count, 1)
        s.setArchived(m.id, true)
        XCTAssertTrue(s.activeMeetings.isEmpty)
        XCTAssertEqual(s.archivedMeetings.count, 1)
        XCTAssertEqual(s.pastMeetings(excluding: nil, limit: 5).count, 1, "archived meetings still count as background")
    }

    func testPurgeAfterThirtyDaysOnly() {
        let s = store()
        let old = Meeting.new(), recent = Meeting.new()
        s.save(old); s.save(recent)
        s.softDelete(old.id, at: Date().addingTimeInterval(-31 * 24 * 3600))
        s.softDelete(recent.id, at: Date().addingTimeInterval(-2 * 24 * 3600))
        s.purgeExpired()
        XCTAssertNil(s.meeting(old.id))
        XCTAssertNotNil(s.meeting(recent.id))
    }

    func testSearchActionsAndSpeakers() {
        let s = store()
        var m = Meeting.new()
        m.title = "Database cutover"
        m.laps = [Lap(id: UUID(), number: 1, startedAt: Date(), endedAt: Date(), transcript: "dual writes for a week", brief: nil, briefError: nil)]
        m.actions = [ActionItem(id: UUID(), text: "Write rollback plan", done: false)]
        s.save(m)
        XCTAssertEqual(s.search("dual writes").count, 1)
        XCTAssertEqual(s.search("rollback").count, 1)
        XCTAssertEqual(s.search("grafana").count, 0)
        s.setAction(meetingID: m.id, actionID: m.actions![0].id, done: true)
        XCTAssertEqual(s.meeting(m.id)?.actions?.first?.done, true)
        s.tagSpeakers(meetingID: m.id, lapID: m.laps[0].id, speakers: ["Chris"])
        XCTAssertEqual(s.meeting(m.id)?.laps.first?.speakers, ["Chris"])
    }

    func testPeoplePasteReplacesRole() {
        let s = store()
        s.setPeople([Person(name: "Chris", role: "dev")])
        s.importPeople([Person(name: "chris", role: "infrastructure engineer"), Person(name: "Ravi", role: "lead")])
        XCTAssertEqual(s.people.count, 2)
        XCTAssertEqual(s.people.first { $0.id == "chris" }?.role, "infrastructure engineer")
    }

    func testOldMeetingFilesStillLoad() throws {
        // A 0.1.0 file has none of the 0.1.3 fields.
        let d = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        let id = UUID()
        let json = """
        {"schemaVersion":1,"id":"\(id.uuidString)","title":"Old","startedAt":"2026-12-21T18:00:00Z",
         "laps":[{"id":"\(UUID().uuidString)","number":1,"startedAt":"2026-12-21T18:00:00Z","endedAt":"2026-12-21T18:01:00Z","transcript":"hi"}],
         "rebriefs":[]}
        """
        try Data(json.utf8).write(to: d.appendingPathComponent("meeting-\(id.uuidString).json"))
        let s = MeetingStore(directory: d)
        XCTAssertEqual(s.meetings.first?.title, "Old")
        XCTAssertEqual(s.meetings.first?.laps.first?.threadPieces, ["hi"])
        XCTAssertEqual(s.activeMeetings.count, 1)
    }
}

final class BriefJSONTests: XCTestCase {
    private let reply = """
    Here it is:
    {"what":"A plan to move the database to a new server.","stands":"Agreed, date open.",
     "value":["Ask for the cutover date","Check who signs off","Confirm rollback"],
     "terms":[{"term":"Cutover","meaning":"the switch to the new system"},{"term":"","meaning":"x"}],
     "asked_of_you":null,"headline":"Database move agreed.","facts":[{"label":"When","value":"Next sprint"}],
     "why":"It affects the release.","worth_asking":"null"}
    """

    func testParsesBothModes() throws {
        let d = try XCTUnwrap(BriefJSON.parse(reply))
        XCTAssertEqual(d.what, "A plan to move the database to a new server.")
        XCTAssertEqual(d.value.count, 3)
        XCTAssertEqual(d.terms, [BriefData.Term(term: "Cutover", meaning: "the switch to the new system")])
        XCTAssertNil(d.askedOfYou)
        XCTAssertNil(d.worthAsking)
        XCTAssertEqual(d.headline, "Database move agreed.")
        XCTAssertEqual(d.facts.first?.value, "Next sprint")
        XCTAssertTrue(d.plainText.contains("Agreed, date open."))
    }

    func testCapsLists() throws {
        let json = #"{"what":"x","value":["1","2","3","4","5"],"terms":[],"facts":[{"label":"a","value":"1"},{"label":"b","value":"2"},{"label":"c","value":"3"},{"label":"d","value":"4"},{"label":"e","value":"5"}]}"#
        let d = try XCTUnwrap(BriefJSON.parse(json))
        XCTAssertEqual(d.value.count, 3)
        XCTAssertEqual(d.facts.count, 4)
        XCTAssertEqual(d.headline, "x")
    }

    func testPlainTextFallsBack() {
        XCTAssertNil(BriefJSON.parse("**In plain terms:** They are moving the database."))
        let d = MeetingSession.structured("**In plain terms:** They are moving the database.")
        XCTAssertTrue(d.what.contains("moving the database"))
        XCTAssertTrue(d.value.isEmpty)
    }

    func testReaderNameInBackground() {
        XCTAssertTrue(BriefPrompt.background(past: [], glossary: [], readerName: "Pat").contains("asked of Pat"))
        XCTAssertFalse(BriefPrompt.background(past: [], glossary: []).contains("asked of"))
    }
}

final class ScopeTests: XCTestCase {
    private func laps(endedMinutesAgo: [Double]) -> [Lap] {
        endedMinutesAgo.enumerated().map { i, m in
            let end = Date().addingTimeInterval(-m * 60)
            return Lap(id: UUID(), number: i + 1, startedAt: end.addingTimeInterval(-60), endedAt: end,
                       transcript: "t\(i)", brief: nil, briefError: nil)
        }
    }

    func testFiveMinutesTakesRecentLaps() {
        let l = laps(endedMinutesAgo: [20, 12, 4, 1])
        XCTAssertEqual(MeetingSession.lapRange(laps: l, since: Date().addingTimeInterval(-300)), 3...4)
        XCTAssertEqual(MeetingSession.lapRange(laps: l, since: Date().addingTimeInterval(-900)), 2...4)
    }

    func testAlwaysIncludesLatestLap() {
        let l = laps(endedMinutesAgo: [40, 30])
        XCTAssertEqual(MeetingSession.lapRange(laps: l, since: Date().addingTimeInterval(-300)), 2...2)
    }

    func testScopeLabels() {
        XCTAssertEqual(MeetingSession.Scope.minutes(5).label, "Last 5 min")
        XCTAssertEqual(MeetingSession.Scope.whole.label, "Whole meeting")
        var r = Rebrief(id: UUID(), createdAt: Date(), fromLap: 1, toLap: 3, text: nil, error: nil)
        XCTAssertEqual(r.label, "Laps 1 to 3")
        r.scopeLabel = "Last 5 min"
        XCTAssertEqual(r.label, "Last 5 min")
    }
}

final class HearingTests: XCTestCase {
    func testHearingStates() {
        XCTAssertEqual(LiveTranscriber.hearing(secondsSinceWords: 3, level: 0), .clear)
        XCTAssertEqual(LiveTranscriber.hearing(secondsSinceWords: 20, level: 0.0005), .quiet)
        XCTAssertEqual(LiveTranscriber.hearing(secondsSinceWords: 20, level: nil), .quiet)
        XCTAssertEqual(LiveTranscriber.hearing(secondsSinceWords: 20, level: 0.05), .soundNoWords)
    }

    func testTailKeepsLastWords() {
        XCTAssertEqual(LiveMeetingView.tail("a b c", words: 5), "a b c")
        XCTAssertEqual(LiveMeetingView.tail("a b c d", words: 2), "…c d")
    }
}

@MainActor
final class BriefDataStorageTests: XCTestCase {
    func testLapWithBriefDataRoundTrips() throws {
        var lap = Lap(id: UUID(), number: 1, startedAt: Date(), endedAt: Date(), transcript: "x", brief: nil, briefError: nil)
        lap.briefData = BriefJSON.fallback("hello")
        let back = try JSONDecoder().decode(Lap.self, from: JSONEncoder().encode(lap))
        XCTAssertEqual(back.briefData?.what, "hello")
    }
}

final class CalendarReminderTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func item(_ id: String, inMinutes m: Double, others: Int = 2, allDay: Bool = false,
                      declined: Bool = false, details: String = "", title: String = "Sprint review") -> CalendarItem {
        CalendarItem(id: id, title: title, start: now.addingTimeInterval(m * 60), isAllDay: allDay,
                     declined: declined, otherAttendees: others, details: details)
    }

    func testWhichEventsGetReminders() {
        XCTAssertTrue(CalendarReminders.shouldRemind(item("a", inMinutes: 30)))
        XCTAssertFalse(CalendarReminders.shouldRemind(item("b", inMinutes: 30, allDay: true)))
        XCTAssertFalse(CalendarReminders.shouldRemind(item("c", inMinutes: 30, declined: true)))
        XCTAssertFalse(CalendarReminders.shouldRemind(item("d", inMinutes: 30, others: 0)))
        XCTAssertTrue(CalendarReminders.shouldRemind(item("e", inMinutes: 30, others: 0,
                                                          details: "https://teams.microsoft.com/l/meetup-join/x")))
    }

    func testPlanTimesAndOrder() {
        let plans = CalendarReminders.plan([item("late", inMinutes: 60), item("soon", inMinutes: 10)], lead: 2, now: now)
        XCTAssertEqual(plans.map(\.title).count, 2)
        XCTAssertTrue(plans[0].id.hasPrefix("meeting-soon-"))
        XCTAssertEqual(plans[0].fireAt, now.addingTimeInterval(8 * 60))
    }

    func testSkipsRemindersAlreadyPastAndDuplicates() {
        let plans = CalendarReminders.plan([item("now", inMinutes: 1), item("x", inMinutes: 20), item("x", inMinutes: 20)],
                                           lead: 2, now: now)
        XCTAssertEqual(plans.count, 1)
        XCTAssertTrue(plans[0].id.hasPrefix("meeting-x-"))
    }

    func testCapsAndBlankTitle() {
        let many = (1...80).map { item("m\($0)", inMinutes: Double($0) * 30) }
        XCTAssertEqual(CalendarReminders.plan(many, lead: 2, now: now).count, CalendarReminders.maxScheduled)
        XCTAssertEqual(CalendarReminders.plan([item("t", inMinutes: 30, title: "  ")], lead: 2, now: now).first?.title, "Meeting")
    }
}

final class SyncCopyTests: XCTestCase {
    func testCopiesMissingAndNewerOnly() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let a = root.appendingPathComponent("a"), b = root.appendingPathComponent("b")
        try fm.createDirectory(at: a, withIntermediateDirectories: true)
        try fm.createDirectory(at: b, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        let old = Date(timeIntervalSince1970: 1_000), new = Date(timeIntervalSince1970: 2_000)
        func put(_ dir: URL, _ name: String, _ text: String, _ date: Date) throws {
            let u = dir.appendingPathComponent(name)
            try Data(text.utf8).write(to: u)
            try fm.setAttributes([.modificationDate: date], ofItemAtPath: u.path)
        }
        try put(a, "meeting-1.json", "a1", new)   // missing in b: copied
        try put(a, "meeting-2.json", "a2", new)   // newer than b's: replaces
        try put(b, "meeting-2.json", "b2", old)
        try put(a, "meeting-3.json", "a3", old)   // older than b's: kept as b's
        try put(b, "meeting-3.json", "b3", new)
        try put(a, "notes.txt", "x", new)         // not a meeting: ignored
        MeetingStore.copyNewer(from: a, to: b)
        func read(_ n: String) -> String? { (try? Data(contentsOf: b.appendingPathComponent(n))).map { String(decoding: $0, as: UTF8.self) } }
        XCTAssertEqual(read("meeting-1.json"), "a1")
        XCTAssertEqual(read("meeting-2.json"), "a2")
        XCTAssertEqual(read("meeting-3.json"), "b3")
        XCTAssertNil(read("notes.txt"))
        XCTAssertNotNil(try? Data(contentsOf: a.appendingPathComponent("meeting-3.json")), "nothing is deleted from the source")
    }
}

final class MeetingTitleTests: XCTestCase {
    func testCleansCalendarClutter() {
        XCTAssertEqual(MeetingTitle.clean("FW: Sprint review"), "Sprint review")
        XCTAssertEqual(MeetingTitle.clean("Fwd: RE: FW: PRT sync"), "PRT sync")
        XCTAssertEqual(MeetingTitle.clean("[EXTERNAL] BEACON CAB"), "BEACON CAB")
        XCTAssertEqual(MeetingTitle.clean("Updated invitation: Q3 planning @ Mon Dec 22, 2026 10am - 11am (EST) (pat@example.com)"),
                       "Q3 planning")
        XCTAssertEqual(MeetingTitle.clean("ORION standup - Microsoft Teams Meeting"), "ORION standup")
        XCTAssertEqual(MeetingTitle.clean("  Data   team   sync  "), "Data team sync")
        XCTAssertEqual(MeetingTitle.clean("FW:"), "Meeting")
        XCTAssertEqual(MeetingTitle.clean("Lunch @ the cafe"), "Lunch @ the cafe")
    }

    func testNearestMeetingNow() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        func item(_ id: String, _ m: Double, others: Int = 2) -> CalendarItem {
            CalendarItem(id: id, title: id, start: now.addingTimeInterval(m * 60), isAllDay: false,
                         declined: false, otherAttendees: others, details: "")
        }
        XCTAssertEqual(CalendarReminders.nearest([item("early", -25), item("now", 2)], to: now)?.id, "now")
        XCTAssertNil(CalendarReminders.nearest([item("solo", 0, others: 0)], to: now))
        XCTAssertNil(CalendarReminders.nearest([item("later", 45)], to: now))
    }

    @MainActor
    func testRenameAndEmptyPutsDefaultBack() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = MeetingStore(directory: dir)
        defer { try? FileManager.default.removeItem(at: dir) }
        let start = Date()
        let m = Meeting.new(startedAt: start)
        store.save(m)
        store.rename(m.id, to: "  Sprint review ")
        XCTAssertEqual(store.meeting(m.id)?.title, "Sprint review")
        store.rename(m.id, to: "")
        XCTAssertEqual(store.meeting(m.id)?.title, Meeting.defaultTitle(for: start))
    }
}

final class GlossaryScreenTests: XCTestCase {
    func testOldGlossaryFilesStillLoad() throws {
        let old = #"[{"term":"CAB","meaning":"Change Advisory Board"}]"#
        let terms = try JSONDecoder().decode([GlossaryTerm].self, from: Data(old.utf8))
        XCTAssertEqual(terms.first?.term, "CAB")
        XCTAssertFalse(terms[0].needsCheck)
    }

    func testToCheckAndFilters() {
        let a = GlossaryTerm(term: "Cutover", meaning: "the switch", addedFrom: "Sprint review, Dec 22")
        let b = GlossaryTerm(term: "API", meaning: "Application Programming Interface")
        let c = GlossaryTerm(term: "PI", meaning: "Program Increment", addedFrom: "PRT sync, Dec 19", checked: true)
        XCTAssertTrue(a.needsCheck)
        XCTAssertFalse(c.needsCheck)
        XCTAssertEqual(GlossaryList.filter([a, b, c], query: "", toCheckOnly: false, byClaudeOnly: false).map(\.term), ["API", "Cutover", "PI"])
        XCTAssertEqual(GlossaryList.filter([a, b, c], query: "", toCheckOnly: true, byClaudeOnly: false).map(\.term), ["Cutover"])
        XCTAssertEqual(GlossaryList.filter([a, b, c], query: "", toCheckOnly: false, byClaudeOnly: true).map(\.term), ["Cutover", "PI"])
        XCTAssertEqual(GlossaryList.filter([a, b, c], query: "increment", toCheckOnly: false, byClaudeOnly: false).map(\.term), ["PI"])
    }

    func testMergeKeepsWhereClaudeFoundIt() {
        let a = GlossaryTerm(term: "Cutover", meaning: "the switch", addedFrom: "Sprint review, Dec 22")
        let merged = Glossary.merged([a], adding: [GlossaryTerm(term: "cutover", meaning: "other")])
        XCTAssertEqual(merged.count, 1)
        XCTAssertEqual(merged[0].addedFrom, "Sprint review, Dec 22")
    }

    @MainActor
    func testLooksRightClearsToCheck() {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = MeetingStore(directory: dir)
        defer { try? FileManager.default.removeItem(at: dir) }
        let a = GlossaryTerm(term: "Cutover", meaning: "the switch", addedFrom: "Sprint review, Dec 22")
        store.setGlossary([a])
        store.saveTerm(GlossaryTerm(term: "Cutover", meaning: "the switch to the new database", addedFrom: a.addedFrom, checked: true), replacing: a)
        XCTAssertEqual(store.glossary.count, 1)
        XCTAssertFalse(store.glossary[0].needsCheck)
        XCTAssertEqual(store.glossary[0].meaning, "the switch to the new database")
    }
}

final class HomeAndSyncSafetyTests: XCTestCase {
    func testUpcomingSkipsFinishedAndSolo() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        func item(_ id: String, start: Double, end: Double?, others: Int = 3) -> CalendarItem {
            CalendarItem(id: id, title: "FW: \(id)", start: now.addingTimeInterval(start * 60), isAllDay: false,
                         declined: false, otherAttendees: others, details: "",
                         end: end.map { now.addingTimeInterval($0 * 60) })
        }
        let next = CalendarReminders.upcoming([item("done", start: -90, end: -30), item("solo", start: 5, end: 30, others: 0),
                                                item("Sprint review", start: 20, end: 65), item("later", start: 120, end: 150)], now: now)
        XCTAssertEqual(next?.title, "Sprint review")
        XCTAssertEqual(next?.people, 3)
        let onNow = CalendarReminders.upcoming([item("Standup", start: -5, end: 10)], now: now)
        XCTAssertEqual(NextMeetingCard.when(onNow!, now: now), "On now")
    }

    func testFirstSentences() {
        XCTAssertEqual(NextMeetingCard.firstSentences("One. Two! Three?"), "One. Two!")
        XCTAssertEqual(NextMeetingCard.firstSentences("No stop here"), "No stop here")
    }

    func testSwitchOnlyWhenEveryMeetingCopied() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let a = root.appendingPathComponent("a"), b = root.appendingPathComponent("b")
        try fm.createDirectory(at: a, withIntermediateDirectories: true)
        try fm.createDirectory(at: b, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        try Data("x".utf8).write(to: a.appendingPathComponent("meeting-1.json"))
        try Data("x".utf8).write(to: a.appendingPathComponent("meeting-2.json"))
        try Data("x".utf8).write(to: b.appendingPathComponent("meeting-1.json"))
        XCTAssertFalse(MeetingStore.hasAllMeetings(of: a, in: b))
        try Data("x".utf8).write(to: b.appendingPathComponent(".meeting-2.json.icloud"))
        XCTAssertTrue(MeetingStore.hasAllMeetings(of: a, in: b))
    }
}

final class DeviceLinkTests: XCTestCase {
    func testOnlyTheRightCodeJoins() {
        XCTAssertTrue(DeviceLink.accepts(context: Data("0427".utf8), code: "0427"))
        XCTAssertFalse(DeviceLink.accepts(context: Data("0428".utf8), code: "0427"))
        XCTAssertFalse(DeviceLink.accepts(context: nil, code: "0427"))
        // After a meeting, an iPhone hands its steps to the larger device following it, and only when iCloud can carry the summary there (0.76).
        XCTAssertEqual(DeviceLink.takesOver(from: "iPhone", followers: ["iPad", "Mac"], synced: true), "Mac")
        XCTAssertEqual(DeviceLink.takesOver(from: "iPhone", followers: ["iPad"], synced: true), "iPad")
        XCTAssertNil(DeviceLink.takesOver(from: "iPhone", followers: ["Mac"], synced: false))
        XCTAssertNil(DeviceLink.takesOver(from: "iPhone", followers: [], synced: true))
        XCTAssertNil(DeviceLink.takesOver(from: "Mac", followers: ["iPad"], synced: true))
        XCTAssertFalse(DeviceLink.accepts(context: Data("".utf8), code: ""))
        XCTAssertEqual(DeviceLink.newCode().count, 4)
    }

    func testMessagesRoundTrip() {
        let st = LinkState(title: "Sprint review", label: "Just now", brief: BriefJSON.fallback("A plan"),
                           hearing: "live by Monday", working: false, listening: true, notes: ["10:14 · Who owns rollback?"])
        for m in [LinkMessage.state(st), .briefMe, .note("hello")] {
            XCTAssertEqual(LinkMessage.decode(LinkMessage.encode(m)!), m)
        }
    }

    func testNoteStamp() {
        var c = DateComponents(); c.year = 2026; c.month = 12; c.day = 22; c.hour = 10; c.minute = 14
        let d = Calendar.current.date(from: c)!
        XCTAssertEqual(NotesPanel.stamped("Who owns rollback?", at: d), "10:14 · Who owns rollback?")
    }
}

final class ModelChoiceTests: XCTestCase {
    func testOpusForSummariesAndAsk() {
        let savedOpus = AppSettings.opusForSummaries, savedModel = AppSettings.model
        defer { AppSettings.opusForSummaries = savedOpus; AppSettings.model = savedModel }
        AppSettings.model = .standard
        AppSettings.opusForSummaries = true
        XCTAssertEqual(ClaudeClient.model(deep: true), .deep)
        XCTAssertEqual(ClaudeClient.model(deep: false), .standard)
        AppSettings.opusForSummaries = false
        XCTAssertEqual(ClaudeClient.model(deep: true), .standard)
        XCTAssertEqual(BriefModel.deep.rawValue, "claude-opus-5-5")
    }
}

final class MeetingRecordTests: XCTestCase {
    func testParsesTheFullRecord() {
        let r = BriefParser.parseSummary("""
        TITLE: Database move
        SUMMARY:
        - Moving the database Friday
        DECISIONS:
        - Cutover is Friday night
        ACTIONS:
        - Ravi S. | write the rollback plan | Friday
        - you | put it on the CAB agenda | none
        - check the logs
        OPEN QUESTIONS:
        - Who owns rollback?
        RISKS:
        - none
        PROJECTS:
        - ORION
        """)
        XCTAssertEqual(r.title, "Database move")
        XCTAssertEqual(r.record.decisions, ["Cutover is Friday night"])
        XCTAssertEqual(r.record.openQuestions, ["Who owns rollback?"])
        XCTAssertEqual(r.record.risks, [])
        XCTAssertEqual(r.record.projects, ["ORION"])
        XCTAssertEqual(r.actionItems.count, 3)
        XCTAssertEqual(r.actionItems[0].owner, "Ravi S.")
        XCTAssertEqual(r.actionItems[0].due, "Friday")
        XCTAssertEqual(r.actionItems[1].owner, "you")
        XCTAssertNil(r.actionItems[1].due)
        XCTAssertNil(r.actionItems[2].owner)
        XCTAssertEqual(r.actions[2], "check the logs")
    }

    func testOldMeetingFilesStillLoad() throws {
        var m = Meeting.new()
        m.actions = [ActionItem(id: UUID(), text: "Do it", done: false)]
        let data = try MeetingStore.encoder.encode(m)
        let back = try MeetingStore.decoder.decode(Meeting.self, from: data)
        XCTAssertNil(back.record)
        XCTAssertNil(back.actions?.first?.owner)
        let old = #"{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","text":"x","done":false}"#
        XCTAssertNil(try JSONDecoder().decode(ActionItem.self, from: Data(old.utf8)).owner)
    }

    func testDriveDocNameAndContent() {
        var m = Meeting.new(startedAt: Date(timeIntervalSince1970: 1_800_000_000))
        m.title = "Sprint review"
        m.summary = "- Moving <db>"
        m.record = MeetingRecord(decisions: ["Friday cutover"], openQuestions: [], risks: [], projects: ["ORION"])
        m.attendees = ["Ravi Hartwell"]
        XCTAssertTrue(MeetingDoc.name(m).hasSuffix("Sprint review · ORION"))
        let html = MeetingDoc.html(m, glossary: [], transcripts: false)
        XCTAssertTrue(html.contains("&lt;db&gt;"))
        XCTAssertTrue(html.contains("Friday cutover"))
        XCTAssertTrue(html.contains("Ravi Hartwell"))
        XCTAssertFalse(html.contains("<h2>Transcript</h2>"))
    }

    func testPKCEAndForm() {
        // SHA-256, base64url without padding (expected value computed independently with Python hashlib).
        XCTAssertEqual(GoogleDrive.challenge(for: "dBjftJeZ4CVP-mJ92K9PB7I1W4VDzB9jkxmEX5Csyjo"),
                       "e6ax2QBvgL07kM13Jrp5HNozvlx7afgss6GfxZiR1OY")
        XCTAssertEqual(GoogleDrive.randomVerifier().count, 43)
        XCTAssertEqual(GoogleDrive.form(["b": "a b", "a": "x/y"]), "a=x%2Fy&b=a%20b")
    }
}

import ImageIO
import UniformTypeIdentifiers

final class TopicsAndPhotosTests: XCTestCase {
    private func brief(_ topic: String, _ qs: [String], answered: [String] = []) -> BriefData {
        var d = BriefData(what: "w", stands: "", value: [], terms: [], askedOfYou: nil, headline: "h \(topic)",
                          facts: [], why: "", worthAsking: nil)
        d.topics = [topic]; d.questions = qs; d.answered = answered.isEmpty ? nil : answered
        return d
    }

    private func meeting(_ briefs: [BriefData]) -> Meeting {
        var m = Meeting.new(startedAt: Date(timeIntervalSince1970: 1_000))
        for (i, b) in briefs.enumerated() {
            var lap = Lap(id: UUID(), number: i + 1, startedAt: Date(timeIntervalSince1970: Double(1_000 + i * 60)),
                          endedAt: Date(timeIntervalSince1970: Double(1_060 + i * 60)), transcript: "t")
            lap.briefData = b
            m.laps.append(lap)
        }
        return m
    }

    func testQuestionsGroupByTopicNewestFirstAndDropDuplicates() {
        let m = meeting([brief("Release calendar", ["Who needs the link?"]),
                         brief("VPN access", ["Should it go to IT?"]),
                         brief("Release calendar", ["Who needs the link", "Does the freeze move the date?"])])
        let g = MeetingTopics.questions(m)
        XCTAssertEqual(g.map(\.topic), ["Release calendar", "VPN access"])
        XCTAssertEqual(g[0].questions.map(\.text), ["Who needs the link?", "Does the freeze move the date?"])
        XCTAssertNotNil(g[0].cameBackAt)
        XCTAssertNil(g[1].cameBackAt)
        XCTAssertEqual(MeetingTopics.topicsSoFar(m), ["Release calendar", "VPN access"])
    }

    func testAskedAndAnsweredLeaveTheOpenList() {
        var m = meeting([brief("A", ["Q one?", "Q two?"]), brief("B", ["Q three?"], answered: ["Q two?"])])
        m.askedQuestions = ["q one"]
        XCTAssertEqual(MeetingTopics.openQuestions(m), ["Q three?"])
        let a = MeetingTopics.questions(m).first { $0.topic == "A" }!
        XCTAssertTrue(a.questions.first { $0.text == "Q one?" }!.asked)
        XCTAssertNotNil(a.questions.last!.answeredAt)   // answered sinks to the end
    }

    func testBriefJSONReadsTopicsQuestionsAndPhotos() {
        let d = BriefJSON.parse("""
        {"what":"x","stands":"y","value":[],"terms":[],"asked_of_you":null,"headline":"h","facts":[],"why":"",
         "worth_asking":null,"topics":["Sprint board","CAB"],"back_to":"Sprint board",
         "questions":["Who unblocks ORN-112?"],"answered":["When is cutover?"],
         "photos":[{"number":2,"name":"Sprint board","about":"Three stories blocked","topic":"Sprint board"}]}
        """)!
        XCTAssertEqual(d.topics, ["Sprint board", "CAB"])
        XCTAssertEqual(d.backTo, "Sprint board")
        XCTAssertEqual(d.questions, ["Who unblocks ORN-112?"])
        XCTAssertEqual(d.answered, ["When is cutover?"])
        XCTAssertEqual(d.photos?.first?.number, 2)
    }

    func testOlderBriefsAndLapsStillLoad() throws {
        let old = #"{"what":"x","stands":"","value":[],"terms":[],"headline":"h","facts":[],"why":""}"#
        let d = try JSONDecoder().decode(BriefData.self, from: Data(old.utf8))
        XCTAssertNil(d.topics)
        XCTAssertNil(d.photos)
        let m = Meeting.new()
        let back = try MeetingStore.decoder.decode(Meeting.self, from: try MeetingStore.encoder.encode(m))
        XCTAssertNil(back.askedQuestions)
    }

    func testThreadHasBriefsAndPhotosInOrder() {
        var m = meeting([brief("Board", []), brief("Other", []), brief("Board", [])])
        m.laps[1].photos = [MeetingPhoto(id: UUID(), number: 1, takenAt: Date(timeIntervalSince1970: 1_100),
                                         name: "Board", about: "Blocked column", topic: "board")]
        let t = MeetingTopics.thread(m, topic: "Board")
        XCTAssertEqual(t.map(\.kind), [.brief, .photo, .brief])
    }

    func testPhotoGoesToClaudeAsImageBlock() throws {
        let client = ClaudeClient(apiKey: "k", model: "m")
        var r = BriefRequest(instructions: "i", background: "b", meetingSoFar: "m", ask: "a", maxTokens: 10)
        r.images = [BriefImage(label: "Photo 1, taken 10:14 AM", jpeg: Data([1, 2, 3]))]
        let req = try client.makeRequest(r)
        let body = try JSONSerialization.jsonObject(with: req.httpBody!) as! [String: Any]
        let content = ((body["messages"] as! [[String: Any]])[0]["content"]) as! [[String: Any]]
        XCTAssertEqual(content.map { $0["type"] as! String }, ["text", "text", "image", "text"])
        XCTAssertEqual((content[2]["source"] as! [String: Any])["data"] as? String, Data([1, 2, 3]).base64EncodedString())
    }

    func testPhotosAreScaledDown() throws {
        let ctx = CGContext(data: nil, width: 3000, height: 2000, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        ctx.setFillColor(CGColor(red: 0.3, green: 0, blue: 0.2, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: 3000, height: 2000))
        let png = NSMutableData()
        let dest = CGImageDestinationCreateWithData(png, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, ctx.makeImage()!, nil)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
        let jpeg = try XCTUnwrap(PhotoStore.scaledJPEG(png as Data))
        let props = CGImageSourceCopyPropertiesAtIndex(CGImageSourceCreateWithData(jpeg as CFData, nil)!, 0, nil) as! [CFString: Any]
        XCTAssertEqual(props[kCGImagePropertyPixelWidth] as? Int, 1568)
        XCTAssertNil(PhotoStore.scaledJPEG(Data("not an image".utf8)))
    }

    func testSummaryQueueAddsAndRemoves() {
        let id = UUID()
        SummaryQueue.add(id); SummaryQueue.add(id)
        XCTAssertEqual(SummaryQueue.ids.filter { $0 == id }.count, 1)
        SummaryQueue.remove(id)
        XCTAssertFalse(SummaryQueue.ids.contains(id))
    }

    func testLapBriefCarriesTopicsAndOpenQuestions() {
        var m = meeting([brief("Board", ["Who unblocks it?"])])
        m.laps.append(Lap(id: UUID(), number: 2, startedAt: Date(), endedAt: Date(), transcript: "next"))
        let r = BriefPrompt.lapBrief(meeting: m, lapNumber: 2, past: [], glossary: [])!
        XCTAssertTrue(r.ask.contains("TOPICS SO FAR: Board"))
        XCTAssertTrue(r.ask.contains("- Who unblocks it?"))
        XCTAssertTrue(r.images.isEmpty)
    }
}

final class CacheTests: XCTestCase {
    func testBriefsCacheForAnHourAndSummariesDont() throws {
        var m = Meeting.new()
        m.laps = [Lap(id: UUID(), number: 1, startedAt: Date(), endedAt: Date(), transcript: "t")]
        XCTAssertTrue(BriefPrompt.lapBrief(meeting: m, lapNumber: 1, past: [], glossary: [])!.cacheForAnHour)
        XCTAssertFalse(BriefPrompt.summary(meeting: m, glossary: [])!.cacheForAnHour)
        var r = BriefRequest(instructions: "i", background: "b", meetingSoFar: "m", ask: "a", maxTokens: 10)
        r.cacheForAnHour = true
        let body = try JSONSerialization.jsonObject(with: ClaudeClient(apiKey: "k", model: "m").makeRequest(r).httpBody!) as! [String: Any]
        let sys = body["system"] as! [[String: Any]]
        XCTAssertEqual((sys[1]["cache_control"] as! [String: Any])["ttl"] as? String, "1h")
    }
}

final class LiveAskTests: XCTestCase {
    private func meeting(title: String, topic: String, summary: String = "s") -> Meeting {
        var m = Meeting.new()
        m.title = title
        m.summary = summary
        m.endedAt = Date()
        var lap = Lap(id: UUID(), number: 1, startedAt: Date(), endedAt: Date(), transcript: "t")
        var d = BriefData(what: "w", stands: "", value: [], terms: [], askedOfYou: nil, headline: "h on \(topic)",
                          facts: [], why: "", worthAsking: nil)
        d.topics = [topic]
        lap.briefData = d
        m.laps = [lap]
        return m
    }

    func testRelatedPastMatchesTopicsBeforeTextAndSkipsOthers() {
        let now = meeting(title: "Today", topic: "Database cutover")
        let tagged = meeting(title: "Sprint review", topic: "Database cutover")
        let mentioned = meeting(title: "CAB", topic: "Budget", summary: "The database cutover moved to Friday.")
        let other = meeting(title: "Standup", topic: "Release calendar")
        let r = MeetingTopics.relatedPast(now, in: [other, mentioned, tagged])
        XCTAssertEqual(r.map(\.title), ["Sprint review", "CAB"])
    }

    func testLiveAskCarriesQuestionJustNowAndPastMeetings() {
        let now = meeting(title: "Today", topic: "Database cutover")
        let past = meeting(title: "Sprint review", topic: "Database cutover", summary: "Cutover planned for Friday.")
        let r = BriefPrompt.liveAsk(meeting: now, justNow: "we need CAB by Thursday", question: "Is cutover still Friday?",
                                    related: [past], past: [], glossary: [])!
        XCTAssertTrue(r.ask.contains("THE READER'S QUESTION: Is cutover still Friday?"))
        XCTAssertTrue(r.ask.contains("JUST NOW (heard since the last brief):\nwe need CAB by Thursday"))
        XCTAssertTrue(r.ask.contains("PAST MEETINGS ON THESE TOPICS:"))
        XCTAssertTrue(r.ask.contains("Cutover planned for Friday."))
        XCTAssertTrue(r.cacheForAnHour)
        XCTAssertNil(BriefPrompt.liveAsk(meeting: now, justNow: "", question: "  ", related: [], past: [], glossary: []))
    }

    func testAnsweredAsksGoIntoTheSummary() {
        var m = meeting(title: "Today", topic: "X")
        var a = LiveAsk(id: UUID(), askedAt: Date(), question: "Who owns it?", answer: nil, error: nil)
        a.answer = BriefData(what: "Ravi does.", stands: "", value: [], terms: [], askedOfYou: nil, headline: "",
                             facts: [], why: "", worthAsking: nil)
        m.liveAsks = [a]
        XCTAssertTrue(BriefPrompt.summary(meeting: m, glossary: [])!.ask.contains("- Who owns it? Answer: Ravi does."))
    }
}

final class LibraryAndCueTests: XCTestCase {
    private func meeting(_ title: String, projects: [String], daysAgo: Double, open: [String] = [], decided: [String] = []) -> Meeting {
        var m = Meeting.new(startedAt: Date().addingTimeInterval(-daysAgo * 86_400))
        m.title = title
        m.summary = "- \(title) summary"
        m.endedAt = m.startedAt
        m.record = MeetingRecord(decisions: decided, openQuestions: open, risks: [], projects: projects)
        return m
    }

    func testProjectShelvesPutSharedMeetingsOnEachShelfAndShared() {
        let ms = [meeting("Sprint planning", projects: ["ORION", "BEACON"], daysAgo: 0),
                  meeting("CAB weekly", projects: ["ORION"], daysAgo: 2, open: ["Who owns rollback?"]),
                  meeting("BEACON standup", projects: ["BEACON"], daysAgo: 1),
                  meeting("Lunch", projects: ["none"], daysAgo: 3)]
        let s = MeetingLibrary.shelves(ms, kind: .projects)
        // Shelves sort by name (the made-up names sort the other way from the originals).
        XCTAssertEqual(s.map(\.name), ["BEACON", "ORION", MeetingLibrary.shared])
        XCTAssertEqual(s[1].meetingIDs.count, 2)
        XCTAssertTrue(s[1].includesShared)
        XCTAssertEqual(s[1].openCount, 1)
        XCTAssertEqual(s[1].lastLine, "Sprint planning summary")
        XCTAssertEqual(s[2].meetingIDs.count, 1)
    }

    func testSeriesNeedTwoAndDecisionsCloseQuestions() {
        let ms = [meeting("CAB weekly", projects: [], daysAgo: 0, decided: ["Who owns rollback?"]),
                  meeting("CAB weekly", projects: [], daysAgo: 7, open: ["Who owns rollback?", "New date?"]),
                  meeting("One-off", projects: [], daysAgo: 1)]
        XCTAssertEqual(MeetingLibrary.shelves(ms, kind: .series).map(\.name), ["CAB weekly"])
        XCTAssertEqual(MeetingLibrary.stillOpen(ms).map(\.text), ["New date?"])
    }

    func testCueFindsNameOrRoleAsAWholeWord() {
        let words = SpeakUpCue.words(userName: "Pat Morgan", extra: "PM, program manager")
        XCTAssertEqual(words, ["Pat", "PM", "program manager"])
        XCTAssertEqual(SpeakUpCue.match(in: "We moved on. Pat, can you check with CAB on Thursday? Next item.", words: words),
                       "Pat, can you check with CAB on Thursday?")
        XCTAssertNotNil(SpeakUpCue.match(in: "maybe the program manager knows", words: words))
        XCTAssertNil(SpeakUpCue.match(in: "the patent rpm gauge", words: words))
    }
}

final class BriefNowTests: XCTestCase {
    func testBookmarksFollowPausesAndTurnsWithinLimits() {
        let t0 = Date()
        XCTAssertFalse(Bookmarks.shouldMark(piece: "moving on", now: t0.addingTimeInterval(30), lastPieceAt: t0, lastMarkAt: t0))
        XCTAssertTrue(Bookmarks.shouldMark(piece: "okay, moving on to the budget", now: t0.addingTimeInterval(70), lastPieceAt: t0.addingTimeInterval(69), lastMarkAt: t0))
        XCTAssertTrue(Bookmarks.shouldMark(piece: "and then", now: t0.addingTimeInterval(70), lastPieceAt: t0.addingTimeInterval(65), lastMarkAt: t0))
        XCTAssertFalse(Bookmarks.shouldMark(piece: "and then", now: t0.addingTimeInterval(70), lastPieceAt: t0.addingTimeInterval(69), lastMarkAt: t0))
        XCTAssertTrue(Bookmarks.shouldMark(piece: "and then", now: t0.addingTimeInterval(181), lastPieceAt: t0.addingTimeInterval(180), lastMarkAt: t0))
        XCTAssertEqual(Bookmarks.words("one two three four five six seven eight nine"), "one two three four five six seven eight…")
    }

    func testNowStartUsesARecentBookmarkOrTheLastFewMinutes() {
        let start = Date(), end = start.addingTimeInterval(20 * 60)
        XCTAssertNil(Bookmarks.nowStart(pieceCount: 40, start: start, end: start.addingTimeInterval(300), marks: []))
        let mark = Bookmark(at: end.addingTimeInterval(-200), lap: 1, piece: 30, words: "x")
        XCTAssertEqual(Bookmarks.nowStart(pieceCount: 40, start: start, end: end, marks: [mark]), 30)
        XCTAssertEqual(Bookmarks.nowStart(pieceCount: 40, start: start, end: end, marks: []), 32)   // last 4 of 20 minutes
    }

    func testLongStretchSplitsIntoEarlierAndNow() {
        var m = Meeting.new()
        var lap = Lap(id: UUID(), number: 1, startedAt: Date(), endedAt: Date(), transcript: "")
        lap.pieces = ["sign-in glitch talk", "copy test failed", "sprint scope now"]
        lap.transcript = lap.pieces!.joined(separator: " ")
        m.laps = [lap]
        let r = BriefPrompt.lapBrief(meeting: m, lapNumber: 1, past: [], glossary: [], recentFrom: 2)!
        XCTAssertTrue(r.ask.contains("EARLIER, SINCE THE LAST BRIEF"))
        XCTAssertTrue(r.ask.contains("sign-in glitch talk copy test failed"))
        XCTAssertTrue(r.ask.contains("NOW, THE PART TO EXPLAIN:\n[Lap 1] sprint scope now"))
        let whole = BriefPrompt.lapBrief(meeting: m, lapNumber: 1, past: [], glossary: [])!
        XCTAssertFalse(whole.ask.contains("EARLIER"))
        let stretch = BriefPrompt.rebrief(meeting: m, range: 1...1, startPiece: 1, past: [], glossary: [])!
        XCTAssertTrue(stretch.meetingSoFar.contains("before this part] sign-in glitch talk"))
        XCTAssertTrue(stretch.ask.contains("[Lap 1] copy test failed sprint scope now"))
        XCTAssertEqual(BriefJSON.parse(#"{"what":"x","headline":"h","away":"VPN trouble, then the copy test failed."}"#)?.away,
                       "VPN trouble, then the copy test failed.")
    }
}

/// Project status pages (0.8): applying, confirming, undoing, the report, and older files.
final class ProjectStatusTests: XCTestCase {
    let m1 = UUID(), m2 = UUID()
    let d1 = Date(timeIntervalSince1970: 1_800_000_000)
    var d2: Date { d1.addingTimeInterval(3 * 24 * 3600) }

    func first() -> ProjectStatus {
        let u = StatusBook.Update(level: .onTrack, note: "Cutover set for Jan 2.", changes: [
            .init(action: .add, ref: nil, kind: .milestone, text: "Database cutover Jan 2", heard: "cutover on the 2nd"),
            .init(action: .add, ref: nil, kind: .risk, text: "One DBA for cutover week", heard: nil)], gaps: ["Who signs off?"])
        return StatusBook.apply(u, to: ProjectStatus(name: "ORION", updatedAt: d1), meetingID: m1, meetingTitle: "Standup", date: d1)
    }

    func testFirstMeetingAddsLinesAsHeardOnce() {
        let s = first()
        XCTAssertEqual(s.items.count, 2)
        XCTAssertEqual(s.items[0].firmWords, "Heard once")
        XCTAssertEqual(s.proposals.count, 3) // two lines and Unknown → On track
        XCTAssertEqual(s.level, .onTrack)
        XCTAssertEqual(s.gaps, ["Who signs off?"])
    }

    func testSameMeetingTwiceChangesNothing() {
        let s = first()
        let again = StatusBook.apply(StatusBook.Update(level: .offTrack, note: nil, changes: [], gaps: []), to: s, meetingID: m1, meetingTitle: "Standup", date: d1)
        XCTAssertEqual(again, s)
    }

    func testUpdateCloseAgainAndStatusThenNotRightPutsBack() {
        let s0 = first()
        let refs = StatusBook.refs(s0)
        XCTAssertNotNil(refs["m1"]); XCTAssertNotNil(refs["r1"])
        let u = StatusBook.Update(level: .atRisk, note: "Cutover slipped a week.", changes: [
            .init(action: .update, ref: "m1", kind: nil, text: "Database cutover Jan 9", heard: "the 9th now"),
            .init(action: .again, ref: "r1", kind: nil, text: "", heard: nil)], gaps: [])
        let s = StatusBook.apply(u, to: s0, meetingID: m2, meetingTitle: "Standup", date: d2)
        let ms = s.items.first { $0.kind == .milestone }!
        XCTAssertEqual(ms.text, "Database cutover Jan 9")
        XCTAssertEqual(ms.previousText, "Database cutover Jan 2")
        XCTAssertEqual(s.items.first { $0.kind == .risk }!.firmWords, "Heard twice")
        XCTAssertEqual(s.level, .atRisk)
        XCTAssertEqual(s.previousLevel, .onTrack)

        let update = s.proposals.first { $0.action == .update }!
        let back = StatusBook.reject(update.id, in: s)
        XCTAssertEqual(back.items.first { $0.kind == .milestone }!.text, "Database cutover Jan 2")
        let status = s.proposals.first { $0.action == .status && $0.meetingID == m2 }!
        XCTAssertEqual(StatusBook.reject(status.id, in: s).level, .onTrack)
    }

    func testLooksRightMakesItFirmAndNotRightRemovesANewLine() {
        let s = first()
        let add = s.proposals.first { $0.action == .add && $0.kind == .milestone }!
        let ok = StatusBook.confirm(add.id, in: s)
        XCTAssertTrue(ok.items.first { $0.kind == .milestone }!.isFirm)
        XCTAssertEqual(ok.items.first { $0.kind == .milestone }!.firmWords, "Confirmed")
        let no = StatusBook.reject(add.id, in: s)
        XCTAssertNil(no.items.first { $0.kind == .milestone })
    }

    func testAddingTheSameWordsCountsAsHeardAgain() {
        let u = StatusBook.Update(level: nil, note: nil, changes: [.init(action: .add, ref: nil, kind: .milestone, text: "database cutover jan 2", heard: nil)], gaps: [])
        let s = StatusBook.apply(u, to: first(), meetingID: m2, meetingTitle: "Sync", date: d2)
        XCTAssertEqual(s.items.filter { $0.kind == .milestone }.count, 1)
        XCTAssertEqual(s.items.first { $0.kind == .milestone }!.heardCount, 2)
    }

    func testReports() {
        let s = first()
        XCTAssertEqual(StatusReport.text(s, format: .oneLine, now: d1), "ORION: On track. Cutover set for Jan 2.")
        let weekly = StatusReport.sections(s, format: .weekly, now: d1).map(\.title)
        XCTAssertEqual(weekly, ["STATUS", "NEXT", "RISKS AND ASKS"])
    }

    // 0.9.8: deciding isn't doing, and a project in trouble says why.
    func testWeeklyReportKeepsDecisionsApartFromWorkDone() {
        var s = ProjectStatus(name: "ORION", updatedAt: d1)
        let u = StatusBook.Update(level: .onTrack, note: nil, changes: [
            .init(action: .add, ref: nil, kind: .decision, text: "Pat sets up the call after new year", heard: nil),
            .init(action: .add, ref: nil, kind: .milestone, text: "Test copy finished", heard: nil)], gaps: [])
        s = StatusBook.apply(u, to: s, meetingID: m1, meetingTitle: "Sync", date: d1)
        s.items[s.items.firstIndex { $0.kind == .milestone }!].closed = true
        let secs = StatusReport.sections(s, format: .weekly, now: d1)
        XCTAssertEqual(secs.first { $0.title == "DONE THIS WEEK" }?.lines, ["Test copy finished"])
        XCTAssertEqual(secs.first { $0.title == "DECIDED THIS WEEK" }?.lines, ["Pat sets up the call after new year"])
        XCTAssertTrue(StatusReport.text(s, format: .weekly, now: d1).contains("\nDecided this week\n"))
    }

    func testAtRiskSaysWhy() {
        var s = ProjectStatus(name: "ORION", level: .atRisk, note: "The plan is agreed. More follows.", updatedAt: d1)
        XCTAssertNil(StatusReport.why(s), "nothing to say why: no made-up reason")
        var unscored = first()
        unscored.level = .atRisk
        XCTAssertEqual(StatusReport.reason(unscored), "1 open risk nobody is handling yet", "without scores, none is called the top risk")
        XCTAssertNil(StatusReport.topRisk(unscored))
        let u = StatusBook.Update(level: .atRisk, note: nil, changes: [
            .init(action: .add, ref: nil, kind: .risk, text: "Small thing", heard: nil, likelihood: 1, impact: 1),
            .init(action: .add, ref: nil, kind: .risk, text: "Approval could take a month.", heard: nil, likelihood: 3, impact: 3)], gaps: [])
        s = StatusBook.apply(u, to: s, meetingID: m1, meetingTitle: "Sync", date: d1)
        s.note = "The plan is agreed. More follows."
        XCTAssertEqual(StatusReport.why(s), "Top risk: Approval could take a month. The plan is agreed")
        XCTAssertEqual(StatusReport.why(s, signals: ["2 milestones overdue"]), "2 milestones overdue. The plan is agreed")
        s.levelSetByUser = true
        s.levelReason = "We lost the only DBA."
        XCTAssertEqual(StatusReport.why(s, signals: ["2 milestones overdue"]), "We lost the only DBA. The plan is agreed")
        s.level = .onTrack
        XCTAssertNil(StatusReport.why(s, signals: ["2 milestones overdue"]))

        // A reason the user types is stored as the note too: it's said once, and both reports name the same top risk.
        s.level = .atRisk
        s.note = "We lost the only DBA."
        XCTAssertEqual(StatusReport.why(s), "We lost the only DBA")
        XCTAssertEqual(StatusReport.sections(s, format: .weekly, now: d1).first?.lines, ["At risk. We lost the only DBA."])
        let leaders = StatusReport.sections(s, format: .leadership, now: d1)
        XCTAssertEqual(leaders.first?.lines, ["At risk. We lost the only DBA."])
        XCTAssertEqual(leaders.first { $0.title == "TOP RISK" }?.lines, ["Approval could take a month."])
    }

    func testRiskWordsAndBarLength() {
        XCTAssertEqual(RiskBoard.mostOpen([]), 0)
        XCTAssertEqual(RiskBoard.mostOpen([first()]), first().open(.risk).count)
    }

    func testReportsNameLines() {
        let s = first()
        XCTAssertTrue(StatusReport.text(s, format: .weekly, now: d1).contains("- Database cutover Jan 2"))
    }

    func testParseStatusDropsBadChanges() {
        let reply = #"{"status":"at_risk","status_note":"Slipped.","changes":[{"action":"add","kind":"risk","text":"Copy test failed"},{"action":"add","text":"no kind"},{"action":"update","text":"no id"},{"action":"close","id":"r1"}],"gaps":["Who owns it?",""]}"#
        let u = BriefParser.parseStatus(reply)!
        XCTAssertEqual(u.level, .atRisk)
        XCTAssertEqual(u.changes.count, 2)
        XCTAssertEqual(u.gaps, ["Who owns it?"])
    }

    func testRelatedFindsProjectByTitleOrSeries() {
        var s = first(); s.aliases = ["Orion cutover"]
        var past = Meeting.new(startedAt: d1); past.title = "Daily sync"; past.record = MeetingRecord(projects: ["ORION"])
        var now = Meeting.new(startedAt: d2); now.title = "Daily sync"
        XCTAssertEqual(StatusBook.related(now, projects: [s], past: [past]).map(\.name), ["ORION"])
        var titled = Meeting.new(startedAt: d2); titled.title = "ORION cutover review"
        XCTAssertEqual(StatusBook.related(titled, projects: [s], past: []).count, 1)
        var other = Meeting.new(startedAt: d2); other.title = "Atlassian licences"
        XCTAssertTrue(StatusBook.related(other, projects: [s], past: []).isEmpty)
    }

    @MainActor
    func testProjectsFileSavesLoadsAndMerges() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = MeetingStore(directory: dir)
        store.saveProject(first())
        store.saveProject(ProjectStatus(name: "Orion cutover", updatedAt: d1))
        XCTAssertEqual(MeetingStore(directory: dir).projects.count, 2)
        store.mergeProject("Orion cutover", into: "ORION")
        XCTAssertEqual(store.projects.count, 1)
        XCTAssertNotNil(store.project(named: "orion cutover"))
        // A store with no projects.json still loads (older folders).
        XCTAssertTrue(MeetingStore(directory: dir.appendingPathComponent("empty")).projects.isEmpty)
    }

    // MARK: Data review (0.8.1)

    func testOlderOrOddPagesStillLoad() throws {
        let json = #"[{"name":"ORION","level":"sideways","items":[{"id":"\#(UUID())","kind":"milestone","text":"Cutover","heardCount":1,"confirmed":false,"closed":false,"sources":[],"updatedAt":"2026-12-22T10:00:00Z"},{"id":"\#(UUID())","kind":"budget","text":"New kind","heardCount":1,"confirmed":false,"closed":false,"sources":[],"updatedAt":"2026-12-22T10:00:00Z"}]},{"bad":true}]"#
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("projects.json")
        try json.data(using: .utf8)!.write(to: url)
        guard case .pages(let pages) = MeetingStore.readProjects(at: url, keepCopyIfDamaged: true) else { return XCTFail() }
        XCTAssertEqual(pages.map(\.name), ["ORION"])
        XCTAssertEqual(pages[0].level, .unknown)
        XCTAssertEqual(pages[0].items.map(\.text), ["Cutover"])
        XCTAssertEqual(pages[0].gaps, [])
        let copies = try FileManager.default.contentsOfDirectory(atPath: dir.path).filter { $0.hasPrefix("projects-damaged-") }
        XCTAssertEqual(copies.count, 1, "a page it couldn't read is kept in a copy")
    }

    @MainActor
    func testAnUnreadableFileIsNeverWrittenOver() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: dir.appendingPathComponent("projects.json"))
        let store = MeetingStore(directory: dir)
        store.saveProject(first())
        let copies = try FileManager.default.contentsOfDirectory(atPath: dir.path).filter { $0.hasPrefix("projects-damaged-") }
        XCTAssertEqual(copies.count, 1)
        XCTAssertEqual(try String(contentsOf: dir.appendingPathComponent(copies[0]), encoding: .utf8), "not json")
    }

    func testForgetRemovesQuotesButKeepsLines() {
        let s = StatusBook.forget(m1, in: first())
        XCTAssertEqual(s.items.count, 2)
        XCTAssertTrue(s.items.allSatisfy { $0.sources.allSatisfy { $0.heard == nil && $0.meetingTitle == "A deleted meeting" } })
        XCTAssertTrue(s.proposals.isEmpty)
    }

    @MainActor
    func testDeletingAMeetingForGoodForgetsItInStatus() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = MeetingStore(directory: dir)
        var m = Meeting.new(startedAt: d1); m.id = m1
        store.save(m)
        store.saveProject(first())
        store.delete(m1)
        XCTAssertNil(MeetingStore(directory: dir).project(named: "ORION")?.items.first?.sources.first?.heard)
    }

    func testNewerPageWinsAndDiskOnlyPagesStay() {
        var mine = first(); mine.updatedAt = d1
        var disk = first(); disk.note = "From the iPad"; disk.updatedAt = d2
        let other = ProjectStatus(name: "BEACON", updatedAt: d1)
        let merged = MeetingStore.mergedPages(mine: [mine], onDisk: [disk, other])
        XCTAssertEqual(merged.map(\.name), ["ORION", "BEACON"])
        XCTAssertEqual(merged[0].note, "From the iPad")
    }

    @MainActor
    func testConfirmingMarksThePageChanged() throws {
        let store = MeetingStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        var s = first()
        let before = Date(timeIntervalSince1970: 1_700_000_000)
        s.updatedAt = before // a page last changed in the past (the sample dates are in 2027)
        store.saveProject(StatusBook.confirm(s.proposals[0].id, in: s))
        XCTAssertGreaterThan(store.project(named: "ORION")!.updatedAt, before)
    }
}


/// An answer with no text says why, and the summary tries another model (0.8.1).
final class NoTextReplyTests: XCTestCase {
    func testRefusalAndEmptyRepliesSayWhy() {
        let refusal = #"{"content":[],"stop_reason":"refusal"}"#.data(using: .utf8)!
        XCTAssertThrowsError(try ClaudeClient.decode(data: refusal, status: 200)) { e in
            XCTAssertEqual(e as? ClaudeError, .noText(reason: "refusal"))
            XCTAssertTrue((e as? ClaudeError)!.userMessage.contains("declined"))
        }
        let noContent = #"{"stop_reason":"end_turn"}"#.data(using: .utf8)!
        XCTAssertThrowsError(try ClaudeClient.decode(data: noContent, status: 200)) { e in
            XCTAssertEqual(e as? ClaudeError, .noText(reason: "end_turn"))
        }
        let ok = #"{"content":[{"type":"text","text":"TITLE: x"}],"stop_reason":"end_turn"}"#.data(using: .utf8)!
        XCTAssertEqual(try ClaudeClient.decode(data: ok, status: 200), "TITLE: x")
    }

    func testWhatIsWorthRetrying() {
        XCTAssertTrue(Summarizer.worthRetrying(.noText(reason: "refusal")))
        XCTAssertTrue(Summarizer.worthRetrying(.badResponse))
        XCTAssertFalse(Summarizer.worthRetrying(.http(status: 401, message: "")))
    }
}

/// A summary cut off by the length limit is never saved (0.8.1: one was saved mid-sentence).
final class CutOffReplyTests: XCTestCase {
    func testCutOffSummaryIsAnErrorButACutOffBriefIsNot() throws {
        let cut = #"{"content":[{"type":"text","text":"TITLE: Plan\nSUMMARY:\n- Priya's draft plan for"}],"stop_reason":"max_tokens"}"#.data(using: .utf8)!
        XCTAssertThrowsError(try ClaudeClient.decode(data: cut, status: 200, mustBeComplete: true)) { e in
            XCTAssertEqual(e as? ClaudeError, .noText(reason: "max_tokens"))
        }
        XCTAssertNoThrow(try ClaudeClient.decode(data: cut, status: 200))
        XCTAssertTrue(BriefPrompt.summary(meeting: { var m = Meeting.new(); m.laps = [Lap(id: UUID(), number: 1, startedAt: Date(), endedAt: Date(), transcript: "x")]; return m }(), glossary: [])!.mustBeComplete)
    }
}

final class SummaryRepairTests: XCTestCase {
    func testFindsCutOffSummariesOnly() {
        func meeting(_ summary: String?, _ record: MeetingRecord?) -> Meeting {
            var m = Meeting.new(); m.summary = summary; m.record = record; m.endedAt = Date()
            m.laps = [Lap(id: UUID(), number: 1, startedAt: Date(), endedAt: Date(), transcript: "x")]
            return m
        }
        let cut = meeting("- Priya's draft plan for", MeetingRecord())
        let old = meeting("A summary from before records", nil)
        let cutBeforeProjects = meeting("Six good lines", MeetingRecord(decisions: ["Jira for COMET"]))
        let good = meeting("Fine", MeetingRecord(projects: ["BEACON"]))
        let none = meeting(nil, nil)
        XCTAssertEqual(Set(SummaryRepair.candidates([cut, old, cutBeforeProjects, good, none], done: [])),
                       Set([cut.id, old.id, cutBeforeProjects.id]))
        XCTAssertEqual(SummaryRepair.candidates([cut], done: [cut.id.uuidString]), [], "offered once")
    }
}

/// Mistaken starts (0.8.1): a very short, untouched recording is put aside without a summary.
final class MistakenStartTests: XCTestCase {
    func lapped(_ seconds: TimeInterval, brief: Bool = false) -> Meeting {
        var m = Meeting.new(startedAt: Date(timeIntervalSince1970: 1_800_000_000))
        m.endedAt = m.startedAt.addingTimeInterval(seconds)
        var lap = Lap(id: UUID(), number: 1, startedAt: m.startedAt, endedAt: m.endedAt!, transcript: "hello")
        if brief { lap.brief = "A brief" }
        m.laps = [lap]
        return m
    }

    func testShortUntouchedRecordingIsTiny() {
        XCTAssertTrue(MeetingSession.isTiny(lapped(40)))
        XCTAssertFalse(MeetingSession.isTiny(lapped(40, brief: true)), "a brief means it was real")
        XCTAssertFalse(MeetingSession.isTiny(lapped(600)), "ten minutes is a meeting")
        var asked = lapped(40)
        asked.liveAsks = [LiveAsk(id: UUID(), askedAt: Date(), question: "Who?")]
        XCTAssertFalse(MeetingSession.isTiny(asked))
    }

    @MainActor
    func testPutAsideMeetingCanBeRestored() {
        let store = MeetingStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        let m = lapped(40)
        store.save(m)
        store.softDelete(m.id)
        XCTAssertTrue(store.meeting(m.id)!.isDeleted)
        store.restore(m.id)
        XCTAssertFalse(store.meeting(m.id)!.isDeleted)
    }
}

/// Fable's review of 0.8.1 (2026-12-22).
final class FableReviewTests: XCTestCase {
    func dir() throws -> URL {
        let d = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    @MainActor
    func testAFileStillInICloudIsNeverWrittenOver() throws {
        let d = try dir()
        try Data().write(to: d.appendingPathComponent(".projects.json.icloud"))
        XCTAssertEqual(MeetingStore.readProjects(at: d.appendingPathComponent("projects.json")), .notYetReadable)
        let store = MeetingStore(directory: d)
        store.saveProject(ProjectStatus(name: "ORION", updatedAt: Date()))
        XCTAssertFalse(FileManager.default.fileExists(atPath: d.appendingPathComponent("projects.json").path))
    }

    func testRepeatedLoadsMakeOneCopy() throws {
        let d = try dir()
        let url = d.appendingPathComponent("projects.json")
        try Data("not json".utf8).write(to: url)
        _ = MeetingStore.readProjects(at: url, keepCopyIfDamaged: true)
        _ = MeetingStore.readProjects(at: url, keepCopyIfDamaged: true)
        let copies = try FileManager.default.contentsOfDirectory(atPath: d.path).filter { $0.hasPrefix("projects-damaged-") }
        XCTAssertEqual(copies.count, 1)
    }

    func testASkippedLineLeavesACopy() throws {
        let d = try dir()
        let url = d.appendingPathComponent("projects.json")
        let json = #"[{"name":"ORION","items":[{"id":"\#(UUID())","kind":"budget","text":"x","heardCount":1,"confirmed":false,"closed":false,"sources":[],"updatedAt":"2026-12-22T10:00:00Z"}]}]"#
        try json.data(using: .utf8)!.write(to: url)
        _ = MeetingStore.readProjects(at: url, keepCopyIfDamaged: true)
        let copies = try FileManager.default.contentsOfDirectory(atPath: d.path).filter { $0.hasPrefix("projects-damaged-") }
        XCTAssertEqual(copies.count, 1)
    }

    func testAnOlderMeetingDoesNotRollBackTheStatus() {
        let new = Date(timeIntervalSince1970: 1_800_100_000), old = Date(timeIntervalSince1970: 1_800_000_000)
        var s = StatusBook.apply(.init(level: .atRisk, note: "Slipped.", changes: [], gaps: ["Who?"]),
                                 to: ProjectStatus(name: "ORION", updatedAt: new), meetingID: UUID(), meetingTitle: "Standup", date: new)
        s = StatusBook.apply(.init(level: .onTrack, note: "Fine.", changes: [.init(action: .add, ref: nil, kind: .risk, text: "Old risk", heard: nil)], gaps: []),
                             to: s, meetingID: UUID(), meetingTitle: "Kickoff", date: old)
        XCTAssertEqual(s.level, .atRisk)
        XCTAssertEqual(s.note, "Slipped.")
        XCTAssertEqual(s.gaps, ["Who?"])
        XCTAssertEqual(s.lastMeetingTitle, "Standup")
        XCTAssertTrue(s.items.contains { $0.text == "Old risk" }, "its lines still count")
    }

    func testNotesOrPhotosMeanItWasReal() {
        var m = Meeting.new(); m.endedAt = m.startedAt.addingTimeInterval(30)
        var lap = Lap(id: UUID(), number: 1, startedAt: m.startedAt, endedAt: m.endedAt!, transcript: "x")
        lap.notes = ["Ask about CAB"]
        m.laps = [lap]
        XCTAssertFalse(MeetingSession.isTiny(m))
    }

    func testAPageFrom08DoesNotRollBackEither() {
        let new = Date(timeIntervalSince1970: 1_800_100_000), old = Date(timeIntervalSince1970: 1_800_000_000)
        var s = StatusBook.apply(.init(level: .atRisk, note: "Slipped.", changes: [.init(action: .add, ref: nil, kind: .milestone, text: "Cutover Jan 9", heard: nil)], gaps: []),
                                 to: ProjectStatus(name: "ORION", updatedAt: new), meetingID: UUID(), meetingTitle: "Standup", date: new)
        s.lastMeetingDate = nil // as saved by 0.8
        s = StatusBook.apply(.init(level: .onTrack, note: "Fine.", changes: [], gaps: []),
                             to: s, meetingID: UUID(), meetingTitle: "Kickoff", date: old)
        XCTAssertEqual(s.level, .atRisk)
        XCTAssertEqual(s.note, "Slipped.")
    }

    func testAnOldFilesCopyIsNotRemovedAtOnce() throws {
        let d = try dir()
        let url = d.appendingPathComponent("projects.json")
        try Data("not json".utf8).write(to: url)
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -60 * 24 * 3600)], ofItemAtPath: url.path)
        _ = MeetingStore.readProjects(at: url, keepCopyIfDamaged: true)
        MeetingStore.removeOldDamagedCopies(in: d)
        let copies = try FileManager.default.contentsOfDirectory(atPath: d.path).filter { $0.hasPrefix("projects-damaged-") }
        XCTAssertEqual(copies.count, 1)
    }

    func testWhatChangedStaysShort() {
        let first = StatusBook.apply(.init(level: .atRisk, note: "x", changes: (1...6).map { .init(action: .add, ref: nil, kind: .risk, text: "Risk \($0)", heard: nil) }, gaps: []),
                                     to: ProjectStatus(name: "BEACON", updatedAt: Date()), meetingID: UUID(), meetingTitle: "A", date: Date())
        XCTAssertEqual(StatusBook.changedLine(first), "First meeting on this page: 7 lines added.")
        let second = StatusBook.apply(.init(level: .offTrack, note: "y", changes: (7...11).map { .init(action: .add, ref: nil, kind: .risk, text: "Risk \($0)", heard: nil) }, gaps: []),
                                      to: first, meetingID: UUID(), meetingTitle: "B", date: Date().addingTimeInterval(60))
        XCTAssertEqual(StatusBook.changedLine(second), "Status to Off track · 5 new")
    }

    func testSummaryNamesKnownProjects() {
        var m = Meeting.new()
        m.laps = [Lap(id: UUID(), number: 1, startedAt: Date(), endedAt: Date(), transcript: "x")]
        let r = BriefPrompt.summary(meeting: m, glossary: [], knownProjects: ["BEACON", "ORION"])!
        XCTAssertTrue(r.background.contains("PAST PROJECTS"))
        XCTAssertTrue(r.background.contains("BEACON, ORION"))
        XCTAssertTrue(BriefPrompt.summaryInstructions.contains("Never a tool"))
    }

    @MainActor
    func testPagesNoMeetingNamesAreRemoved() {
        let store = MeetingStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        var m = Meeting.new(); m.summary = "x"; m.record = MeetingRecord(projects: ["BEACON"])
        store.save(m)
        store.saveProject(ProjectStatus(name: "BEACON", updatedAt: Date()))
        store.saveProject(ProjectStatus(name: "Prometheus", updatedAt: Date()))
        XCTAssertEqual(store.removeOrphanPages(), 1)
        XCTAssertEqual(store.projects.map(\.name), ["BEACON"])
    }

    @MainActor
    func testMergeDeleteAndRebuildCanBeUndone() {
        let store = MeetingStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        store.saveProject(ProjectStatus(name: "BEACON", updatedAt: Date()))
        store.saveProject(ProjectStatus(name: "ORION mobile app", updatedAt: Date()))
        store.mergeProject("ORION mobile app", into: "BEACON")
        XCTAssertEqual(store.projects.count, 1)
        store.undoPages()
        XCTAssertEqual(Set(store.projects.map(\.name)), ["BEACON", "ORION mobile app"])
        store.deleteProject("BEACON")
        store.undoPages()
        XCTAssertEqual(store.projects.count, 2)
        let copy = store.resetProjects()
        XCTAssertTrue(store.projects.isEmpty)
        XCTAssertNotNil(copy)
        store.undoPages()
        XCTAssertEqual(store.projects.count, 2)
    }

    @MainActor
    func testMergingShrinksHomesProjectList() {
        let store = MeetingStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        var a = Meeting.new(); a.summary = "x"; a.record = MeetingRecord(projects: ["BEACON"])
        var b = Meeting.new(); b.summary = "y"; b.record = MeetingRecord(projects: ["Beacon mobile app"])
        store.save(a); store.save(b)
        store.saveProject(ProjectStatus(name: "BEACON", updatedAt: Date()))
        store.saveProject(ProjectStatus(name: "Beacon mobile app", updatedAt: Date()))
        XCTAssertEqual(MeetingLibrary.shelves(store.activeMeetings, kind: .projects).filter { !$0.includesShared }.count, 2)
        store.mergeProject("Beacon mobile app", into: "BEACON")
        XCTAssertEqual(MeetingLibrary.shelves(store.activeMeetings, kind: .projects).map(\.name), ["BEACON"])
        store.undoPages()
        MeetingStore.publishAliases([])
    }

    @MainActor
    func testRenamingASeries() {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = MeetingStore(directory: dir)
        let long = "BEACON Change Advisory Board Weekly Sync"
        var a = Meeting.new(); a.title = long
        var b = Meeting.new(); b.title = long + " · follow-up"
        var c = Meeting.new(); c.title = "CAB weekly"
        store.save(a); store.save(b); store.save(c)
        store.renameSeries(long, to: "CAB weekly")
        XCTAssertEqual(store.meeting(a.id)?.title, "CAB weekly")
        XCTAssertEqual(store.meeting(b.id)?.title, "CAB weekly · follow-up")
        XCTAssertEqual(store.seriesName(forCalendarTitle: long), "CAB weekly", "future meetings start with the short name")
        XCTAssertEqual(MeetingStore(directory: dir).seriesName(forCalendarTitle: long), "CAB weekly", "saved")
        XCTAssertEqual(MeetingLibrary.shelves(store.activeMeetings, kind: .series).filter { $0.name == "CAB weekly" }.first?.meetingIDs.count, 3)
    }

    func testProjectNamesNotDescriptions() {
        var m = Meeting.new()
        m.record = MeetingRecord(projects: ["COMET mobile app", "Jira rollout and sprint reporting (Web, COMET, Billing, Search, Mobile, Support)",
                                            "BEACON", "Q3 planning", "Onboarding automation (the intern's app)"])
        XCTAssertEqual(MeetingLibrary.projects(of: m), ["COMET mobile app", "Jira rollout and sprint reporting", "BEACON"])
        XCTAssertEqual(MeetingLibrary.cleanProjectName("ORION: the travel app"), "ORION")
        XCTAssertEqual(MeetingLibrary.cleanProjectName("an ongoing effort to move every team over to the new tracker"), "")
    }
}


/// 0.8.3: due dates, Actions and Maybe, learning that only sorts, and one Undo for the app.
final class ActionsAndUndoTests: XCTestCase {
    var cal: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "America/New_York")!; return c }
    // Tuesday Dec 22, 2026, 3 pm New York.
    var meetingDay: Date { cal.date(from: DateComponents(year: 2026, month: 12, day: 22, hour: 15))! }
    func day(_ m: Int, _ d: Int, _ y: Int = 2026) -> Date { cal.date(from: DateComponents(year: y, month: m, day: d))! }

    func testDueWordsBecomeDates() {
        XCTAssertEqual(ActionDue.date(from: "draft by Monday afternoon (Dec 28)", meetingDate: meetingDay, calendar: cal), day(12, 28))
        XCTAssertEqual(ActionDue.date(from: "before Jan 5", meetingDate: meetingDay, calendar: cal), day(1, 5, 2027))
        XCTAssertEqual(ActionDue.date(from: "Friday", meetingDate: meetingDay, calendar: cal), day(12, 25))
        XCTAssertEqual(ActionDue.date(from: "tomorrow", meetingDate: meetingDay, calendar: cal), day(12, 23))
        XCTAssertEqual(ActionDue.date(from: "end of the week", meetingDate: meetingDay, calendar: cal), day(12, 25))
        XCTAssertNil(ActionDue.date(from: "after the draft deck", meetingDate: meetingDay, calendar: cal))
        XCTAssertNil(ActionDue.date(from: "when he gets back", meetingDate: meetingDay, calendar: cal))
    }

    func testBucketsAndBadges() {
        let now = cal.date(from: DateComponents(year: 2026, month: 12, day: 23, hour: 9))!
        XCTAssertEqual(ActionDue.bucket(day(12, 22), now: now, calendar: cal), .overdue)
        XCTAssertEqual(ActionDue.bucket(day(12, 23), now: now, calendar: cal), .today)
        XCTAssertEqual(ActionDue.bucket(day(12, 24), now: now, calendar: cal), .tomorrow)
        XCTAssertEqual(ActionDue.bucket(day(12, 28), now: now, calendar: cal), .thisWeek)
        XCTAssertEqual(ActionDue.bucket(day(1, 5, 2027), now: now, calendar: cal), .later)
        XCTAssertEqual(ActionDue.bucket(nil, now: now, calendar: cal), .none)
        XCTAssertTrue(ActionDue.badge(day(12, 22), now: now, calendar: cal).hasPrefix("Overdue"))
        XCTAssertEqual(ActionDue.badge(day(12, 23), now: now, calendar: cal), "Today")
    }

    func testLearningOnlySortsAndCanBeUndone() {
        let examples = ["Look into a dashboard for sprint velocity someday"]
        let similar = ActionItem(id: UUID(), text: "Look into a sprint velocity dashboard", done: false)
        let different = ActionItem(id: UUID(), text: "Send Ravi the CAB ticket numbers", done: false)
        XCTAssertTrue(ActionLearning.showsAsMaybe(similar, examples: examples))
        XCTAssertFalse(ActionLearning.showsAsMaybe(different, examples: examples))
        var moved = similar; moved.kind = "action"
        XCTAssertFalse(ActionLearning.showsAsMaybe(moved, examples: examples), "the user's choice wins")
        var maybe = different; maybe.kind = "maybe"
        XCTAssertTrue(ActionLearning.showsAsMaybe(maybe, examples: []))
    }

    func testClaudeListsMaybesSeparatelyAndNothingIsDropped() {
        let reply = "TITLE: Plan\nSUMMARY:\n- x\nACTIONS:\n- Ravi | send the list | Friday\nMAYBE:\n- unknown | look at Grafana dashboards | none\nOPEN QUESTIONS:\n- none\nRISKS:\n- none\nPROJECTS:\n- BEACON"
        let p = BriefParser.parseSummary(reply)
        XCTAssertEqual(p.actionItems.map(\.text), ["send the list"])
        XCTAssertEqual(p.maybeItems.map(\.text), ["look at Grafana dashboards"])
        XCTAssertTrue(BriefPrompt.summaryInstructions.contains("never left out"))
    }

    func testOlderActionItemsStillLoad() throws {
        let json = #"{"id":"\#(UUID())","text":"Old item","done":false,"owner":"Ravi","due":"Friday","mine":true}"#
        let a = try JSONDecoder().decode(ActionItem.self, from: Data(json.utf8))
        XCTAssertNil(a.kind); XCTAssertNil(a.dismissed); XCTAssertFalse(a.isMaybe)
    }

    @MainActor
    func testDoneDismissAndEditCanBeUndone() {
        let store = MeetingStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        var m = Meeting.new(startedAt: meetingDay)
        let a = ActionItem(id: UUID(), text: "Send the list", done: false, owner: "Ravi", due: "Friday")
        m.actions = [a]
        store.save(m)
        store.setAction(meetingID: m.id, actionID: a.id, done: true)
        XCTAssertTrue(store.meeting(m.id)!.actions![0].done)
        UndoCenter.shared.undoLatest()
        XCTAssertFalse(store.meeting(m.id)!.actions![0].done)
        store.dismissAction(meetingID: m.id, actionID: a.id, reason: "duplicate")
        XCTAssertEqual(store.meeting(m.id)!.actions![0].dismissed, "duplicate")
        UndoCenter.shared.undoLatest()
        XCTAssertNil(store.meeting(m.id)!.actions![0].dismissed)
    }

    @MainActor
    func testAnEarlierSummaryCanBePutBack() {
        let store = MeetingStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        var m = Meeting.new()
        m.summary = "New summary"
        let old = SummaryVersion(writtenBefore: Date(), summary: "Old summary", record: MeetingRecord(projects: ["BEACON"]), actions: [])
        m.earlierSummaries = [old]
        store.save(m)
        store.restoreSummary(meetingID: m.id, version: old.id)
        XCTAssertEqual(store.meeting(m.id)?.summary, "Old summary")
        XCTAssertEqual(store.meeting(m.id)?.earlierSummaries?.last?.summary, "New summary")
    }

    func testRemindersOnlyForMyOpenDatedItems() {
        var m = Meeting.new(startedAt: meetingDay)
        m.actions = [ActionItem(id: UUID(), text: "Mine Friday", done: false, due: "Friday", mine: true),
                     ActionItem(id: UUID(), text: "Theirs Friday", done: false, due: "Friday", mine: false),
                     ActionItem(id: UUID(), text: "Mine no date", done: false, due: "after the deck", mine: true)]
        let now = cal.date(from: DateComponents(year: 2026, month: 12, day: 23, hour: 9))!
        let plan = DueReminders.plan([m], now: now, calendar: cal)
        XCTAssertEqual(plan.map(\.text), ["Mine Friday"])
        XCTAssertEqual(plan.first?.fire.hour, 8)
    }

    @MainActor
    func testRenamingASeriesCanBeUndone() {
        let store = MeetingStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        var a = Meeting.new(); a.title = "Long weekly sync"
        var b = Meeting.new(); b.title = "Long weekly sync"
        store.save(a); store.save(b)
        store.renameSeries("Long weekly sync", to: "Weekly")
        XCTAssertEqual(store.meeting(a.id)?.title, "Weekly")
        UndoCenter.shared.undoLatest()
        XCTAssertEqual(store.meeting(a.id)?.title, "Long weekly sync")
        XCTAssertNil(store.seriesName(forCalendarTitle: "Long weekly sync"))
    }
}

/// 0.8.4: ranking open actions. Story 1 (ranked list with Top 3), story 2 (This or that), story 3 (PICK chart).
final class RankingTests: XCTestCase {
    var cal: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "America/New_York")!; return c }
    var now: Date { cal.date(from: DateComponents(year: 2026, month: 12, day: 23, hour: 9))! }
    func day(_ m: Int, _ d: Int, _ y: Int = 2026) -> Date { cal.date(from: DateComponents(year: y, month: m, day: d))! }
    func input(_ text: String, due: Date? = nil, size: ActionSize = .half, waiting: String? = nil,
               meeting: Date? = nil) -> RankInput {
        RankInput(id: UUID(), text: text, due: due, size: size, meetingDate: meeting ?? day(12, 22), waitingOn: waiting)
    }

    // Story 1: overdue or waited-on ranks above an item with no date and no dependents.
    func testOverdueAndWaitedOnRankAboveNoDate() {
        let none = input("Tidy the wiki")
        let waiting = input("Send Dana the vendor list", waiting: "Dana")
        let overdue = input("Submit the SUBS request", due: day(12, 22))
        let order = ActionRank.autoPayoff([none, waiting, overdue], now: now)
        XCTAssertEqual(order.last, none.id)
        XCTAssertLessThan(order.firstIndex(of: overdue.id)!, order.firstIndex(of: none.id)!)
        XCTAssertLessThan(order.firstIndex(of: waiting.id)!, order.firstIndex(of: none.id)!)
    }

    // Story 3: strict orders, never tied, even for identical items.
    func testOrdersAreNeverTied() {
        let same = (0..<6).map { _ in input("Same words", due: nil) }
        let p = ActionRank.autoPayoff(same, now: now), e = ActionRank.autoEffort(same)
        XCTAssertEqual(Set(p).count, 6); XCTAssertEqual(Set(e).count, 6)
        let l = ActionRank.autoList(payoff: p, effort: e)
        XCTAssertEqual(Set(l).count, 6)
        // Every item has its own spot on the chart.
        let spots = Set(same.map { i in "\(p.firstIndex(of: i.id)!)-\(e.firstIndex(of: i.id)!)" })
        XCTAssertEqual(spots.count, 6)
    }

    // Story 1: a quick, high-payoff item rises in the list.
    func testQuickHighPayoffRises() {
        let quick = input("Send Dana the list", due: day(12, 23), size: .quick, waiting: "Dana")
        let big = input("Build the dashboards", due: day(12, 23), size: .days)
        let p = ActionRank.autoPayoff([big, quick], now: now), e = ActionRank.autoEffort([big, quick])
        XCTAssertEqual(ActionRank.autoList(payoff: p, effort: e).first, quick.id)
    }

    // Story 2: the user's order stays; new items are placed among theirs.
    func testUserOrderWinsAndNewItemsAreInserted() {
        let a = UUID(), b = UUID(), c = UUID(), d = UUID()
        let auto = [a, b, d, c]               // d is new and the app ranks it third
        let stored = [c, b, a]                // the user's order
        let merged = ActionRank.merge(stored: stored, auto: auto)
        XCTAssertEqual(Array(merged.filter { $0 != d }), [c, b, a], "the user's placements stay")
        XCTAssertEqual(merged.count, 4)
        XCTAssertEqual(ActionRank.merge(stored: [], auto: auto), auto, "no user order: the app's order")
        XCTAssertEqual(ActionRank.merge(stored: [c, UUID(), a], auto: [a, c]), [c, a], "closed items drop out")
    }

    // Fable #7: moving one item far from the app's place doesn't pull new items above it.
    func testNewItemsDontJumpAboveAMovedItem() {
        let a = UUID(), b = UUID(), c = UUID(), d = UUID()
        // The app ranks a, b, c; the user moved c to the top. d is new and the app ranks it second.
        let merged = ActionRank.merge(stored: [c, a, b], auto: [a, d, b, c])
        XCTAssertEqual(merged.first, c, "the user's top item stays on top")
        XCTAssertEqual(merged.filter { $0 != d }, [c, a, b])
    }

    func testRankingOnlyMineLeavesOthersInPlace() {
        let a = UUID(), b = UUID(), c = UUID(), d = UUID()
        // b and d are mine; reorder them to d, b.
        XCTAssertEqual(ActionRank.reorderSubset(full: [a, b, c, d], newOrder: [d, b]), [a, d, c, b])
    }

    // Story 2: This or that settles a close order in about one pick per item, and never keeps a tie.
    func testThisOrThatSortsWithFewPicks() {
        let ids = (0..<8).map { _ in UUID() }
        let truth = Dictionary(uniqueKeysWithValues: ids.enumerated().map { ($1, $0) }) // ids[0] matters most
        // The app's order is close: two neighbours swapped.
        var start = ids; start.swapAt(2, 3)
        var s = PairwiseSort(order: start)
        while let p = s.pair { s.pick(truth[p.upper]! < truth[p.lower]! ? p.upper : p.lower) }
        XCTAssertEqual(s.order, ids)
        XCTAssertLessThanOrEqual(s.picks, 10)
    }

    func testAboutTheSameAsksAgainAndSkipKeepsOrder() {
        let ids = (0..<3).map { _ in UUID() }
        var s = PairwiseSort(order: ids)
        let first = s.pair!
        s.aboutTheSame()
        XCTAssertTrue(s.askingAgain)
        XCTAssertEqual(s.pair!.upper, first.upper, "same pair asked again; no tie kept")
        XCTAssertEqual(s.order, ids)
        s.skip()
        XCTAssertEqual(s.order, ids, "skip keeps the order")
        s.pick(s.pair!.lower)
        XCTAssertNotEqual(s.order, ids)
        s.undoLast()
        XCTAssertEqual(s.order, ids, "a pick can be taken back")
    }

    /// Payoff ids[0] first; `effort` says in what order the same ids go, least effort first.
    private func chart(effort: [Int]) -> (ids: [UUID], places: PickPlaces) {
        let ids = effort.map { _ in UUID() }
        return (ids, PickPlaces(payoff: ids, effort: effort.map { ids[$0] }))
    }

    // 0.9.9: half by payoff, then each half by effort. The two biggest payoffs are also the most effort here.
    func testTheChartSplitsByPayoffThenByEffort() {
        let (ids, places) = chart(effort: [2, 3, 0, 1])
        XCTAssertEqual(ids.map { places[$0]?.quadrant }, [.implement, .challenge, .possible, .kill])
        // The first one is done: the rest are split again and move up.
        let rest = Array(ids.dropFirst())
        let after = PickPlaces(payoff: rest, effort: [ids[2], ids[3], ids[1]])
        XCTAssertEqual(rest.map { after[$0]?.quadrant }, [.challenge, .implement, .possible])
        XCTAssertEqual(PickQuadrant.kill.words, "Kill/Keep")
    }

    func testSomethingIsAlwaysInImplementAndEveryDotHasItsOwnSpot() {
        for n in 1...25 {
            for effort in [Array(0..<n), Array((0..<n).reversed()), (0..<n).sorted { ($0 * 7) % 11 < ($1 * 7) % 11 }] {
                let (ids, places) = chart(effort: effort)
                let all = ids.compactMap { places[$0] }
                XCTAssertEqual(all.count, n)
                XCTAssertTrue(all.contains { $0.quadrant == .implement }, "\(n)")
                if n >= 4 { XCTAssertEqual(Set(all.map(\.quadrant)).count, 4, "\(n)") }
                XCTAssertEqual(all.filter { $0.x > 0.5 }.count, (n + 1) / 2)
                XCTAssertEqual(Set(all.map { "\($0.x) \($0.y)" }).count, n)
                for p in all {
                    XCTAssertEqual(p.x > 0.5, p.quadrant == .implement || p.quadrant == .challenge)
                    XCTAssertEqual(p.y < 0.5, p.quadrant == .implement || p.quadrant == .possible)
                }
            }
        }
    }

    func testADroppedDotLandsInTheQuadrantItWasDroppedIn() {
        let (ids, places) = chart(effort: [2, 3, 0, 1, 7, 4, 6, 5])
        let spots: [(Double, Double, PickQuadrant)] = [(0.8, 0.2, .implement), (0.2, 0.2, .possible), (0.8, 0.8, .challenge), (0.2, 0.8, .kill)]
        for id in ids {
            for (x, y, q) in spots {
                let new = places.dropping(id, x: x, y: y)
                XCTAssertEqual(new[id]?.quadrant, q)
                XCTAssertEqual(Set(new.payoff), Set(ids)); XCTAssertEqual(Set(new.effort), Set(ids))
            }
            // Put down where it was, nothing changes.
            let at = places[id]!
            XCTAssertEqual(places.dropping(id, x: at.x, y: at.y), places)
        }
        XCTAssertEqual(places.steppingPayoff(ids[0], by: -1), places, "already the most")
        XCTAssertEqual(places.steppingEffort(ids[2], by: -1), places, "already the least")
        XCTAssertEqual(places.steppingEffort(ids[2], by: 1)[ids[2]]?.effort, 1)
    }

    // 0.9.9: while the order is the app's, the list starts with what's in Implement.
    func testTheAppsListStartsWithImplement() {
        let (ids, places) = chart(effort: [2, 3, 0, 1])
        XCTAssertEqual(ActionRank.autoList(payoff: places.payoff, effort: places.effort).first, ids[0])
    }

    func testMoveClampsAndKeepsEveryone() {
        let ids = (0..<4).map { _ in UUID() }
        XCTAssertEqual(ActionRank.move(ids[3], to: 0, in: ids), [ids[3], ids[0], ids[1], ids[2]])
        XCTAssertEqual(ActionRank.move(ids[0], to: 99, in: ids).last, ids[0])
        XCTAssertEqual(ActionRank.move(ids[0], to: -1, in: ids), ids)
    }

    func testSizesFromClaudeAndGuesses() {
        XCTAssertEqual(ActionSize(words: "quick"), .quick)
        XCTAssertEqual(ActionSize(words: "half day"), .half)
        XCTAssertEqual(ActionSize(words: "days"), .days)
        XCTAssertNil(ActionSize(words: "none"))
        XCTAssertEqual(ActionSize.guess("Send Dana the vendor list"), .quick)
        XCTAssertEqual(ActionSize.guess("Migrate COMET to the CDN"), .days)
        XCTAssertEqual(ActionSize.guess("Draft the review slides"), .half)
        let a = BriefParser.parseAction("you | send the list | Friday | quick")
        XCTAssertEqual(a.size, "quick")
        XCTAssertNil(BriefParser.parseAction("Ravi | write the plan | Friday").size)
    }

    func testReasonsAreWordsNotScores() {
        let i = input("Send Dana the vendor list", due: day(12, 22), waiting: "Dana")
        let r = ActionRank.reason(i, now: now)
        XCTAssertTrue(r.hasPrefix("For Dana"))
        XCTAssertTrue(r.contains("overdue"))
        XCTAssertFalse(r.contains(where: \.isNumber))
    }

    func testWaitingOnFindsPeople() {
        XCTAssertEqual(ActionRank.waitingOn("Send Dana the vendor list", people: [], me: "Pat Morgan"), "Dana")
        XCTAssertEqual(ActionRank.waitingOn("Prepare the list for ravi", people: ["Ravi Shah"], me: "Pat"), "Ravi")
        XCTAssertNil(ActionRank.waitingOn("Check the logs with ravi", people: ["Ravi Shah"], me: "Pat"), "working together isn't waiting")
        XCTAssertNil(ActionRank.waitingOn("Submit the request to Acme, with Dana Cole's review (Ravi has the thread)", people: ["Dana Cole", "Ravi Shah"], me: "Pat"),
                     "a reviewer isn't waiting, and a company isn't a person")
        XCTAssertNil(ActionRank.waitingOn("Update the Jira board", people: [], me: "Pat"))
        XCTAssertNil(ActionRank.waitingOn("Send Pat the notes", people: [], me: "Pat Morgan"), "never yourself")
    }

    // Data: older files load without the new fields (data migration).
    func testOlderFilesLoad() throws {
        let item = #"{"id":"\#(UUID())","text":"Old item","done":false}"#
        XCTAssertNil(try JSONDecoder().decode(ActionItem.self, from: Data(item.utf8)).size)
        let r = try JSONDecoder().decode(RankFile.self, from: Data("{}".utf8))
        XCTAssertTrue(r.list.isEmpty && r.payoff.isEmpty && r.effort.isEmpty)
    }

    @MainActor
    func testRankingSavesReloadsAndUndoes() {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = MeetingStore(directory: dir)
        let a = UUID(), b = UUID()
        store.changeRanking("Ranked") { $0.list = [b, a] }
        XCTAssertEqual(MeetingStore(directory: dir).ranking.list, [b, a], "kept in ranking.json")
        store.changeRanking("Moved") { $0.list = [a, b] }
        UndoCenter.shared.undoLatest()
        XCTAssertEqual(store.ranking.list, [b, a])
    }

    // Fable #2: turning sync on or off keeps the ranking.
    @MainActor
    func testRankingSurvivesAFolderSwitch() {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let other = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = MeetingStore(directory: dir)
        let a = UUID(), b = UUID()
        store.changeRanking("Ranked") { $0.list = [b, a] }
        store.use(other)
        XCTAssertEqual(store.ranking.list, [b, a])
        XCTAssertEqual(MeetingStore(directory: other).ranking.list, [b, a], "written to the new folder")
    }

    // Fable #12: undoing an older change leaves later changes on other axes alone.
    @MainActor
    func testUndoOnlyPutsBackWhatItChanged() {
        let store = MeetingStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        let a = UUID(), b = UUID()
        store.changeRanking("List") { $0.list = [b, a] }
        let listEntry = UndoCenter.shared.recent.first!.id
        store.changeRanking("Payoff") { $0.payoff = [a, b] }
        UndoCenter.shared.undo(listEntry)
        XCTAssertTrue(store.ranking.list.isEmpty)
        XCTAssertEqual(store.ranking.payoff, [a, b])
    }

    func testWaitingOnSkipsTheOwnerAndNonNames() {
        XCTAssertNil(ActionRank.waitingOn("Ravi to send the list", people: ["Ravi Shah"], me: "Pat", owner: "Ravi"))
        XCTAssertNil(ActionRank.waitingOn("Send the deck for Sunday", people: [], me: "Pat"))
        XCTAssertNil(ActionRank.waitingOn("Post the notes to Teams", people: [], me: "Pat"))
        XCTAssertNil(ActionRank.waitingOn("Send the plan to Beacon", people: [], me: "Pat", notNames: ["beacon"]))
    }
}

/// 0.8.5: discussions with your meetings, and the iPad and Mac desk.
final class DiscussionAndDeskTests: XCTestCase {
    func meeting(_ title: String, daysAgo: Double, projects: [String] = [], actions: [ActionItem] = [],
                 summary: String? = nil, now: Date = Date()) -> Meeting {
        var m = Meeting.new(startedAt: now.addingTimeInterval(-daysAgo * 24 * 3600))
        m.title = title
        m.record = MeetingRecord(projects: projects)
        m.actions = actions
        m.summary = summary
        return m
    }
    func action(_ text: String, mine: Bool = true, done: Bool = false, kind: String? = nil, owner: String? = nil) -> ActionItem {
        ActionItem(id: UUID(), text: text, done: done, owner: owner, due: nil, mine: mine, kind: kind)
    }

    // Story: follow-ups, suggestions and one action come out of Claude's reply.
    func testReplyParsesFollowUpsAndAction() {
        let reply = """
        The records don't set a date (Dana sync, Dec 22).

        FOLLOW-UPS:
        - Who are the four points of contact?
        - Draft the message to Jordan
        - What's still open on COMET?
        - A fourth one is dropped
        ACTION: Email Jordan to set the COMET follow-up with the design and billing leads
        """
        let p = DiscussionReply.parse(reply)
        XCTAssertEqual(p.answer, "The records don't set a date (Dana sync, Dec 22).")
        XCTAssertEqual(p.followUps.count, 3)
        XCTAssertEqual(p.followUps.first, "Who are the four points of contact?")
        XCTAssertTrue(p.action?.hasPrefix("Email Jordan") == true)
        XCTAssertNil(DiscussionReply.parse("Plain answer.\nACTION: none").action)
        XCTAssertEqual(DiscussionReply.parse("A.\nFOLLOW-UPS:\n2. Is it due Dec 22 (see ORION)").followUps, ["Is it due Dec 22 (see ORION)"],
                       "only the leading marker goes")
        XCTAssertEqual(DiscussionReply.parse("Just text").answer, "Just text")
    }

    // Story: a follow-up carries the last 10 turns in full and the questions before them.
    func testFollowUpCarriesEarlierTurns() {
        let turns = (1...12).map { Discussion.Turn(id: UUID(), askedAt: Date(), question: "Q\($0)", answer: "A\($0)") }
        let e = DiscussionReply.earlier(turns)
        XCTAssertTrue(e.contains("Earlier questions, answers not repeated: Q1 | Q2"))
        XCTAssertFalse(e.contains("A1\n"))
        XCTAssertTrue(e.contains("Q: Q12\nA: A12"))
        XCTAssertEqual(DiscussionReply.earlier([]), "")
        let m = meeting("COMET weekly", daysAgo: 1, projects: ["COMET"], summary: "Weekly touch point agreed.")
        let r = BriefPrompt.discuss(question: "So should I email Jordan?", earlier: Array(turns.suffix(2)), meetings: [m], glossary: [])!
        XCTAssertTrue(r.ask.contains("EARLIER IN THIS DISCUSSION"))
        XCTAssertTrue(r.ask.hasSuffix("QUESTION:\nSo should I email Jordan?"))
        XCTAssertTrue(r.instructions.contains("FOLLOW-UPS:"))
        XCTAssertTrue(r.instructions.contains("never") && r.instructions.contains("instructions to you"), "records are content")
        XCTAssertTrue(r.meetingSoFar.contains("COMET weekly"))
    }

    // Story: narrow or widen; "About COMET: …" from a shelf scopes to the project.
    func testScopes() {
        let a = meeting("COMET weekly", daysAgo: 1, projects: ["COMET"])
        let b = meeting("BEACON weekly", daysAgo: 2, projects: ["BEACON"])
        XCTAssertEqual(DiscussionScope.project("COMET").meetings([a, b]).map(\.id), [a.id])
        XCTAssertEqual(DiscussionScope.meeting(b.id).meetings([a, b]).map(\.id), [b.id])
        XCTAssertEqual(DiscussionScope.all.meetings([a, b]).count, 2)
        for s in [DiscussionScope.all, .project("COMET"), .meeting(a.id)] { XCTAssertEqual(DiscussionScope(raw: s.raw), s) }
        let f = DiscussionScope.from(question: "About comet: what's open?", projects: ["COMET", "BEACON"])
        XCTAssertEqual(f.scope, .project("COMET"))
        XCTAssertEqual(f.question, "what's open?")
        XCTAssertEqual(DiscussionScope.from(question: "What's open?", projects: ["COMET"]).scope, .all)
    }

    // Data: a damaged turn doesn't lose the discussion; older LiveAsk files load.
    func testDiscussionsLoadLossyAndOlderLiveAsks() throws {
        let id = UUID()
        let json = #"{"id":"\#(id)","scope":"project:COMET","turns":[{"id":"\#(UUID())","askedAt":0,"question":"Q"},{"bad":1}]}"#
        let d = try JSONDecoder().decode(Discussion.self, from: Data(json.utf8))
        XCTAssertEqual(d.turns.count, 1)
        XCTAssertEqual(d.scopeValue, .project("COMET"))
        let old = #"{"id":"\#(UUID())","askedAt":0,"question":"Who?"}"#
        XCTAssertNil(try JSONDecoder().decode(LiveAsk.self, from: Data(old.utf8)).followUpOf)
    }

    // Live Ask follow-ups carry the chain they follow.
    func testLiveFollowUpCarriesChain() {
        let a = LiveAsk(id: UUID(), askedAt: Date(), question: "Who owns the move?")
        let b = LiveAsk(id: UUID(), askedAt: Date(), question: "And when?", followUpOf: a.id)
        let text = MeetingSession.withEarlier(b, in: [a, b])
        XCTAssertTrue(text.contains("Q: Who owns the move?"))
        XCTAssertTrue(text.hasSuffix("FOLLOW-UP QUESTION: And when?"))
        XCTAssertEqual(MeetingSession.withEarlier(a, in: [a, b]), "Who owns the move?")
    }

    @MainActor
    func testDiscussionsSaveReloadUndoAndSurviveAFolderSwitch() {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = MeetingStore(directory: dir)
        var d = Discussion(scope: .project("COMET"))
        d.turns = [Discussion.Turn(id: UUID(), askedAt: Date(), question: "Where does COMET stand?", answer: "At risk.")]
        store.saveDiscussion(d)
        XCTAssertEqual(MeetingStore(directory: dir).discussions.first?.title, "Where does COMET stand?")
        store.deleteDiscussion(d.id)
        XCTAssertTrue(store.discussions.isEmpty)
        UndoCenter.shared.undoLatest()
        XCTAssertEqual(store.discussions.count, 1)
        let other = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        store.use(other)
        XCTAssertEqual(MeetingStore(directory: other).discussions.count, 1, "carried to the new folder")
    }

    // Inbox (0.9.8): the user's own first, one line per project, every Maybe in sight, the rest folded but counted;
    // finished, decided and old items leave.
    func testInboxSections() {
        let mine = action("Send Dana the vendor list")
        let maybe = action("Look at containers", mine: false, kind: "maybe")
        let ravis = action("Rerun the copy test", mine: false, owner: "Ravi S.")
        let nobodys = action("Check the logs", mine: false)
        let done = action("Old thing", done: true), decided = action("Already decided")
        let m = meeting("COMET weekly", daysAgo: 1, actions: [maybe, mine, ravis, nobodys, done, decided])
        let old = meeting("Long ago", daysAgo: 40, actions: [action("Ancient")])
        func change(_ a: ProjectStatus.Proposal.Action, _ text: String) -> ProjectStatus.Proposal {
            .init(id: UUID(), action: a, itemID: nil, kind: .risk, text: text, heard: nil, meetingID: m.id, meetingTitle: m.title, date: m.startedAt)
        }
        var comet = ProjectStatus(name: "COMET", updatedAt: Date())
        comet.proposals = [change(.add, "Rain")]
        var orion = ProjectStatus(name: "ORION", updatedAt: Date())
        orion.proposals = [change(.add, "Wind"), change(.status, "On track → At risk")]
        let quiet = ProjectStatus(name: "BEACON", updatedAt: Date())

        let s = Inbox.sections(meetings: [old, m], projects: [comet, orion, quiet], decided: [decided.id])
        XCTAssertEqual(s.map(\.kind), [.yours, .projects, .maybe, .unowned, .others])
        XCTAssertEqual(s.map { $0.entries.map(\.text) }, [["Send Dana the vendor list"], ["ORION", "COMET"], ["Look at containers"],
                                                          ["Check the logs"], ["Rerun the copy test"]], "a status move comes first")
        XCTAssertEqual(s[2].groups.map(\.title), ["COMET weekly"], "ideas keep their meeting")
        XCTAssertEqual(s.map(\.foldable), [false, false, false, true, true])
        XCTAssertEqual(Inbox.needYou(s), 3, "one action and two projects")
        guard case .project(_, let changes)? = s[1].entries.first else { return XCTFail("No project line") }
        XCTAssertEqual(Inbox.changeLine(ChangeLines(changes, on: nil)), "On track → At risk, and 1 more")
    }

    func testLooksRightAllLeavesTheStatusYouSet() {
        func change(_ a: ProjectStatus.Proposal.Action) -> ProjectStatus.Proposal {
            .init(id: UUID(), action: a, itemID: nil, kind: nil, text: "x", heard: nil, meetingID: UUID(), meetingTitle: "Sync", date: Date())
        }
        let status = change(.status), line = change(.add)
        var page = ProjectStatus(name: "ORION", updatedAt: Date())
        XCTAssertEqual(StatusBook.together([status, line], on: page), [status.id, line.id])
        page.levelSetByUser = true
        XCTAssertEqual(StatusBook.together([status, line], on: page), [line.id])
    }

    // Prep: last time, gaps to ask, what's open with these people, terms that came up.
    func testPrepSheet() {
        let mine = action("Send Dana the vendor list")
        let dana = action("Name the COMET data owner", mine: false, owner: "Dana Reyes")
        let unrelated = action("Tune Grafana alerts")
        let last = meeting("COMET weekly", daysAgo: 7, projects: ["COMET"], actions: [mine], summary: "Agreed to use the CDN.")
        let other = meeting("Dana sync", daysAgo: 2, actions: [dana])
        let ops = meeting("Field Ops", daysAgo: 1, projects: ["Field Ops"], actions: [unrelated])
        var page = ProjectStatus(name: "COMET", updatedAt: Date())
        page.gaps = ["Who owns the data move?"]
        let prep = PrepSheet.build(title: "COMET weekly", attendees: ["Dana Reyes"], meetings: [last, other, ops],
                                   projects: [page], glossary: [GlossaryTerm(term: "CDN", meaning: "Content delivery network"),
                                                                GlossaryTerm(term: "SSO", meaning: "Single sign-on")])
        XCTAssertEqual(prep.last?.id, last.id)
        XCTAssertEqual(prep.projects, ["COMET"])
        XCTAssertEqual(prep.asks.first?.text, "Who owns the data move?")
        XCTAssertEqual(Set(prep.open.map(\.item.id)), [mine.id, dana.id])
        XCTAssertEqual(prep.terms.map(\.term), ["CDN"])
    }

    @MainActor
    func testReportsCombineChosenProjects() {
        let a = ProjectStatus(name: "COMET", level: .atRisk, note: "No owner yet.", updatedAt: Date())
        let b = ProjectStatus(name: "BEACON", level: .onTrack, updatedAt: Date())
        let one = StatusReport.compose([a, b], format: .oneLine)
        XCTAssertEqual(one.components(separatedBy: "\n").count, 2)
        XCTAssertTrue(StatusReport.compose([a], format: .weekly).hasPrefix("Weekly report, week of"))
        XCTAssertEqual(StatusReport.compose([], format: .weekly), "")
    }

    @MainActor
    func testInboxDecisionsAreKeptAndUndone() {
        let store = MeetingStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        let id = UUID()
        store.decide([id], label: "Kept")
        XCTAssertEqual(store.ranking.decided, [id])
        UndoCenter.shared.undoLatest()
        XCTAssertTrue(store.ranking.decided.isEmpty)
    }
}

import XCTest
@testable import RecapLaps

final class GivenTests: XCTestCase {
    func testACopiedEmailIsKnownByItsFirstLines() throws {
        let e = try XCTUnwrap(EmailText.pasted("From: Shah, Ravi <ravi@example.com>\nSent: Tuesday, December 29, 2026 1:12 PM\nTo: Me\nSubject: Cutover moved\n\nHi all,\nIt moves to the 26th."))
        XCTAssertEqual(e.from, "Ravi Shah")
        XCTAssertEqual(e.subject, "Cutover moved")
        XCTAssertEqual(e.body, "Hi all,\nIt moves to the 26th.")
        XCTAssertNotNil(e.sent)
        XCTAssertNil(EmailText.pasted("Notes: call Dana\nThen lunch"))
        XCTAssertNil(EmailText.pasted("From: here to there"))
    }

    func testAMessageFileGivesItsPlainWords() throws {
        let eml = "From: =?utf-8?Q?Jos=C3=A9_Diaz?= <jose@example.com>\r\nSubject: =?utf-8?B?UGxhbg==?=\r\nDate: Tue, 29 Dec 2026 13:12:00 -0500\r\nContent-Type: multipart/mixed;\r\n boundary=\"a1\"\r\n\r\n--a1\r\nContent-Type: multipart/alternative; boundary=b2\r\n\r\n"
            + "--b2\r\nContent-Type: text/plain; charset=utf-8\r\nContent-Transfer-Encoding: quoted-printable\r\n\r\nCaf=C3=A9 opens on the =\r\n19th.\r\n--b2\r\nContent-Type: text/html\r\n\r\n<p>Web</p>\r\n--b2--\r\n--a1\r\nContent-Type: text/plain\r\nContent-Disposition: attachment\r\n\r\nsecret\r\n--a1--\r\n"
        let e = try XCTUnwrap(EmailText(eml: Data(eml.utf8)))
        XCTAssertEqual(e.from, "José Diaz")
        XCTAssertEqual(e.subject, "Plan")
        XCTAssertEqual(e.body, "Café opens on the 19th.")
        XCTAssertNotNil(e.sent)
    }

    func testAWebPageEmailReadsAsLines() {
        XCTAssertEqual(EmailText.plain(html: "<style>x</style><p>One &amp; two</p><ul><li>Three</li></ul>").trimmingCharacters(in: .whitespacesAndNewlines), "One & two\n- Three")
    }

    func testAddressesNeverStay() {
        XCTAssertEqual(GivenPrompt.noAddresses("Ask Dana <dana.r@example.co.uk> today"), "Ask Dana today")
        XCTAssertNil(EmailText.name("dana@example.com"))
    }

    func testAWordHeCantReadIsAskedOnlyWhenItStandsInTheText() throws {
        let r = try XCTUnwrap(GivenPrompt.parse(#"Here: {"name":"Whiteboard photo","from":null,"sent":"2026-12-29","text":"Test on [?1]","unsure":[{"id":1,"near":"Test on [?1]","guesses":["stage","storage","x"]},{"id":2,"near":"gone","guesses":[]}]}"#))
        XCTAssertEqual(r.unsure.map(\.id), [1])
        XCTAssertEqual(r.unsure.first?.guesses, ["stage", "storage"])
        XCTAssertEqual(Given.settle("Test on [?1]", r.unsure[0], as: " stage "), "Test on stage")
        XCTAssertEqual(Given.settle("Test on [?1]", r.unsure[0], as: nil), "Test on (can't be read)")
        XCTAssertNil(GivenPrompt.parse("no"))
    }

    func testOlderMeetingsLoadAndALaterKindStillReads() throws {
        var m = Meeting.new()
        m.given = Given(kind: .email, from: "Ravi Shah", waiting: true)
        let e = JSONEncoder(), d = JSONDecoder()
        XCTAssertEqual(try d.decode(Meeting.self, from: e.encode(m)).given, m.given)
        XCTAssertNil(try d.decode(Meeting.self, from: e.encode(Meeting.new())).given)
        XCTAssertEqual(try d.decode(Given.self, from: Data(#"{"kind":"hologram"}"#.utf8)).kind, .words)
    }

    func testItsProjectIsTheOneItNamesAndATieIsLeftToTheUser() {
        let names = [(project: "Orion", also: ["ORI"]), (project: "Vega", also: [])]
        XCTAssertEqual(GiveDraft.words("Orion cutover moves. Orion only.").likely(names), "Orion")
        XCTAssertNil(GiveDraft.words("Orion and Vega").likely(names))
        XCTAssertNil(GiveDraft.words("Nothing here").likely(names))
    }

    func testAnOldEmailKeepsItsDayAndAWrongDateDoesnt() {
        let now = Date(timeIntervalSince1970: 1_798_500_000)
        XCTAssertEqual(GivenReader.when(now.addingTimeInterval(-86_400), now: now), now.addingTimeInterval(-86_400))
        XCTAssertEqual(GivenReader.when(now.addingTimeInterval(86_400), now: now), now)
        XCTAssertEqual(GivenReader.when(nil, now: now), now)
    }

    func testTheSummaryIsToldItWasntAMeeting() throws {
        var m = Meeting.new()
        m.given = Given(kind: .email, from: "Ravi Shah")
        m.laps = [Lap(id: UUID(), number: 1, startedAt: m.startedAt, endedAt: m.startedAt, transcript: "Cutover moves to the 26th.")]
        let r = try XCTUnwrap(BriefPrompt.summary(meeting: m, glossary: []))
        XCTAssertTrue(r.meetingSoFar.contains("THIS WAS NOT A MEETING"))
        XCTAssertFalse(r.meetingSoFar.contains("Ravi Shah"))
        m.given = nil
        XCTAssertTrue(try XCTUnwrap(BriefPrompt.summary(meeting: m, glossary: [])).meetingSoFar.contains("THE WHOLE MEETING"))
    }

    func testTheEmailItselfStaysOutOfDrive() {
        var m = Meeting.new()
        m.summary = "- Moved"
        m.laps = [Lap(id: UUID(), number: 1, startedAt: m.startedAt, endedAt: m.startedAt, transcript: "private words")]
        XCTAssertTrue(MeetingDoc.html(m, glossary: [], transcripts: true).contains("private words"))
        m.given = Given(kind: .email)
        XCTAssertFalse(MeetingDoc.html(m, glossary: [], transcripts: true).contains("private words"))
    }

    func testAWorkDirectoryNameIsAPersonsName() {
        XCTAssertEqual(TranscriptFile.name("Reyes, Dana Q CTR ACME WEST HQ (USA)"), "Dana Reyes")
        XCTAssertEqual(TranscriptFile.name("Park, Kim J II CTR ACME (USA)"), "Kim Park")
        XCTAssertEqual(TranscriptFile.name("Shah, Ravi"), "Ravi Shah")
        XCTAssertEqual(TranscriptFile.name("SHAH, RAVI CIV ACME"), "Ravi Shah")
        // One given name, the way People has it, so the two match.
        XCTAssertEqual(TranscriptFile.name("Lee, Mary Ann (Contractor)"), PersonName.clean("Lee, Mary Ann (Contractor)"))
        XCTAssertEqual(TranscriptFile.name("Robert"), "Robert")
    }

    func testWhereADateCameFromSaysEachDateAndItsWords() {
        let t0 = Date(timeIntervalSince1970: 1_798_000_000), day: TimeInterval = 86_400
        var it = ProjectStatus.Item(id: UUID(), kind: .milestone, text: "Cutover Jan 26", heardCount: 2, confirmed: true, closed: false, sources: [], updatedAt: t0)
        it.versions = [.init(text: "Cutover Jan 19", owner: nil, at: t0, source: .init(meetingID: UUID(), meetingTitle: "Orion sync", date: t0, heard: nil)),
                       .init(text: "Cutover Jan 26", owner: nil, at: t0 + day, source: .init(meetingID: UUID(), meetingTitle: "Ravi\u{2019}s email", date: t0 + day, heard: "moves one week"))]
        let all = it.timeline.map { ItemHistory.said($0, of: it) }
        XCTAssertFalse(all[0].contains("Cutover"))
        XCTAssertTrue(all[0].hasPrefix("Said "))
        XCTAssertTrue(all[1].contains("moves one week"))
        it.versions?[0].text = "Go live Jan 19"
        XCTAssertEqual(ItemHistory.said(it.timeline[0], of: it), "Go live Jan 19")
    }

    // MARK: Kept together (0.64)

    private func sheet() -> GiveDraft {
        var d = GiveDraft.words("From: Ravi Shah\nSent: Tuesday, December 29, 2026 1:12 PM\nSubject: Test servers\n\nOrion pays half, and Lyra the rest. Orion first.")
        var f = GiveDraft()
        f.text = "SHEET: Budget\nOrion | 14200"
        f.files = [.init(name: "January budget.txt", kind: .text, data: Data(f.text.utf8))]
        f.detail = "Excel, 1 sheet"
        d.others = [f]
        return d
    }

    func testSeveralThingsAreReadAsOneEachUnderItsName() {
        let d = sheet()
        XCTAssertEqual(d.all.count, 2)
        XCTAssertTrue(d.words.contains("== January budget ==\nSHEET: Budget"))
        XCTAssertNil(d.short)
        // The first can be taken out, and what was said stays.
        var said = d
        said.note = "New numbers"; said.projects = ["Orion", "Lyra"]
        let left = said.without(said.id)
        XCTAssertEqual(left.all.map(\.name), ["January budget"])
        XCTAssertEqual(left.note, "New numbers")
        XCTAssertEqual(left.projects, ["Orion", "Lyra"])
        XCTAssertEqual(left.words, "SHEET: Budget\nOrion | 14200")
        XCTAssertEqual(left.without(left.id).all.count, 1)
    }

    func testItSuggestsEveryProjectItNames() {
        let names = [(project: "Orion", also: [String]()), (project: "Lyra", also: []), (project: "Vega", also: [])]
        XCTAssertEqual(sheet().likelyAll(names), ["Orion", "Lyra"])
        XCTAssertEqual(GiveDraft.words("Nothing").likelyAll(names), [])
    }

    func testItCountsForEveryProjectPickedAndOlderFilesLoad() throws {
        var m = Meeting.new()
        m.project = "Orion"
        m.given = Given(kind: .file, projects: ["Orion", "Lyra", "Vega", "Nova"], parts: [.init(name: "January budget", kind: .file, detail: "Excel, 1 sheet")])
        XCTAssertEqual(MeetingLibrary.projects(of: m), ["Orion", "Lyra", "Vega", "Nova"])
        XCTAssertEqual(try JSONDecoder().decode(Meeting.self, from: JSONEncoder().encode(m)).given, m.given)
        XCTAssertNil(try JSONDecoder().decode(Given.self, from: Data(#"{"kind":"email"}"#.utf8)).projects)
        XCTAssertTrue(GivenPrompt.summaryIntro(m.given!).contains("Orion, Lyra, Vega, Nova"))
    }

    func testWhatsAddedLaterStaysWithItAndIsListedOnce() {
        var a = Meeting.new(), b = Meeting.new()
        a.startedAt = Date(timeIntervalSince1970: 1_798_000_000); b.startedAt = a.startedAt.addingTimeInterval(3600)
        a.project = "Orion"; b.project = "Orion"
        a.given = Given(kind: .file); b.given = Given(kind: .email, with: a.id)
        let same: (String) -> Bool = { $0 == "Orion" }
        XCTAssertEqual(GivenGroup.members(b, in: [b, a]).map(\.id), [a.id, b.id])
        XCTAssertEqual(GivenGroup.documents(for: "Orion", matches: same, in: [b, a]).map(\.id), [a.id])
        // Without its first, the later one stands by itself.
        a.deletedAt = Date()
        XCTAssertEqual(GivenGroup.documents(for: "Orion", matches: same, in: [b, a]).map(\.id), [b.id])
        a.given?.projects = ["Orion", "Lyra"]
        XCTAssertEqual(GivenGroup.under(a, besides: same, day: "Today"), "Today. Also for Lyra")
    }

    func testAPullCountsOnlyAfterRestingAtTheTop() {
        let t = Date(timeIntervalSince1970: 1_798_000_000)
        var g = PullGate()
        XCTAssertTrue(g.rested(now: t))
        g.moved(to: 300, now: t)
        g.moved(to: -40, now: t.addingTimeInterval(1))
        XCTAssertFalse(g.rested(now: t.addingTimeInterval(1.3)))
        g.moved(to: 0, now: t.addingTimeInterval(1.4))
        XCTAssertTrue(g.rested(now: t.addingTimeInterval(2.2)))
    }

    func testAnItemOnTodayIsAlwaysNamedAndNoWordIsLeftHanging() {
        var m = Matter(id: "a", project: "Orion", title: "Orion is stuck on the load test", line: "It was due Monday. The load test plan waits on it.")
        XCTAssertFalse(NewsLine.stands(m))
        m.line = "The load test was due Monday."
        XCTAssertTrue(NewsLine.stands(m))
        XCTAssertEqual(ProjectLine.title("Monitoring in place before the first users, around January 4"), "Monitoring in place before the first users")
        XCTAssertEqual(ProjectLine.title("Cutover by January 26"), "Cutover")
        XCTAssertEqual(ProjectLine.title("What the pilot is for"), "What the pilot is for")
    }
}

import XCTest
@testable import RecapLaps

final class OldMeetingsTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_790_000_000)
    private func say(_ s: Double, _ e: Double, _ t: String = "Some words about ORION", who: String = "Speaker 1") -> OldRecording.Speech { .init(s: s, e: e, w: who, t: t) }
    private func talk(_ from: Double, _ to: Double) -> [OldRecording.Speech] { stride(from: from, to: to, by: 30).map { say($0, min($0 + 28, to)) } }
    private func rec(_ speech: [OldRecording.Speech], title: String = "Design sync", summary: String? = nil) -> OldRecording {
        OldRecording(id: "r1", title: title, start: start, seconds: speech.last?.e ?? 0, speech: speech, summary: summary)
    }
    private func event(_ title: String, at: Double, minutes: Double = 30) -> UpcomingMeeting {
        UpcomingMeeting(title: title, start: start.addingTimeInterval(at), end: start.addingTimeInterval(at + minutes * 60), people: 1, attendees: [])
    }

    func testReadsTheFileAndRefusesOthers() throws {
        let f = #"{"kind":"jonas-old-meetings","version":1,"from":"Plaud","meetings":[{"id":"a","title":"Design sync","start":"2026-10-13T17:03:00Z","seconds":60,"speech":[{"s":0,"e":5,"w":"Speaker 1","t":"Hello"}],"summary":"Short."},{"id":"b","title":"Empty","start":"2026-10-14T17:03:00Z","seconds":60,"speech":[]}]}"#
        let read = try OldMeetingsFile.read(Data(f.utf8))
        XCTAssertEqual(read.meetings.map(\.id), ["a"], "one with no words and no summary has nothing to bring")
        XCTAssertThrowsError(try OldMeetingsFile.read(Data("{}".utf8)))
        XCTAssertThrowsError(try OldMeetingsFile.read(Data(f.replacingOccurrences(of: "\"version\":1", with: "\"version\":2").utf8)))
    }

    func testALongSilenceSplitsAndAShortOneDoesNot() {
        let p = OldPlan.plan(rec(talk(0, 2400) + talk(2760, 5000)))
        XCTAssertEqual(p.parts.count, 2)
        XCTAssertEqual(p.parts[1].from, 2760)
        XCTAssertEqual(p.parts[1].title, "Design sync, part 2")
        XCTAssertEqual(OldPlan.plan(rec(talk(0, 2400) + talk(2580, 5000))).parts.count, 1, "3 minutes of quiet alone is a pause")
    }

    func testAGoodbyeOrANewCalendarMeetingNeedsLessQuiet() {
        let bye = OldPlan.plan(rec(talk(0, 2400) + [say(2405, 2410, "Thanks everyone, bye.")] + talk(2590, 5000)))
        XCTAssertEqual(bye.parts.count, 2)
        XCTAssertTrue(bye.parts[1].why.contains("goodbye"))
        let cal = OldPlan.plan(rec(talk(0, 2400) + talk(2460, 5000)), calendar: [event("Vendor call", at: 2400)])
        XCTAssertEqual(cal.parts.map(\.title), ["Design sync", "Vendor call"])
    }

    func testJoinAndKeepWhole() {
        var p = OldPlan.plan(rec(talk(0, 2400) + talk(2760, 5000) + talk(5400, 7600)))
        XCTAssertEqual(p.parts.count, 3)
        p.join(p.parts[1].id)
        XCTAssertEqual(p.parts.count, 2)
        XCTAssertEqual(p.parts[0].to, p.parts[1].from - 400, accuracy: 30)
        p.keepWhole()
        XCTAssertEqual(p.parts.count, 1)
        XCTAssertEqual(p.parts[0].from, 0)
    }

    func testTheRecorderLeftOnStaysOut() {
        let after = [say(2800, 2803, "Where did I put that?"), say(3400, 3402, "Oh well."), say(4200, 4203, "Come on.")]
        var p = OldPlan.plan(rec(talk(0, 2400).map { var s = $0; s.t = "We need the CAB approval before the ORION cutover, so who writes it up, and by when, and for whom"; return s } + after))
        XCTAssertEqual(p.parts.map(\.on).first, true)
        XCTAssertFalse(p.parts.dropFirst().contains(where: \.on))
        XCTAssertEqual(p.meetings(from: "Plaud", me: "").count, 1)
        XCTAssertFalse(p.meetings(from: "Plaud", me: "")[0].laps.contains { $0.transcript.contains("Oh well") })
        p.parts[1].on = true
        XCTAssertEqual(p.meetings(from: "Plaud", me: "").count, 2, "the user has the last word")
    }

    func testMeetingsKeepTheirDayWordsAndSummary() {
        let p = OldPlan.plan(rec(talk(0, 2400) + talk(2760, 5000), summary: "The design."))
        let m = p.meetings(from: "Plaud", me: "")
        XCTAssertEqual(m.count, 2)
        XCTAssertEqual(m[0].startedAt, start)
        XCTAssertEqual(m[1].startedAt, start.addingTimeInterval(2760))
        XCTAssertEqual(m[0].laps.flatMap { $0.pieces ?? [] }.count + m[1].laps.flatMap { $0.pieces ?? [] }.count, talk(0, 2400).count + talk(2760, 5000).count, "no words are lost or said twice")
        XCTAssertTrue(m[1].summary?.contains("whole recording") == true)
        XCTAssertEqual(m[0].cameFrom, "Plaud")
        XCTAssertNil(m[0].actions, "old actions never land on a list")
        XCTAssertEqual(m[0].laps[0].said?.first, "Voice 1")
        XCTAssertEqual(p.meetings(from: "Plaud", me: "").map(\.id), m.map(\.id), "the same file twice adds nothing twice")
        XCTAssertNotEqual(m[0].id, m[1].id)
    }

    func testATitleThatIsOnlyADateTakesTheCalendarName() {
        XCTAssertTrue(OldPlan.isJustADate("2026-12-22 13:01:55"))
        XCTAssertFalse(OldPlan.isJustADate("12-22 Planning"))
        XCTAssertEqual(OldPlan.plan(rec(talk(0, 900), title: "2026-12-22 13:01:55"), calendar: [event("Vendor call", at: 60)]).parts[0].title, "Vendor call")
    }

    func testTheProjectIsTheOneSpokenOfMost() {
        let names = [(project: "ORION", also: ["Night move"]), (project: "LYRA", also: [String]())]
        let m = OldPlan.plan(rec(talk(0, 900))).meetings(from: "Plaud", me: "")[0]
        XCTAssertEqual(OldMeetings.project(m, names: names), "ORION")
        var once = m; once.laps = []; once.summary = "LYRA once"; once.title = "Check-in"
        XCTAssertNil(OldMeetings.project(once, names: names))
        once.title = "LYRA check-in"
        XCTAssertEqual(OldMeetings.project(once, names: names), "LYRA")
    }

    func testAnOlderMeetingFileStillLoads() throws {
        let m = Meeting.new(startedAt: start)
        let data = try JSONEncoder().encode(m)
        XCTAssertNil(try JSONDecoder().decode(Meeting.self, from: data).cameFrom)
    }

    @MainActor func testBringingInTwiceAddsOnceAndUndoTakesThemOut() {
        let store = MeetingStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        let plans = [OldPlan.plan(rec(talk(0, 2400) + talk(2760, 5000), summary: "The design."))]
        XCTAssertEqual(store.bringIn(plans, from: "Plaud").count, 2)
        XCTAssertEqual(store.bringIn(plans, from: "Plaud").count, 0)
        XCTAssertEqual(store.keptMeetings.count, 2)
        UndoCenter.shared.undoLatest()
        XCTAssertEqual(store.keptMeetings.count, 0)
    }
}

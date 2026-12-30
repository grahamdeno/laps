import XCTest
@testable import RecapLaps

final class FixTests0621: XCTestCase {
    func testAQuickBriefDoesntThinkFirst() throws {
        var r = BriefRequest(instructions: "i", background: "b", meetingSoFar: "m", ask: "a", maxTokens: 100)
        func body(_ m: BriefModel) throws -> [String: Any] { try JSONSerialization.jsonObject(with: ClaudeClient(apiKey: "k", model: m.rawValue).makeRequest(r).httpBody!) as! [String: Any] }
        XCTAssertNil(try body(.standard)["thinking"])
        r.quick = true
        XCTAssertEqual((try body(.standard)["thinking"] as? [String: String]) ?? [:], ["type": "between_tools"])
        XCTAssertEqual((try body(.fast)["thinking"] as? [String: String]) ?? [:], ["type": "disabled"])
        // Opus refuses to have its thinking turned off.
        XCTAssertNil(try body(.deep)["thinking"])
        XCTAssertEqual((try body(.deep)["output_config"] as? [String: String]) ?? [:], ["effort": "low"])
    }

    func testABriefStillBeingWrittenIsReadable() {
        let part = #"{"what": "The copy moves records to the new system.", "stands": "Not started", "value": ["Ask who"#
        let d = BriefJSON.parse(part)
        XCTAssertEqual(d?.what, "The copy moves records to the new system.")
        XCTAssertEqual(d?.stands, "Not started")
    }

    func testPaceIsKeptAndSaid() {
        let d = UserDefaults(suiteName: "pace-\(UUID())")!
        XCTAssertNil(BriefPace.words(BriefPace.all(d)))
        for n in 1...70 { BriefPace.add(.init(at: Date(), sent: 0.2, first: 3, done: Double(n % 10 + 1), size: 10, model: "m"), d) }
        XCTAssertEqual(BriefPace.all(d).count, BriefPace.kept)
        XCTAssertTrue(BriefPace.words(BriefPace.all(d))!.contains("about 3 seconds"))
    }

    func testTheNearestMeetingIsOfferedFirst() {
        let now = Date()
        func m(_ t: String, _ from: Double, _ to: Double) -> UpcomingMeeting { .init(title: t, start: now.addingTimeInterval(from * 60), end: now.addingTimeInterval(to * 60), people: 2) }
        let list = CalendarNames.choices([m("Lyra review", -240, -200), m("Orion sync", -5, 25), m("Vega planning", 40, 70), m("Orion sync", 300, 330)], near: now, title: "Standup")
        XCTAssertEqual(list.map(\.title), ["Orion sync", "Vega planning", "Lyra review"])
        XCTAssertFalse(CalendarNames.choices(list, near: now, title: "Orion sync").contains { $0.title == "Orion sync" })
    }

    func testTheNameCrossesToTheOtherDevice() {
        let m = LinkMessage.named("Orion sync", Date(timeIntervalSince1970: 1_000))
        XCTAssertEqual(LinkMessage.encode(m).flatMap(LinkMessage.decode), m)
    }

    @MainActor func testWhatWasReadIsSaid() {
        XCTAssertEqual(OldMeetingReader.words(.init(read: 12, projects: ["Orion", "Lyra"], decisions: 8)), "12 meetings are read into Orion and Lyra, with 8 decisions.")
        XCTAssertEqual(OldMeetingReader.words(.init(read: 1, projects: [], decisions: 0)), "1 meeting is read.")
    }
}

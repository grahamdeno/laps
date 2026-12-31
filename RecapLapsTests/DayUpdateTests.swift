import XCTest
@testable import RecapLaps

final class DayUpdateTests: XCTestCase {
    private func matter(_ kind: String, _ id: String, _ title: String) -> Matter {
        let r = [Matter.Ref(kind: kind, id: id, project: "Orion")]
        var m = Matter(id: Matter.id(r), title: title)
        m.refs = r; m.project = "Orion"
        return m
    }

    func testAMeetingChangesOnlyWhatItTouched() {
        let made = Date(timeIntervalSince1970: 1_798_000_000), now = made.addingTimeInterval(4 * 3600), id = UUID()
        var run = DayRun(); run.madeAt = made
        run.matters = [matter("date", "a", "Ask for access"), matter("action", "b", "Send the list"), matter("risk", "c", "Name an owner")]
        let u = DayUpdate(gone: ["m-action-b"], matters: [matter("risk", "c", "Agree the owner"), matter("date", "d", "Move the demo")], changed: ["The demo moved."])
        let r = u.on(run, after: "Standup", meetings: [id], now: now)
        XCTAssertEqual(r.matters.map(\.title), ["Ask for access", "Move the demo", "Agree the owner"])
        XCTAssertEqual(r.madeAt, made)
        XCTAssertEqual(r.asOf, now)
        XCTAssertEqual(r.covered, [id])
        XCTAssertEqual(r.updatedAfter, "Standup")
    }

    func testWhatWasDealtWithStaysAwayUnlessAMeetingBringsItBack() {
        let made = Date(timeIntervalSince1970: 1_798_000_000)
        var run = DayRun(); run.madeAt = made
        run.matters = [matter("date", "a", "Ask"), matter("action", "b", "Send")]
        var a = MatterMark(id: "m-date-a", state: "done"), b = MatterMark(id: "m-action-b", state: "done")
        a.at = made.addingTimeInterval(60); b.at = made.addingTimeInterval(60)
        let r = DayUpdate(matters: [matter("action", "b", "Send it again")]).on(run, after: "Standup", meetings: [UUID()], now: made.addingTimeInterval(3600))
        XCTAssertEqual(DayRules.live(r, marks: [a, b], today: "2026-12-31", now: made.addingTimeInterval(3700), open: { _ in true }).map(\.title), ["Send it again"])
    }

    func testItWaitsForTheUserOrHalfAnHour() {
        let end = Date(timeIntervalSince1970: 1_798_000_000), id = UUID()
        XCTAssertTrue(DayUpdate.ready((id, end, true), now: end))
        XCTAssertFalse(DayUpdate.ready((id, end, false), now: end.addingTimeInterval(1700)))
        XCTAssertTrue(DayUpdate.ready((id, end, false), now: end.addingTimeInterval(1800)))
    }

    func testTheEveningStillReadsEverything() {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "UTC")!
        func at(_ h: Int) -> Date { cal.date(from: DateComponents(year: 2026, month: 12, day: 31, hour: h))! }
        XCTAssertFalse(DayRules.isDue(last: at(7), tried: at(7), fresh: false, today: 1, now: at(11), updated: true, calendar: cal))
        XCTAssertFalse(DayRules.isDue(last: at(7), tried: at(7), fresh: false, today: 1, now: at(14), updated: true, calendar: cal))
        XCTAssertTrue(DayRules.isDue(last: at(9), tried: at(9), fresh: false, today: 1, now: at(17), updated: true, calendar: cal))
        XCTAssertFalse(DayRules.isDue(last: at(17), tried: at(17), fresh: false, today: 2, now: at(19), updated: true, calendar: cal))
    }

    func testTwoDevicesKeepEveryMeeting() {
        let x = UUID(), y = UUID()
        var a = DayRun(); a.updatedAt = Date(); a.updatedAfter = "Later"; a.covered = [x]
        var b = a; b.updatedAt = Date().addingTimeInterval(-60); b.updatedAfter = "Earlier"; b.covered = [y]
        XCTAssertEqual(DayRun.both(b, a).updatedAfter, "Later")
        XCTAssertEqual(Set(DayRun.both(a, b).covered ?? []), [x, y])
    }

    func testTheReplyIsChecked() {
        var f = DayFacts(); f.refs["A1"] = .init(kind: "action", id: "b", project: "Orion"); f.projects[MeetingLibrary.key("Orion")] = "Orion"
        let u = DayPrompt.readUpdate(#"{"gone": ["T1", "T9"], "matters": [{"refs": ["A1"], "title": "Send the list"}, {"refs": ["Z4"], "title": "Made up"}], "changed": ["It moved."]}"#, now: ["T1": "m-date-a"], facts: f, book: JiraBook(), known: [])
        XCTAssertEqual(u?.gone, ["m-date-a"])
        XCTAssertEqual(u?.matters.map(\.title), ["Send the list"])
        XCTAssertNil(DayPrompt.readUpdate("no", now: [:], facts: f, book: JiraBook(), known: []))
    }
}

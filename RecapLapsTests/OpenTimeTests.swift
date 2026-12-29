import XCTest
@testable import RecapLaps

/// 0.39: what goes into the calendar's form. Made-up people and work.
final class OpenTimeTests: XCTestCase {
    private var cal: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "America/New_York")!; return c }
    private func at(_ m: Int, _ d: Int, _ h: Int, _ min: Int = 0, y: Int = 2026) -> Date { cal.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))! }
    private func put(_ when: String?) -> CalendarPut { var d = MailDraft(kind: .meeting, subject: "Copy test"); d.length = "30 minutes"; d.when = when; return CalendarPut(d) }

    func testLengthsAndRepeats() {
        XCTAssertEqual(OpenTime.minutes("30 minutes"), 30)
        XCTAssertEqual(OpenTime.minutes("1 hour"), 60)
        XCTAssertEqual(OpenTime.minutes("1.5 hours"), 90)
        XCTAssertEqual(OpenTime.minutes("half an hour"), 30)
        XCTAssertEqual(OpenTime.minutes("an hour"), 60)
        XCTAssertEqual(OpenTime.minutes(nil), 30)
        XCTAssertEqual(OpenTime.weeks("every 2 weeks"), 2)
        XCTAssertEqual(OpenTime.weeks("Biweekly"), 2)
        XCTAssertEqual(OpenTime.weeks("every other week"), 2)
        XCTAssertEqual(OpenTime.weeks("weekly"), 1)
        XCTAssertNil(OpenTime.weeks(nil))
    }

    func testTheFirstOpenTimeSkipsWhatsBusy() {
        // Monday, 8 am, with a meeting from 9 to 10:15.
        let busy = [DateInterval(start: at(12, 28, 9), end: at(12, 28, 10, 15))]
        XCTAssertEqual(OpenTime.first(30, busy: busy, now: at(12, 28, 8), calendar: cal), at(12, 28, 10, 30))
        XCTAssertEqual(OpenTime.first(60, busy: [], now: at(12, 28, 15, 40), calendar: cal), at(12, 29, 9), "nothing left today")
        XCTAssertEqual(OpenTime.first(30, busy: [], now: at(1, 1, 17, y: 2027), calendar: cal), at(1, 4, 9, y: 2027), "not on a weekend")
    }

    func testTheUsersOwnTimeWins() {
        let now = at(12, 28, 14, 30)
        XCTAssertEqual(OpenTime.start(put("Thursday at 2"), busy: [DateInterval(start: at(12, 31, 14), end: at(12, 31, 15))], now: now, calendar: cal), at(12, 31, 14))
        XCTAssertEqual(OpenTime.start(put("tomorrow at 10:30 am"), busy: [], now: now, calendar: cal), at(12, 29, 10, 30))
        XCTAssertEqual(OpenTime.start(put("Thursday"), busy: [DateInterval(start: at(12, 31, 9), end: at(12, 31, 11))], now: now, calendar: cal), at(12, 31, 11))
        XCTAssertEqual(OpenTime.start(put(nil), busy: [], now: now, calendar: cal), at(12, 28, 15, 30))
        XCTAssertEqual(OpenTime.clock("2 pm")?.hour, 14)
        XCTAssertEqual(OpenTime.clock("at 9")?.hour, 9)
        XCTAssertNil(OpenTime.clock("Jan 5"))
    }

    func testTheReplyCarriesRepeatsAndWhen() {
        let d = ActionChatReply.parse("Here it is.\n\nDRAFT MEETING\nTITLE: Check-in\nLENGTH: 30 minutes\nREPEATS: every 2 weeks\nWHO: Dana Reyes\nPURPOSE: Keep work balanced.\nAGENDA:\n- Updates\nEND DRAFT").draft
        XCTAssertEqual(d?.repeats, "every 2 weeks")
        XCTAssertNil(d?.when)
        XCTAssertEqual(d.map { CalendarPut($0).everyWeeks }, 2)
        XCTAssertEqual(d.map { CalendarPut($0).notes }, "Keep work balanced.\n\nAgenda:\n- Updates")
        let old = try? JSONDecoder().decode(MailDraft.self, from: Data(#"{"kind":"meeting","to":[],"subject":"A","body":""}"#.utf8))
        XCTAssertNotNil(old, "one kept before 0.39 still opens")
    }

    func testTheMacsEventFile() {
        var p = put(nil); p.title = "Fix, or replace; it"; p.everyWeeks = 2
        let t = EventFile.text(p, start: at(12, 31, 14))
        XCTAssertTrue(t.contains("DTSTART:20261231T190000Z\r\n"))
        XCTAssertTrue(t.contains("DTEND:20261231T193000Z\r\n"))
        XCTAssertTrue(t.contains("SUMMARY:Fix\\, or replace\\; it\r\n"))
        XCTAssertTrue(t.contains("RRULE:FREQ=WEEKLY;INTERVAL=2\r\n"))
    }

    // MARK: 0.44: the file for Outlook

    func testLongLinesAreFoldedAndNamesAreSafe() {
        var d = MailDraft(kind: .meeting, subject: "Fix/replace: the copy test?")
        d.length = "30 minutes"
        d.purpose = String(repeating: "Choose what to do about the caf\u{e9} system. ", count: 6)
        let t = EventFile.text(CalendarPut(d), start: at(12, 31, 14))
        XCTAssertTrue(t.contains("METHOD:PUBLISH"))
        XCTAssertTrue(t.components(separatedBy: "\r\n").allSatisfy { $0.utf8.count <= 75 })
        XCTAssertTrue(t.replacingOccurrences(of: "\r\n ", with: "").contains(d.purpose?.trimmingCharacters(in: .whitespaces) ?? "?"))
        XCTAssertFalse(t.contains("ATTENDEE"))
        XCTAssertEqual(EventFile.name("Fix/replace: the copy test?"), "Fix replace the copy test.ics")
        XCTAssertEqual(EventFile.name("??"), "Meeting.ics")
    }

    @MainActor
    func testTheFileIsWritten() throws {
        var d = MailDraft(kind: .meeting, subject: "Copy test")
        d.length = "30 minutes"
        let f = PutOnCalendar.file(d)
        XCTAssertEqual(f.files.map(\.lastPathComponent), ["Copy test.ics"])
        XCTAssertTrue(try String(contentsOf: f.files[0], encoding: .utf8).contains("SUMMARY:Copy test"))
        XCTAssertTrue(f.note.hasPrefix("Open the attached file in Outlook"))
    }
}

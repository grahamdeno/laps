import XCTest
@testable import RecapLaps

final class UsageTests: XCTestCase {
    private var cal: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "America/New_York")!; return c }
    private func at(_ y: Int, _ m: Int, _ d: Int) -> Date { cal.date(from: DateComponents(year: y, month: m, day: d, hour: 12))! }

    func testTokensAreReadFromAWholeReply() {
        let data = Data(#"{"content":[],"usage":{"input_tokens":100,"output_tokens":50,"cache_read_input_tokens":2000,"cache_creation_input_tokens":300,"cache_creation":{"ephemeral_5m_input_tokens":100,"ephemeral_1h_input_tokens":200}}}"#.utf8)
        let t = UsageTokens.of(data)
        XCTAssertEqual(t, UsageTokens(input: 100, output: 50, cacheRead: 2000, written5: 100, written60: 200))
        XCTAssertEqual(t?.read, 2400)
        XCTAssertNil(UsageTokens.of(Data(#"{"error":{"message":"busy"}}"#.utf8)))
    }

    func testTokensAreReadAsAReplyArrives() throws {
        var r = StreamedReply()
        _ = try r.take(#"data: {"type":"message_start","message":{"usage":{"input_tokens":900,"output_tokens":1}}}"#)
        XCTAssertEqual(r.usage?.read, 900)
        _ = try r.take(#"data: {"type":"message_delta","delta":{"stop_reason":"end_turn"},"usage":{"output_tokens":240}}"#)
        XCTAssertEqual(r.usage, UsageTokens(input: 900, output: 240))
    }

    func testDollarsFollowThePublishedPrices() {
        // Opus: $4 in, $20 out for a million.
        let o = UsagePrice.micros(UsageTokens(input: 1_000_000, output: 100_000), model: "claude-opus-5-5")
        XCTAssertEqual(o.read, 4_000_000); XCTAssertEqual(o.written, 2_000_000)
        // What's kept costs a quarter more for five minutes and double for an hour, and reading it again a twentieth.
        let s = UsagePrice.micros(UsageTokens(cacheRead: 1_000_000, written5: 1_000_000, written60: 1_000_000), model: "claude-sonnet-5-5")
        XCTAssertEqual(s.read, 100_000 + 2_500_000 + 4_000_000)
        XCTAssertEqual(UsagePrice.micros(UsageTokens(input: 100_000), model: "claude-haiku-5-5").read, 10_000)
        XCTAssertEqual(UsagePrice.micros(UsageTokens(input: 200_000), model: "claude-haiku-5-5").read, 100_000)
    }

    func testCallsAreCountedUnderWhatTheyWereFor() {
        XCTAssertEqual(UsageJob.from("RecapLaps/DayWorker.swift"), .day)
        XCTAssertEqual(UsageJob.from("RecapLaps/AppLookup.swift").group, .ask)
        XCTAssertEqual(UsageJob.from("RecapLaps/SomethingNew.swift"), .other)
    }

    func testAddingAndTrimming() {
        var f = UsageFile()
        let m = UUID()
        f.add(UsageRow(day: "2026-12-30", job: "brief", meeting: m, times: 1, read: 10, readCost: 5))
        f.add(UsageRow(day: "2026-12-30", job: "brief", meeting: m, times: 1, read: 20, readCost: 7))
        XCTAssertEqual(f.rows.count, 1)
        XCTAssertEqual(f.rows[0].times, 2); XCTAssertEqual(f.rows[0].cost, 12)
        f.add(UsageRow(day: "2026-08-11", job: "brief", meeting: m, times: 1, readCost: 3))
        f.add(UsageRow(day: "2026-08-20", job: "brief", times: 1, readCost: 4))
        f.add(UsageRow(day: "2025-08-20", job: "brief", times: 1, readCost: 4))
        let t = f.trimmed(now: at(2026, 12, 30), calendar: cal)
        XCTAssertEqual(t.rows.map(\.day).sorted(), ["2026-08-01", "2026-12-30"])
        XCTAssertEqual(t.rows.first { $0.day == "2026-08-01" }?.cost, 7)
        XCTAssertNil(t.rows.first { $0.day == "2026-08-01" }?.meeting)
        XCTAssertEqual(t.trimmed(now: at(2026, 12, 30), calendar: cal), t)
    }

    func testLastMonthIsComparedOnlyWhenItWasCountedFromItsStart() {
        let now = at(2026, 12, 10)
        var b = UsageBook(rows: [UsageRow(day: "2026-12-05", job: "day", readCost: 10), UsageRow(day: "2026-11-05", job: "day", readCost: 4), UsageRow(day: "2026-11-25", job: "day", readCost: 50)])
        XCTAssertNil(b.sinceLastMonth(now: now, calendar: cal))
        b.rows.append(UsageRow(day: "2026-11-01", job: "day", readCost: 1))
        XCTAssertEqual(b.sinceLastMonth(now: now, calendar: cal), 5)
        XCTAssertEqual(b.pace(now: now, calendar: cal), 31)
        XCTAssertNil(b.pace(now: at(2026, 12, 2), calendar: cal))
    }

    func testAnAmountIsReadFromPlainWords() {
        XCTAssertEqual(UsageWords.amount("Tell me at $25"), 25)
        XCTAssertEqual(UsageWords.amount("let me know when it passes 40 dollars"), 40)
        XCTAssertEqual(UsageWords.amount("30"), 30)
        XCTAssertEqual(UsageWords.amount("tell me at $1,200"), 1200)
        XCTAssertNil(UsageWords.amount("why was Tuesday so high"))
        XCTAssertNil(UsageWords.amount("move the date to January 20"))
        XCTAssertNil(UsageWords.amount("tell me at 20 or 30"))
    }

    func testTheWords() {
        XCTAssertEqual(UsageWords.money(18_400_000), "$18.40")
        XCTAssertEqual(UsageWords.said(480_000), "48 cents")
        XCTAssertEqual(UsageWords.said(2_300_000), "$2.30")
        XCTAssertEqual(UsageWords.tokens(4_200_000), "4.2 million")
        XCTAssertEqual(UsageWords.tokens(1_000_000), "1 million")
        XCTAssertEqual(UsageWords.tokens(165_300), "165,000")
        XCTAssertEqual(UsageTold.next(25, cost: 25_400_000), 35)
        XCTAssertEqual(UsageTold.next(25, cost: 61_000_000), 65)
    }

    func testTheDayWaitsForSomethingNewOnlyWhenAsked() {
        let now = cal.date(from: DateComponents(year: 2026, month: 12, day: 30, hour: 8))!, last = now.addingTimeInterval(-24 * 3600)
        XCTAssertTrue(DayRules.isDue(last: last, tried: nil, fresh: false, today: 0, now: now, calendar: cal))
        XCTAssertFalse(DayRules.isDue(last: last, tried: nil, fresh: false, today: 0, now: now, onlyNew: true, calendar: cal))
        XCTAssertTrue(DayRules.isDue(last: last, tried: nil, fresh: true, today: 0, now: now, onlyNew: true, calendar: cal))
        XCTAssertTrue(DayRules.isDue(last: nil, tried: nil, fresh: false, today: 0, now: now, onlyNew: true, calendar: cal))
    }

    @MainActor func testCountsAreKeptAndEachDeviceHasItsOwnFile() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let one = UserDefaults(suiteName: UUID().uuidString)!, two = UserDefaults(suiteName: UUID().uuidString)!
        let today = UsageBook.day(Date())
        let a = UsageLog(keep: one)
        // Counted before the folder is known, then kept.
        a.add(UsageRow(day: today, job: "ask", times: 1, readCost: 3_000_000))
        a.read(dir)
        a.finishWriting()
        let b = UsageLog(keep: two)
        b.read(dir)
        XCTAssertEqual(b.book.cost, 3_000_000)
        b.add(UsageRow(day: today, job: "ask", times: 1, readCost: 2_500_000))
        b.tell(at: 5)
        b.finishWriting()
        a.read(dir)
        XCTAssertEqual(a.book.cost, 5_500_000)
        XCTAssertEqual(a.passed(Date()), 5)
        a.ok(5, Date())
        XCTAssertNil(a.passed(Date()))
        a.finishWriting()
        // The app opened again.
        let again = UsageLog(keep: one)
        again.read(dir)
        XCTAssertEqual(again.book.cost, 5_500_000)
        XCTAssertNil(again.passed(Date()))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: dir.path).filter { $0.hasPrefix("usage-") }.count, 2)
    }

    @MainActor func testAFileThatCantBeReadIsNeverWrittenOver() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let keep = UserDefaults(suiteName: UUID().uuidString)!
        keep.set("ONE", forKey: "usageDevice")
        let url = dir.appendingPathComponent("usage-ONE.json"), bad = Data("not this".utf8)
        try bad.write(to: url)
        let log = UsageLog(keep: keep)
        log.read(dir)
        log.add(UsageRow(day: UsageBook.day(Date()), job: "ask", times: 1, readCost: 1))
        log.finishWriting()
        XCTAssertEqual(try Data(contentsOf: url), bad)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: dir.path).filter { $0.hasPrefix("usage-") }.count, 2)
    }
}

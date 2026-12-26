import XCTest
@testable import RecapLaps

/// 0.18: thumbs, rules, quick checks and history. Everything here is made up.
final class LearnedTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_798_000_000)
    private let day: TimeInterval = 86_400

    private func source(_ at: Date, _ title: String = "Sync") -> ProjectStatus.Source { .init(meetingID: UUID(), meetingTitle: title, date: at, heard: "words") }
    private func item(_ text: String, _ kind: ProjectStatus.Kind = .milestone, at: Date? = nil) -> ProjectStatus.Item {
        .init(id: UUID(), kind: kind, text: text, heardCount: 1, confirmed: true, closed: false, sources: [source(at ?? t0)], updatedAt: at ?? t0)
    }
    private func page(_ items: [ProjectStatus.Item]) -> ProjectStatus {
        var p = ProjectStatus(name: "ORION", updatedAt: t0)
        p.items = items
        p.lastMeetingDate = t0
        return p
    }
    private func update(_ changes: [StatusBook.Update.Change]) -> StatusBook.Update { .init(level: nil, note: nil, changes: changes, gaps: []) }

    // MARK: Words

    func testASwappedWordIsNoticed() {
        let c = PhraseChange.between("Send the list to the vendor on time", "Send the list to Northwind on time")
        XCTAssertEqual(c?.from, "the vendor")
        XCTAssertEqual(c?.to, "Northwind")
    }

    func testDatesAndNewSentencesAreNotWords() {
        XCTAssertNil(PhraseChange.between("Send the list by Friday", "Send the list by Monday"))
        XCTAssertNil(PhraseChange.between("Cutover is Jan 9", "Cutover is Jan 15"))
        XCTAssertNil(PhraseChange.between("Send the list", "Ask Dana who owns the rollback plan"))
        XCTAssertNil(PhraseChange.between("Send the list", "Send the list"))
        XCTAssertNil(PhraseChange.between("Send the list today", "Send the list"))
    }

    private func words(_ n: Int, project: String? = "ORION") -> [Correction] {
        (0..<n).map { Correction(kind: .words, place: UUID(), from: "the vendor", to: "Northwind", project: project, at: t0 + Double($0)) }
    }

    func testThreeOfTheSameAskForARule() {
        var b = LearnedBook()
        b.corrections = words(2)
        XCTAssertTrue(RuleIdea.find(b).isEmpty)
        b.corrections = words(3)
        let r = RuleIdea.find(b)
        XCTAssertEqual(r.count, 1)
        XCTAssertEqual(r.first?.project, "ORION")
        XCTAssertTrue(r.first?.rule.contains("Northwind") == true)
        // Taken back in one place: it isn't three any more.
        let gone = b.corrections[0].place
        XCTAssertTrue(RuleIdea.find(b, stands: { $0.place != gone }).isEmpty)
        // No means no.
        b.settle("rule:" + r[0].key)
        XCTAssertTrue(RuleIdea.find(b).isEmpty)
    }

    // MARK: Thumbs

    func testGreatPiecesAreExamplesOfTheirKind() {
        var b = LearnedBook()
        XCTAssertEqual(b.styleText("brief"), "")
        b.thumbs = [Thumb(up: true, kind: "brief", target: "a", reasons: ["Short"], text: "A short brief."), Thumb(up: false, kind: "summary", target: "b", reasons: ["Too long"], text: "A long one.")]
        let t = b.styleText("brief")
        XCTAssertTrue(t.contains("A short brief."))
        XCTAssertTrue(t.contains("too long (1)"))
        XCTAssertFalse(t.contains("A long one."))
        XCTAssertFalse(b.styleText("summary").contains("A short brief."))
    }

    func testWhatWasWrongStaysWithItsMeeting() {
        let m = UUID()
        var b = LearnedBook()
        b.thumbs = [Thumb(up: false, kind: "brief", target: "a", reasons: [Thumb.notTrue], note: "One day, not two", text: "Marcus wants two days.", meetingID: m)]
        XCTAssertTrue(b.correctionsText(m).contains("One day, not two"))
        XCTAssertEqual(b.correctionsText(UUID()), "")
        b.forget(m)
        XCTAssertTrue(b.thumbs.isEmpty)
    }

    // MARK: The file

    func testTwoDevicesJoin() {
        var base = LearnedBook()
        base.count(kept: 2, not: 0, device: "a", now: t0)
        var mine = base, theirs = base
        mine.count(kept: 3, not: 1, device: "a", now: t0)
        mine.thumbs = [Thumb(up: true, kind: "brief", target: "x", text: "X", at: t0)]
        theirs.count(kept: 1, not: 0, device: "b", now: t0)
        theirs.thumbs = [Thumb(up: false, kind: "brief", target: "y", text: "Y", at: t0)]
        let m = LearnedBook.merge(mine: mine, theirs: theirs, base: base)
        XCTAssertEqual(m.thumbs.count, 2)
        let s = m.score(30, before: t0 + day)
        XCTAssertEqual(s.kept, 6)
        XCTAssertEqual(s.all, 7)
    }

    func testAnOddOrOldFileStillLoads() throws {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        XCTAssertTrue(try d.decode(LearnedBook.self, from: Data("{}".utf8)).isEmpty)
        let odd = #"{"thumbs":[{"up":true}],"settled":[{"key":"k","at":"2026-12-26T00:00:00Z"}]}"#
        let b = try d.decode(LearnedBook.self, from: Data(odd.utf8))
        XCTAssertTrue(b.thumbs.isEmpty)
        XCTAssertTrue(b.isSettled("k"))
        // A line saved before 0.18.
        let line = #"{"id":"00000000-0000-0000-0000-000000000001","kind":"decision","text":"T","heardCount":1,"confirmed":false,"closed":false,"sources":[],"updatedAt":"2026-12-26T00:00:00Z"}"#
        XCTAssertNil(try d.decode(ProjectStatus.Item.self, from: Data(line.utf8)).versions)
    }

    // MARK: History

    func testADateThatMovesTwiceRemembersEach() {
        let it = item("Cutover Jan 5")
        var p = page([it])
        p.meetingIDs = []
        p = StatusBook.apply(update([.init(action: .update, ref: "m1", kind: nil, text: "Cutover Jan 9", heard: "the 9th")]), to: p, meetingID: UUID(), meetingTitle: "Vendor sync", date: t0 + day)
        p = StatusBook.apply(update([.init(action: .update, ref: "m1", kind: nil, text: "Cutover Jan 15", heard: "the 15th")]), to: p, meetingID: UUID(), meetingTitle: "Standup", date: t0 + 2 * day)
        let now = p.items[0]
        XCTAssertEqual(now.timeline.map(\.text), ["Cutover Jan 5", "Cutover Jan 9", "Cutover Jan 15"])
        XCTAssertEqual(now.timeline.last?.source?.meetingTitle, "Standup")
        XCTAssertEqual(ItemHistory.headline(now), "Moved twice, 10 days later than first planned.")
        XCTAssertNil(ItemHistory.headline(it))
        XCTAssertTrue(LivingDocs.project(p, meetings: []).body.contains("Vendor sync"))
    }

    func testNotRightTakesTheChangeOutOfTheHistory() {
        var p = page([item("Cutover Jan 5")])
        p = StatusBook.apply(update([.init(action: .update, ref: "m1", kind: nil, text: "Cutover Jan 9", heard: nil)]), to: p, meetingID: UUID(), meetingTitle: "Sync", date: t0 + day)
        XCTAssertEqual(p.items[0].timeline.count, 2)
        p = StatusBook.reject(p.proposals[0].id, in: p)
        XCTAssertEqual(p.items[0].text, "Cutover Jan 5")
        XCTAssertNil(p.items[0].versions)
    }

    @MainActor
    func testUndoTakesOnlyItsOwnChangeOut() {
        let store = MeetingStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true))
        let it = item("Go live Jan 5")
        store.saveProject(page([it]))
        store.editLine(it.id, text: "Go live Jan 9", in: "ORION")
        XCTAssertEqual(store.project(named: "ORION")?.items[0].timeline.map(\.text), ["Go live Jan 5", "Go live Jan 9"])
        UndoCenter.shared.undoLatest()
        XCTAssertEqual(store.project(named: "ORION")?.items[0].text, "Go live Jan 5")
        XCTAssertNil(store.project(named: "ORION")?.items[0].versions)
    }

    func testAnOlderPageStillShowsWhatItWas() {
        var it = item("Cutover Jan 9")
        it.previousText = "Cutover Jan 5"
        XCTAssertEqual(it.timeline.map(\.text), ["Cutover Jan 5", "Cutover Jan 9"])
    }

    func testTwoDevicesKeepOneHistory() {
        let it = item("Cutover Jan 5")
        let base = page([it])
        var a = base, b = base
        a.items[0].text = "Cutover Jan 9"; a.items[0].updatedAt = t0 + day; a.updatedAt = t0 + day
        a = ItemHistory.recorded(a, since: base, now: t0 + day)
        b.items[0].text = "Cutover Jan 15"; b.items[0].updatedAt = t0 + 2 * day; b.updatedAt = t0 + 2 * day
        b = ItemHistory.recorded(b, since: base, now: t0 + 2 * day)
        let m = ProjectStatus.merge(mine: a, theirs: b, base: base)
        XCTAssertEqual(m.items[0].timeline.map(\.text), ["Cutover Jan 5", "Cutover Jan 9", "Cutover Jan 15"])
    }

    // MARK: Quick checks

    func testAQuietDecisionIsAskedAboutOnlyOnAnActiveProject() {
        let now = t0 + 60 * day
        var d = item("Test with real data only", .decision)
        var p = page([d])
        XCTAssertTrue(QuickCheck.find([p], book: LearnedBook(), rules: [], now: now).isEmpty)
        p.lastMeetingDate = now - day
        XCTAssertEqual(QuickCheck.find([p], book: LearnedBook(), rules: [], now: now).count, 1)
        var b = LearnedBook()
        b.settle("true:" + d.id.uuidString, until: now + day, at: now)
        XCTAssertTrue(QuickCheck.find([p], book: b, rules: [], now: now).isEmpty)
        XCTAssertEqual(QuickCheck.find([p], book: b, rules: [], now: now + 2 * day).count, 1)
        d.stillTrueAt = now
        p.items = [d]
        XCTAssertTrue(QuickCheck.find([p], book: LearnedBook(), rules: [], now: now).isEmpty)
    }

    func testTheReaderSaysWhichDecisionStands() {
        let old = item("Go live on a Friday night", .decision)
        var p = page([old])
        var c = StatusBook.Update.Change(action: .add, ref: nil, kind: .decision, text: "Go live on a Tuesday morning", heard: "Tuesday then")
        c.replaces = "d1"
        p = StatusBook.apply(update([c]), to: p, meetingID: UUID(), meetingTitle: "Standup", date: t0 + day)
        XCTAssertEqual(p.open(.decision).count, 2)
        guard case .replaces(_, let new, let was)? = QuickCheck.find([p], book: LearnedBook(), rules: [], now: t0 + day).first else { return XCTFail("not asked") }
        XCTAssertEqual(was.id, old.id)
        let done = StatusBook.replace(was.id, with: new.id, in: p, at: t0 + day)
        XCTAssertEqual(done.open(.decision).map(\.text), ["Go live on a Tuesday morning"])
        XCTAssertEqual(done.open(.decision)[0].timeline.map(\.text), ["Go live on a Friday night", "Go live on a Tuesday morning"])
        XCTAssertTrue(done.proposals.isEmpty)
        XCTAssertTrue(ItemHistory.wasReplaced(done.items[0], on: done))
    }

    func testTheReplyCanSayWhatADecisionReplaces() {
        let r = BriefParser.parseStatus(#"{"status":"on_track","changes":[{"action":"add","kind":"decision","text":"Go live Tuesday","replaces":"d1"}],"gaps":[]}"#)
        XCTAssertEqual(r?.changes.first?.replaces, "d1")
    }
}

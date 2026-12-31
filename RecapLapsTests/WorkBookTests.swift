import XCTest
@testable import RecapLaps

/// 0.22: jobs, without asking, and switches. Everything here is made up.
final class WorkBookTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_798_300_000)
    private let day: TimeInterval = 86_400

    private func heardTwice(_ kind: ProjectStatus.Kind = .milestone, action: ProjectStatus.Proposal.Action = .add) -> ProjectStatus {
        let id = UUID(), m = UUID()
        var p = ProjectStatus(name: "ORION", updatedAt: now)
        let from = ["Standup", "Vendor sync"].map { ProjectStatus.Source(meetingID: UUID(), meetingTitle: $0, date: now, heard: nil) }
        p.items = [.init(id: id, kind: kind, text: "Cutover Jan 15", heardCount: 2, confirmed: false, closed: false, sources: from, updatedAt: now)]
        p.proposals = [.init(id: UUID(), action: action, itemID: id, kind: kind, text: "Cutover Jan 15", heard: nil, meetingID: m, meetingTitle: "Standup", date: now)]
        return p
    }

    // MARK: Without asking

    func testConfirmsWhatTwoMeetingsSaidAndUndoes() throws {
        let p = heardTwice()
        let f = try XCTUnwrap(Alone.find([p], meetings: [], isOn: { _ in true }, already: []).first)
        XCTAssertEqual(f.did.rule, .date)
        XCTAssertEqual(f.did.detail, "Heard in Standup and Vendor sync")
        let after = Alone.confirm(f.did, on: p)
        XCTAssertTrue(after.items[0].confirmed)
        XCTAssertTrue(after.proposals.isEmpty)
        let back = Alone.undo(f.did, on: after)
        XCTAssertFalse(back.items[0].confirmed)
        XCTAssertEqual(back.proposals, p.proposals)
        // Taken back once, it's never done again.
        var did = f.did
        did.undoneAt = now
        XCTAssertTrue(Alone.find([back], meetings: [], isOn: { _ in true }, already: [did]).isEmpty)
    }

    func testLeavesTheRestToTheUser() {
        XCTAssertTrue(Alone.find([heardTwice()], meetings: [], isOn: { _ in false }, already: []).isEmpty)
        XCTAssertTrue(Alone.find([heardTwice(action: .close)], meetings: [], isOn: { _ in true }, already: []).isEmpty)
        var once = heardTwice()
        once.items[0].heardCount = 1
        XCTAssertTrue(Alone.find([once], meetings: [], isOn: { _ in true }, already: []).isEmpty)
        var maybe = heardTwice(.decision)
        maybe.items[0].mayReplace = UUID()
        XCTAssertTrue(Alone.find([maybe], meetings: [], isOn: { _ in true }, already: []).isEmpty)
    }

    func testUndoLeavesALineTheUserChangedSince() throws {
        let p = heardTwice()
        let d = try XCTUnwrap(Alone.find([p], meetings: [], isOn: { _ in true }, already: []).first).did
        var after = Alone.confirm(d, on: p)
        after.items[0].text = "Cutover Jan 22"
        XCTAssertEqual(Alone.undo(d, on: after), after)
    }

    func testOnlyTheOlderOfTwoRepeatsIsDropped() {
        func meeting(_ ago: Double, owner: String) -> Meeting {
            var m = Meeting.new(startedAt: now.addingTimeInterval(-ago * day))
            m.title = "Sync"
            m.actions = [ActionItem(id: UUID(), text: "Send the vendor list", done: false, owner: owner)]
            return m
        }
        let old = meeting(5, owner: "Dana"), new = meeting(1, owner: "Dana"), other = meeting(3, owner: "Ravi")
        let f = Alone.find([], meetings: [old, new, other], isOn: { $0 == .repeats }, already: [])
        XCTAssertEqual(f.map(\.did.actionID), [old.actions?.first?.id])
    }

    // MARK: Reading a job

    func testPartsWithNothingBehindThemAreDropped() {
        let l = UUID(), a = UUID(), b = UUID()
        let reply = #"{"parts":[{"title":"One","from":["L1","L9"],"next":{"label":"Do it","action":"Name a backup"}},{"title":"Guess","from":["L9"]}]}"#
        let r = JobPrompt.read(reply, kind: .premortem, lines: ["L1": l], meetings: [:]).parts
        XCTAssertEqual(r.map(\.items), [[l]])
        XCTAssertEqual(r[0].next?.action, "Name a backup")
        let t = JobPrompt.read(#"{"parts":[{"title":"Once","from":["M1","M1"]},{"title":"Twice","from":["M1","M2"]}]}"#, kind: .themes, lines: [:], meetings: ["M1": a, "M2": b]).parts
        XCTAssertEqual(t.map(\.title), ["Twice"])
        XCTAssertTrue(JobPrompt.read("sorry", kind: .agenda, lines: [:], meetings: [:]).parts.isEmpty)
    }

    func testTextToPaste() {
        let r = JobRun(kind: .agenda, title: "Agenda", lead: "Leave with a yes.", parts: [JobPart(title: "The date", text: "Decide", minutes: 10)])
        XCTAssertEqual(r.text, "Agenda\n\nLeave with a yes.\n- The date (10 min): Decide\n")
    }

    // MARK: Switches and uses

    func testKeepItIsAskedOnceAfterTwoWeeksOfUse() {
        var b = WorkBook()
        b.set("since:jobs", true, now: now.addingTimeInterval(-15 * day))
        let on: (Feature) -> Bool = { $0 == .jobs }
        XCTAssertNil(Feature.toAsk(b, isOn: on, uses: { _ in 0 }, now: now))
        XCTAssertEqual(Feature.toAsk(b, isOn: on, uses: { _ in 2 }, now: now), .jobs)
        XCTAssertNil(Feature.toAsk(b, isOn: { _ in false }, uses: { _ in 2 }, now: now))
        b.set("keep:jobs", true, until: now.addingTimeInterval(-1), now: now)
        XCTAssertEqual(Feature.toAsk(b, isOn: on, uses: { _ in 2 }, now: now), .jobs)
        b.set("keep:jobs", true, now: now)
        XCTAssertNil(Feature.toAsk(b, isOn: on, uses: { _ in 2 }, now: now))
    }

    func testTwoDevicesAddUp() {
        var a = WorkBook(), b = WorkBook()
        a.used("job:agenda", calls: 1, device: "one", now: now)
        a.used("job:agenda", calls: 1, device: "one", now: now)
        b.used("job:agenda", calls: 1, device: "two", now: now)
        a.set("feature:jobs", true, now: now)
        b.set("feature:jobs", false, now: now.addingTimeInterval(5))
        let m = WorkBook.merge(mine: a, theirs: b, base: nil)
        XCTAssertEqual(m.total(["job:agenda"]).n, 3)
        XCTAssertEqual(m.total(["job:agenda"]).calls, 3)
        XCTAssertFalse(m.isOn("feature:jobs"))
    }

    func testWithoutAskingIsOffUntilTurnedOn() {
        XCTAssertFalse(Feature.alone.usually)
        XCTAssertTrue(Did.Rule.repeats.usually, "Joining repeats was approved for 0.75")
        XCTAssertFalse(WorkBook().paused)
    }

    func testAnUnknownValueNeverLosesTheRest() throws {
        let one = JobRun(kind: .retro, title: "R")
        let json = try XCTUnwrap(String(data: JSONEncoder().encode(one), encoding: .utf8)).replacingOccurrences(of: "\"retro\"", with: "\"later\"")
        let b = try JSONDecoder().decode(WorkBook.self, from: Data("{\"runs\":[\(json),{\"bad\":1}]}".utf8))
        XCTAssertEqual(b.runs.map(\.kind), [.own])
    }

    func testSinceYouLastAsked() {
        var p = heardTwice()
        p.items[0].updatedAt = now
        XCTAssertEqual(SinceAsked.lines(p, since: now.addingTimeInterval(-day)), ["Cutover Jan 15"])
        XCTAssertTrue(SinceAsked.lines(p, since: now.addingTimeInterval(day)).isEmpty)
    }
}

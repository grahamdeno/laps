import XCTest
@testable import RecapLaps

/// 0.20: what went quiet, and follow-ups. Everything here is made up.
final class QuietTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_798_300_000)
    private let day: TimeInterval = 86_400
    private let id = UUID()

    private func meeting(_ ago: Double, _ actions: [ActionItem] = [], summary: String = "- Nothing much") -> Meeting {
        var m = Meeting.new(startedAt: now.addingTimeInterval(-ago * day))
        m.title = "Vendor sync"
        m.endedAt = m.startedAt + 1800
        m.summary = summary
        m.record = MeetingRecord(decisions: [], openQuestions: [], risks: [], projects: ["ORION"])
        m.actions = actions
        return m
    }
    private func list(owner: String? = "Dana Reyes", due: String? = nil, mine: Bool? = nil) -> ActionItem {
        ActionItem(id: id, text: "Send the vendor list", done: false, owner: owner, due: due, mine: mine)
    }
    private func find(_ ms: [Meeting], projects: [ProjectStatus] = [], sent: [UUID: Date] = [:], settled: [String: Date] = [:], never: [String] = [], people: [String] = []) -> [QuietItem] {
        Quiet.find(meetings: ms, projects: projects, sent: sent, settled: settled, never: never, people: people, me: "Pat Morgan", after: 5, now: now)
    }

    func testSomethingNobodyMentionedIsQuiet() {
        let q = find([meeting(9, [list()]), meeting(3), meeting(2)])
        XCTAssertEqual(q.count, 1)
        XCTAssertEqual(q.first?.days, 9)
        XCTAssertEqual(q.first?.meetingsSince, 2)
        XCTAssertEqual(q.first?.kind, .waiting)
        XCTAssertTrue(find([meeting(3, [list()])]).isEmpty)
    }

    func testAMentionStartsTheCountAgain() {
        XCTAssertTrue(find([meeting(9, [list()]), meeting(2, summary: "- Dana will send the vendor list tomorrow")]).isEmpty)
        XCTAssertEqual(find([meeting(12, [list()]), meeting(7, summary: "- The vendor list: Dana will send it")]).first?.days, 7)
    }

    func testDoneNotDueUnownedAndNeverAreLeftAlone() {
        var done = list(); done.done = true
        XCTAssertTrue(find([meeting(9, [done])]).isEmpty)
        XCTAssertTrue(find([meeting(9, [list(owner: nil)])]).isEmpty)
        XCTAssertTrue(find([meeting(9, [list(owner: "Voice 2")])]).isEmpty)
        let soon = now.addingTimeInterval(4 * day).formatted(.dateTime.month(.abbreviated).day().locale(Locale(identifier: "en_US")))
        XCTAssertTrue(find([meeting(9, [list(due: soon)])]).isEmpty)
        XCTAssertTrue(find([meeting(9, [list()])], never: ["dana reyes"]).isEmpty)
        XCTAssertTrue(find([meeting(70, [list()])]).isEmpty)
    }

    func testAnsweredOrSentStartsTheCountAgain() {
        let m = meeting(12, [list()])
        XCTAssertTrue(find([m], settled: ["quiet:" + id.uuidString: now.addingTimeInterval(-2 * day)]).isEmpty)
        XCTAssertTrue(find([m], sent: [id: now.addingTimeInterval(-2 * day)]).isEmpty)
        let again = find([m], sent: [id: now.addingTimeInterval(-6 * day)]).first
        XCTAssertEqual(again?.days, 6)
        XCTAssertEqual(again?.followedUp, true)
    }

    func testWhatTheUserOwesSomeone() {
        let a = ActionItem(id: id, text: "Share the training dates with Priya", done: false, owner: "Pat", mine: true)
        XCTAssertEqual(find([meeting(8, [a])], people: ["Priya Shah"]).first?.kind, .owed)
        let own = ActionItem(id: UUID(), text: "Tidy the notes", done: false, owner: "Pat", mine: true)
        XCTAssertTrue(find([meeting(8, [own])], people: ["Priya Shah"]).isEmpty)
    }

    func testAProjectNobodyMentions() {
        var p = ProjectStatus(name: "VEGA", updatedAt: now)
        p.items = [.init(id: UUID(), kind: .milestone, text: "Pilot", heardCount: 1, confirmed: true, closed: false, sources: [], updatedAt: now)]
        p.lastMeetingDate = now.addingTimeInterval(-16 * day)
        XCTAssertEqual(find([], projects: [p]).first?.days, 16)
        XCTAssertTrue(find([], projects: [p], settled: ["quiet:project-" + p.id: now]).isEmpty)
        p.lastMeetingDate = now.addingTimeInterval(-10 * day)
        XCTAssertTrue(find([], projects: [p]).isEmpty)
    }

    func testTheseMarksDontUseUpTheQuickChecks() {
        var b = LearnedBook()
        b.settle("quiet:x")
        b.settle("never:Luis Vega")
        XCTAssertEqual(b.answeredToday(), 0)
        XCTAssertEqual(b.never, ["Luis Vega"])
        for i in 0..<600 { b.settled.append(Settled(key: "k\(i)", at: now)) }
        XCTAssertEqual(b.trimmed().never, ["Luis Vega"])
    }

    @MainActor
    func testFollowUpsAreOffUntilTurnedOnAndStayOutOfDrive() {
        UserDefaults.standard.removeObject(forKey: "followUpsOn")
        XCTAssertFalse(FollowUps.isOn)
        let m = meeting(9, [list()])
        var d = Discussion(scope: .meeting(m.id))
        d.turns = [Discussion.Turn(id: UUID(), askedAt: now, question: FollowUps.marker + " email", answer: "Draft")]
        XCTAssertTrue(GoogleDrive.followUps(m, [d]).isEmpty)
        d.turns.append(Discussion.Turn(id: UUID(), askedAt: now, question: "Who has this?", answer: "Dana"))
        XCTAssertEqual(GoogleDrive.followUps(m, [d]).first?.turns.count, 1)
    }
}

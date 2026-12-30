import XCTest
@testable import RecapLaps

/// The decision log (0.55). All names and projects are made up.
@MainActor
final class DecisionLogTests: XCTestCase {
    private func meeting(_ title: String, daysAgo: Double, _ decisions: [String]) -> Meeting {
        var m = Meeting.new(startedAt: Date().addingTimeInterval(-daysAgo * 86_400)); m.title = title; m.endedAt = m.startedAt.addingTimeInterval(600); m.summary = "- Talked"
        m.record = MeetingRecord(decisions: decisions, openQuestions: [], risks: [], projects: ["Orion"])
        return m
    }
    private func store(_ list: [Meeting]) -> MeetingStore {
        let s = MeetingStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        list.forEach { s.save($0) }
        return s
    }
    private let old = "Ravi S.: the copy tool goes straight to live", new = "The copy tool runs in test first, then live"

    func testWhoIsKeptApartFromWhat() {
        XCTAssertEqual(DecisionLog.split(old).who, "Ravi S.")
        XCTAssertEqual(DecisionLog.split(old).what, "The copy tool goes straight to live")
        XCTAssertEqual(DecisionLog.split("Ravi S. and Dana R.: one request is enough").who, "Ravi S. and Dana R.")
        XCTAssertEqual(DecisionLog.split("Slide wording: questions can be real").who, "")
        XCTAssertEqual(DecisionLog.split("Keep the old server").what, "Keep the old server")
    }

    func testTheReplyIsReadOnlyForWhatWasGiven() throws {
        let a = DecisionPrompt.Item(ref: .init(meeting: UUID(), key: "a"), text: "Straight to live", date: Date().addingTimeInterval(-9e5)), b = DecisionPrompt.Item(ref: .init(meeting: UUID(), key: "b"), text: "Test first", date: Date())
        let reply = #"{"decisions": [{"id": "D1", "kind": "built", "who": "Voice 2", "why": "It failed", "replaces": ["E1", "E9", "D1"], "changes": [], "unsure": ["E1"]}, {"id": "D7", "kind": "built"}, {"id": "D1", "kind": "tools"}]}"#
        let r = try XCTUnwrap(DecisionPrompt.parse(reply, new: [b], earlier: [a]))
        XCTAssertEqual(r.count, 1)
        XCTAssertNil(r[0].who)
        XCTAssertEqual(r[0].why, "It failed")
        XCTAssertEqual(r[0].replaces, [a.ref])
        XCTAssertNil(r[0].unsure)
        // An older one never replaces a newer one.
        XCTAssertEqual(DecisionPrompt.parse(reply, new: [a], earlier: [b])?.first?.replaces, [])
        XCTAssertNil(DecisionPrompt.parse("no", new: [b], earlier: [a]))
    }

    func testAReplacedDecisionStopsStandingAndUndoBringsItBack() throws {
        let a = meeting("Planning", daysAgo: 20, [old, "Keep the old server until March"]), b = meeting("Orion sync", daysAgo: 2, [new])
        let s = store([a, b]), key = MeetingLibrary.key
        let ra = DecisionNote.Ref(meeting: a.id, key: key(old)), rb = DecisionNote.Ref(meeting: b.id, key: key(new))
        s.keep([.init(item: .init(ref: rb, text: new, date: b.startedAt), kind: .built, replaces: [ra])])
        XCTAssertEqual(s.meeting(a.id)?.standingDecisions, ["Keep the old server until March"])
        var log = DecisionLog.entries(s.keptMeetings)
        XCTAssertEqual(log.first { $0.ref == ra }?.replacedBy?.text, new)
        XCTAssertEqual(log.first { $0.ref == rb }?.replaced.map(\.text), ["The copy tool goes straight to live"])
        XCTAssertFalse(DecisionLog.text(log, name: "Orion").contains("straight"))
        // The user says it stands: the AI doesn't change that again.
        s.standsAgain(try XCTUnwrap(log.first { $0.ref == ra }), in: s.keptMeetings)
        s.keep([.init(item: .init(ref: rb, text: new, date: b.startedAt), kind: .built, replaces: [ra])])
        XCTAssertEqual(s.meeting(a.id)?.standingDecisions.count, 2)
        // New words keep what's known, and what points at them.
        s.settleBoth(try XCTUnwrap(DecisionLog.entries(s.keptMeetings).first { $0.ref == ra }), try XCTUnwrap(DecisionLog.entries(s.keptMeetings).first { $0.ref == rb }), .new)
        s.reword(decision: new, to: "Test first, then live", in: s.keptMeetings)
        log = DecisionLog.entries(s.keptMeetings)
        XCTAssertEqual(log.first { $0.ref == ra }?.replacedBy?.text, "Test first, then live")
        UndoCenter.shared.undoLatest()
        XCTAssertEqual(DecisionLog.entries(s.keptMeetings).first { $0.ref == ra }?.replacedBy?.text, new)
    }

    func testKindsNotDecisionsAndOldFiles() throws {
        let a = meeting("Planning", daysAgo: 3, ["Slide 4 stays in the backup", "Keep the old server"])
        let s = store([a])
        XCTAssertEqual(s.meeting(a.id)?.unsortedDecisions.count, 2)
        let d = try XCTUnwrap(DecisionLog.entries(s.keptMeetings).first { $0.text.hasPrefix("Slide") })
        s.setKind(d, .not)
        XCTAssertEqual(s.meeting(a.id)?.standingDecisions, ["Keep the old server"])
        UndoCenter.shared.undoLatest()
        XCTAssertEqual(s.meeting(a.id)?.standingDecisions.count, 2)
        // A file from before, and a kind from a later version.
        var o = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(a)) as? [String: Any])
        o["decided"] = nil
        XCTAssertNil(try JSONDecoder().decode(Meeting.self, from: JSONSerialization.data(withJSONObject: o)).decided)
        XCTAssertEqual(try JSONDecoder().decode(DecisionNote.self, from: Data(#"{"key": "k", "kind": "new-one"}"#.utf8)).kind, .small)
    }
}

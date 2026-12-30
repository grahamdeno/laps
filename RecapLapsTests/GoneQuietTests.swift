import XCTest
@testable import RecapLaps

/// 0.59: what nobody has said for a while. Made up.
final class GoneQuietTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_798_000_000)
    private func ago(_ n: Double) -> Date { now.addingTimeInterval(-n * 86_400) }
    private func meeting(_ n: Double, _ actions: [ActionItem]) -> Meeting { var m = Meeting.new(startedAt: ago(n)); m.title = "Orion sync"; m.actions = actions; return m }
    private func act(_ t: String, due: String? = nil) -> ActionItem { ActionItem(id: UUID(), text: t, done: false, owner: "Dana", due: due) }
    private func line(_ k: ProjectStatus.Kind, _ t: String, _ n: Double) -> ProjectStatus.Item {
        ProjectStatus.Item(id: UUID(), kind: k, text: t, heardCount: 1, confirmed: false, closed: false, sources: [.init(meetingID: UUID(), meetingTitle: "Orion sync", date: ago(n), heard: nil)], updatedAt: ago(n))
    }
    private func find(_ ms: [Meeting], pages: [ProjectStatus] = [], questions: [(text: String, last: Date, asked: Bool, meeting: UUID?, on: String)] = [], days: Int = 60) -> GoneQuiet {
        GoneQuiet.find(actions: ms.flatMap { m in (m.actions ?? []).map { (item: $0, meeting: m) } }, questions: questions, pages: pages,
                       titles: Dictionary(ms.map { ($0.id, (title: $0.title, at: $0.startedAt)) }, uniquingKeysWith: { a, _ in a }), days: days, now: now)
    }

    func testOldOnesByMeeting() {
        let old = meeting(70, [act("Book the demo room"), act("Print the badges")]), new = meeting(10, [act("Order servers")])
        let q = find([old, new])
        XCTAssertEqual(q.count, 2)
        XCTAssertEqual(q.groups.first?.counts, "2 actions")
        XCTAssertEqual(find([old, new], days: 90).count, 0)
    }
    func testSaidAgainLatelyIsNotQuiet() {
        XCTAssertEqual(find([meeting(70, [act("Book the demo room")]), meeting(5, [act("Book a demo room for Friday")])]).count, 0)
    }
    func testWhatStaysOpen() {
        var page = ProjectStatus(name: "Orion", updatedAt: now)
        let access = line(.milestone, "Test access", 80), copy = line(.milestone, "Copy test", 3)
        var risk = line(.risk, "No way back after the cutover", 80); risk.likelihood = 3; risk.impact = 3
        page.items = [access, copy, risk, line(.risk, "The room is small", 80)]
        page.needs = [.init(from: WorkStep.ref(access.id), to: WorkStep.ref(copy.id), state: .yes, at: now)]
        let q = find([], pages: [page], questions: [("Who signs?", ago(80), true, nil, "Orion"), ("Which tool?", ago(80), false, nil, "Orion")])
        XCTAssertEqual(Set(q.kept.map(\.text)), ["Test access", "No way back after the cutover", "Who signs?"])
        XCTAssertEqual(q.count, 2)
    }
    func testAMeetingBringsItBack() {
        var page = ProjectStatus(name: "Orion", updatedAt: ago(20))
        var it = line(.risk, "Only one person knows the scripts", 80); it.closed = true; it.asideAt = ago(5)
        page.items = [it]
        let add = StatusBook.Update(level: nil, note: nil, changes: [.init(action: .add, ref: nil, kind: .risk, text: "Only one person knows the scripts", heard: nil)], gaps: [])
        let back = StatusBook.apply(add, to: page, meetingID: UUID(), meetingTitle: "Orion sync", date: ago(1))
        XCTAssertEqual(back.open(.risk).map(\.id), [it.id])
        let older = StatusBook.apply(add, to: page, meetingID: UUID(), meetingTitle: "Old sync", date: ago(40))
        XCTAssertTrue(older.open(.risk).isEmpty, "an older meeting read later doesn't")
    }
    func testSetAsideIsNeverDone() {
        var page = ProjectStatus(name: "Orion", updatedAt: now)
        var it = line(.risk, "Old risk", 80); it.closed = true; it.asideAt = now; it.updatedAt = now
        page.items = [it]
        XCTAssertTrue(RiskBoard.cards(page).values.allSatisfy(\.isEmpty))
        XCTAssertTrue(MilestoneEdit.doneLately(page, now: now).isEmpty)
    }
    func testTwoDevicesKeepItAside() {
        let it = line(.risk, "Old risk", 80)
        var aside = it; aside.closed = true; aside.asideAt = ago(1)
        var touched = it; touched.updatedAt = now
        let m = ProjectStatus.Item.merge(mine: touched, theirs: aside, base: nil, preferMine: true)
        XCTAssertTrue(m.closed); XCTAssertNotNil(m.asideAt)
    }
}

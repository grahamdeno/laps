import XCTest
@testable import RecapLaps

/// The one thing to push (0.56). All names and projects are made up.
final class PushTests: XCTestCase {
    private let cal = Calendar.current, now = Date()
    private func day(_ n: Double) -> Date { now.addingTimeInterval(n * 86_400) }
    private func item(_ t: String, _ due: Double?, who: String?, heard: Double = -2, kind: ProjectStatus.Kind = .milestone) -> ProjectStatus.Item {
        .init(id: UUID(), kind: kind, text: due.map { "\(t) \(day($0).formatted(.dateTime.month(.abbreviated).day().year()))" } ?? t, heardCount: 2, confirmed: true, closed: false,
              sources: [.init(meetingID: UUID(), meetingTitle: "Orion sync", date: day(heard), heard: "It can\u{2019}t start yet")], updatedAt: day(heard), roamOwner: who)
    }
    private func page(_ items: [ProjectStatus.Item], waits: [(Int, Int)] = [], state: ProjectStatus.Need.State = .yes) -> ProjectStatus {
        var p = ProjectStatus(name: "Orion", updatedAt: now)
        p.items = items
        p.needs = waits.map { .init(from: WorkStep.ref(items[$0.0].id), to: WorkStep.ref(items[$0.1].id), state: state, at: now) }
        return p
    }
    private func stuck(_ p: ProjectStatus, place: Int? = 1) -> [Stuck] {
        Push.stuck(p, ProductWork.build(project: p.name, page: p, actions: [], jira: [], knowHow: KnowHow(), people: [], me: "You"), place: place, now: now)
    }

    func testSomethingLateThatOthersWaitOnIsStuck() {
        let p = page([item("Test access", -1, who: "Marcus Lee"), item("Copy test", 3, who: "Ravi Shah"), item("Cutover", 16, who: nil)], waits: [(0, 1), (1, 2)])
        let s = stuck(p)
        XCTAssertEqual(s.map(\.title), ["Test access"])
        XCTAssertEqual(s.first?.held.map(\.title), ["Copy test", "Cutover"])
        XCTAssertEqual(s.first.map(Push.headline), "Orion is stuck on test access")
        let m = Push.matter(s[0], could: nil, now: now)
        XCTAssertEqual(m.tell.first?.who, "Marcus Lee")
        XCTAssertTrue(m.tell.first?.words.contains("the copy test waits on it") ?? false, m.tell.first?.words ?? "")
        XCTAssertEqual(m.lead?.kind, "date")
    }

    /// Held by the user: nobody is asked where it is, least of all the user (0.68).
    func testYourOwnHasNobodyToAsk() {
        var s = stuck(page([item("Test access", -1, who: "Lena Ortiz"), item("Copy test", 3, who: "Ravi Shah")], waits: [(0, 1)]))[0]
        s.yours = true
        let m = Push.matter(s, could: "Ravi Shah", now: now)
        XCTAssertTrue(m.tell.isEmpty); XCTAssertEqual(m.askWho, "")
        XCTAssertTrue(m.line.contains("You have it."), m.line)
    }

    func testTheWordsCanBeSentAsTheyAre() {
        XCTAssertEqual(Push.bare("Initial Orion access in place", "Orion"), "Initial access in place")
        XCTAssertEqual(Push.bare("Orion", "Orion"), "Orion")
        XCTAssertEqual(Push.bare("Orion's launch plan", "Orion"), "Orion's launch plan")
        let s = stuck(page([item("Test access", -1, who: nil), item("Copy test", 3, who: "Ravi Shah")], waits: [(0, 1)]))[0]
        let w = Push.matter(s, could: "Dana Reyes", now: now).tell.first?.words ?? ""
        XCTAssertTrue(w.hasPrefix("Dana, nobody has the test access on Orion yet. Can you take it, or tell me who should? Copy test waits on it, due "), w)
        XCTAssertTrue(Push.ahead(day(3), now).hasSuffix(TodayTalk.day(day(3))))
        XCTAssertEqual(Tell.about("Find other tools for the checks."), "this: \u{201C}Find other tools for the checks\u{201D}")
        XCTAssertEqual(Tell.about("Write the rollback plan"), "the rollback plan")
        XCTAssertEqual(Tell.about("Cutover"), "cutover")
    }

    func testItNeverShoutsWhenItIsntSure() {
        let items = [item("Test access", -1, who: "Marcus Lee"), item("Copy test", 3, who: nil)]
        // Late, but nothing is known to wait on it; or only suggested.
        XCTAssertTrue(stuck(page(items)).isEmpty)
        XCTAssertTrue(stuck(page(items, waits: [(0, 1)], state: .suggested)).isEmpty)
        // Waited on, not late, and someone has it.
        XCTAssertTrue(stuck(page([item("Test access", 5, who: "Marcus Lee"), items[1]], waits: [(0, 1)])).isEmpty)
        // Due soon and nobody has it.
        XCTAssertEqual(stuck(page([item("Test access", 5, who: nil), items[1]], waits: [(0, 1)])).count, 1)
        // Nobody has said it in a month: it may be done.
        XCTAssertTrue(stuck(page([item("Test access", -40, who: nil, heard: -45), items[1]], waits: [(0, 1)])).isEmpty)
    }

    func testTheOneThatFreesTheMostComesFirst() {
        func s(_ p: String, _ place: Int, held: Int, due: Double) -> Stuck {
            .init(project: p, place: place, itemID: UUID(), kind: "date", title: "It", was: "It", due: day(due), holder: "Ravi", held: (0..<held).map { .init(title: "Step \($0)", date: day(10)) }, heard: now)
        }
        let a = s("Orion", 1, held: 1, due: -1), b = s("Lyra", 2, held: 3, due: -1)
        XCTAssertEqual(Push.ranked([a, b], needed: { _ in false }, now: now).first?.project, "Lyra")
        // What Today already says needs the user wins over a little more waiting.
        XCTAssertEqual(Push.ranked([a, b], needed: { $0.project == "Orion" }, now: now).first?.project, "Orion")
    }

    func testAProjectsLineIsHonest() {
        func stand(_ p: ProjectStatus, last: Double?) -> ProjectStand { .make(p, stuck: nil, asked: nil, last: last.map(day), signals: [], now: now) }
        var fine = page([item("Demo", 4, who: nil)]); fine.level = .onTrack
        XCTAssertEqual(stand(fine, last: -1).mark, .fine)
        XCTAssertTrue(stand(fine, last: -1).text.hasPrefix("Moving. Next: Demo"))
        // Quiet is never a tick.
        XCTAssertEqual(stand(fine, last: -12), .init(mark: .unknown, text: "Not enough known. Last heard 12 days ago"))
        // On track with a date that passed says the date.
        var late = page([item("Demo", -3, who: nil)]); late.level = .onTrack
        XCTAssertEqual(stand(late, last: -1).mark, .warn)
        // One from months ago isn't called late.
        var old = page([item("Demo", -60, who: nil, heard: -60)]); old.level = .onTrack
        XCTAssertEqual(stand(old, last: -1), .init(mark: .fine, text: "Moving. No dates yet"))
        XCTAssertEqual(ProjectStand.make(fine, stuck: nil, asked: "Marcus", last: now, signals: [], now: now).text, "Waiting on Marcus")
    }
}

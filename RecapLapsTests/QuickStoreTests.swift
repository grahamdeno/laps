import XCTest
@testable import RecapLaps

/// Answering a tap quickly (0.32): nothing is read or worked out again unless something changed, and nothing that did change is missed.
@MainActor
final class QuickStoreTests: XCTestCase {
    private var dir: URL!
    override func setUp() { dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true) }
    override func tearDown() { try? FileManager.default.removeItem(at: dir) }

    private func meeting(_ title: String) -> Meeting {
        var m = Meeting(title: title, startedAt: Date())
        m.actions = [ActionItem(id: UUID(), text: "Order wood", done: false, mine: true)]
        return m
    }

    func testOurOwnSaveIsntNews() {
        let store = MeetingStore(directory: dir)
        var m = meeting("Garden sync")
        store.save(m); store.setPeople([Person(name: "Dana", role: "")]); store.addProject("Shed"); store.load()
        XCTAssertFalse(store.hasNews)
        m.title = "Shed sync"
        store.save(m)
        store.saveProject(store.projects[0])
        store.changeGlossary("Added", [GlossaryTerm(term: "Joist", meaning: "a beam")])
        XCTAssertFalse(store.hasNews, "saving on this device isn't news from another")
    }

    func testAnotherDevicesChangeIsReadAndOursIsKept() throws {
        let here = MeetingStore(directory: dir)
        var m = meeting("Garden sync")
        let other = meeting("Fence sync")
        here.save(m); here.save(other); here.load()
        let there = MeetingStore(directory: dir)
        var changed = other
        changed.title = "Fence and gate sync"
        there.save(changed)
        there.save(meeting("New one"))
        there.setPeople([Person(name: "Ravi", role: "")])
        XCTAssertTrue(here.hasNews)
        m.title = "Ours"
        here.save(m)
        here.load()
        XCTAssertEqual(Set(here.meetings.map(\.title)), ["Ours", "Fence and gate sync", "New one"])
        XCTAssertEqual(here.people.map(\.name), ["Ravi"])
        XCTAssertFalse(here.hasNews)
    }

    func testADeletedFileGoesAndADamagedOneIsLeft() throws {
        let store = MeetingStore(directory: dir)
        let a = meeting("A"), b = meeting("B")
        store.save(a); store.save(b); store.load()
        try FileManager.default.removeItem(at: dir.appendingPathComponent("meeting-\(a.id.uuidString).json"))
        try Data("not json".utf8).write(to: dir.appendingPathComponent("meeting-\(b.id.uuidString).json"))
        XCTAssertTrue(store.hasNews)
        store.load()
        XCTAssertTrue(store.meetings.isEmpty)
        XCTAssertTrue(FileManager.default.fileExists(atPath: dir.appendingPathComponent("meeting-\(b.id.uuidString).json").path), "a damaged file is skipped, never removed")
    }

    func testWorkedOutOnceUntilSomethingChanges() {
        let store = MeetingStore(directory: dir)
        let m = meeting("Garden sync")
        store.save(m)
        var n = 0
        func ask() -> Int { store.once("test") { n += 1; return store.meetings.count } }
        XCTAssertEqual([ask(), ask(), ask()], [1, 1, 1])
        XCTAssertLessThanOrEqual(n, 2, "twice only when the minute turned")
        store.save(meeting("Another"))
        XCTAssertEqual(ask(), 2)
    }

    func testWhatWaitsFollowsEveryChange() {
        let store = MeetingStore(directory: dir)
        let m = meeting("Garden sync")
        store.save(m)
        XCTAssertEqual(RankedActions(store: store, mineOnly: true).list.count, 1)
        store.setAction(meetingID: m.id, actionID: m.actions![0].id, done: true)
        XCTAssertEqual(RankedActions(store: store, mineOnly: true).list.count, 0)
        XCTAssertEqual(store.products.count, 0)
        store.addProject("Shed")
        XCTAssertEqual(store.products.map(\.name), ["Shed"])
    }

    /// Comparing only items that share a word finds the same ones as comparing every pair (0.33).
    func testAlikeItemsAreTheSameAsComparingEveryPair() {
        let pool = ["copy", "test", "vendor", "login", "date", "review", "data", "rollback"]
        var n = 5
        func rnd(_ m: Int) -> Int { n = (n &* 1103515245 &+ 12345) & 0x7fffffff; return (n >> 8) % m }
        let sets = (0..<60).map { _ in (meeting: UUID(), words: Set((0..<rnd(5)).map { _ in pool[rnd(pool.count)] })) }
        var holding: [String: [Int]] = [:]
        for (i, s) in sets.enumerated() { for w in s.words { holding[w, default: []].append(i) } }
        for k in sets.indices {
            let mine = sets[k].words
            let every = Set(sets.filter { !mine.isEmpty && !$0.words.isEmpty && Double($0.words.intersection(mine).count) / Double($0.words.union(mine).count) >= 0.5 }.map(\.meeting))
            XCTAssertEqual(ActionRank.alikeIn(sets, holding: holding, k), every)
        }
    }

    /// The quicker way to place new actions among the user's own order puts them where the slow one did (0.34).
    func testMergeIsTheSameAsCountingBothSidesEveryTime() {
        func slow(stored: [UUID], auto: [UUID]) -> [UUID] {
            guard !stored.isEmpty else { return auto }
            let present = Set(auto)
            var seen = Set<UUID>()
            var out = stored.filter { present.contains($0) && seen.insert($0).inserted }
            let rank = Dictionary(auto.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
            for id in auto where !seen.contains(id) {
                let r = rank[id]!
                var best = out.count, cost = Int.max
                for at in 0...out.count {
                    let c = out[..<at].filter { rank[$0]! > r }.count + out[at...].filter { rank[$0]! < r }.count
                    if c <= cost { cost = c; best = at }
                }
                out.insert(id, at: best); seen.insert(id)
            }
            return out
        }
        for n in [1, 2, 7, 25] {
            for _ in 0..<20 {
                let auto = (0..<n).map { _ in UUID() }
                let stored = Array(auto.shuffled().prefix(Int.random(in: 0...n))) + [UUID()]
                XCTAssertEqual(ActionRank.merge(stored: stored, auto: auto), slow(stored: stored, auto: auto))
            }
        }
    }

    /// A kept date answers for its own meeting, not for another day's.
    func testKeptDatesBelongToTheirMeeting() {
        let a = Date(timeIntervalSince1970: 1_766_900_000), b = a.addingTimeInterval(7 * 86_400)
        let x = ActionDue.date(from: "Friday", meetingDate: a), y = ActionDue.date(from: "Friday", meetingDate: b)
        XCTAssertNotEqual(x, y)
        XCTAssertEqual(ActionDue.date(from: "Friday", meetingDate: a), x)
        XCTAssertNil(ActionDue.date(from: "after the draft", meetingDate: a))
        XCTAssertNil(ActionDue.date(from: "after the draft", meetingDate: a))
    }
}

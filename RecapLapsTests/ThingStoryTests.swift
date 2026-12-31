import XCTest
@testable import RecapLaps

/// The page for one thing (0.71). Made-up work only.
@MainActor
final class ThingStoryTests: XCTestCase {
    private var dir: URL!
    private func at(_ d: Double) -> Date { Calendar.current.startOfDay(for: Date()).addingTimeInterval(d * 86_400 + 43_200) }
    override func tearDown() { if let dir { try? FileManager.default.removeItem(at: dir) } }

    func testADayNamedIsSaidAndTheRestIsWorkedOut() {
        for w in ["I should have it sometime next week", "end of the month", "in a couple of weeks", "early January", "probably next month"] { XCTAssertTrue(KnownDate.isVague(w), w) }
        for w in ["the 23rd", "by Jan 9", "Friday next week", "it's 1/14", "done tomorrow", "January 9th works"] { XCTAssertFalse(KnownDate.isVague(w), w) }
    }

    private func item(_ text: String, _ day: Double, heard: String?, at when: Double) -> ProjectStatus.Item {
        let s = ProjectStatus.Source(meetingID: UUID(), meetingTitle: "Orion standup", date: at(when), heard: heard)
        return .init(id: UUID(), kind: .milestone, text: MilestoneEdit.dated(text, at(day)), heardCount: 1, confirmed: true, closed: false, sources: [s], updatedAt: at(when))
    }

    func testHowADateIsKnown() {
        XCTAssertEqual(KnownDate.worked(item("Monitoring", 6, heard: "sometime next week", at: -2), day: at(6))?.how, .workedOut)
        XCTAssertEqual(KnownDate.worked(item("Monitoring", 6, heard: "by the 6th", at: -2), day: at(6))?.how, .said)
        XCTAssertNil(KnownDate.worked(item("Monitoring", 6, heard: nil, at: -2), day: nil))
        var mine = item("Monitoring", 6, heard: "the 3rd", at: -4)
        mine.versions = [.init(text: MilestoneEdit.dated("Monitoring", at(2)), owner: nil, at: at(-4), source: mine.sources[0]), .init(text: mine.text, owner: nil, at: at(-1), source: nil)]
        XCTAssertEqual(KnownDate.worked(mine, day: at(6))?.how, .setByUser)
        let story = ThingStory.events(mine, known: nil)
        XCTAssertEqual(story.map(\.how), [.setByUser, .said, nil])
        XCTAssertEqual(story.last?.title, "First came up")
    }

    func testOneThingDoneSettlesTheRestWithOneUndo() {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("things-\(UUID().uuidString)", isDirectory: true)
        let store = MeetingStore(directory: dir)
        UndoCenter.shared.startFresh()
        let big = item("Monitoring", 6, heard: "next week", at: -2), load = item("Load test", 9, heard: nil, at: -2), other = item("Training", 12, heard: nil, at: -2)
        let risk = ProjectStatus.Item(id: UUID(), kind: .risk, text: "No one sees problems early", heardCount: 1, confirmed: true, closed: false, sources: [], updatedAt: at(-2))
        var p = ProjectStatus(name: "Orion", updatedAt: Date())
        p.items = [big, load, other, risk]
        p.gaps = ["Is monitoring ready?"]
        store.saveProject(p)
        store.importJira([JiraItem(key: "ORN-12", summary: "Set up monitoring", type: "Story", status: "In Progress")], source: "one.csv")
        let r = ThingRef.line(big.id), q = ThingRef.question("Is monitoring ready?", project: "Orion")
        XCTAssertEqual(store.mayGoWith(r), [q])
        store.changeThreads { b in
            b.join(r, .jira("ORN-12"), at: Date()); b.join(r, .line(risk.id), at: Date()); b.join(r, q, at: Date())
            b.link(r, .line(load.id), .blocks, state: .confirmed, at: Date())
            // Training waits on this and on the load test, so it isn't free yet.
            b.link(r, .line(other.id), .blocks, state: .confirmed, at: Date()); b.link(.line(load.id), .line(other.id), .blocks, state: .confirmed, at: Date())
        }
        let list = store.ifDone(r)
        XCTAssertEqual(list.map(\.what), [.close, .close, .close, .ticket, .frees])
        XCTAssertEqual(list.last?.thing, .line(load.id))
        store.settle(list, label: "Monitoring: done")
        XCTAssertFalse(store.isOpen(r)); XCTAssertFalse(store.isOpen(.line(risk.id))); XCTAssertFalse(store.isOpen(q))
        XCTAssertEqual(store.jira.changes.map(\.to), ["Done"])
        XCTAssertTrue(store.isOpen(.line(load.id)))
        UndoCenter.shared.undoLatest()
        XCTAssertTrue(store.isOpen(r)); XCTAssertTrue(store.isOpen(.line(risk.id))); XCTAssertTrue(store.isOpen(q))
        XCTAssertEqual(store.jira.changes.count, 0)
    }

    func testANoIsRemembered() {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("things-\(UUID().uuidString)", isDirectory: true)
        let store = MeetingStore(directory: dir)
        let big = item("Monitoring", 6, heard: nil, at: -2)
        var p = ProjectStatus(name: "Orion", updatedAt: Date())
        p.items = [big]
        p.gaps = ["Is monitoring ready?"]
        store.saveProject(p)
        store.notWith(.question("Is monitoring ready?", project: "Orion"), .line(big.id))
        XCTAssertEqual(store.mayGoWith(.line(big.id)), [])
        store.importJira([JiraItem(key: "ORN-1", summary: "X", type: "Story", status: "Draft")], source: "one.csv")
        XCTAssertEqual(store.mayGoWith(.line(big.id)), [])
    }
}

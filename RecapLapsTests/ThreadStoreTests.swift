import XCTest
@testable import RecapLaps

/// Threads in the app (0.70): an import moves the dates that follow it, with one Undo, and never the user's own. Made-up work only.
@MainActor
final class ThreadStoreTests: XCTestCase {
    private var dir: URL!
    private func day(_ d: Double) -> Date { Calendar.current.startOfDay(for: Date()).addingTimeInterval(d * 86_400 + 43_200) }
    private func ticket(_ end: Double) -> JiraItem { var i = JiraItem(key: "ORN-12", summary: "First users", type: "Epic", status: "In Progress"); i.targetEnd = day(end); return i }
    private func make() -> (MeetingStore, UUID) {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("threads-\(UUID().uuidString)", isDirectory: true)
        let store = MeetingStore(directory: dir)
        UndoCenter.shared.startFresh()
        var p = ProjectStatus(name: "Orion", updatedAt: Date())
        let id = UUID()
        p.items = [.init(id: id, kind: .milestone, text: MilestoneEdit.dated("First users", day(10)), heardCount: 1, confirmed: true, closed: false, sources: [], updatedAt: Date(), jiraKey: "ORN-12", reportUses: "jira")]
        store.saveProject(p)
        return (store, id)
    }
    override func tearDown() { if let dir { try? FileManager.default.removeItem(at: dir) } }
    private func text(_ s: MeetingStore) -> String { s.project(named: "Orion")?.items.first?.text ?? "" }

    func testAnImportMovesTheDateAndOneUndoTakesItBack() {
        let (store, id) = make()
        store.importJira([ticket(10)], source: "one.csv")
        XCTAssertEqual(store.threads.date(of: .line(id))?.how, .jira)
        XCTAssertEqual(store.threads.together(with: .line(id)), [.jira("ORN-12")])
        store.importJira([ticket(17)], source: "two.csv")
        XCTAssertEqual(text(store), MilestoneEdit.dated("First users", day(17)))
        UndoCenter.shared.undoLatest()
        XCTAssertEqual(text(store), MilestoneEdit.dated("First users", day(10)))
        XCTAssertEqual(store.threads.date(of: .line(id)).flatMap(\.day).map { Calendar.current.isDate($0, inSameDayAs: day(10)) }, true)
    }

    func testTheUsersDateStaysAndIsAsked() {
        let (store, id) = make()
        store.importJira([ticket(10)], source: "one.csv")
        store.setMilestoneDate(id, day(20), in: "Orion")
        store.importJira([ticket(17)], source: "two.csv")
        XCTAssertEqual(text(store), MilestoneEdit.dated("First users", day(20)))
        XCTAssertEqual(store.importNews.count, 1)
        guard case .differs = store.importNews.first?.what else { return XCTFail("both dates are asked about") }
    }

    func testATicketLeftOutOfTheExportIsAskedAbout() {
        let (store, _) = make()
        var other = JiraItem(key: "ORN-13", summary: "Load test", type: "Epic", status: "In Progress")
        other.targetEnd = day(30)
        store.importJira([ticket(10), other], source: "one.csv")
        XCTAssertEqual(store.importNews, [])
        store.importJira([other], source: "two.csv")
        XCTAssertEqual(store.importNews.map(\.what), [.missing])
        XCTAssertEqual(store.project(named: "Orion")?.items.first?.closed, false)
    }

    func testThreadsAreReadBack() {
        let (store, id) = make()
        store.importJira([ticket(10)], source: "one.csv")
        XCTAssertTrue(FileManager.default.fileExists(atPath: dir.appendingPathComponent("threads.json").path))
        XCTAssertEqual(MeetingStore(directory: dir).threads.together(with: .line(id)), [.jira("ORN-12")])
    }

    func testAnUnreadableFileIsNeverWrittenOver() throws {
        let (store, _) = make()
        _ = store
        let f = dir.appendingPathComponent("threads.json")
        try Data("not a file".utf8).write(to: f)
        let again = MeetingStore(directory: dir)
        again.changeThreads { $0.join(.jira("A-1"), .jira("A-2"), at: Date()) }
        XCTAssertEqual(try String(contentsOf: f, encoding: .utf8), "not a file")
    }
}

import XCTest
@testable import RecapLaps

/// 0.42: one risk on two projects. Made-up work.
final class SharedRiskTests: XCTestCase {
    private let day = Date(timeIntervalSince1970: 1_798_000_000), met = UUID()
    private func page(_ name: String, _ text: String, _ meeting: UUID) -> ProjectStatus {
        var p = ProjectStatus(name: name, updatedAt: day)
        p.items = [.init(id: UUID(), kind: .risk, text: text, heardCount: 1, confirmed: false, closed: false, sources: [.init(meetingID: meeting, meetingTitle: "Sync", date: day, heard: nil)], updatedAt: day)]
        return p
    }

    func testTheSameRiskFromOneMeetingShowsOnce() {
        var a = page("Orion", "The scanner not working could derail the demo", met)
        let b = page("Vega", "The scanner not working could derail the demo.", met)
        let g = SharedRisks.groups([a, b])
        XCTAssertEqual(g.count, 1); XCTAssertEqual(g.first?.also.map(\.project), ["Vega"])
        XCTAssertEqual(SharedRisks.groups([a, page("Vega", "The scanner not working could derail the demo", UUID())]).count, 2, "heard in another meeting")
        XCTAssertEqual(SharedRisks.groups([a, page("Vega", "The scanner is late for the demo", met)]).count, 2, "other words")
        a.items[0].apart = true
        XCTAssertEqual(SharedRisks.groups([a, b]).count, 2, "the user said they're separate")
    }

    @MainActor func testAChangeGoesToBoth() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = MeetingStore(directory: dir)
        let a = page("Orion", "The scanner could derail the demo", met), b = page("Vega", "The scanner could derail the demo", met)
        store.saveProject(a); store.saveProject(b)
        store.setRiskOwner(a.items[0].id, "Ravi Shah", in: "Orion")
        XCTAssertEqual(store.project(named: "Vega")?.items.first?.roamOwner, "Ravi Shah")
        store.moveRisk(b.items[0].id, to: .accepted, in: "Vega")
        XCTAssertEqual(store.project(named: "Orion")?.items.first?.column, .accepted)
        store.separateRisk(a.items[0].id, in: "Orion")
        store.moveRisk(a.items[0].id, to: .mitigated, in: "Orion")
        XCTAssertEqual(store.project(named: "Vega")?.items.first?.column, .accepted)
    }
}

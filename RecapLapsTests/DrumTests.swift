import XCTest
@testable import RecapLaps

/// 0.19: drum rhythms the user feels; no sounds since 0.30.
final class DrumTests: XCTestCase {
    func testThereAreNoSounds() {
        XCTAssertTrue((Bundle.main.urls(forResourcesWithExtension: "wav", subdirectory: nil) ?? []).filter { $0.lastPathComponent.hasPrefix("drum-") }.isEmpty)
    }

    func testHitsAreInOrderAndInRange() {
        for d in Drum.allCases {
            XCTAssertFalse(d.hits.isEmpty)
            XCTAssertEqual(d.hits.map(\.at), d.hits.map(\.at).sorted())
            XCTAssertTrue(d.hits.allSatisfy { (0...1).contains($0.strength) && (0...1).contains($0.pitch) })
        }
    }

    func testTheOneThatSaysMostWins() {
        XCTAssertGreaterThan(Drum.done.weight, Drum.right.weight)
        XCTAssertGreaterThan(Drum.merge.weight, Drum.right.weight)
        XCTAssertGreaterThan(Drum.empty.weight, Drum.done.weight)
    }
}

import XCTest
@testable import RecapLaps

/// 0.19: tube drums.
final class DrumTests: XCTestCase {
    func testEverySoundIsInTheAppAndShort() throws {
        for d in Drum.allCases {
            guard let f = d.file else { XCTAssertEqual(d, .name); continue }
            let url = try XCTUnwrap(Bundle.main.url(forResource: f, withExtension: "wav"), f)
            XCTAssertLessThan(try Data(contentsOf: url).count, 120_000)
        }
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

    /// The drums must be over before the microphone opens.
    func testStartRecordingIsOverInTime() { XCTAssertLessThan(Drum.start.hits.last?.at ?? 1, 0.4) }
}

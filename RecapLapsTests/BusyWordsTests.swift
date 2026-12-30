import XCTest
@testable import RecapLaps

final class BusyWordsTests: XCTestCase {
    func testEveryWordHasATurnBeforeOneComesBack() {
        var w = BusyWords()
        for s in BusyWords.Step.allCases {
            let all = BusyWords.all[s] ?? []
            XCTAssertFalse(all.isEmpty)
            XCTAssertEqual(Set(all.map { _ in w.next(s) }), Set(all))
        }
        let every = BusyWords.all.values.flatMap { $0 }
        XCTAssertEqual(Set(every).count, every.count, "None in two steps")
    }

    func testWhatItCameTo() {
        XCTAssertEqual(BusyWords.result(0), "You\u{2019}re caught up")
        XCTAssertEqual(BusyWords.result(1), "1 new thing")
        XCTAssertEqual(BusyWords.result(3), "3 new things")
    }
}

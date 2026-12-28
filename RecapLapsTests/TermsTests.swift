import XCTest
@testable import RecapLaps

/// 0.41: the words given to Apple's dictation model.
final class TermsTests: XCTestCase {
    func testVocabularyIsShortAndEachOnce() {
        guard #available(iOS 26.0, macOS 26.0, *) else { return }
        XCTAssertEqual(ModernEngine.vocabulary(["Orion", "orion", " ", "Ravi Shah", "x"]), ["Orion", "Ravi Shah"])
        XCTAssertEqual(ModernEngine.vocabulary((0..<300).map { "Term \($0)" }).count, 100)
    }
}

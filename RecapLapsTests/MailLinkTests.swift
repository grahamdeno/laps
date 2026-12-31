import XCTest
@testable import RecapLaps

final class MailLinkTests: XCTestCase {
    func testWordsSurviveTheLink() {
        let u = MailLink.url(to: ["dana+work@example.com"], subject: "Fence & gate?", body: "One\nTwo: 50% + tax")
        XCTAssertEqual(u?.absoluteString, "mailto:dana%2Bwork@example.com?subject=Fence%20%26%20gate%3F&body=One%0D%0ATwo%3A%2050%25%20%2B%20tax")
        XCTAssertNotNil(MailLink.url(to: [], subject: "", body: String(repeating: "Long line \u{2019}\n", count: 900)))
    }
}

import XCTest
@testable import RecapLaps

final class AccountErrorTests: XCTestCase {
    /// 0.35: Settings says which key this device uses without showing it.
    func testWhichKeyIsSaidByItsEnd() {
        XCTAssertNil(Keychain.words(own: nil, synced: nil))
        XCTAssertEqual(Keychain.words(own: nil, synced: "made-up-key-for-tests-WXYZ"), "Ends in WXYZ")
        XCTAssertEqual(Keychain.words(own: "made-up-key-for-tests-ABCD", synced: "made-up-key-for-tests-WXYZ"), "Ends in ABCD, on this device only. Your other devices use one that ends in WXYZ")
    }

    /// 0.35: when the user's Claude account is what stopped it, the message says so and what to do.
    func testAccountLimitsAreSaidPlainly() {
        let limit = ClaudeError.http(status: 400, message: "You have reached your specified API usage limits. You will regain access on 2030-01-01 at 00:00 UTC.").userMessage
        XCTAssertTrue(limit.contains("spending limit"))
        XCTAssertTrue(ClaudeError.http(status: 400, message: "Your credit balance is too low to access the Anthropic API.").userMessage.contains("out of credit"))
        XCTAssertEqual(ClaudeError.http(status: 400, message: "Something else").userMessage, "Something else")
        XCTAssertEqual(ClaudeError.http(status: 429, message: "Slow down").userMessage, "Too many requests right now. Try again in a minute.")
    }
}

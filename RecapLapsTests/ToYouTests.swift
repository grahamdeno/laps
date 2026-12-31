import XCTest
@testable import RecapLaps

/// Jonas talks to the user as "you" (0.73). Made-up names.
final class ToYouTests: XCTestCase {
    private func say(_ t: String) -> String { ToYou.say(t, names: ["Alex Moore", "Alex M.", "Alex"]) }

    func testTheUserIsYou() {
        XCTAssertEqual(say("Alex has the rollback plan."), "You have the rollback plan.")
        XCTAssertEqual(say("Chat with Alex"), "Chat with you")
        XCTAssertEqual(say("Dana asked Alex Moore for the list."), "Dana asked you for the list.")
        XCTAssertEqual(say("Dana waits on Alex's review. Alex owns it."), "Dana waits on your review. You own it.")
        XCTAssertEqual(say("Alex: send the list"), "You: send the list")
        XCTAssertEqual(say("Ravi and Alex M. agree on Friday"), "Ravi and you agree on Friday")
        XCTAssertEqual(say("Alex tries the copy test"), "You try the copy test")
        XCTAssertEqual(say("Alex tries the copy test, then pushes it"), "Alex tries the copy test, then pushes it")
        XCTAssertEqual(say("Alex said yes"), "You said yes")
    }

    func testWhatIsntTheUserIsLeftAlone() {
        XCTAssertEqual(say("Alexandra has it"), "Alexandra has it")
        XCTAssertEqual(say("\u{201C}Alex, can you look?\u{201D} Dana asked"), "\u{201C}Alex, can you look?\u{201D} Dana asked")
        XCTAssertEqual(say("Alex sends his notes on Friday"), "Alex sends his notes on Friday")
        XCTAssertEqual(say("Write to alex@orion.example"), "Write to alex@orion.example")
        XCTAssertEqual(ToYou.say("Alex has it", names: []), "Alex has it")
        XCTAssertEqual(say("Nothing about them"), "Nothing about them")
    }
}

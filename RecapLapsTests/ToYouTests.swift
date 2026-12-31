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

    // MARK: One name on every device

    func testTheNameGoesToTheOtherDevices() {
        var b = WorkBook()
        XCTAssertNil(b.myName)
        b.setMyName("Alex Moore")
        XCTAssertEqual(b.myName, "Alex Moore")
        XCTAssertEqual(SharedName.step(here: "Alex", last: nil, there: nil), .give("Alex"))
        XCTAssertEqual(SharedName.step(here: "", last: nil, there: "Alex Moore"), .take("Alex Moore"))
        XCTAssertEqual(SharedName.step(here: "Alex", last: nil, there: "Alex Moore"), .take("Alex Moore"))
        XCTAssertEqual(SharedName.step(here: "Alex M", last: "Alex Moore", there: "Alex Moore"), .give("Alex M"))
        XCTAssertEqual(SharedName.step(here: "Alex Moore", last: "Alex Moore", there: "Alex M"), .take("Alex M"))
        XCTAssertEqual(SharedName.step(here: "", last: nil, there: nil), .nothing)
    }

    func testTwoDevicesEndOnTheLaterName() throws {
        let t = Date(timeIntervalSince1970: 1_798_300_000)
        var a = WorkBook(), b = WorkBook()
        a.setMyName("Alex", now: t); b.setMyName("Alex Moore", now: t.addingTimeInterval(60))
        XCTAssertEqual(WorkBook.merge(mine: a, theirs: b, base: nil).myName, "Alex Moore")
        XCTAssertEqual(try JSONDecoder().decode(WorkBook.self, from: JSONEncoder().encode(b)).myName, "Alex Moore")
    }

    func testATextIsMeasuredOnceForEachWidth() {
        let t = TextSizes()
        var times = 0
        func size(_ s: String, _ w: CGFloat) -> CGSize { t.of(s, w) { times += 1; return CGSize(width: w, height: CGFloat(s.count)) } }
        _ = size("one", 300); _ = size("one", 300); _ = size("one", 200)
        XCTAssertEqual(times, 2)
        XCTAssertEqual(size("three", 300).height, 5, "new words are measured again")
        XCTAssertEqual(size("one", 300).height, 3)
    }
}

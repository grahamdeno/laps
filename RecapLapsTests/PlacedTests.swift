import XCTest
@testable import RecapLaps

/// 0.76: what Jonas does with people by itself, and clearing what a finished job leaves. Made-up people.
final class PlacedTests: XCTestCase {
    func testOneAddressTwoNames() {
        let had = [Contact(name: "Dana Reyes", email: "dana@example.com"), Contact(name: "Kim Park", email: "kim@example.com")]
        let found = [Contact(name: "Dana Reyes-Cole", email: "DANA@example.com"), Contact(name: "Dana Cole Reyes", email: "dana@example.com"), Contact(name: "Owen Hart", email: "kim@example.com")]
        let j = KnowHow.joined(had, found, known: ["dana reyes"])
        XCTAssertTrue(j.allSatisfy { $0.to == "Dana Reyes" })
        XCTAssertFalse(j.contains { $0.from == "Owen Hart" || $0.to == "Owen Hart" }, "An address passed on isn't the same person")
        XCTAssertTrue(KnowHow.joined(had, [Contact(name: "Dana Cole", email: "dana@example.com")], known: ["dana reyes", "dana cole"]).isEmpty, "Two people the user has are theirs to join")
    }

    func testFactsAreKeptReadAndMerged() throws {
        var k = KnowHow()
        k.setFacts("Dana Reyes", now: Date(timeIntervalSince1970: 10)) { $0.helps = [.init(team: "Data", much: "about half", project: "Orion")]; $0.customerOf = "Vega" }
        let back = try JSONDecoder().decode(KnowHow.self, from: JSONEncoder().encode(k))
        XCTAssertEqual(back.facts("Reyes, Dana")?.helps.first?.words, "about half on Data, for Orion")
        var other = back
        other.setFacts("Dana Reyes", now: Date(timeIntervalSince1970: 20)) { $0.known = .noMatter; $0.helps = [] }
        XCTAssertEqual(KnowHow.merge(mine: k, theirs: other, base: k).facts("Dana Reyes")?.known, .noMatter)
        XCTAssertTrue(try JSONDecoder().decode(KnowHow.self, from: Data("{}".utf8)).facts.isEmpty)
    }

    func testWhichMeetingsGetWords() {
        XCTAssertTrue(StandUp.isOne("Combined Scrum"))
        XCTAssertTrue(StandUp.isOne("Orion stand-up"))
        XCTAssertTrue(StandUp.isOne("D2 | Daily Standup"))
        XCTAssertFalse(StandUp.isOne("Sprint planning"))
        XCTAssertFalse(StandUp.isOne("Vendor call"))
        XCTAssertEqual(StandUp.words(you: ["I sent the list."], people: [.init(name: "Ravi Shah", lines: ["Ravi Shah fixed it."]), .init(name: "Kim Park", lines: [])], blocked: []), "ME\nI sent the list.\n\nRAVI SHAH\nRavi Shah fixed it.")
    }

    func testSaidByTheUser() {
        XCTAssertEqual(ToYou.asMe("You sent Priya your list."), "I sent Priya my list.")
        XCTAssertEqual(ToYou.asMe("Ravi asked you to call, and you are late."), "Ravi asked me to call, and I am late.")
        XCTAssertEqual(ToYou.asMe("Kim is waiting for you."), "Kim is waiting for me.")
        XCTAssertEqual(ToYou.asMe("Ravi said \u{201C}you can go\u{201D} to you."), "Ravi said \u{201C}you can go\u{201D} to me.")
    }

    func testOnlyAQuestionAboutTheJobItselfGoesWithIt() {
        XCTAssertTrue(SameJob.asksIfDone("Did the vendor list go to Priya?", "Send Priya the vendor list to go out") )
        XCTAssertFalse(SameJob.asksIfDone("Who sends Priya the vendor list?", "Send Priya the vendor list"))
        XCTAssertFalse(SameJob.asksIfDone("Did Priya approve the vendor list?", "Send Priya the vendor list"))
    }
}

import XCTest
@testable import RecapLaps

/// 0.75: a story says only what was given. Made-up people and projects.
final class DayStoryTests: XCTestCase {
    private func facts() -> StoryFacts {
        var f = StoryFacts()
        f.add("The copy test failed", from: "Orion sync")
        f.add("Ravi S. is changing the slow step, due January 6", from: "Orion sync")
        f.add("Leaders have the old date", from: "Orion\u{2019}s page")
        return f
    }

    func testASentenceNeedsASourceAndItsNumbers() throws {
        let r = #"{"stories":[{"project":"Orion","lead":{"text":"Orion waits on a copy test.","from":["S1","S2"]},"paragraphs":[[{"text":"Ravi S. changes the slow step by January 6.","from":["s2"]},{"text":"It finishes January 9.","from":["S2"]},{"text":"Everyone is happy.","from":[]},{"text":"Kim said so.","from":["S44"]}]],"watch":{"text":"leaders have the old date.","from":["S3"]}}]}"#
        let s = try XCTUnwrap(StoryPrompt.read("Here it is: " + r, facts: facts(), day: "2026-12-31"))
        XCTAssertEqual(s.parts.count, 1)
        XCTAssertEqual(s.parts[0].paragraphs.flatMap { $0 }.map(\.text), ["Ravi S. changes the slow step by January 6."])
        XCTAssertEqual(s.parts[0].watch?.sources.first?.from, "Orion\u{2019}s page")
    }

    func testAFirstLineOnOneSourceGivesWay() throws {
        let r = #"{"stories":[{"project":"Orion","lead":{"text":"Most of today went into this.","from":["S1"]},"paragraphs":[[{"text":"The copy test failed.","from":["S1"]}]],"watch":null},{"project":"Vega","lead":{"text":"Nothing.","from":[]},"paragraphs":[]}]}"#
        let s = try XCTUnwrap(StoryPrompt.read(r, facts: facts(), day: "d"))
        XCTAssertEqual(s.parts.map(\.lead.text), ["The copy test failed."])
        XCTAssertTrue(s.parts[0].paragraphs.isEmpty)
        XCTAssertNil(StoryPrompt.read("no", facts: facts(), day: "d"))
    }

    func testTheUsersWordsStandAndCanTakeASentenceOut() {
        var s = DayStory(id: "d", parts: [.init(project: "Orion", lead: .init(text: "A"), paragraphs: [[.init(text: "Ravi finished the copy test today"), .init(text: "C")]])])
        let b = s.parts[0].paragraphs[0][0].id, c = s.parts[0].paragraphs[0][1].id
        s.correct(b, "Ravi started the copy test today")
        s.correct(c, " ")
        s.correct(s.parts[0].lead.id, "")
        XCTAssertEqual(s.parts[0].lines.map(\.text), ["A", "Ravi started the copy test today"])
        let again = DayStory(id: "d", parts: [.init(project: "orion", lead: .init(text: "New"), paragraphs: [[.init(text: "Ravi finished the copy test today")]])]).keeping(s)
        XCTAssertEqual(again.parts[0].lines.map(\.text), ["New", "Ravi started the copy test today"])
    }

    func testStoriesAreKeptMergedAndForgottenWithTheirMeeting() throws {
        let m = UUID()
        var a = WorkBook(), b = WorkBook()
        a.stories = [DayStory(id: "2026-12-30", changedAt: Date(timeIntervalSince1970: 1)), DayStory(id: "2026-12-31", changedAt: Date(timeIntervalSince1970: 5), meetings: [m])]
        b.stories = [DayStory(id: "2026-12-31", changedAt: Date(timeIntervalSince1970: 9))]
        XCTAssertEqual(WorkBook.merge(mine: a, theirs: b, base: nil).stories.map(\.changedAt.timeIntervalSince1970), [1, 9])
        XCTAssertEqual(try JSONDecoder().decode(WorkBook.self, from: JSONEncoder().encode(a)).stories.count, 2)
        XCTAssertTrue(try JSONDecoder().decode(WorkBook.self, from: Data("{}".utf8)).stories.isEmpty)
        a.forget(m)
        XCTAssertEqual(a.stories.map(\.id), ["2026-12-30"])
    }

    func testTwoAtMostAndNoneComesBack() {
        let d = UserDefaults(suiteName: "eveningTwoTest")!
        d.removePersistentDomain(forName: "eveningTwoTest")
        XCTAssertEqual(EveningTwo.chosen("d", from: ["a", "b", "c"], keep: d), ["a", "b"])
        XCTAssertEqual(EveningTwo.chosen("d", from: ["c"], keep: d), ["a", "b"])
        XCTAssertEqual(EveningTwo.chosen("e", from: ["c"], keep: d), ["c"])
        XCTAssertEqual(EveningTwo.title(1), "You can stop, except for this")
    }
}

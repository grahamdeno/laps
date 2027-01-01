import XCTest
@testable import RecapLaps

/// 0.82: a page and its conversation. Made-up projects only.
final class TalkPageTests: XCTestCase {
    func testTheButtonsShowTwoThumbSwipesAway() {
        XCTAssertEqual(TalkSpot.at(offset: 0, content: 700, height: 800), TalkSpot())
        let far = TalkSpot.at(offset: 960, content: 4_000, height: 800)
        XCTAssertTrue(far.farDown && far.farUp && far.named)
        XCTAssertFalse(TalkSpot.at(offset: 900, content: 4_000, height: 800).farDown, "not yet two swipes")
        XCTAssertFalse(TalkSpot.at(offset: 2_300, content: 4_000, height: 800).farUp, "nearly at the end")
        XCTAssertTrue(TalkSpot.at(offset: 0, content: 4_000, height: 800).farUp)
    }

    func testATopSaysWhatItIsAndWhere() {
        XCTAssertEqual(PageTop(kind: .action, name: "Send the list", project: "Orion").words, "Action in Orion")
        XCTAssertEqual(PageTop(kind: .project, name: "Orion", project: "Orion").words, "Project")
        XCTAssertEqual(PageTop(kind: .person, name: "Dana R.").words, "Person")
        XCTAssertEqual(ThingKind(.ask), .question)
        XCTAssertEqual(Set(ThingKind.allCases.map(\.lines)).count, ThingKind.allCases.count, "no two share a shape")
    }

    private func turn(_ q: String, _ a: String? = nil, key: String? = nil, title: String? = nil, scope: String? = nil) -> Discussion.Turn {
        var t = Discussion.Turn(id: UUID(), askedAt: Date(), question: q, scopeWords: nil)
        t.answer = a; t.aboutKey = key; t.aboutTitle = title; t.aboutScope = scope
        return t
    }

    func testAPageShowsItsOwnPart() {
        let d = { (t: [Discussion.Turn]) -> Discussion in var d = Discussion(id: TodayThread.shared(TodayLog.day(Date()))); d.turns = t; return d }
        let onReports = turn("Make the weekly one shorter", "Done.", key: "page:reports", title: "Reports")
        let onProjects = turn("Which one should I worry about?", "Orion, because its test is late. Vega is fine.", key: "page:projects", title: "Projects")
        let onVega = turn("Where does it stand?", "On track.", scope: DiscussionScope.project("Vega").raw)
        let parts = OneTalk.parts([], today: d([onReports, onProjects, onVega])), names = ["Orion", "Vega"]
        let orion = AskAbout(scope: .project("Orion"), title: "Orion").subject?.key
        XCTAssertEqual(OneTalk.shown(parts, only: "page:reports", projects: names).map(\.id), [onReports.id])
        XCTAssertEqual(OneTalk.shown(parts, only: orion, projects: names).map(\.id), [onProjects.id], "asked on Projects, about Orion")
        XCTAssertEqual(OneTalk.shown(parts, only: AskAbout(scope: .project("Vega"), title: "Vega").subject?.key, projects: names).map(\.id), [onVega.id])
        XCTAssertEqual(OneTalk.shown(parts, only: nil).count, 3, "everything is still one conversation")
    }

    func testWhatWasSaidUnderTodaysTopThingIsOnlyAGuess() {
        var d = Discussion(id: TodayThread.shared(TodayLog.day(Date())))
        let off = turn("I was off today", "Nothing was due.", key: "M1", title: "Rerun the copy test", scope: DiscussionScope.project("Orion").raw)
        let about = turn("The Orion test runs Monday", "Got it.", key: "M1", title: "Rerun the copy test", scope: DiscussionScope.project("Orion").raw)
        d.turns = [off, about]
        let orion = AskAbout(scope: .project("Orion"), title: "Orion").subject?.key
        XCTAssertEqual(OneTalk.shown(OneTalk.parts([], today: d), only: orion, projects: ["Orion", "Vega"]).map(\.id), [about.id])
    }

    func testAlsoNamesOnlyOneProject() {
        XCTAssertEqual(OneTalk.also(turn("When is the Orion test?"), ["Orion", "Vega"]), "Orion")
        XCTAssertNil(OneTalk.also(turn("Is Orion before Vega?"), ["Orion", "Vega"]))
        XCTAssertNil(OneTalk.also(turn("What about Orionids?"), ["Orion"]))
    }

    @MainActor func testAPlaceHasItsOwnName() {
        let s = MeetingStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true))
        XCTAssertEqual(AskAbout.place(.reports, s).subject?.title, "Reports")
        XCTAssertEqual(AskAbout.place(.projects, s).subject?.key, "page:projects")
        XCTAssertNil(AskAbout.place(.today, s).place)
    }
}

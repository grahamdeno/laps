import XCTest
@testable import RecapLaps

/// 0.21: slides, one page, the story and practice. Everything here is made up.
final class MadeTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_798_300_000)
    private let day: TimeInterval = 86_400

    private func item(_ kind: ProjectStatus.Kind, _ text: String, ago: Double = 5) -> ProjectStatus.Item {
        let at = now.addingTimeInterval(-ago * day)
        return .init(id: UUID(), kind: kind, text: text, heardCount: 1, confirmed: true, closed: false, sources: [.init(meetingID: UUID(), meetingTitle: "Kickoff", date: at, heard: "the words")], updatedAt: at)
    }
    private func page(_ items: [ProjectStatus.Item]) -> ProjectStatus {
        var p = ProjectStatus(name: "ORION", updatedAt: now)
        p.items = items
        return p
    }
    private func on(_ n: Double) -> String { now.addingTimeInterval(n * day).formatted(.dateTime.month(.abbreviated).day()) }

    // MARK: The PowerPoint file

    private func parts(_ slides: [Slide], footer: String = "ORION & team") throws -> [(name: String, text: String)] {
        let url = try XCTUnwrap(Bundle.main.url(forResource: "deck-base", withExtension: "json"))
        let base = try JSONDecoder().decode([String: String].self, from: Data(contentsOf: url))
        return SlideFile.files(slides, dates: [.init(day: "Jan 5", title: "Cutover <now>", past: false), .init(day: "Jan 9", title: "Demo", past: false)], footer: footer, base: base)
    }

    func testEveryPartIsReadableXML() throws {
        let slides = [Slide(kind: .cover, title: "One & only \"cover\"", points: [.init(lead: nil, text: "a < b")]), Slide(kind: .dates, title: "Dates\u{0007}", points: []),
                      Slide(kind: .points, title: "Points", points: [.init(lead: "Lead.", text: "Text"), .init(lead: nil, text: "More")])]
        let all = try parts(slides)
        XCTAssertEqual(all.first?.name, "[Content_Types].xml")
        XCTAssertEqual(all.filter { $0.name.hasPrefix("ppt/slides/slide") }.count, 3)
        XCTAssertEqual(Set(all.map(\.name)).count, all.count)
        for p in all { XCTAssertTrue(XMLParser(data: Data(p.text.utf8)).parse(), p.name) }
    }

    func testTheZipIsRight() {
        XCTAssertEqual(Zip.crc(Data("123456789".utf8)), 0xCBF4_3926)
        let z = Zip.data([("a.xml", "hello"), ("b/c.xml", "")])
        XCTAssertEqual(Array(z.prefix(4)), [0x50, 0x4B, 3, 4])
        XCTAssertEqual(Array(z.suffix(22).prefix(4)), [0x50, 0x4B, 5, 6])
        // The list of contents starts where the end record says.
        let end = Array(z.suffix(22)), at = Int(end[16]) | Int(end[17]) << 8
        XCTAssertEqual(Array(z[at..<at + 4]), [0x50, 0x4B, 1, 2])
        XCTAssertEqual(end[8], 2)
    }

    func testFileNamesAreSafe() {
        XCTAssertEqual(SlideFile.name(Deck(project: "R&D / Phase #2", audience: .customer, slides: [])), "R D Phase 2 for the customer.pptx")
    }

    // MARK: What the AI sends back

    func testSlidesKeepOnlyLinesThatExist() {
        let a = UUID()
        let s = MakePrompt.slides(#"Here: {"slides":[{"kind":"cover","title":"At risk","points":[{"text":"x"}],"from":["L1","L99"]},{"kind":"odd","title":"Next","points":[{"lead":"A.","text":"b"},{"lead":"c"}]},{"title":""}]}"#, ["L1": a], most: 4)
        XCTAssertEqual(s.count, 2)
        XCTAssertEqual(s[0].from, [a])
        XCTAssertEqual(s[1].kind, .points)
        XCTAssertEqual(s[1].points, [.init(lead: "A.", text: "b")])
        XCTAssertTrue(MakePrompt.slides("not json", [:], most: 4).isEmpty)
    }

    func testStoryQuestionsAndCoaching() {
        let a = UUID()
        XCTAssertEqual(MakePrompt.beats(#"{"beats":[{"day":"Dec 1","title":"It began","text":"t","from":"L1"},{"title":"no day"}]}"#, ["L1": a]).map(\.from), [a])
        XCTAssertEqual(MakePrompt.questions(#"{"questions":[{"question":"Why?","from":["L1"]},{"question":""}]}"#, ["L1": a]).count, 1)
        let c = MakePrompt.coaching(#"{"landed":"Clear.","try":""}"#)
        XCTAssertEqual(c?.landed, "Clear.")
        XCTAssertNil(c?.tryThis)
        XCTAssertNil(MakePrompt.coaching("{}"))
    }

    func testThePageSentHasShortNamesAndLeavesOutWhatThePositionRulesOut() {
        var risk = item(.risk, "One database admin")
        risk.roamOwner = "Dana Reyes"
        var out = item(.risk, "Ruled out")
        out.outOfPlan = true
        let t = MakePrompt.page(page([risk, out]), actions: [], reason: nil)
        XCTAssertTrue(t.text.contains("Dana R."))
        XCTAssertFalse(t.text.contains("Reyes"))
        XCTAssertFalse(t.text.contains("Ruled out"))
        XCTAssertEqual(Array(t.handles.values), [risk.id])
    }

    // MARK: Dates and the one page

    func testDatesRunFromTheStartThroughNow() {
        let d = MakeDate.list(page([item(.milestone, "Cutover \(on(10))", ago: 20), item(.milestone, "Demo \(on(4))")]), now: now)
        XCTAssertEqual(d.map(\.title).first, "Kickoff")
        XCTAssertEqual(d.map(\.past), [true, true, false, false])
        XCTAssertEqual(d[1].title, "Now")
        XCTAssertTrue(d[2].title.contains("Demo"))
    }

    @MainActor
    func testOnePageLeavesOutEmptyParts() {
        let p = page([item(.risk, "One database admin"), item(.ask, "Approve the window")])
        XCTAssertEqual(OnePageCard.blocks(p, actions: [], for: .leaders, now: now).map(\.title), ["In the way", "We need"])
        let dated = OnePageCard.blocks(page([item(.milestone, "Demo \(on(4))")]), actions: [], for: .leaders, now: now)
        XCTAssertEqual(dated.first?.lines, ["\(on(4)): Demo"])
        XCTAssertEqual(OnePageCard.blocks(p, actions: [], for: .team, now: now).map(\.title), ["In the way"])
    }

    // MARK: Saving

    func testTwoDevicesKeepBoth() {
        var a = MadeBook(), b = MadeBook()
        a.stories = [Story(project: "ORION", beats: [])]
        a.updatedAt = now
        b.decks = [Deck(project: "ORION", audience: .team, slides: [])]
        b.updatedAt = now.addingTimeInterval(5)
        let m = MadeBook.merge(mine: a, theirs: b, base: MadeBook())
        XCTAssertEqual(m.stories.count, 1)
        XCTAssertEqual(m.decks.count, 1)
    }

    func testAnUnknownValueNeverLosesTheRest() throws {
        let one = Deck(project: "ORION", audience: .leaders, slides: [Slide(kind: .cover, title: "T")])
        var json = try XCTUnwrap(String(data: JSONEncoder().encode(one), encoding: .utf8))
        json = json.replacingOccurrences(of: "\"cover\"", with: "\"later\"").replacingOccurrences(of: "\"Leaders\"", with: "\"Board\"")
        let book = try JSONDecoder().decode(MadeBook.self, from: Data("{\"decks\":[\(json),{\"bad\":1}]}".utf8))
        XCTAssertEqual(book.decks.count, 1)
        XCTAssertEqual(book.decks[0].slides[0].kind, .points)
        XCTAssertEqual(book.decks[0].audience, .leaders)
    }
}

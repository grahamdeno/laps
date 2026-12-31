import XCTest
import SwiftUI
@testable import RecapLaps

@MainActor
final class AskQuoteTests: XCTestCase {
    func testWordsAndQuestionComeApartAgain() {
        let q = AskQuote("We need a rollback\n window  first", from: "Sprint review, Dec 18")!
        let kept = q.with("What does this mean?")
        XCTAssertTrue(kept.hasPrefix("About these words, from Sprint review, Dec 18: \u{201C}We need a rollback window first\u{201D}"))
        XCTAssertEqual(AskQuote.read(kept).quote, q)
        XCTAssertEqual(AskQuote.read(kept).question, "What does this mean?")
        let bare = AskQuote("Cutover")!
        XCTAssertEqual(AskQuote.read(bare.with("Who?")).quote, bare)
    }

    func testAnOrdinaryQuestionIsLeftAlone() {
        XCTAssertNil(AskQuote.read("What do I owe this week?").quote)
        XCTAssertEqual(AskQuote.read("About these words").question, "About these words")
        XCTAssertNil(AskQuote("  \n "))
        XCTAssertLessThanOrEqual(AskQuote(String(repeating: "a", count: 5_000))!.text.count, AskQuote.most + 1)
    }

    func testAConversationIsNamedByItsQuestion() {
        var d = Discussion(scope: .all)
        d.turns = [Discussion.Turn(id: UUID(), askedAt: Date(), question: AskQuote("Cutover")!.with("Who owns this?"))]
        XCTAssertEqual(d.title, "Who owns this?")
    }

    func testAskingFromAPageOpensAboutThatPage() {
        let s = MeetingStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true))
        s.saveProject(ProjectStatus(name: "ORION", updatedAt: Date()))
        let ask = AskAnywhere.shared
        ask.putDown(s)
        let about = AskAbout(scope: .project("ORION"), title: "ORION")
        ask.ask("The copy test failed", about: about, s)
        XCTAssertTrue(ask.open)
        XCTAssertEqual(ask.quote, AskQuote("The copy test failed", from: "ORION"))
        XCTAssertEqual(ask.talk?.about, about)
        ask.quote = nil
        ask.putDown(s)
    }

    /// One text, so a selection runs across lines; a bar covers neighbors in someone's words (0.51).
    func testSeveralLinesAreOneText() {
        let made = ReadingDoc.made(AnswerText.parts([.text("First line"), .item(mark: "\u{2022}", text: "A point", deep: false), .quote("It passed", from: "Priya"), .text("Last")]))
        XCTAssertEqual(made.text.string, "First line\n\u{2022}\tA point\nIt passed\nPriya\nLast")
        XCTAssertEqual(made.bars.count, 1)
        XCTAssertEqual((made.text.string as NSString).substring(with: made.bars[0]), "It passed\nPriya")
        XCTAssertEqual(ReadingDoc.made([]).text.length, 0)
    }

    /// Drawn for real, on a screen: made the wrong way, it crashed the first time it was laid out (0.51).
    @MainActor func testAnAnswerIsDrawn() async throws {
        let doc = AnswerText("First line.\n- A point\n- Another point\n\n> It passed this morning (Priya, Orion sync)\n\nLast line.").frame(width: 320)
        #if os(iOS)
        let host = UIHostingController(rootView: doc), window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 800))
        window.rootViewController = host
        window.isHidden = false
        for _ in 0..<5 { host.view.setNeedsLayout(); host.view.layoutIfNeeded(); try await Task.sleep(nanoseconds: 60_000_000) }
        XCTAssertGreaterThan(host.sizeThatFits(in: CGSize(width: 320, height: 2000)).height, 80)
        window.isHidden = true
        #endif
    }

    func testBoldStaysBold() {
        let t = ReadingText.styled(BriefCard.markdown("**At risk.** The test failed"), .body, Theme.ink)
        XCTAssertEqual(t.string, "At risk. The test failed")
        let first = t.attribute(.font, at: 0, effectiveRange: nil) as? NSObject, last = t.attribute(.font, at: t.length - 1, effectiveRange: nil) as? NSObject
        XCTAssertNotEqual(first, last)
    }
}

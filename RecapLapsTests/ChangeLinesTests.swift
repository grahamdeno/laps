import XCTest
@testable import RecapLaps

/// A project's waiting changes in the Inbox (0.9.9): what matters first, repeats joined, nothing lost or confirmed unseen.
final class ChangeLinesTests: XCTestCase {
    private let day = Date(timeIntervalSince1970: 1_790_000_000)
    private let first = UUID(), second = UUID()

    /// A page after two meetings, built the way the app builds it.
    private func page(_ a: [StatusBook.Update.Change], _ b: [StatusBook.Update.Change] = [], level: ProjectStatus.Level? = nil) -> ProjectStatus {
        var p = ProjectStatus(name: "ORION", updatedAt: day)
        p = StatusBook.apply(.init(level: level, note: level == nil ? nil : "The wood is late.", changes: a, gaps: []), to: p,
                             meetingID: first, meetingTitle: "Shed review", date: day)
        return StatusBook.apply(.init(level: nil, note: nil, changes: b, gaps: []), to: p,
                                meetingID: second, meetingTitle: "Shed sync", date: day + 86_400)
    }

    private func add(_ kind: ProjectStatus.Kind, _ text: String, likelihood: Int? = nil, impact: Int? = nil) -> StatusBook.Update.Change {
        .init(action: .add, ref: nil, kind: kind, text: text, heard: "Words from \(text)", likelihood: likelihood, impact: impact)
    }

    func testWhatMattersIsFirstAndTheRestIsFoldedWithNothingLost() {
        let asks = ["Ravi to lend a ladder", "Dana to pick the paint", "Priya to order hinges", "Pat to find a plumber"].map { add(.ask, $0) }
        let p = page(asks + [add(.risk, "Rain floods the floor", likelihood: 3, impact: 3), add(.risk, "Paint may fade", likelihood: 1, impact: 1),
                             add(.decision, "Use cedar boards"), add(.milestone, "Roof on; Jan 9")], level: .atRisk)
        let l = ChangeLines(p.proposals, on: p)
        XCTAssertEqual(Set(l.first.map(\.main.text)), ["Not known yet → At risk", "Rain floods the floor", "Use cedar boards", "Roof on; Jan 9"])
        XCTAssertEqual(l.smaller.count, 5)
        XCTAssertEqual(l.count, p.proposals.count)
    }

    func testFoldedOnesStayFoldedOnceTheOthersAreAnswered() {
        let p = page((1...5).map { add(.ask, "Ask number \($0)") } + [add(.risk, "Paint may fade"), add(.decision, "Use cedar boards")])
        let before = ChangeLines(p.proposals, on: p)
        XCTAssertEqual(before.foldWords, "6 more changes, 1 of them a risk without a score")
        let after = before.first.reduce(p) { StatusBook.confirm($1, in: $0) }
        let kept = ChangeLines(after.proposals, on: after, keepFolded: true)
        XCTAssertTrue(kept.first.isEmpty)
        XCTAssertEqual(kept.smaller.count, 6)
        XCTAssertEqual(kept.foldWords, "6 changes left, 1 of them a risk without a score")
    }

    func testAFewSmallOnesArentFolded() {
        let p = page([add(.decision, "Use cedar boards"), add(.ask, "Ravi to lend a ladder")])
        XCTAssertEqual(ChangeLines(p.proposals, on: p).first.count, 2)
        let small = page((1...6).map { add(.ask, "Ask number \($0)") })
        XCTAssertTrue(ChangeLines(small.proposals, on: small).smaller.isEmpty, "with nothing above them there is nothing to fold under")
    }

    func testTheSamePointFromTwoMeetingsIsOneLineAndConfirmingJoinsIt() {
        let p = page([add(.risk, "The cedar boards may arrive late from the yard")],
                     [add(.risk, "Cedar boards may arrive late from the yard", likelihood: 2, impact: 3), add(.risk, "Rain floods the floor")])
        let l = ChangeLines(p.proposals, on: p)
        XCTAssertEqual(l.count, 2)
        guard let both = l.first.first(where: { !$0.also.isEmpty }) else { return XCTFail("not joined") }
        XCTAssertEqual(both.main.meetingID, second, "the newest wording")
        let yes = StatusBook.confirm(both, in: p)
        XCTAssertEqual(yes.items.count, 2)
        XCTAssertEqual(yes.proposals.count, 1)
        let kept = yes.items.first { $0.id == both.main.itemID }
        XCTAssertEqual(kept?.confirmed, true)
        XCTAssertEqual(kept?.heardCount, 2)
        XCTAssertEqual(Set(kept?.sources.map(\.meetingID) ?? []), [first, second])
        XCTAssertEqual(kept?.impact, 3)
        XCTAssertEqual(kept?.sources.last?.meetingID, second, "the latest meeting is still shown as the latest")
        let no = StatusBook.reject(both, in: p)
        XCTAssertEqual(no.items.map(\.text), ["Rain floods the floor"])
        XCTAssertEqual(no.proposals.count, 1)
    }

    func testDifferentDatesNumbersOrAnswersAreNeverJoined() {
        XCTAssertTrue(ChangeLines.sameThing("The cedar boards may arrive late", "Cedar boards may arrive late."))
        XCTAssertFalse(ChangeLines.sameThing("Roof boards fitted and painted; Jan 9", "Roof boards fitted and painted; Jan 12"))
        XCTAssertFalse(ChangeLines.sameThing("Roof boards fitted and painted by Friday", "Roof boards fitted and painted by Monday"))
        XCTAssertFalse(ChangeLines.sameThing("Cedar boards approved for the roof", "Cedar boards not approved for the roof"))
        XCTAssertFalse(ChangeLines.sameThing("Cedar boards are approved for the roof", "Cedar boards aren\u{2019}t approved for the roof"))
        XCTAssertFalse(ChangeLines.sameThing("Paint the door", "Order the hinges"))
        XCTAssertFalse(ChangeLines.sameThing("Roof boards fitted and painted by Friday", "Roof boards fitted and painted"), "a date isn't lost")
        XCTAssertFalse(ChangeLines.sameThing("Dana will call Ravi about boards", "Ravi will call Dana about boards"))
        XCTAssertFalse(ChangeLines.sameThing("Move the cedar order from the yard to the mill", "Move the cedar order from the mill to the yard"))
        XCTAssertFalse(ChangeLines.sameThing("Board approved cedar order from the yard supplier", "Board rejected cedar order from the yard supplier"))
        XCTAssertFalse(ChangeLines.sameThing("Team A finishes the roof frame inspection", "Team B finishes the roof frame inspection"))
        XCTAssertFalse(ChangeLines.sameThing("Order two more cedar boards for the roof frame", "Order three more cedar boards for the roof frame"))
        XCTAssertFalse(ChangeLines.sameThing("Dana to confirm cedar board delivery schedule with yard supplier",
                                             "Ravi to confirm cedar board delivery schedule with yard supplier"))
        XCTAssertFalse(ChangeLines.sameThing("Cedar boards approved for the roof frame", "Cedar boards approved for the roof frame pending inspection"))
    }

    func testALineChangedSinceIsNotJoined() {
        var p = page([add(.risk, "The cedar boards may arrive late from the yard")], [add(.risk, "Cedar boards may arrive late from the yard")])
        p.items[0].text = "The boards came"
        XCTAssertEqual(ChangeLines(p.proposals, on: p).count, 2)
    }

    func testTheRowReadsWell() {
        let p = page([add(.decision, "Use cedar boards."), add(.ask, "Ravi to lend a ladder")])
        XCTAssertEqual(Inbox.changeLine(ChangeLines(p.proposals, on: p)), "Use cedar boards, and 1 more")
        XCTAssertEqual(Inbox.changeLine(ChangeLines(Array(p.proposals.prefix(1)), on: p)), "Use cedar boards.")
    }
}

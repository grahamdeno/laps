import XCTest
@testable import RecapLaps

/// One thread per thing (0.70): what belongs together, what waits on what, how dates are known, and two devices at once. Made-up work only.
final class ThreadBookTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    private func at(_ h: Double) -> Date { t0.addingTimeInterval(h * 3600) }
    private let a = ThingRef.action(UUID()), m = ThingRef.line(UUID()), r = ThingRef.line(UUID()), j = ThingRef.jira("ORN-12"), q = ThingRef.question("Who approves it?", project: "Orion")

    func testThingsJoinOneThread() {
        var b = ThreadBook()
        b.join(a, j, at: at(0)); b.join(m, q, at: at(1)); b.join(j, m, at: at(2))
        XCTAssertEqual(b.threads.count, 1)
        XCTAssertEqual(Set(b.together(with: a)), [j, m, q])
        b.takeOff(q, at: at(3))
        XCTAssertNil(b.thread(of: q))
        XCTAssertTrue(b.saidApart(q, a))
        b.join(q, a, at: at(4))
        XCTAssertFalse(b.saidApart(q, a))
    }

    func testOnlyAConfirmedLinkBlocks() {
        var b = ThreadBook()
        b.link(j, m, .blocks, state: .suggested, at: at(0))
        XCTAssertEqual(b.waitsOn(m), [])
        b.answer(b.links[0].id, .confirmed, at: at(1))
        XCTAssertEqual(b.waitsOn(m), [j])
        // Things on one thread count as one.
        b.join(j, a, at: at(2))
        XCTAssertEqual(b.waiting(for: a), [m])
    }

    func testARefusedLinkStaysAway() {
        var b = ThreadBook()
        b.link(j, m, .blocks, state: .suggested, at: at(0))
        b.answer(b.links[0].id, .refused, at: at(1))
        b.link(j, m, .blocks, state: .suggested, at: at(2))
        XCTAssertEqual(b.links(of: m), [])
        b.link(j, m, .blocks, state: .confirmed, byUser: true, at: at(3))
        XCTAssertEqual(b.waitsOn(m), [j])
    }

    func testALoopIsFoundAndNeverFollowedForever() {
        var b = ThreadBook()
        b.link(a, m, .blocks, state: .confirmed, at: at(0)); b.link(m, r, .blocks, state: .confirmed, at: at(0))
        XCTAssertEqual(b.allWaiting(for: a), [m, r])
        XCTAssertFalse(b.isLoop(a))
        b.link(r, a, .blocks, state: .confirmed, at: at(1))
        XCTAssertTrue(b.isLoop(a))
        XCTAssertEqual(b.allWaiting(for: a), [m, r])
    }

    func testJirasLinksBecomeFour() {
        XCTAssertEqual(ThingLink.Kind.jira("is blocked by")?.kind, .blocks)
        XCTAssertEqual(ThingLink.Kind.jira("is blocked by")?.forward, false)
        XCTAssertEqual(ThingLink.Kind.jira("Depends on")?.forward, false)
        XCTAssertEqual(ThingLink.Kind.jira("Split to")?.kind, .parent)
        XCTAssertEqual(ThingLink.Kind.jira("clones")?.kind, .relates)
        XCTAssertNil(ThingLink.Kind.jira("has to be finished together with"))
    }

    func testAWorkedOutDateIsNeverLate() {
        var b = ThreadBook()
        b.setDate(m, at(-72), how: .workedOut, said: SaidBy(words: "next week", who: nil, meetingID: nil, meetingTitle: nil, at: at(-200)), at: at(-200))
        XCTAssertEqual(b.date(of: m)?.isLate(at(0)), false)
        XCTAssertEqual(b.date(of: m)?.words, "Worked out from \u{201C}next week\u{201D}")
        b.setDate(m, at(-72), how: .said, said: SaidBy(words: nil, who: "Ravi", meetingID: nil, meetingTitle: nil, at: at(-100)), at: at(-100))
        XCTAssertEqual(b.date(of: m)?.isLate(at(0)), true)
        XCTAssertEqual(b.date(of: m)?.before.count, 1)
    }

    func testTheUsersDateIsNeverReplaced() {
        var b = ThreadBook()
        b.setDate(m, at(48), how: .jira, follows: "ORN-12", at: at(0))
        b.setDate(m, at(96), how: .setByUser, at: at(1))
        XCTAssertFalse(b.setDate(m, at(24), how: .jira, follows: "ORN-12", at: at(2)))
        XCTAssertEqual(b.date(of: m)?.day, at(96))
        XCTAssertEqual(b.date(of: m)?.before.map(\.how), [.jira])
    }

    func testOnlyTheLowestTicketIsLinked() {
        let up = ["ORN-12": "ORN-5", "ORN-5": "ORN-1"]
        XCTAssertEqual(ThreadBook.lowest(["ORN-1", "ORN-12", "ORN-5", "VGA-3", "ORN-12"], parents: up), ["ORN-12", "VGA-3"])
        XCTAssertEqual(ThreadBook.lowest(["A-1", "A-2"], parents: ["A-1": "A-2", "A-2": "A-1"]), [], "a loop in Jira doesn't hang")
    }

    func testAProposalKeepsEverythingWhenItGetsItsKey() {
        var b = ThreadBook()
        let new = ThingRef.jira("NEW-3")
        b.join(a, new, at: at(0)); b.link(new, m, .blocks, state: .confirmed, at: at(0)); b.setDate(m, at(48), how: .jira, follows: "NEW-3", at: at(0))
        let code = b.code(for: "NEW-3", at: at(0))
        b.landed("NEW-3", as: "ORN-40", at: at(1))
        XCTAssertEqual(b.together(with: a), [.jira("ORN-40")])
        XCTAssertEqual(b.waitsOn(m), [.jira("ORN-40")])
        XCTAssertEqual(b.date(of: m)?.follows, "ORN-40")
        XCTAssertEqual(b.code(for: "orn-40", at: at(2)), code)
        XCTAssertEqual(b.code(for: "ORN-41", at: at(2)), "J-0002")
    }

    func testTwoDevicesKeepBothSidesWork() {
        var base = ThreadBook()
        base.join(a, j, at: at(0))
        var x = base, y = base
        x.join(j, m, at: at(1)); x.setDate(m, at(48), how: .setByUser, at: at(1)); _ = x.code(for: "ORN-1", at: at(1))
        y.join(q, r, at: at(2)); y.link(a, r, .blocks, state: .confirmed, at: at(2)); y.setDate(m, at(24), how: .jira, follows: "ORN-12", at: at(3)); _ = y.code(for: "ORN-2", at: at(3))
        for z in [ThreadBook.merge(mine: x, theirs: y, base: base), ThreadBook.merge(mine: y, theirs: x, base: base)] {
            XCTAssertEqual(Set(z.together(with: a)), [j, m])
            XCTAssertEqual(z.together(with: q), [r])
            XCTAssertEqual(z.waitsOn(r), [a])
            XCTAssertEqual(z.date(of: m)?.how, .setByUser)
            XCTAssertEqual(Set(z.codes.values).count, 2)
        }
    }

    func testAThreadTakenApartOnOneDeviceStaysApart() {
        var base = ThreadBook()
        base.join(a, j, at: at(0)); base.join(a, m, at: at(0))
        var x = base
        x.takeOff(m, at: at(1))
        var y = base
        y.join(a, q, at: at(2))
        let z = ThreadBook.merge(mine: x, theirs: y, base: base)
        XCTAssertEqual(Set(z.together(with: a)), [j, q])
        XCTAssertNil(z.thread(of: m))
    }

    func testUndoTakesOutOnlyItsOwnChange() {
        var before = ThreadBook()
        before.join(a, j, at: at(0)); before.setDate(m, at(48), how: .jira, follows: "ORN-12", at: at(0))
        var after = before
        after.setDate(m, at(96), how: .setByUser, at: at(1)); after.join(m, a, at: at(1)); after.link(a, r, .blocks, state: .confirmed, at: at(1))
        XCTAssertEqual(after.takingOut(from: before, to: after), { var x = before; x.updatedAt = after.updatedAt; return x }())
        // Something else done since stays.
        var later = after
        later.join(q, r, at: at(2))
        let back = later.takingOut(from: before, to: after)
        XCTAssertEqual(back.date(of: m)?.day, at(48))
        XCTAssertEqual(back.together(with: q), [r])
        XCTAssertEqual(back.together(with: a), [j])
        XCTAssertEqual(back.links, [])
    }

    func testAFileFromALaterVersionStillReads() throws {
        let json = #"{"threads":[{"id":"\#(UUID().uuidString)","things":[{"kind":"document","id":"x"},{"kind":"jira","id":"ORN-1"}],"updatedAt":1},{"broken":true}],"links":[{"kind":"somethingNew"}],"codes":{"ORN-1":"J-0007"},"more":[1]}"#
        let b = try JSONDecoder().decode(ThreadBook.self, from: Data(json.utf8))
        XCTAssertEqual(b.threads.count, 1)
        XCTAssertEqual(b.threads[0].things[0].kind, "document")
        XCTAssertEqual(b.links.count, 0)
        XCTAssertEqual(b.codes["ORN-1"], "J-0007")
    }
}

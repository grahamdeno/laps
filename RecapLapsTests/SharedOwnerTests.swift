import XCTest
@testable import RecapLaps

/// Shared work and work under the user's full name is on their list (0.61).
final class SharedOwnerTests: XCTestCase {
    private let me = "Lena Ortiz"
    private func person(_ n: String) -> Person { Person(name: n, role: "") }
    private var team: [Person] { [person("Lena Ortiz"), person("Dana Reyes")] }

    private func meeting(_ owner: String?, mine: Bool? = nil) -> Meeting {
        var m = Meeting.new(startedAt: Date(timeIntervalSince1970: 1_790_000_000))
        var a = ActionItem(id: UUID(), text: "Send the plan", done: false)
        a.owner = owner; a.mine = mine
        m.actions = [a]
        return m
    }

    func testFullNameAndSharedNamesAreYours() {
        for o in ["Lena Ortiz", "Ortiz, Lena", "Dana Reyes and Lena Ortiz", "Dana / Lena", "Lena"] {
            XCTAssertEqual(meeting(o, mine: false).readingOwners(me: me, people: team).actions?.first?.mine, true, o)
        }
    }

    func testOthersStayTheirs() {
        for o in ["Dana Reyes", "Whole group", "Lena Park", "Voice 3", ""] {
            XCTAssertNotEqual(meeting(o, mine: false).readingOwners(me: me, people: team).actions?.first?.mine, true, o)
        }
        // Two people with the same first name: only the full name counts.
        XCTAssertFalse(SharedOwner.includes(me, in: "Lena", people: team + [person("Lena Park")]))
        XCTAssertFalse(SharedOwner.includes("", in: "Lena", people: team))
    }

    /// However the user is written, it's the user; and nobody else is (0.68).
    func testEveryWayOfWritingYouIsYou() {
        for n in ["Lena", "Lena O.", "Lena Ortiz", "Ortiz, Lena", "Lena M. Ortiz"] { XCTAssertTrue(SharedOwner.isSame(me, n, people: team), n) }
        // The app knows only a first name or an initial.
        XCTAssertTrue(SharedOwner.isSame("Lena", "Lena Ortiz", people: team))
        XCTAssertTrue(SharedOwner.isSame("Lena O.", "Lena Ortiz", people: team))
        for n in ["Lena Park", "Lena P.", "Dana Reyes", "Dana", ""] { XCTAssertFalse(SharedOwner.isSame(me, n, people: team), n) }
        let two = team + [person("Lena Park")]
        XCTAssertFalse(SharedOwner.isSame(me, "Lena", people: two))
        XCTAssertFalse(SharedOwner.isSame("Lena", "Lena Ortiz", people: two))
        XCTAssertTrue(SharedOwner.isSame(me, "Lena O.", people: two))
    }

    func testNotMineTakesOnlyYouOut() {
        XCTAssertEqual(SharedOwner.without(me, "Dana Reyes and Lena Ortiz", people: team), "Dana Reyes")
        XCTAssertNil(SharedOwner.without(me, "Lena Ortiz", people: team))
        XCTAssertEqual(SharedOwner.without(me, "Dana Reyes", people: team), "Dana Reyes")
        XCTAssertEqual(SharedOwner.others(me, "Dana Reyes and Lena Ortiz"), ["Dana Reyes"])
        XCTAssertEqual(SharedOwner.others(me, "Lena Ortiz"), [])
    }

    func testAVoiceWithoutANameOwnsNothing() {
        let body = LivingDocs.openNow(projects: [], meetings: [meeting("Voice 3")]).body
        XCTAssertFalse(body.contains("Voice 3"))
        XCTAssertTrue(body.contains("Actions with nobody named"))
    }
}

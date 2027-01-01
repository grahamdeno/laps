import XCTest
@testable import RecapLaps

/// What people go by (0.78). Made-up people only.
final class GoesByTests: XCTestCase {
    override func setUp() {
        GoesBy.set([Person(name: "Rowan Ellis", role: "", also: ["Ro"], called: "MAJ Ellis"), Person(name: "Marcus Lee", role: "", called: "Mack"), Person(name: "Dana Reyes", role: ""),
                    Person(name: "Dana Ortiz", role: ""), Person(name: "Kevin Foss", role: "", called: "F Kevin"), Person(name: "Priya Shah", role: "")])
    }
    override func tearDown() { GoesBy.set([]) }

    func testShownWrittenAndSentAgree() {
        XCTAssertEqual(GoesBy.shown("Rowan Ellis"), "MAJ Ellis")
        XCTAssertEqual(TeamName.short("Ellis, Rowan CTR"), "MAJ Ellis")
        XCTAssertEqual(TeamName.short("Rowan E."), "MAJ Ellis")
        XCTAssertEqual(MeetingBrief.first("Rowan Ellis"), "MAJ Ellis")
        XCTAssertEqual(MeetingBrief.greet("Rowan Ellis"), "MAJ Ellis")
    }

    func testNobodyElseChanges() {
        XCTAssertEqual(GoesBy.shown("Priya Shah"), "Priya S.")
        XCTAssertEqual(TeamName.short("Priya Shah"), "Priya S.")
        XCTAssertEqual(MeetingBrief.first("Priya Shah"), "Priya")
        // Two Danas: the button says which; a greeting stays a first name.
        XCTAssertEqual(MeetingBrief.first("Dana Reyes"), "Dana R.")
        XCTAssertEqual(MeetingBrief.greet("Dana Reyes"), "Dana")
    }

    func testTwoPeopleWhoWouldReadTheSameKeepTheWholeName() {
        GoesBy.set([Person(name: "Dana Reyes", role: ""), Person(name: "Dana Ruiz", role: "")])
        XCTAssertEqual(GoesBy.shown("Dana Reyes"), "Dana Reyes")
    }

    func testSentences() {
        XCTAssertEqual(GoesBy.say("Rowan Ellis owes Rowan E. a reply"), "MAJ Ellis owes MAJ Ellis a reply")
        XCTAssertEqual(GoesBy.say("Ask Rowan about it"), "Ask MAJ Ellis about it")
        XCTAssertEqual(GoesBy.say("MAJ Ellis and F Kevin met"), "MAJ Ellis and F Kevin met")
        XCTAssertEqual(GoesBy.say("Kevin Foss has it"), "F Kevin has it")
        XCTAssertEqual(GoesBy.say("It went to Priya Shah."), "It went to Priya S.")
        // Another Rowan isn't this one.
        XCTAssertEqual(GoesBy.say("Rowan Hale is new"), "Rowan Hale is new")
        XCTAssertEqual(GoesBy.say("Ask Dana about it"), "Ask Dana about it")
    }

    func testRanksOutLoud() {
        XCTAssertEqual(GoesBy.aloud("Ask LTC Ellis today"), "Ask Lieutenant Colonel Ellis today")
        XCTAssertEqual(GoesBy.aloud("The MG team and COL review"), "The MG team and COL review")
    }

    func testARankIsNobodysFirstName() {
        let people = [Person(name: "Rowan Ellis", role: "", called: "MAJ Ellis")]
        XCTAssertEqual(MeetingFocus.matchPerson("MAJ Ellis", people: people)?.name, "Rowan Ellis")
        XCTAssertNil(MeetingFocus.matchPerson("MAJ Hale", people: people))
    }

    func testHowLong() {
        XCTAssertEqual(WorkingLine.time(8.9), "8s")
        XCTAssertEqual(WorkingLine.time(65), "1m 5s")
        XCTAssertEqual(WorkingLine.time(-1), "0s")
    }

    /// The moving picture stays inside its box, whatever the moment, and starts and ends each round as one dot.
    func testTheStatusPictureStaysInItsBox() {
        for i in 0..<1200 {
            let t = Double(i) * 0.01
            for n in ThoughtWeb.nodes(at: t) {
                XCTAssertTrue(n.r >= 1.5 && n.r < 9, "\(t)")
                XCTAssertTrue(n.x - n.r > -3 && n.x + n.r < 47 && n.y - n.r > -3 && n.y + n.r < 47, "\(t)")
            }
        }
        for n in ThoughtWeb.nodes(at: ThoughtWeb.round - 0.05) { XCTAssertEqual(hypot(n.x - 22, n.y - 22), 0, accuracy: 0.6) }
    }

    func testReadingAList() {
        let l = GoesBy.read("Rowan Ellis = MAJ Ellis; Ro, R. Ellis\n\u{2022} Lee, Marcus: Mack\nPriya Shah = ?\nnot a line\nRowan Ellis = twice")
        XCTAssertEqual(l.map(\.name), ["Rowan Ellis", "Marcus Lee", "Priya Shah"])
        XCTAssertEqual(l.map(\.goesBy), ["MAJ Ellis", "Mack", ""])
        XCTAssertEqual(l[0].also, ["Ro", "R. Ellis"])
    }

    @MainActor func testKeepingAListIsOneUndo() throws {
        let store = MeetingStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        store.setPeople([Person(name: "Rowan Ellis", role: "Lead")])
        store.keepGoesBy(GoesBy.read("Rowan Ellis = MAJ Ellis\nMarcus Lee = Mack"))
        XCTAssertEqual(store.people.first { $0.name == "Rowan Ellis" }?.called, "MAJ Ellis")
        XCTAssertEqual(store.people.first { $0.name == "Rowan Ellis" }?.role, "Lead")
        XCTAssertEqual(store.people.first { $0.name == "Marcus Lee" }?.called, "Mack")
        store.changeGoesBy(.init(name: "Marcus Lee", goesBy: ""))
        XCTAssertNil(store.people.first { $0.name == "Marcus Lee" }?.called)
        XCTAssertEqual(MeetingBrief.first("Marcus Lee"), "Marcus")
    }
}

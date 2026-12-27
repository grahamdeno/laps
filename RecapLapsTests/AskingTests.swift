import XCTest
@testable import RecapLaps

@MainActor
final class AskingTests: XCTestCase {
    func testOnlyTheAnswerShowsWhileItIsWritten() {
        XCTAssertEqual(LiveAnswer.shown("Two people.\nFOLLOW-UPS:\n- Who else?"), "Two people.")
        XCTAssertEqual(LiveAnswer.shown("Two people.\nCHANGE {\"do\": \"team\", \"na"), "Two people.")
        XCTAssertEqual(LiveAnswer.shown("Two people. CHANGE {\"do\": \"team\"}"), "Two people.")
        XCTAssertEqual(LiveAnswer.shown("Two people.\nCHAN"), "Two people.")
        XCTAssertEqual(LiveAnswer.shown("Two people.\nFOLLOW"), "Two people.")
        XCTAssertEqual(LiveAnswer.shown("Two people.\nACTION: Call Dana\nMore"), "Two people.\nMore")
        XCTAssertEqual(LiveAnswer.shown("Changes came late.\nChanges are fine."), "Changes came late.\nChanges are fine.")
        XCTAssertEqual(LiveAnswer.shown("The test [id 00000000-0000-0000-0000-0000000000A1] failed"), "The test failed")
        XCTAssertEqual(LiveAnswer.shown("The test [id 0000"), "The test")
        XCTAssertEqual(LiveAnswer.shown("**At ri"), "**At ri**")
        XCTAssertEqual(LiveAnswer.shown("So **"), "So")
        XCTAssertEqual(LiveAnswer.shown("Here's a draft.\n**DRAFT EMAIL**\nTO: Dana"), "Here's a draft.")
        XCTAssertTrue(LiveAnswer.isDrafting("Here.\n**DRAFT EMAIL**\nTO: Dana"))
    }

    func testListsAreRead() {
        XCTAssertEqual(AnswerLines.read("Here they are:\n\n**No team yet**\n- **Kim P.**: program manager\n  - joined in May\n2. Luis\nThat's all."),
                       [.text("Here they are:"), .heading("No team yet"), .item(mark: "•", text: "**Kim P.**: program manager", deep: false),
                        .item(mark: "•", text: "joined in May", deep: true), .item(mark: "2.", text: "Luis", deep: false), .text("That's all.")])
        XCTAssertEqual(AnswerLines.read("One line\nand the next"), [.text("One line\nand the next")])
    }

    func testAShortStartIsNotShownAndTakenAway() {
        let id = UUID()
        let p = AskProgress(id)
        p.hear("I'll look at your people.")
        XCTAssertEqual(p.text, "")
        p.looked(["Looked at your people and teams", "Looked at your people and teams"])
        XCTAssertEqual(p.done, ["Looked at your people and teams"])
        XCTAssertTrue(p.isGoing)
        p.stop()
        XCTAssertFalse(p.isGoing)
        XCTAssertNil(AskProgress.going[id])
    }

    func testAskingAgainEndsTheOneBefore() {
        let id = UUID()
        let first = AskProgress(id), second = AskProgress(id)
        first.finish()
        XCTAssertFalse(first.isGoing)
        XCTAssertTrue(second.isGoing)
        second.finish()
        XCTAssertNil(AskProgress.going[id])
    }

    func testWhatIsTypedMeanwhileWaits() {
        let one = NextQuestion.adding("Who leads it?", spoken: false, to: nil)
        XCTAssertEqual(NextQuestion.adding("And since when?", spoken: true, to: one), NextQuestion(text: "Who leads it? And since when?", spoken: true))
    }

    func testEveryoneIsListedWithTheirTeam() {
        var k = KnowHow()
        k.areas = [FunctionalArea(name: "Security", lead: "Marcus Lee", members: ["Owen Clark"])]
        let list = AppLookup.everyone(people: [Person(name: "Marcus Lee", role: "Security lead"), Person(name: "Kim Park", role: "")], knowHow: k, reader: "Kim Park")
        XCTAssertEqual(list.components(separatedBy: "\n").count, 3)
        XCTAssertTrue(list.contains("Marcus L.: Security lead · Security"))
        XCTAssertTrue(list.contains("(the reader): no role saved · no team"))
        XCTAssertTrue(list.contains("Owen C.: no role saved · Security"))
    }

    func testAnEarlierAnswerWithNoCardIsSaidToHaveNone() {
        let t = Discussion.Turn(id: UUID(), askedAt: Date(), question: "Put Luis in Infrastructure", answer: "I've set it up. Tap it to confirm.")
        XCTAssertTrue(DiscussionReply.earlier([t]).contains("nothing is waiting"))
        let plain = Discussion.Turn(id: UUID(), askedAt: Date(), question: "Who leads it?", answer: "Luis leads it.")
        XCTAssertFalse(DiscussionReply.earlier([plain]).contains("nothing is waiting"))
    }

    func testSeveralPeopleCanBeOfferedNewTeamsAtOnce() {
        let s = MeetingStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true))
        s.setPeople([Person(name: "Priya Shah", role: "Leads Testing"), Person(name: "Luis Vega", role: "Infrastructure lead"), Person(name: "Kim Park", role: "Program manager")])
        let r = ChatProposal.read(Demo.askingReply, in: s.chatRecords())
        XCTAssertEqual(r.changes.count, 2)
        XCTAssertTrue(r.changes.allSatisfy(\.isNewTeam))
        XCTAssertFalse(r.text.contains("CHANGE"))
    }

    func testThereIsOneListOfPeople() {
        let s = MeetingStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true))
        s.setPeople([Person(name: "Priya Shah", role: "Leads Testing")])
        var m = Meeting.new(startedAt: Date())
        m.attendees = ["Vega, Luis CTR ORG (USA)", "Shah, Priya CTR ORG (USA)"]
        s.save(m)
        s.addArea("Security")
        s.setTeams(["Security"], for: "Owen Clark")
        XCTAssertTrue(Set(["Luis Vega", "Owen Clark", "Priya Shah"]).isSubset(of: Set(s.everyone)), "listed, met and in a team, once each")
        XCTAssertEqual(s.everyone.filter { $0.contains("Priya") }.count, 1)
    }

    func testSomeoneIsPutInTeamsAndTakenOut() {
        let s = MeetingStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true))
        s.setPeople([Person(name: "Luis Vega", role: "Infrastructure lead")])
        s.setTeams(["Infrastructure", "Security"], for: "Luis Vega")
        XCTAssertEqual(Set(s.peopleBook().person("Luis Vega")?.teams ?? []), ["Infrastructure", "Security"])
        s.setTeams(["Security"], for: "Luis Vega")
        XCTAssertEqual(s.peopleBook().person("Luis Vega")?.teamWords, "Security")
        XCTAssertEqual(s.knowHow.area(named: "Infrastructure")?.everyone, [])
        s.setTeams([], for: "Luis Vega")
        XCTAssertEqual(s.peopleBook().person("Luis Vega")?.teamWords, "No team")
    }
}

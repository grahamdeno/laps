import XCTest
@testable import RecapLaps

/// 0.58: who a new voice probably is. Made-up people and words.
final class VoiceGuessTests: XCTestCase {
    private let invited = ["Priya Patel", "Marcus Lee", "Ravi Shah", "Kim Park", "Dana Reyes"]
    private let voices = [MeetingVoice(label: "Voice 1", seconds: 60), MeetingVoice(label: "Marcus Lee", seconds: 60), MeetingVoice(label: "Ravi Shah", seconds: 60)]
    private func guess(_ said: [(String, String)], invited: [String]? = nil, people: [String] = [], voices: [MeetingVoice]? = nil, not: Set<String> = []) -> VoiceGuess? {
        VoiceGuess.about("Voice 1", lines: said.map { VoiceLine(who: $0.0, text: $0.1) }, invited: invited ?? self.invited, people: people, me: "Pat Quinn", voices: voices ?? self.voices, not: not)
    }

    func testCalledOnAndAnswered() {
        let g = guess([("Marcus Lee", "Okay. Priya, where are we on access?"), ("Voice 1", "The request went in on Monday.")])
        XCTAssertEqual(g?.name, "Priya Patel")
        XCTAssertEqual(g?.question, "Is this Priya?")
        XCTAssertEqual(g?.why(), "Marcus asked \u{201C}Priya, where are we on access?\u{201D} and this voice answered.")
        XCTAssertEqual(VoiceGuess.proof(g?.clues ?? [], of: 2), [0, 1])
    }

    func testSomeoneElseAnsweredIsNoClue() {
        XCTAssertNil(guess([("Marcus Lee", "Priya, where are we?"), ("Ravi Shah", "Priya is out today, so I'll take it."), ("Voice 1", "I have the numbers here.")]))
        XCTAssertNil(guess([("Marcus Lee", "Priya, where are we?"), ("Voice 1", "Yeah.")]), "a word isn't an answer")
    }

    func testOneClueAloneIsNotEnough() {
        XCTAssertNil(guess([("Marcus Lee", "Priya, where are we?"), ("Voice 1", "The request went in on Monday.")], invited: [], people: ["Priya Patel"]), "not on the invite")
        XCTAssertNil(guess([("Voice 1", "The request went in on Monday."), ("Ravi Shah", "Thanks, Priya.")]))
        XCTAssertEqual(guess([("Marcus Lee", "Priya, where are we?"), ("Voice 1", "The request went in on Monday."), ("Ravi Shah", "Thanks, Priya. Good.")], invited: [], people: ["Priya Patel"])?.name, "Priya Patel")
    }

    func testTheirOwnName() {
        XCTAssertEqual(guess([("Voice 1", "Hi everyone. This is Dana, I run training.")])?.name, "Dana Reyes")
        XCTAssertEqual(guess([("Voice 1", "Dana here.")])?.name, "Dana Reyes")
        XCTAssertEqual(guess([("Voice 1", "My name is Sam and I just started.")])?.name, "Sam", "nobody listed, said outright")
        XCTAssertNil(guess([("Voice 1", "This is Great news for us.")]))
        XCTAssertNil(guess([("Voice 1", "Everyone, this is Dana, she runs training.")]), "introducing someone else")
        XCTAssertNil(guess([("Voice 1", "This is Dana's part of it.")]))
    }

    func testTalkingToAPersonIsntBeingThem() {
        let g = guess([("Marcus Lee", "Priya, where are we?"), ("Voice 1", "Not sure. Priya, do you know?"), ("Ravi Shah", "I can look.")])
        XCTAssertNil(g)
    }

    func testTwoCluesThatDisagree() {
        let g = guess([("Marcus Lee", "Priya, where are we?"), ("Voice 1", "The request went in on Monday."), ("Ravi Shah", "Thanks, Kim. That helps.")])
        XCTAssertEqual(g?.question, "Priya or Kim?")
        XCTAssertEqual(g?.why(), "Marcus asked for Priya. Ravi thanked Kim.")
    }

    func testTheOnlyOneLeft() {
        let g = guess([("Voice 1", "Friday works for training.")], invited: ["Marcus Lee", "Ravi Shah", "Dana Reyes", "Pat Quinn"])
        XCTAssertEqual(g?.name, "Dana Reyes")
        XCTAssertNil(guess([("Voice 1", "Friday works for training.")]), "three are left")
        XCTAssertNil(guess([("Voice 1", "Friday works.")], invited: ["Marcus Lee", "Ravi Shah", "Dana Reyes"], voices: voices + [MeetingVoice(label: "Voice 2", seconds: 9)]), "two voices, one name")
    }

    func testNamesThatAreWords() {
        let list = ["Will Hart", "Mark Dunn", "Marcus Lee"]
        XCTAssertNil(guess([("Marcus Lee", "Will you send it today?"), ("Voice 1", "I can send it today.")], invited: list))
        XCTAssertEqual(guess([("Marcus Lee", "Will, can you send it today?"), ("Voice 1", "I can send it today.")], invited: list)?.name, "Will Hart")
        XCTAssertNil(guess([("Marcus Lee", "Did anyone check with Kim?"), ("Voice 1", "I did it this morning.")]), "talking about someone")
        XCTAssertNil(guess([("Marcus Lee", "Priya, Kim and Dana are coming?"), ("Voice 1", "All three are coming.")]), "a list")
    }

    func testNoIsRemembered() {
        let said = [("Marcus Lee", "Priya, where are we?"), ("Voice 1", "The request went in on Monday.")]
        XCTAssertNil(guess(said, not: ["Priya Patel"]))
    }

    func testANameThatTwoShare() {
        let said = [("Marcus Lee", "Dana, where are we?"), ("Voice 1", "The request went in on Monday.")]
        XCTAssertEqual(guess(said, people: ["Dana Cole"])?.name, "Dana Reyes", "the one on the invite")
        XCTAssertNil(guess(said, invited: ["Dana Cole", "Dana Reyes"]))
    }

    func testAVoiceWithANameIsNeverGuessed() {
        XCTAssertNil(VoiceGuess.about("Marcus Lee", lines: [VoiceLine(who: "Marcus Lee", text: "This is Dana.")], invited: invited, people: [], me: "", voices: voices))
    }

    func testItsYou() {
        XCTAssertEqual(guess([("Marcus Lee", "Pat, can you take that?"), ("Voice 1", "Yes, I can take that one.")])?.question, "Is this you?")
    }
}

/// 0.58: the AI's own handles never reach the reader.
final class HandleWordsTests: XCTestCase {
    func testAHandleInWordsBecomesTheLine() {
        let item = ProjectStatus.Item(id: UUID(), kind: .milestone, text: "Copy test passes.", heardCount: 1, confirmed: true, closed: false, sources: [], updatedAt: Date())
        let refs = ["m17": item.id]
        XCTAssertEqual(StatusBook.spelled("Whether milestone m17 can close depends on it.", refs, [item]), "Whether \u{201C}Copy test passes\u{201D} can close depends on it.")
        XCTAssertEqual(StatusBook.spelled("m3 and M365 stay.", refs, [item]), "m3 and M365 stay.")
        var u = StatusBook.Update(level: nil, note: nil, changes: [], gaps: ["Does m17 hold?"])
        u.gapWhys = [MeetingLibrary.key("Does m17 hold?"): "It waits on m17."]
        let out = StatusBook.spelled(u, refs, [item])
        XCTAssertEqual(out.gapWhys[MeetingLibrary.key(out.gaps[0])], "It waits on \u{201C}Copy test passes\u{201D}.")
    }
    func testWordsKeptFromBefore() {
        XCTAssertEqual(StatusBook.unhandled("Whether milestone m17 can close depends on whether they cover it."), "Whether that milestone can close depends on whether they cover it.")
        XCTAssertEqual(StatusBook.unhandled("The cutover (m2) moved."), "The cutover moved.")
    }
    func testAQuestionForSomeoneElseToAsk() {
        XCTAssertEqual(Tell.yourQuestion("Did the copy test pass?", who: "Kim Park", project: "Orion").words, "Kim, can you find this out for Orion? Did the copy test pass? I think it\u{2019}s better coming from you.")
    }
}

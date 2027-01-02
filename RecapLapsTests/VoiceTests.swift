import XCTest
@testable import RecapLaps

/// 0.9.7: talking with Jonas. Every name here is made up.
final class VoiceTests: XCTestCase {
    /// Feeds an answer a few letters at a time, as it arrives.
    private func spoken(_ text: String, step: Int = 3) -> [String] {
        var s = SpokenStream()
        var out: [String] = []
        var rest = Substring(text)
        while !rest.isEmpty {
            out += s.add(String(rest.prefix(step)))
            rest = rest.dropFirst(step)
        }
        return out + s.end()
    }

    func testSentencesAreSaidAsTheyArrive() {
        var s = SpokenStream()
        XCTAssertEqual(s.add("ORION is waiting on the vendor list"), [])
        XCTAssertEqual(s.add(". Dana has it"), ["ORION is waiting on the vendor list."])
        XCTAssertEqual(s.end(), ["Dana has it"])
        XCTAssertEqual(spoken("We agreed in the sync on Dec. 18 that Dana R. owns it. She starts Monday."),
                       ["We agreed in the sync on Dec. 18 that Dana R. owns it.", "She starts Monday."])
    }

    func testABlankLineStartsANewTopic() {
        var s = SpokenStream()
        XCTAssertEqual(s.add("The website is on track. Dana has the form. \nIt takes a day.\n\nThe office move is behind. Nobody sent the plan.\n"),
                       ["The website is on track. Dana has the form.", "It takes a day.", "The office move is behind.", "Nobody sent the plan."],
                       "A very short sentence is said with the one after it")
        XCTAssertEqual(s.topics, [2])
        XCTAssertEqual(s.add("\nThat is everything for now today. "), ["That is everything for now today."])
        XCTAssertEqual(s.topics, [0])
    }

    func testOnlyTheAnswerIsSaid() {
        let reply = """
        Sure, that one is **Dana's** list [id 0A1B2C3D-0000-0000-0000-000000000000].
        - It was due Friday
        ACTION: Call Dana. Then write it up.
        CHANGE {"do": "done", "id": "this", "value": "Sent it. All good."}
        FOLLOW-UPS:
        - What else is open?
        """
        XCTAssertEqual(spoken(reply), ["Sure, that one is Dana's list .", "It was due Friday"])
        XCTAssertEqual(spoken("Here's a draft.\nDRAFT EMAIL\nTO: Dana\nBODY:\nHi\nEND DRAFT"), ["Here's a draft."])
        XCTAssertEqual(spoken("Change is coming to the schedule."), ["Change is coming to the schedule."])
        XCTAssertEqual(spoken("CHANGES to the plan were approved."), ["CHANGES to the plan were approved."])
        XCTAssertEqual(spoken("That's the list. CHANGE {\"do\": \"done\", \"id\": \"this\"}\nFollow-ups:\n- What else?"), ["That's the list."])
        let split = ChatProposal.split("That's the list. CHANGE {\"do\": \"done\", \"id\": \"this\"}")
        XCTAssertEqual(split.text, "That's the list.")
        XCTAssertEqual(split.raw.first?["do"], "done")
        XCTAssertEqual(ChatProposal.split("Done?\n- CHANGE {\"do\": \"done\", \"id\": \"this\"}").text, "Done?")
        XCTAssertEqual(SpokenStream.clean("All good.\"}"), "")
    }

    func testTheLastWordsAreKeptWhenTheyNeverSettled() {
        XCTAssertEqual(VoiceTalk.better(said: "Where does", seen: "Where does ORION stand right now"), "Where does ORION stand right now")
        XCTAssertEqual(VoiceTalk.better(said: "Where does ORION stand?", seen: "where does orion stand"), "Where does ORION stand?")
        XCTAssertEqual(VoiceTalk.better(said: " ", seen: ""), "")
    }

    @MainActor
    func testTalkingIsOffDuringAMeeting() async {
        let store = MeetingStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        let session = MeetingSession(store: store)
        session.pretendListening()
        ActiveMeeting.shared.session = session
        defer { ActiveMeeting.shared.session = nil }
        let voice = VoiceTalk()
        await voice.begin(terms: [])
        XCTAssertEqual(voice.phase, .idle)
        XCTAssertEqual(voice.problem, VoiceTalk.duringMeeting)
        voice.problem = nil
        voice.say("Hello")
        XCTAssertEqual(voice.phase, .idle)
        XCTAssertEqual(voice.problem, VoiceTalk.duringMeeting)
    }

    @MainActor
    func testTalkingIsOffFromTheMomentAMeetingOpensTheMicrophone() async {
        LiveTranscriber.meetingOwnsAudio = true
        defer { LiveTranscriber.meetingOwnsAudio = false }
        let voice = VoiceTalk()
        await voice.begin(terms: [])
        XCTAssertEqual(voice.phase, .idle)
        XCTAssertEqual(voice.problem, VoiceTalk.duringMeeting)
        let id = voice.startReply()
        voice.hear(id, "This must never be said out loud. Not a word of it.")
        XCTAssertEqual(voice.phase, .idle)
    }

    @MainActor
    func testTheWaveRisesWithTheVoiceAndSettles() {
        let motion = WaveMotion()
        var now = 100.0
        func run(_ mood: JonasWave.Mood, _ loud: Double) -> WaveFrame {
            var f = WaveFrame()
            for _ in 0..<90 { now += 1.0 / 30.0; f = motion.next(at: now, mood: mood, loudness: loud) }
            return f
        }
        let quiet = run(.listening, 0).height
        let loud = run(.listening, 1).height
        XCTAssertGreaterThan(loud, quiet + 0.5)
        XCTAssertLessThanOrEqual(loud, 1.11, "never out of its box")
        XCTAssertNil(run(.speaking, 0.5).lit)
        XCTAssertNotNil(run(.thinking, 0).lit)
        // The points light from the left, one after the other.
        let fresh = WaveMotion()
        XCTAssertEqual(fresh.next(at: 5, mood: .thinking, loudness: 0).lit, 0)
        XCTAssertEqual(fresh.next(at: 5.6, mood: .thinking, loudness: 0).lit, 1)
        // The ends stay put, so it never looks cut off.
        for i in 0..<3 {
            XCTAssertEqual(WaveDrawing.height(0, ribbon: i, edge: 1, time: 3), 0, accuracy: 0.001)
            XCTAssertEqual(WaveDrawing.height(1, ribbon: i, edge: 1, time: 3), 0, accuracy: 0.001)
        }
    }

    /// At its loudest, every ribbon and point stays inside the box, on a phone and on a wide iPad (2026-12-25).
    func testTheLoudestWaveStaysInItsBox() {
        for space in [CGSize(width: 360, height: 140), CGSize(width: 700, height: 200), CGSize(width: 200, height: 200)] {
            let size = CGSize(width: WaveDrawing.width(in: space), height: space.height)
            XCTAssertLessThanOrEqual(size.width, space.width)
            for t in stride(from: 0.0, to: 60, by: 0.37) {
                let shape = WaveShape(WaveFrame(time: t, height: WaveMotion.target(.speaking, 1), ripple: 1), size: size)
                XCTAssertEqual(shape.curves.count, 6 * (WaveShape.steps + 1))
                XCTAssertGreaterThanOrEqual(shape.curves.min() ?? -1, 0)
                XCTAssertLessThanOrEqual(shape.curves.max() ?? .infinity, Float(size.height))
                XCTAssertEqual(shape.points.count, 7)
            }
        }
    }

    /// However long it has been moving, a change in the voice never makes the ripples jump.
    @MainActor
    func testTheRipplesNeverJump() {
        let motion = WaveMotion()
        var now = 0.0
        var before: Double?
        for i in 0..<9000 {
            now += 1.0 / 30.0
            let f = motion.next(at: now, mood: .speaking, loudness: (i / 7) % 2 == 0 ? 1 : 0.2)
            let y = WaveDrawing.height(0.5, ribbon: 0, edge: 1, time: f.time, height: f.height, ripple: f.ripple)
            if let before { XCTAssertLessThan(abs(y - before), 0.08) }
            before = y
        }
    }

    func testAStreamedReplyIsPutBackTogether() throws {
        var r = StreamedReply()
        var heard = ""
        for line in [#"event: content_block_start"#,
                     #"data: {"type":"content_block_start","index":0,"content_block":{"type":"text","text":""}}"#,
                     #"data: {"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"Let me "}}"#,
                     #"data: {"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"check."}}"#,
                     #"data: {"type":"content_block_start","index":1,"content_block":{"type":"tool_use","id":"t1","name":"get_project","input":{}}}"#,
                     #"data: {"type":"content_block_delta","index":1,"delta":{"type":"input_json_delta","partial_json":"{\"name\": \"OR"}}"#,
                     #"data: {"type":"content_block_delta","index":1,"delta":{"type":"input_json_delta","partial_json":"ION\"}"}}"#,
                     #"data: {"type":"message_delta","delta":{"stop_reason":"tool_use"}}"#] {
            heard += try r.take(line) ?? ""
        }
        let done = try r.finished()
        XCTAssertEqual(heard, "Let me check.")
        XCTAssertEqual(StreamedReply.text(done.content), "Let me check.")
        XCTAssertEqual(done.stop, "tool_use")
        XCTAssertEqual((done.content.last?["input"] as? [String: Any])?["name"] as? String, "ORION")
    }

    /// The AI's thinking comes with no words and a signature. It goes back as it came; one without a signature is left out (0.34.1).
    func testThinkingGoesBackWithItsSignature() throws {
        var r = StreamedReply()
        for line in [#"data: {"type":"content_block_start","index":0,"content_block":{"type":"thinking","thinking":"","signature":""}}"#,
                     #"data: {"type":"content_block_delta","index":0,"delta":{"type":"signature_delta","signature":"Eos"}}"#,
                     #"data: {"type":"content_block_delta","index":0,"delta":{"type":"signature_delta","signature":"nCk"}}"#,
                     #"data: {"type":"content_block_start","index":1,"content_block":{"type":"thinking","thinking":""}}"#,
                     #"data: {"type":"content_block_delta","index":1,"delta":{"type":"thinking_delta","thinking":"Look it up."}}"#,
                     #"data: {"type":"content_block_start","index":2,"content_block":{"type":"redacted_thinking","data":"abc"}}"#,
                     #"data: {"type":"content_block_start","index":3,"content_block":{"type":"tool_use","id":"t1","name":"list_projects","input":{}}}"#,
                     #"data: {"type":"message_delta","delta":{"stop_reason":"tool_use"}}"#] {
            XCTAssertNil(try r.take(line), "thinking is never shown or spoken")
        }
        let done = try r.finished()
        XCTAssertEqual(done.content.map { $0["type"] as? String }, ["thinking", "redacted_thinking", "tool_use"])
        XCTAssertEqual(done.content[0]["signature"] as? String, "EosnCk")
        XCTAssertEqual(done.content[0]["thinking"] as? String, "")
        XCTAssertEqual(done.content[1]["data"] as? String, "abc")
    }

    func testAReplyThatStopsPartwayIsAnError() throws {
        var r = StreamedReply()
        _ = try r.take(#"data: {"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"Half"}}"#)
        XCTAssertThrowsError(try r.finished())
        XCTAssertThrowsError(try r.take(#"data: {"type":"error","error":{"type":"overloaded_error","message":"Busy"}}"#))
    }

    @MainActor
    func testTheConversationKeepsToTheRecordsForFactsAboutWork() {
        XCTAssertTrue(AppLookup.instructions.contains("comes only from what you looked up"))
        XCTAssertTrue(AppLookup.instructions.contains("which is your own view"))
        XCTAssertTrue(VoiceList.isNovelty("com.apple.speech.synthesis.voice.Zarvox"))
        XCTAssertFalse(VoiceList.isNovelty("com.apple.voice.premium.en-US.Zoe"))
    }
}

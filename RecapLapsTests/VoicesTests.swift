import XCTest
@testable import RecapLaps

/// 0.14: who was talking. Made-up people and words.
final class VoicesTests: XCTestCase {
    private func v(_ x: Float, _ y: Float, _ z: Float = 0) -> [Float] { [x, y, z] }

    // MARK: Telling voices apart

    func testTheSameVoiceIsFoundAgain() {
        var b = VoiceBook()
        XCTAssertEqual(b.place([(v(1, 0), 4), (v(0, 1), 3)]), [1, 2])
        XCTAssertEqual(b.place([(v(0.1, 1), 2)]), [2])
        XCTAssertEqual(b.place([(v(0, 0, 1), 0.5)]), [nil], "too short to be someone new")
        XCTAssertEqual(b.place([(v(0, 0, 1), 3)]), [3])
        XCTAssertEqual(b.place([(v(0, 0), 3)]), [nil], "nothing heard")
    }

    func testTwoAtOnceAreNeverOnePerson() {
        var b = VoiceBook()
        _ = b.place([(v(1, 0), 4)])
        let ids = b.place([(v(1, 0.05), 3), (v(1, 0.9), 3)])
        XCTAssertEqual(ids[0], 1)
        XCTAssertNotEqual(ids[1], 1)
    }

    func testVoicesThatTurnOutAlikeJoin() {
        var b = VoiceBook()
        _ = b.place([(v(1, 0), 2), (v(0.55, 0.83), 2)])
        XCTAssertEqual(b.voices.count, 2)
        for _ in 0..<6 { _ = b.place([(v(0.9, 0.42), 20)]) }
        XCTAssertEqual(b.resolve(b.voices[0].id), b.voices[0].id)
        for id in 1...2 { XCTAssertNotNil(b.voice(id)) }
    }

    func testKnownOnlyWhenClear() {
        let now = Date()
        let people = [KnownVoice(name: "Dana Reyes", vector: v(1, 0), learnedAt: now), KnownVoice(name: "Ravi Shah", vector: v(0, 1), learnedAt: now)]
        XCTAssertEqual(VoiceBook.match(v(1, 0.1), among: people), "Dana Reyes")
        XCTAssertNil(VoiceBook.match(v(1, 1), among: people), "between two is nobody")
        XCTAssertNil(VoiceBook.match(v(0, 0, 1), among: people))
        XCTAssertNil(VoiceBook.match(v(1, 0), among: []))
    }

    func testWhoseLine() {
        let turns = [VoiceTurn(start: 0, end: 4, voice: 1), VoiceTurn(start: 4, end: 9, voice: 2)]
        XCTAssertEqual(VoiceMatch.voice(from: 3, to: 7, in: turns, resolve: { $0 }), 2)
        XCTAssertNil(VoiceMatch.voice(from: 20, to: 22, in: turns, resolve: { $0 }))
        XCTAssertEqual(VoiceMatch.voice(from: 0, to: 9, in: turns, resolve: { _ in 1 }), 1)
    }

    func testActivityAndStretches() {
        let quiet: [Float] = [1, 0, 0, 0, 0, 0, 0], first: [Float] = [0, 1, 0, 0, 0, 0, 0], both: [Float] = [0, 0, 0, 0, 1, 0, 0]
        let (on, alone) = VoiceMatch.activity([quiet, first, first, both])
        XCTAssertEqual(on[0], [false, true, true, true])
        XCTAssertEqual(on[1], [false, false, false, true])
        XCTAssertEqual(alone[0], [0, 1, 1, 0])
        let s = VoiceMatch.stretches([true, true, false, true, false, false, false, false, true], from: 10, step: 0.25)
        XCTAssertEqual(s.count, 2)
        XCTAssertEqual(s[0].start, 10); XCTAssertEqual(s[0].end, 11)
    }

    func testTheModelsShipAndAnswer() throws {
        let m = try VoiceModels()
        var x: UInt32 = 7
        let noise = (0..<VoiceModels.samples).map { i -> Float in x = x &* 1_664_525 &+ 1_013_904_223; return Float(x % 2_000) / 10_000 * Float(sin(Double(i) / 90)) }
        let scores = try m.scores(noise)
        XCTAssertEqual(scores.count, 589)
        XCTAssertEqual(scores.first?.count, 7)
        let all = [Float](repeating: 1, count: 589)
        let vectors = try m.vectors(noise, alone: [all, all, [Float](repeating: 0, count: 589)])
        XCTAssertEqual(vectors.count, 3)
        XCTAssertEqual(vectors[0].count, 256)
        XCTAssertLessThan(VoiceBook.distance(vectors[0], vectors[1]), 0.01, "the same sound is the same voice")
    }

    /// Two voices taking turns, without the models.
    private struct Pretend: VoiceHearing {
        func scores(_ s: [Float]) throws -> [[Float]] { (0..<589).map { $0 < 295 ? [0, 1, 0, 0, 0, 0, 0] : [0, 0, 1, 0, 0, 0, 0] } }
        func vectors(_ s: [Float], alone: [[Float]]) throws -> [[Float]] { [[1, 0], [0, 1], [0, 0]] }
    }

    func testFollowingAMeeting() async {
        let f = VoiceFollower { Pretend() }
        for i in 0..<25 { f.feed([Float](repeating: 0.1, count: 16_000), at: Double(i), mine: i == 3) }
        let h = await f.finish()
        XCTAssertEqual(h.book.voices.count, 2)
        XCTAssertEqual(h.turns.count, 6, "two stretches of ten seconds, and what was left")
        XCTAssertEqual(h.turns[2].start, 10, accuracy: 0.01)
        XCTAssertEqual(h.mine.count, 1)
        XCTAssertTrue(SoundSamples.isMine(microphone: 0.1, call: 0.02))
        XCTAssertFalse(SoundSamples.isMine(microphone: 0.05, call: 0.1), "the call heard back isn't the user")
        XCTAssertEqual(SoundSamples.resampled([Float](repeating: 1, count: 48_000), from: 48_000).count, 16_000)
    }

    // MARK: Names

    private func meeting() -> Meeting {
        var m = Meeting.new(startedAt: Date(timeIntervalSince1970: 1_800_000_000))
        var l = Lap(id: UUID(), number: 1, startedAt: m.startedAt, endedAt: m.startedAt.addingTimeInterval(60), transcript: "It moved. Fine by me. I will ask.")
        l.pieces = ["It moved.", "Fine by me.", "I will ask."]
        l.said = ["Dana Reyes", "Voice 1", "Voice 12"]
        m.laps = [l]
        m.voices = [MeetingVoice(label: "Dana Reyes", seconds: 9), MeetingVoice(label: "Voice 1", seconds: 5), MeetingVoice(label: "Voice 12", seconds: 4)]
        m.summary = "- Voice 1 is fine with it\n- Voice 12 will ask Dana R."
        m.actions = [ActionItem(id: UUID(), text: "Ask Voice 1", done: false, owner: "Voice 12")]
        return m
    }

    func testANameGoesEverywhere() {
        let m = meeting().namingVoice("Voice 1", "Marcus \"Lee\" Hill")
        XCTAssertEqual(m.laps[0].said, ["Dana Reyes", "Marcus \"Lee\" Hill", "Voice 12"])
        XCTAssertTrue(m.summary?.contains("Marcus H. is fine") == true)
        XCTAssertTrue(m.summary?.contains("Voice 12 will") == true, "Voice 1 isn't Voice 12")
        XCTAssertEqual(m.actions?[0].text, "Ask Marcus H.")
        let mine = m.namingVoice("Voice 12", "You")
        XCTAssertEqual(mine.actions?[0].mine, true)
        XCTAssertEqual(mine.voices?.last?.label, "You")
        let fixed = meeting().namingVoice("Dana Reyes", "Priya Shah")
        XCTAssertEqual(fixed.laps[0].said?.first, "Priya Shah")
        XCTAssertTrue(fixed.summary?.contains("ask Dana R.") == true, "people talk about each other")
        XCTAssertEqual(meeting().namingVoice("Voice 1", "Dana Reyes").voices?.first?.seconds, 14, "two that were one person")
        let same = meeting()
        XCTAssertEqual(same.namingVoice("Voice 1", " "), same)
        XCTAssertEqual(same.namingVoice("Voice 1", "Voice 1"), same)
    }

    func testWhatTheAIGets() {
        let t = BriefPrompt.lapsText(meeting().laps)
        XCTAssertTrue(t.contains("Dana R.: It moved."))
        XCTAssertFalse(t.contains("Reyes"))
        XCTAssertTrue(t.contains("Voice 1: Fine by me."))
        var plain = meeting().laps
        plain[0].said = nil
        XCTAssertFalse(BriefPrompt.lapsText(plain).contains("best guess"))
        plain[0].said = ["Dana Reyes"]
        XCTAssertEqual(VoiceLabel.text(plain[0]), plain[0].transcript, "names that don't line up are left out")
        XCTAssertEqual(VoiceLabel.forTheAI("You"), "Reader")
    }

    func testOlderMeetingsLoad() throws {
        var m = meeting()
        m.voices = nil; m.laps[0].said = nil
        let data = try JSONEncoder().encode(m)
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("voices"))
        XCTAssertNil(try JSONDecoder().decode(Meeting.self, from: data).voices)
        XCTAssertEqual(try JSONDecoder().decode(Meeting.self, from: JSONEncoder().encode(meeting())).voices?.count, 3)
    }

    // MARK: Teams transcripts

    private let vtt = "WEBVTT\r\n\r\n0a1/7-0\r\n00:00:03.000 --> 00:00:05.500\r\n<v Reyes, Dana (Contractor)>Legal has the form.</v>\r\n\r\n0a1/8-0\r\n00:00:06.000 --> 00:00:08.000\r\n<v Reyes, Dana (Contractor)>About a week &amp; a half.</v>\r\n\r\n00:12:10.000 --> 00:12:12.000\r\n<v Pat Doe>Thanks.</v>\r\n"

    func testReadingATranscript() {
        let l = TranscriptFile.parse(vtt)
        XCTAssertEqual(l.count, 2)
        XCTAssertEqual(l[0], .init(start: 3, end: 8, who: "Dana Reyes", text: "Legal has the form. About a week & a half."))
        XCTAssertEqual(l[1].start, 730)
        XCTAssertEqual(TranscriptFile.parse("WEBVTT\n\n1\n00:01.000 --> 00:02.000\nRavi Shah: Hello there").first?.who, "Ravi Shah")
        XCTAssertTrue(TranscriptFile.parse("Just some notes").isEmpty)
        XCTAssertNil(TranscriptFile.seconds("soon"))
    }

    func testAMeetingFromATranscript() {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let m = TranscriptFile.meeting(TranscriptFile.parse(vtt), title: "Orion sync", startedAt: start, me: "pat doe")
        XCTAssertEqual(m.laps.count, 2, "about ten minutes each")
        XCTAssertEqual(m.laps[1].said, ["You"])
        XCTAssertEqual(m.endedAt, start.addingTimeInterval(732))
        XCTAssertEqual(m.voices?.first?.label, "Dana Reyes")
    }

    func testJoiningARecordingKeepsItsBriefs() {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        var rec = Meeting.new(startedAt: start)
        for i in 0..<2 {
            var l = Lap(id: UUID(), number: i + 1, startedAt: start.addingTimeInterval(Double(i) * 370), endedAt: start.addingTimeInterval(Double(i + 1) * 370), transcript: "mumble")
            l.brief = "Brief \(i)"
            rec.laps.append(l)
        }
        let m = TranscriptFile.joined(TranscriptFile.parse(vtt), to: rec, me: "")
        XCTAssertEqual(m.laps.map(\.brief), ["Brief 0", "Brief 1"])
        XCTAssertEqual(m.laps[0].said, ["Dana Reyes"])
        XCTAssertEqual(m.laps[1].transcript, "Thanks.")
        XCTAssertEqual(m.id, rec.id)
    }
}

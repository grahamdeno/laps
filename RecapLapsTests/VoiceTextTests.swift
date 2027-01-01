import XCTest
@testable import RecapLaps

/// A brief's words on their way to Alfred, against what the voice kit's say.py makes of the same briefs. Made-up names only.
final class VoiceTextTests: XCTestCase {
    private struct Piece: Decodable { var ids: [Int64]; var extra: [Float]; var seconds: [Double] }
    private struct Kit: Decodable {
        var brief: String, text: String, sections: [[[String]]], bad: Bool, gaps: [Double], guess: [String: String], names: [String: String]?, pieces: [Piece]
    }
    private struct Sound: Decodable { var samples: Int; var loud: [Double] }
    private struct Three: Decodable { var text: String; var scale: Double; var lengths: [Int]; var lasts: [[Float]]; var joined: Int; var samples: Int; var loud: [Double] }
    private struct Guesses: WordGuesser { let list: [String: String]; func sounds(of word: String) -> String? { list[word] } }

    private func data(_ name: String, _ ext: String = "json") throws -> Data {
        let b = Bundle(for: Self.self)
        return try Data(contentsOf: try XCTUnwrap(b.url(forResource: name, withExtension: ext) ?? b.url(forResource: name, withExtension: ext, subdirectory: "Voice")))
    }
    private func kit() throws -> [String: Kit] { try JSONDecoder().decode([String: Kit].self, from: data("briefs")) }
    private func own(_ name: String) throws -> Data { try Data(contentsOf: try XCTUnwrap(AlfredVoice.file(name))) }

    private func writer(_ rules: VoiceRules, names: [String: String] = [:], guesser: WordGuesser) throws -> (write: VoiceScriptWriter, sounds: VoiceSounds, words: VoiceWords) {
        let s = rules.speech
        var words = try JSONDecoder().decode(VoiceWords.self, from: own(s.words))
        for (a, b) in names { words.names[a] = b }
        let sounds = VoiceSounds(gold: SoundList(try own(s.gold)), silver: SoundList(try own(s.silver)), splits: SoundList(try own(s.splits)), votes: SoundList(try own(s.tags)), words: words, guesser: guesser)
        return (VoiceScriptWriter(speech: s, words: words, sounds: sounds, numbers: try JSONDecoder().decode([String: Int64].self, from: own(s.sounds))), sounds, words)
    }

    func testEveryBriefIsWorkedOutAsTheKitDoes() throws {
        let rules = try XCTUnwrap(AlfredVoice.rules)
        for (name, k) in try kit() {
            // The app's own guesses, not the kit's: they have to agree too.
            let w = try writer(rules, names: k.names ?? [:], guesser: WordGuess.make(AlfredVoice.folder))
            let s = try XCTUnwrap(w.write.write(VoiceWriting.plain(k.brief)), name)
            XCTAssertEqual(s.text, k.text, name)
            let writing = VoiceWriting(w: w.words)
            for (section, want) in zip(s.text.components(separatedBy: "\n\n"), k.sections) {
                XCTAssertEqual(writing.sentences(section).map { [$0, w.sounds.say($0)] }, want, name)
            }
            XCTAssertEqual(s.bad, k.bad, name)
            XCTAssertEqual(s.pieces.map(\.ids), k.pieces.map(\.ids), name)
            XCTAssertEqual(s.pieces.map(\.extra), k.pieces.map(\.extra), name)
            XCTAssertEqual(s.pieces.map { $0.pauses.map(\.seconds) }, k.pieces.map(\.seconds), name)
            XCTAssertEqual(Set(s.guessed), Set(k.guess.keys), name)
            for p in s.pieces { XCTAssertLessThan(p.ids.count, 510, name) }
            XCTAssertEqual(s.gaps, k.gaps, name)
        }
    }

    /// Sentences said one at a time: joined, measured and evened out the way the kit does it.
    func testPiecesAreJoinedLikeTheKit() throws {
        let k = try JSONDecoder().decode(Three.self, from: data("three")), rules = try XCTUnwrap(AlfredVoice.rules), d = try data("three", "pcm")
        let all = stride(from: 0, to: d.count - 1, by: 2).map { Float(Int16(bitPattern: UInt16(d[$0]) | UInt16(d[$0 + 1]) << 8)) / 32_767 * Float(k.scale) }
        let s = try XCTUnwrap(try writer(rules, guesser: Guesses(list: [:])).write.write(k.text))
        XCTAssertEqual(s.pieces.map(\.ids.count).map { $0 + 2 }, k.lasts.map(\.count))
        var at = 0
        let said = zip(s.pieces, zip(k.lengths, k.lasts)).map { p, x -> (raw: [Float], lasts: [Float], piece: VoicePiece) in
            defer { at += x.0 }
            return (Array(all[at..<(at + x.0)]), x.1, p)
        }
        let y = VoiceShaping.joined(said, gaps: s.gaps, rules)
        XCTAssertEqual(y.count, k.joined)
        let z = VoiceShaping.polished(y, rules)
        XCTAssertEqual(z.count, k.samples)
        XCTAssertGreaterThan(alike(z, k.loud), 0.999)
    }

    /// The whole way, from words to sound, next to the kit's. Runs only where the voice model is (it's 326 MB, so not in the ordinary checks).
    func testTheSoundMatchesTheKit() throws {
        guard AlfredVoice.isHere else { throw XCTSkip("The voice model isn't in this build") }
        let sounds = try JSONDecoder().decode([String: Sound].self, from: data("briefs-sound")), voice = try AlfredVoice(), rules = try XCTUnwrap(AlfredVoice.rules)
        let only = ProcessInfo.processInfo.environment["VOICE_ONLY"]?.split(separator: ",").map(String.init)
        for (name, k) in try kit().sorted(by: { $0.key < $1.key }) where k.names == nil && only?.contains(name) != false {
            let m = try voice.say(k.brief), want = try XCTUnwrap(sounds[name])
            let y = stride(from: 44, to: m.sound.count - 1, by: 2).map { Double(Int16(bitPattern: UInt16(m.sound[$0]) | UInt16(m.sound[$0 + 1]) << 8)) / 32_767 }
            let same = alike(y, want.loud)
            print("WALK|voice|\(name)|speed \(m.speed)|\(y.count) samples, kit \(want.samples)|alike \(same)|speaking \(m.speaking) s|\(Int(m.memory)) MB")
            try? m.sound.write(to: URL(fileURLWithPath: "/tmp/voice-\(name).wav"))
            XCTAssertEqual(m.speed, rules.speed, name)
            XCTAssertEqual(Double(y.count), Double(want.samples), accuracy: Double(want.samples) * 0.03, name)
            if ["guessed", "test-5"].contains(name) { XCTAssertGreaterThan(same, 0.99, name) }
        }
    }

    /// The lines the voice was approved on, kept as sounds to listen to. Only where the voice model is.
    func testTheApprovedLinesAreSaid() throws {
        guard AlfredVoice.isHere else { throw XCTSkip("The voice model isn't in this build") }
        let voice = try AlfredVoice()
        for (i, line) in ["Good morning, Graham. Two things need you today.", "The deployment is due tomorrow, and nobody's said whether the last test passed.", "Ask Greg at your nine-thirty stand-up.", AlfredTester.sample].enumerated() {
            let m = try voice.say(line)
            XCTAssertGreaterThan(m.seconds, 1.5)
            print("WALK|line|\(i)|\(m.seconds) s|speaking \(m.speaking) s|\(Int(m.memory)) MB")
            try? m.sound.write(to: URL(fileURLWithPath: "/tmp/voice-line-\(i).wav"))
        }
    }

    func testItNeverStartsWithoutRoom() {
        XCTAssertFalse(AlfredMaker.hasRoom(opened: false, free: 1200))
        XCTAssertTrue(AlfredMaker.hasRoom(opened: true, free: 1200))
        XCTAssertFalse(AlfredMaker.hasRoom(opened: true, free: 800))
        XCTAssertTrue(AlfredMaker.hasRoom(opened: false, free: 0))
    }

    func testABriefFromTheAppIsMadePlain() {
        XCTAssertEqual(VoiceWriting.plain("## Where it stands\n**Orion** waits\n- Ravi: scan\n\nIt\u{2019}s done."), "Where it stands.\nOrion waits.\n- Ravi: scan.\n\nIt\u{2019}s done.")
    }

    func testAlfredSpeaksUnlessOliverIsPicked() {
        let was = UserDefaults.standard.object(forKey: "oliverSpeaks")
        defer { UserDefaults.standard.set(was, forKey: "oliverSpeaks") }
        UserDefaults.standard.removeObject(forKey: "oliverSpeaks")
        XCTAssertFalse(AppSettings.oliver)
        XCTAssertEqual(AlfredMaker.isWanted, AlfredVoice.isHere)
        AppSettings.oliver = true
        XCTAssertFalse(AlfredMaker.isWanted)
    }

    /// How alike two sounds are, by how loud each hundredth of a second is: 1 is the same.
    private func alike(_ y: [Double], _ want: [Double]) -> Double {
        let n = 240, k = min(y.count / n, want.count)
        guard k > 0 else { return 0 }
        var a = 0.0, b = 0.0, c = 0.0
        for i in 0..<k {
            var m = 0.0
            for j in (i * n)..<((i + 1) * n) { m += y[j] * y[j] }
            let e = (m / Double(n)).squareRoot(), w = want[i] / 10_000
            a += e * w; b += e * e; c += w * w
        }
        return a / (b * c).squareRoot()
    }
}

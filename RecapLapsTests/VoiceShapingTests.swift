import XCTest
@testable import RecapLaps

/// The phone's version of the voice kit's steps after the model, against what the kit itself makes of the same sound.
final class VoiceShapingTests: XCTestCase {
    private struct Kit: Decodable { var scale: Double; var lasts: [Float]; var spoken: Int; var loudness: Double; var peak: Double; var brightness: Double; var spokenBrightness: Double }
    private func data(_ name: String, _ ext: String) throws -> Data {
        let b = Bundle(for: Self.self)
        return try Data(contentsOf: try XCTUnwrap(b.url(forResource: name, withExtension: ext) ?? b.url(forResource: name, withExtension: ext, subdirectory: "Voice")))
    }
    private func pcm(_ name: String) throws -> [Double] {
        let d = try data(name, "pcm")
        return stride(from: 0, to: d.count - 1, by: 2).map { Double(Int16(bitPattern: UInt16(d[$0]) | UInt16(d[$0 + 1]) << 8)) / 32_767 }
    }

    func testItSoundsLikeTheKit() throws {
        let kit = try JSONDecoder().decode(Kit.self, from: data("kit", "json"))
        let raw = try pcm("raw").map { Float($0 * kit.scale) }, want = try pcm("finished")
        let piece = try JSONDecoder().decode(VoicePiece.self, from: data("one", "json"))
        let rules = try XCTUnwrap(AlfredVoice.rules)
        XCTAssertEqual(piece.ids.count + 2, kit.lasts.count)
        let got = VoiceShaping.finished(raw, lasts: kit.lasts, piece, rules)
        XCTAssertEqual(got.count, want.count, "the pauses came out a different length")
        XCTAssertEqual(VoiceShaping.loudness(got), kit.loudness, accuracy: 0.1)
        XCTAssertEqual(VoiceShaping.peak(got), kit.peak, accuracy: 0.3)
        XCTAssertEqual(VoiceShaping.brightness(got), kit.brightness, accuracy: 0.2)
        guard got.count == want.count else { return }
        var a = 0.0, b = 0.0, c = 0.0
        for i in got.indices { a += got[i] * want[i]; b += got[i] * got[i]; c += want[i] * want[i] }
        XCTAssertGreaterThan(a / (b * c).squareRoot(), 0.999)
    }

    func testTheVoiceIsAllInOnePlace() throws {
        let rules = try XCTUnwrap(AlfredVoice.rules)
        XCTAssertEqual(rules.name, "Alfred")
        XCTAssertEqual(rules.speed, 1.24)
        XCTAssertEqual(rules.speech.afterSentence, 0.2)
        XCTAssertEqual(try Data(contentsOf: try XCTUnwrap(AlfredVoice.file(rules.style))).count, AlfredVoice.rows * AlfredVoice.width * 4)
        var d = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(rules)) as? [String: Any])
        d["speed"] = nil
        XCTAssertNil(try JSONDecoder().decode(VoiceRules.self, from: JSONSerialization.data(withJSONObject: d)).speed, "a file without a speed still reads")
    }

    func testEachLengthOfSentenceHasItsOwnRow() {
        XCTAssertEqual(AlfredVoice.row(1), 0)
        XCTAssertEqual(AlfredVoice.row(40), 39)
        XCTAssertEqual(AlfredVoice.row(0), 0)
        XCTAssertEqual(AlfredVoice.row(900), 509)
    }

    func testASentenceWithMoreAfterItEndsWithTheShorterPause() throws {
        let rules = try XCTUnwrap(AlfredVoice.rules), piece = VoicePiece(ids: [1], extra: [0], pauses: [])
        let raw = (0..<24_000).map { Float(sin(Double($0) / 20)) * ($0 < 20_000 ? 0.5 : 0) }
        let whole = VoiceShaping.joined([(raw, [], piece)], gaps: [], rules), more = VoiceShaping.joined([(raw, [], piece)], gaps: [], more: true, rules)
        XCTAssertGreaterThan(whole.count - more.count, 4_000)
    }

    func testASoundFileIsWhole() {
        let d = VoiceShaping.wav([0, 0.5, -0.5])
        XCTAssertEqual(d.count, 50)
        XCTAssertEqual(String(data: d.prefix(4), encoding: .ascii), "RIFF")
    }
}

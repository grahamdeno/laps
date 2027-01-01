#if canImport(CryptoKit)
import CryptoKit
#endif
import Foundation

// A brief's words made ready for the model (0.69): a topic in one go, or a sentence at a time, and how long each pause is. The kit's say.py, step for step, checked against it in VoiceTextTests.

/// How Alfred speaks: the files it reads words from, and its pauses in seconds. Part of voice.json, the one place for the voice.
struct VoiceSpeech: Codable, Equatable {
    var words: String
    var gold: String
    var silver: String
    var splits: String
    var tags: String
    /// Each sound's number in the model.
    var sounds: String
    var afterSentence: Double
    var badNewsAfterSentence: Double
    var afterShortSentence: Double
    var shortSentenceWords: Int
    var afterComma: Double
    var afterOpeningPhrase: Double
    var afterGreeting: Double
    var betweenSections: Double
    var varyBy: Double
    var mostSoundsPerPiece: Int
    /// Each topic is said in one go, with the voice's own pauses at commas and between sentences (0.81, chosen by the product owner by ear). Not set: a sentence at a time, each pause set to length.
    var flow: Bool?
}

/// The same dice as Python's `random.Random(text)`, so a brief's pauses vary the way the kit's do, and the same way each time.
struct KitDice {
    private var state = [UInt32](repeating: 0, count: 624), at = 624

    init(_ text: String) {
        let t = Array(text.utf8)
        #if canImport(CryptoKit)
        let all = t + Array(SHA512.hash(data: Data(t)))
        #else
        let all = t + sha512(t)
        #endif
        // One long number, its lowest 32 bits first.
        var key: [UInt32] = [], end = all.count
        while end > 0 {
            let from = max(0, end - 4)
            key.append(all[from..<end].reduce(0) { $0 << 8 | UInt32($1) })
            end = from
        }
        while key.count > 1, key.last == 0 { key.removeLast() }
        state[0] = 19_650_218
        for i in 1..<624 { state[i] = 1_812_433_253 &* (state[i - 1] ^ state[i - 1] >> 30) &+ UInt32(i) }
        var i = 1, j = 0
        for _ in 0..<max(624, key.count) {
            state[i] = (state[i] ^ (state[i - 1] ^ state[i - 1] >> 30) &* 1_664_525) &+ key[j] &+ UInt32(j)
            i += 1; j += 1
            if i >= 624 { state[0] = state[623]; i = 1 }
            if j >= key.count { j = 0 }
        }
        for _ in 0..<623 {
            state[i] = (state[i] ^ (state[i - 1] ^ state[i - 1] >> 30) &* 1_566_083_941) &- UInt32(i)
            i += 1
            if i >= 624 { state[0] = state[623]; i = 1 }
        }
        state[0] = 0x8000_0000
    }
    private mutating func bits() -> UInt32 {
        if at >= 624 {
            for k in 0..<624 {
                let y = state[k] & 0x8000_0000 | state[(k + 1) % 624] & 0x7fff_ffff
                state[k] = state[(k + 397) % 624] ^ y >> 1 ^ (y & 1 == 0 ? 0 : 0x9908_b0df)
            }
            at = 0
        }
        var y = state[at]
        at += 1
        y ^= y >> 11
        y ^= y << 7 & 0x9d2c_5680
        y ^= y << 15 & 0xefc6_0000
        return y ^ y >> 18
    }
    /// Somewhere from -1 to 1.
    mutating func roll() -> Double {
        let a = Double(bits() >> 5), b = Double(bits() >> 6)
        return -1 + 2 * ((a * 67_108_864 + b) / 9_007_199_254_740_992)
    }
}

/// One brief, worked out: what's said, and its pauses.
struct VoiceScript {
    /// The words as they're spoken.
    var text: String
    var bad: Bool
    /// One for each topic (`flow`), or for each sentence: the voice pack has a row for each length.
    var pieces: [VoicePiece]
    /// The pause before each piece but the first, in seconds.
    var gaps: [Double]
    /// Words on no list, and so guessed.
    var guessed: [String]
}

final class VoiceScriptWriter {
    private let speech: VoiceSpeech, words: VoiceWords, writing: VoiceWriting, sounds: VoiceSounds
    private let numbers: [String: Int64]

    init(speech: VoiceSpeech, words: VoiceWords, sounds: VoiceSounds, numbers: [String: Int64]) {
        (self.speech, self.words, self.sounds, self.numbers) = (speech, words, sounds, numbers)
        writing = VoiceWriting(w: words)
    }

    static func rounded(_ x: Double) -> Double { Double(String(format: "%.3f", x)) ?? x }
    private func length(_ s: String) -> Int { sounds.say(s).unicodeScalars.count }

    /// The kit stops when one sentence is longer than the model can say; here it's said in parts, at a comma if there is one.
    private func fitting(_ s: String) -> [String] {
        guard length(s) > speech.mostSoundsPerPiece else { return [s] }
        let c = Array(s), half = c.count / 2
        let cuts = c.indices.filter { c[$0] == "," }.isEmpty ? c.indices.filter { c[$0] == " " } : c.indices.filter { c[$0] == "," }
        guard let cut = cuts.filter({ $0 > 0 && $0 < c.count - 2 }).min(by: { abs($0 - half) < abs($1 - half) }) else { return [] }
        let a = String(c[..<cut]).trimmingCharacters(in: .whitespaces) + ".", b = String(c[(cut + 1)...]).trimmingCharacters(in: .whitespaces)
        return fitting(a) + fitting(b)
    }

    func write(_ brief: String) -> VoiceScript? {
        let text = writing.clean(brief), sections = text.components(separatedBy: "\n\n")
        let flat = sections.enumerated().flatMap { k, s in writing.sentences(s).flatMap(fitting).map { (s: $0, section: k) } }
        guard !flat.isEmpty else { return nil }
        let opening = writing.sentences(text.replacingOccurrences(of: "\n\n", with: " ")).prefix(3).joined(separator: " ").lowercased()
        let bad = words.badNews.contains { opening.contains($0.lowercased()) }
        let after = bad ? speech.badNewsAfterSentence : speech.afterSentence

        var dice = KitDice(text), pieces: [VoicePiece] = [], gaps: [Double] = []
        if speech.flow == true {
            var topics: [(said: String, section: Int)] = []
            for x in flat {
                let p = sounds.say(x.s)
                if let t = topics.last, t.section == x.section, t.said.unicodeScalars.count + 1 + p.unicodeScalars.count <= speech.mostSoundsPerPiece { topics[topics.count - 1].said += " " + p } else { topics.append((p, x.section)) }
            }
            for (i, t) in topics.enumerated() {
                let ids = t.said.unicodeScalars.map { numbers[String($0)] ?? numbers[" "] ?? 16 }
                pieces.append(VoicePiece(ids: ids, extra: [Float](repeating: 0, count: ids.count), pauses: []))
                if i + 1 < topics.count { gaps.append(vary(topics[i + 1].section != t.section ? speech.betweenSections : speech.afterSentence, &dice)) }
            }
            return VoiceScript(text: text, bad: bad, pieces: pieces, gaps: gaps, guessed: sounds.guessed)
        }
        for (i, x) in flat.enumerated() {
            pieces.append(piece(x.s, &dice))
            guard i + 1 < flat.count else { break }
            let short = x.s.split(separator: " ").count <= speech.shortSentenceWords && !bad
            gaps.append(vary(flat[i + 1].section != x.section ? speech.betweenSections : short ? speech.afterShortSentence : after, &dice))
        }
        return VoiceScript(text: text, bad: bad, pieces: pieces, gaps: gaps, guessed: sounds.guessed)
    }

    private func vary(_ s: Double, _ dice: inout KitDice) -> Double { Self.rounded(s + dice.roll() * min(speech.varyBy, s * 0.2)) }

    private func piece(_ sentence: String, _ dice: inout KitDice) -> VoicePiece {
        let p = Array(sounds.say(sentence).unicodeScalars), first = p.firstIndex(of: ",")
        let start = { (list: [String]) in Pattern("^(?:" + list.map(Pattern.escaped).joined(separator: "|") + "),", .caseInsensitive) }
        let hello = start(words.greetings), opener = start(words.openingPhrases)
        var pauses: [VoicePiece.Pause] = []
        for (j, c) in p.enumerated() where c == "," {
            let kind = j == first && hello.has(sentence) ? speech.afterGreeting : j == first && opener.has(sentence) ? speech.afterOpeningPhrase : speech.afterComma
            pauses.append(.init(at: j, seconds: vary(kind, &dice)))
        }
        // A sign the model doesn't know is said as a space, so every pause stays in its place.
        let ids = p.map { numbers[String($0)] ?? numbers[" "] ?? 16 }
        var extra = [Float](repeating: 0, count: ids.count)
        // The voice leaves room for the pause.
        for w in pauses { extra[min(w.at + 1, ids.count - 1)] = Float(max(0, (w.seconds / 0.025).rounded(.toNearestOrEven) - 5)) }
        return VoicePiece(ids: ids, extra: extra, pauses: pauses)
    }
}

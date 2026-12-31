#if canImport(CryptoKit)
import CryptoKit
#endif
import Foundation

// A brief's words made ready for the model (voice kit R6b, 0.69): which sentences go in one breath, how long each pause is, and how fast to speak. The kit's say.py, step for step, checked against it in VoiceTextTests.

/// How Jonas's own voice speaks: the files it reads words from, its pauses in seconds, and its pace. Part of voice.json, the one place for the voice.
struct VoiceSpeech: Codable, Equatable {
    var words: String
    var gold: String
    var silver: String
    var splits: String
    var tags: String
    /// Each sound's number in the model.
    var sounds: String
    var syllablesASecond: Double
    var badNewsSyllablesASecond: Double
    var firstSpeed: Double
    var badNewsFirstSpeed: Double
    var slowest: Double
    var fastest: Double
    /// Where the pace usually ends up: for a sentence of a conversation, which is said once and not measured (0.71).
    var usualSpeed: Double
    /// Close enough to the pace asked for, and how many times it may say a brief to get there.
    var closeEnough: Double
    var mostTries: Int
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

/// One brief, worked out: what's said, and everything but the speed.
struct VoiceScript {
    /// The words as they're spoken.
    var text: String
    var bad: Bool
    var syllables: Int
    /// Speech, silence and all: several when a brief is too long for one breath of the model.
    var pieces: [VoicePiece]
    /// Between two pieces, in seconds.
    var between: Double
    /// Syllables a second, pauses not counted.
    var pace: Double
    var firstSpeed: Double
    /// Words on no list, and so guessed.
    var guessed: [String]
}

final class VoiceScriptWriter {
    private let speech: VoiceSpeech, words: VoiceWords, writing: VoiceWriting, sounds: VoiceSounds
    private let numbers: [String: Int64]
    private static let vowel = Pattern("[AIWYQ]|[ɪeʊi]ə|[ɑɒɔəɛɜɪʊʌaæᵊiueo]")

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

        // As many sentences as fit are said in one go, so the voice carries on across a new section.
        var groups: [[(s: String, section: Int)]] = [[]], size = 0
        for x in flat {
            let n = length(x.s)
            if let g = groups.last, !g.isEmpty, size + n > speech.mostSoundsPerPiece { groups.append([]); size = 0 }
            groups[groups.count - 1].append(x)
            size += n + 1
        }
        var dice = KitDice(text)
        let count = flat.reduce(0) { $0 + Self.vowel.all(sounds.say($1.s)).count }
        return VoiceScript(text: text, bad: bad, syllables: count, pieces: groups.map { piece($0, &dice, after) }, between: after, pace: bad ? speech.badNewsSyllablesASecond : speech.syllablesASecond,
                           firstSpeed: bad ? speech.badNewsFirstSpeed : speech.firstSpeed, guessed: sounds.guessed)
    }

    private func piece(_ said: [(s: String, section: Int)], _ dice: inout KitDice, _ after: Double) -> VoicePiece {
        var all: [Unicode.Scalar] = [], pauses: [VoicePiece.Pause] = []
        func vary(_ s: Double) -> Double { Self.rounded(s + dice.roll() * min(speech.varyBy, s * 0.2)) }
        let start = { (list: [String]) in Pattern("^(?:" + list.map(Pattern.escaped).joined(separator: "|") + "),", .caseInsensitive) }
        let hello = start(words.greetings), opener = start(words.openingPhrases)
        for (i, x) in said.enumerated() {
            let p = Array(sounds.say(x.s).unicodeScalars), from = all.count, more = i + 1 < said.count
            all += p
            if more { all.append(" ") }
            let first = p.firstIndex(of: ",")
            for (j, c) in p.enumerated() where c == "," {
                let kind = j == first && hello.has(x.s) ? speech.afterGreeting : j == first && opener.has(x.s) ? speech.afterOpeningPhrase : speech.afterComma
                pauses.append(.init(at: from + j, seconds: vary(kind)))
            }
            guard more else { continue }
            let short = x.s.split(separator: " ").count <= speech.shortSentenceWords && after == speech.afterSentence
            pauses.append(.init(at: from + p.count - 1, seconds: vary(said[i + 1].section != x.section ? speech.betweenSections : short ? speech.afterShortSentence : after)))
        }
        // A sign the model doesn't know is said as a space, so every pause stays in its place.
        let ids = all.map { numbers[String($0)] ?? numbers[" "] ?? 16 }
        var extra = [Float](repeating: 0, count: ids.count)
        // The voice leaves room for the pause.
        for w in pauses { extra[min(w.at + 1, ids.count - 1)] = Float(max(0, (w.seconds / 0.025).rounded(.toNearestOrEven) - 5)) }
        return VoicePiece(ids: ids, extra: extra, speed: 0, pauses: pauses)
    }
}

/// Says a brief, measures it, and says it again until it's close enough to the pace asked for.
enum VoicePace {
    /// `say`: speaks at a speed, and gives back the sound and how many seconds of it are speech.
    static func find<T>(_ speech: VoiceSpeech, syllables: Int, pace want: Double, first: Double, say: (Double) throws -> (made: T, talking: Double)) rethrows -> (made: T, speed: Double)? {
        var tried: [(speed: Double, got: Double, made: T)] = [], speed = first
        for _ in 0..<max(1, speech.mostTries) {
            let r = try say(speed), got = r.talking > 0 ? Double(syllables) / r.talking : want
            tried.append((speed, got, r.made))
            if abs(got / want - 1) < speech.closeEnough { break }
            let slow = tried.filter { $0.got < want }.max { $0.speed < $1.speed }, fast = tried.filter { $0.got >= want }.min { $0.speed < $1.speed }
            if let slow, let fast { speed = slow.speed + (fast.speed - slow.speed) * (want - slow.got) / (fast.got - slow.got) } else { speed = speed * want / got }
            speed = VoiceScriptWriter.rounded(min(speech.fastest, max(speech.slowest, speed)))
            if tried.contains(where: { $0.speed == speed }) { break }
        }
        return tried.min { abs($0.got - want) < abs($1.got - want) }.map { ($0.made, $0.speed) }
    }
}

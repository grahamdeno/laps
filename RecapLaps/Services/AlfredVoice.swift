import Combine
import Foundation
#if os(iOS)
import os
#endif

/// Alfred, made on this device: Kokoro through ONNX Runtime. Nothing is sent anywhere. Which model, pack and speed is said only in Resources/JonasVoice/voice.json.
/// From 0.79: the stock model, a sentence at a time, each with its own row of the voice pack (g050).
final class AlfredVoice {
    struct Made { var sound: Data; var seconds: Double; var opening: Double; var speaking: Double; var shaping: Double; var memory: Double; var speed = 0.0; var guessed: [String] = [] }
    enum Problem: LocalizedError {
        case missing, wrong, room
        var errorDescription: String? {
            switch self {
            case .missing: return "the voice isn\u{2019}t in this build."
            case .wrong: return "the brief couldn\u{2019}t be turned into speech."
            case .room: return "there isn\u{2019}t enough free memory right now. Closing other apps helps."
            }
        }
    }

    static var folder: URL? { Bundle.main.url(forResource: "JonasVoice", withExtension: nil) }
    static func file(_ name: String) -> URL? { folder.map { $0.appendingPathComponent(name) }.flatMap { FileManager.default.fileExists(atPath: $0.path) ? $0 : nil } }
    static var rules: VoiceRules? { file("voice.json").flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode(VoiceRules.self, from: $0) } }
    /// The model is added when a build is made, so a build without it says so by not offering the voice.
    static var isHere: Bool { rules.map { file($0.model) != nil && file($0.style) != nil } ?? false }

    /// What turns a brief's words into sounds, pauses and a pace. Reads its lists from the voice's own folder; needs no model.
    static func writer(_ r: VoiceRules) throws -> VoiceScriptWriter {
        func read(_ n: String) throws -> Data { guard let f = file(n) else { throw Problem.missing }; return try Data(contentsOf: f, options: .mappedIfSafe) }
        let s = r.speech, words = try JSONDecoder().decode(VoiceWords.self, from: read(s.words))
        let sounds = VoiceSounds(gold: SoundList(try read(s.gold)), silver: SoundList(try read(s.silver)), splits: SoundList(try read(s.splits)), votes: SoundList(try read(s.tags)), words: words, guesser: WordGuess.make(folder))
        return VoiceScriptWriter(speech: s, words: words, sounds: sounds, numbers: try JSONDecoder().decode([String: Int64].self, from: read(s.sounds)))
    }

    private let rules: VoiceRules
    private let engine: AlfredEngine
    private let pack: Data
    private var writer: VoiceScriptWriter?
    let opening: Double

    init() throws {
        let t = Date()
        guard let r = Self.rules, let model = Self.file(r.model), let s = Self.file(r.style) else { throw Problem.missing }
        rules = r
        pack = try Data(contentsOf: s)
        guard pack.count == Self.rows * Self.width * 4 else { throw Problem.wrong }
        engine = try AlfredEngine(model: model.path, threads: 2)
        opening = Date().timeIntervalSince(t)
    }

    /// Any brief, from its words, said once. `more`: a sentence of an answer with others after it. `times`: the user's own pace, 1 for the voice's.
    func say(_ brief: String, more: Bool = false, times: Double = 1) throws -> Made {
        let w = try writer ?? Self.writer(rules)
        writer = w
        guard let script = w.write(VoiceWriting.plain(brief)) else { throw Problem.wrong }
        var t = Date()
        let speed = (rules.speed ?? 1) * times
        let said = try script.pieces.map { p -> (raw: [Float], lasts: [Float], piece: VoicePiece) in
            try Task.checkCancellation()
            let r = try speak(p, Float(speed))
            return (r.raw, r.lasts, p)
        }
        let speaking = Date().timeIntervalSince(t)
        t = Date()
        let y = VoiceShaping.polished(VoiceShaping.joined(said, gaps: script.gaps, more: more, rules), rules)
        return Made(sound: VoiceShaping.wav(y), seconds: Double(y.count) / VoiceShaping.rate, opening: opening, speaking: speaking, shaping: Date().timeIntervalSince(t), memory: Self.memory,
                    speed: speed, guessed: script.guessed)
    }

    /// The voice pack's row for a sentence of this many sounds, the way Kokoro's own packs work.
    static func row(_ sounds: Int) -> Int { min(rows - 1, max(0, sounds - 1)) }
    static let rows = 510, width = 256
    /// Five more steps of 25 ms on the end of a sentence, so a last M or P is heard whole.
    static let lastSound: Float = 5

    private func speak(_ p: VoicePiece, _ speed: Float) throws -> (raw: [Float], lasts: [Float]) {
        guard p.ids.count == p.extra.count, p.ids.count <= 510 else { throw Problem.wrong }
        let ids: [Int64] = [0] + p.ids + [0], extra: [Float] = [0] + p.extra + [Self.lastSound]
        let from = Self.row(p.ids.count) * Self.width * 4, style = pack.subdata(in: from..<(from + Self.width * 4))
        let out = try engine.speakTokens(ids.withUnsafeBufferPointer { Data(buffer: $0) }, style: style, extra: extra.withUnsafeBufferPointer { Data(buffer: $0) },
                                         speed: speed, pitch: Float(pow(2, rules.pitchSemitones / 12)), ceiling: Float(rules.highestPitch))
        guard out.count == 2 else { throw Problem.wrong }
        return (Self.floats(out[0]), Self.floats(out[1]))
    }

    private static func floats(_ d: Data) -> [Float] {
        var out = [Float](repeating: 0, count: d.count / 4)
        _ = out.withUnsafeMutableBytes { d.copyBytes(to: $0) }
        return out
    }

    /// What the app holds in memory now, in megabytes.
    static var memory: Double {
        var info = task_vm_info_data_t(), count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let ok = withUnsafeMutablePointer(to: &info) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) } }
        return ok == KERN_SUCCESS ? Double(info.phys_footprint) / 1_048_576 : 0
    }
}

/// Makes briefs in Alfred, one at a time and off the main thread (0.69). The model is big, so it's let go of a minute after the last one.
actor AlfredMaker {
    static let shared = AlfredMaker()
    private var voice: AlfredVoice?
    private var closing: Task<Void, Never>?

    /// Everything is said in Alfred, unless the user picked Oliver or it isn't in this build (0.71).
    static var isWanted: Bool { !AppSettings.oliver && AlfredVoice.isHere }

    func make(_ brief: String, more: Bool = false) throws -> AlfredVoice.Made {
        try Task.checkCancellation()
        closing?.cancel()
        // It needs about 1.2 GB while it speaks. With less to spare it doesn't start, so it never costs a recording; Apple's voice reads instead.
        guard Self.hasRoom(opened: voice != nil) else { voice = nil; throw AlfredVoice.Problem.room }
        defer {
            closing = Task { [weak self] in
                try? await Task.sleep(nanoseconds: 60_000_000_000)
                if !Task.isCancelled { await self?.close() }
            }
        }
        let v = try voice ?? AlfredVoice()
        voice = v
        let m = try v.say(brief, more: more, times: AppSettings.voicePace.times)
        let words = m.guessed
        Task { @MainActor in GuessedWords.shared.add(words) }
        return m
    }

    private func close() { voice = nil }

    /// `free` in megabytes. Nothing known (the simulator says 0): it goes ahead.
    static func hasRoom(opened: Bool, free: Double = AlfredMaker.free) -> Bool { free <= 0 || free > (opened ? 1100 : 1600) }
    static var free: Double {
        #if os(iOS)
        return Double(os_proc_available_memory()) / 1_048_576
        #else
        return 0
        #endif
    }
}

/// The words that were on no list, like the kit's "guessed" line. Kept only while the app is open; shown in Settings, Alfred.
@MainActor
final class GuessedWords: ObservableObject {
    static let shared = GuessedWords()
    @Published private(set) var words: [String] = []
    func add(_ new: [String]) { for w in new where !words.contains(w) { words.append(w) }; if words.count > 60 { words.removeFirst(words.count - 60) } }
}

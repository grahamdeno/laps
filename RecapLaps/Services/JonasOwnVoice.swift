import Foundation

/// Jonas's own voice, made on this device (voice kit R6b): Kokoro through ONNX Runtime. Nothing is sent anywhere. Which model and mix is said only in Resources/JonasVoice/voice.json.
/// First test (0.54.1): one ready-made brief, to hear whether this device makes the same sound, and how fast.
final class JonasOwnVoice {
    struct Made { var sound: Data; var seconds: Double; var opening: Double; var speaking: Double; var shaping: Double; var memory: Double }
    enum Problem: Error { case missing, wrong }

    static var folder: URL? { Bundle.main.url(forResource: "JonasVoice", withExtension: nil) }
    static func file(_ name: String) -> URL? { folder.map { $0.appendingPathComponent(name) }.flatMap { FileManager.default.fileExists(atPath: $0.path) ? $0 : nil } }
    static var rules: VoiceRules? { file("voice.json").flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode(VoiceRules.self, from: $0) } }
    /// The model is added when a build is made, so a build without it says so by not offering the voice.
    static var isHere: Bool { Platform.isMac ? false : rules.map { file($0.model) != nil && file($0.style) != nil } ?? false }

    #if os(iOS)
    private let rules: VoiceRules
    private let engine: JonasEngine
    private let style: Data
    let opening: Double

    init() throws {
        let t = Date()
        guard let r = Self.rules, let model = Self.file(r.model), let s = Self.file(r.style) else { throw Problem.missing }
        rules = r
        style = try Data(contentsOf: s)
        guard style.count == 256 * 4 else { throw Problem.wrong }
        engine = try JonasEngine(model: model.path, threads: 2)
        opening = Date().timeIntervalSince(t)
    }

    func say(_ p: VoicePiece) throws -> Made {
        guard p.ids.count == p.extra.count else { throw Problem.wrong }
        let ids: [Int64] = [0] + p.ids + [0], extra: [Float] = [0] + p.extra + [0]
        var t = Date()
        let out = try engine.speakTokens(ids.withUnsafeBufferPointer { Data(buffer: $0) }, style: style, extra: extra.withUnsafeBufferPointer { Data(buffer: $0) },
                                         speed: p.speed, pitch: Float(pow(2, rules.pitchSemitones / 12)), ceiling: Float(rules.highestPitch))
        guard out.count == 2 else { throw Problem.wrong }
        let speaking = Date().timeIntervalSince(t)
        t = Date()
        let y = VoiceShaping.finished(Self.floats(out[0]), lasts: Self.floats(out[1]), p, rules)
        return Made(sound: VoiceShaping.wav(y), seconds: Double(y.count) / VoiceShaping.rate, opening: opening, speaking: speaking, shaping: Date().timeIntervalSince(t), memory: Self.memory)
    }
    #else
    /// The Mac's engine comes later.
    init() throws { throw Problem.missing }
    func say(_ p: VoicePiece) throws -> Made { throw Problem.missing }
    #endif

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

import AVFoundation
import CoreML
import Foundation

// Telling voices apart (0.14), on this device. Two small models ship inside the app, so nothing is downloaded: pyannote's segmentation
// (who talks when, within ten seconds) and WeSpeaker's embedding (what a voice sounds like, as 256 numbers), both converted by
// FluidInference (Resources/VoiceModels/SOURCE.txt; credits in Settings, Voices). The sound is let go as soon as it has been looked at.

/// What the models say about ten seconds of sound.
protocol VoiceHearing {
    /// For each frame, scores for silence, each of three voices, and each two together.
    func scores(_ samples: [Float]) throws -> [[Float]]
    /// What each voice sounds like, from the frames where it talked alone.
    func vectors(_ samples: [Float], alone: [[Float]]) throws -> [[Float]]
}

final class VoiceModels: VoiceHearing {
    static let rate = 16_000.0, seconds = 10.0, samples = 160_000, step = 0.016875
    enum Failure: Error { case missing, output }

    private let segmentation: MLModel, embedding: MLModel

    init(bundle: Bundle = .main) throws {
        guard let dir = bundle.url(forResource: "VoiceModels", withExtension: nil) else { throw Failure.missing }
        let c = MLModelConfiguration()
        // Never the graphics chip: iOS doesn't allow it while a meeting records with the screen off.
        c.computeUnits = .cpuAndNeuralEngine
        segmentation = try MLModel(contentsOf: dir.appendingPathComponent("pyannote_segmentation.mlmodelc"), configuration: c)
        embedding = try MLModel(contentsOf: dir.appendingPathComponent("wespeaker_v2.mlmodelc"), configuration: c)
    }

    func scores(_ samples: [Float]) throws -> [[Float]] {
        let input = try Self.array([1, 1, Self.samples], [samples])
        let out = try segmentation.prediction(from: MLDictionaryFeatureProvider(dictionary: ["audio": input]))
        guard let a = out.featureValue(for: "segments")?.multiArrayValue, a.shape.count == 3 else { throw Failure.output }
        return Self.rows(a, count: a.shape[1].intValue, width: a.shape[2].intValue)
    }

    func vectors(_ samples: [Float], alone: [[Float]]) throws -> [[Float]] {
        guard let frames = alone.first?.count, alone.count == 3 else { throw Failure.output }
        let wave = try Self.array([3, Self.samples], [samples, samples, samples])
        let mask = try Self.array([3, frames], alone)
        let out = try embedding.prediction(from: MLDictionaryFeatureProvider(dictionary: ["waveform": wave, "mask": mask]))
        guard let a = out.featureValue(for: "embedding")?.multiArrayValue, a.shape.count == 2 else { throw Failure.output }
        return Self.rows(a, count: a.shape[0].intValue, width: a.shape[1].intValue)
    }

    /// An input of the given shape, a row at a time; a short row is followed by silence.
    private static func array(_ shape: [Int], _ rows: [[Float]]) throws -> MLMultiArray {
        let a = try MLMultiArray(shape: shape.map { NSNumber(value: $0) }, dataType: .float32)
        let width = shape.last ?? 0
        a.withUnsafeMutableBytes { raw, strides in
            guard let p = raw.bindMemory(to: Float.self).baseAddress else { return }
            let apart = strides.count > 1 ? strides[strides.count - 2] : width
            for (r, row) in rows.enumerated() { for i in 0..<width { p[r * apart + i] = i < row.count ? row[i] : 0 } }
        }
        return a
    }

    /// The last two dimensions as rows, whatever space the model leaves between them.
    private static func rows(_ a: MLMultiArray, count: Int, width: Int) -> [[Float]] {
        let s = a.strides.map(\.intValue), down = s[s.count - 2], across = s[s.count - 1]
        return a.withUnsafeBytes { raw in
            guard a.dataType == .float32, let p = raw.bindMemory(to: Float.self).baseAddress else {
                return (0..<count).map { r in (0..<width).map { c in a[r * down + c * across].floatValue } }
            }
            return (0..<count).map { r in (0..<width).map { c in p[r * down + c * across] } }
        }
    }
}

/// Follows the voices of one meeting. Sound comes in from the audio thread; the looking happens on its own queue, ten seconds at a time.
final class VoiceFollower: @unchecked Sendable {
    /// Everything known so far, for the meeting's screen.
    struct Heard {
        var turns: [VoiceTurn] = []
        var book = VoiceBook()
        /// Stretches where the user's own microphone was the loud one (Mac, hearing the call and the microphone).
        var mine: [(start: Double, end: Double)] = []
    }

    private let queue = DispatchQueue(label: "voices", qos: .utility)
    private let make: () throws -> VoiceHearing
    private var models: VoiceHearing?
    private var failed = false
    private var buffer: [Float] = []
    private var bufferStart = 0.0
    private var heard = Heard()
    var onChange: ((Heard) -> Void)?

    init(make: @escaping () throws -> VoiceHearing = { try VoiceModels() }) { self.make = make }

    /// Sound at 16,000 samples a second, and where it starts on the meeting's audio clock.
    func feed(_ samples: [Float], at start: Double, mine: Bool? = nil) {
        queue.async { [self] in
            if mine == true {
                let end = start + Double(samples.count) / VoiceModels.rate
                if let last = heard.mine.last, start - last.end < 0.4 { heard.mine[heard.mine.count - 1].end = end } else { heard.mine.append((start, end)) }
            }
            guard !failed else { return }
            if buffer.isEmpty { bufferStart = start }
            buffer += samples
            while buffer.count >= VoiceModels.samples {
                look(Array(buffer.prefix(VoiceModels.samples)))
                buffer.removeFirst(VoiceModels.samples)
                bufferStart += VoiceModels.seconds
            }
        }
    }

    /// Looks at what's left and returns everything heard.
    func finish() async -> Heard {
        await withCheckedContinuation { done in
            queue.async { [self] in
                if !failed, buffer.count > Int(VoiceModels.rate) { look(buffer) }
                buffer = []
                models = nil
                done.resume(returning: heard)
            }
        }
    }

    private func look(_ samples: [Float]) {
        // Silence needs no looking at.
        let loud = samples.reduce(0) { $0 + $1 * $1 } / Float(max(samples.count, 1))
        guard loud > 0.0000005 else { return }
        do {
            if models == nil { models = try make() }
            guard let models else { return }
            let (on, alone) = VoiceMatch.activity(try models.scores(samples))
            let time = alone.map { Double($0.reduce(0, +)) * VoiceModels.step }
            guard time.contains(where: { $0 > 0.2 }) else { return }
            let vectors = try models.vectors(samples, alone: alone)
            let present = (0..<3).filter { time[$0] > 0.2 && vectors[$0].allSatisfy(\.isFinite) }
            let ids = heard.book.place(present.map { (vectors[$0], time[$0]) })
            for (k, s) in present.enumerated() {
                guard let id = ids[k] else { continue }
                heard.turns += VoiceMatch.stretches(on[s], from: bufferStart, step: VoiceModels.step).map { VoiceTurn(start: $0.start, end: $0.end, voice: id) }
            }
            onChange?(heard)
        } catch {
            // Without the models a meeting is as it was before: words, no names.
            failed = true
            buffer = []
        }
    }
}

/// Sound as plain numbers.
enum SoundSamples {
    static func floats(_ b: AVAudioPCMBuffer) -> [Float] {
        let n = Int(b.frameLength)
        if let p = b.floatChannelData?[0] { return Array(UnsafeBufferPointer(start: p, count: n)) }
        if let p = b.int16ChannelData?[0] { return (0..<n).map { Float(p[$0]) / 32_768 } }
        return []
    }

    /// Adds other sound on top.
    static func mix(_ add: [Float], into b: AVAudioPCMBuffer) {
        let n = min(Int(b.frameLength), add.count)
        if let p = b.floatChannelData?[0] { for i in 0..<n { p[i] = max(-1, min(1, p[i] + add[i])) } }
        else if let p = b.int16ChannelData?[0] { for i in 0..<n { p[i] = Int16(max(-32_768, min(32_767, Float(p[i]) + add[i] * 32_768))) } }
    }

    static func loudness(_ s: [Float]) -> Float { s.isEmpty ? 0 : (s.reduce(0) { $0 + $1 * $1 } / Float(s.count)).squareRoot() }

    /// To the models' 16,000 a second, straight lines between samples.
    static func resampled(_ s: [Float], from rate: Double) -> [Float] {
        guard rate != VoiceModels.rate, rate > 0, s.count > 1 else { return s }
        let n = Int(Double(s.count) * VoiceModels.rate / rate), k = rate / VoiceModels.rate
        return (0..<n).map { i in
            let x = Double(i) * k, j = min(Int(x), s.count - 2)
            return s[j] + (s[j + 1] - s[j]) * Float(x - Double(j))
        }
    }

    /// Whether the user is the one talking: their microphone is clearly louder than the call. The call heard back through the microphone
    /// is quieter than the call itself.
    static func isMine(microphone: Float, call: Float) -> Bool { microphone > 0.012 && microphone > call * 1.6 }
}

#if os(macOS)
/// The Mac's microphone, beside the sound of the call, so the user's own words are heard too (0.14).
final class MacMicrophone: @unchecked Sendable {
    private let engine = AVAudioEngine()
    private let lock = NSLock()
    private var waiting: [Float] = []
    private var converter: AVAudioConverter?
    private let format: AVAudioFormat

    init?(rate: Double) {
        guard let f = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: rate, channels: 1, interleaved: false) else { return nil }
        format = f
    }

    func start() throws {
        let input = engine.inputNode, from = input.outputFormat(forBus: 0)
        guard from.sampleRate > 0, let c = AVAudioConverter(from: from, to: format) else { throw VoiceModels.Failure.missing }
        converter = c
        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 4096, format: from, block: Self.tap(self))
        engine.prepare()
        try engine.start()
    }

    func stop() {
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        lock.lock(); waiting = []; lock.unlock()
    }

    nonisolated private static func tap(_ mic: MacMicrophone) -> AVAudioNodeTapBlock { { b, _ in mic.take(in: b) } }

    private func take(in b: AVAudioPCMBuffer) {
        guard let converter, let out = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(Double(b.frameLength) * format.sampleRate / b.format.sampleRate) + 1024) else { return }
        let handed = HandedFlag()
        var error: NSError?
        _ = converter.convert(to: out, error: &error) { _, status in
            if handed.done { status.pointee = .noDataNow; return nil }
            handed.done = true
            status.pointee = .haveData
            return b
        }
        guard error == nil else { return }
        lock.lock(); defer { lock.unlock() }
        waiting += SoundSamples.floats(out)
        // The two clocks drift apart a little; never let the microphone fall more than half a second behind.
        let most = Int(format.sampleRate / 2)
        if waiting.count > most { waiting.removeFirst(waiting.count - most / 4) }
    }

    /// The next samples, with silence for what hasn't arrived.
    func next(_ n: Int) -> [Float] {
        lock.lock(); defer { lock.unlock() }
        let k = min(n, waiting.count)
        let out = Array(waiting.prefix(k)) + [Float](repeating: 0, count: n - k)
        waiting.removeFirst(k)
        return out
    }
}
#endif

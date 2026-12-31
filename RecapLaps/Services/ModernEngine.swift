import AVFoundation
import CoreMedia
import Foundation
import Speech

/// One finished piece of transcript and where it sits on the meeting's audio timeline (seconds).
struct TimedText: Equatable, Sendable {
    var start: Double
    var end: Double
    var text: String
}

/// Picks the finished text that belongs to one lap.
enum LapSlicer {
    /// The phrases whose start is at or after `from` and before `to` (no end when `to` is nil).
    static func pieces(_ finals: [TimedText], from: Double, to: Double?) -> [String] {
        let tolerance = 0.05
        return finals
            .filter { piece in piece.start >= from - tolerance && (to.map { end in piece.start < end - tolerance } ?? true) }
            .map { $0.text.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    /// The same phrases with where each sits on the audio clock (0.14).
    static func timed(_ finals: [TimedText], from: Double, to: Double?) -> [TimedText] {
        let tolerance = 0.05
        return finals.compactMap { p in
            let t = p.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !t.isEmpty, p.start >= from - tolerance, to.map({ p.start < $0 - tolerance }) ?? true else { return nil }
            return TimedText(start: p.start, end: p.end, text: t)
        }
    }

    /// Text whose start is at or after `from` and before `to` (no end when `to` is nil).
    /// A piece that starts within 50 ms before a boundary counts as after it.
    static func text(_ finals: [TimedText], from: Double, to: Double?) -> String {
        let tolerance = 0.05
        return finals
            .filter { piece in piece.start >= from - tolerance && (to.map { end in piece.start < end - tolerance } ?? true) }
            .map { $0.text.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }
}

/// Marks that the converter has been handed its one input buffer.
final class HandedFlag: @unchecked Sendable {
    var done = false
}

/// Converts microphone audio to the analyzer's format and feeds it in. Runs on the audio thread.
@available(iOS 26.0, macOS 26.0, *)
final class AudioFeeder: @unchecked Sendable {
    private let lock = NSLock()
    private let outFormat: AVAudioFormat
    private let continuation: AsyncStream<AnalyzerInput>.Continuation
    private var converter: AVAudioConverter?
    private var frames: Int64 = 0
    private var finished = false
    private var smoothedLevel: Float = 0
    /// Follows who is talking (0.14), and on the Mac the microphone heard on top of the call.
    var voices: VoiceFollower?
    #if os(macOS)
    var microphone: MacMicrophone?
    #endif

    /// Recent loudness of the microphone (root mean square, 0 to 1), smoothed.
    var level: Float {
        lock.lock(); defer { lock.unlock() }
        return smoothedLevel
    }

    init(outFormat: AVAudioFormat, continuation: AsyncStream<AnalyzerInput>.Continuation) {
        self.outFormat = outFormat
        self.continuation = continuation
    }

    /// Seconds of audio handed to the analyzer so far: the meeting's audio clock.
    var fedSeconds: Double {
        lock.lock(); defer { lock.unlock() }
        return Double(frames) / outFormat.sampleRate
    }

    func feed(_ buffer: AVAudioPCMBuffer) {
        lock.lock(); defer { lock.unlock() }
        guard !finished, buffer.frameLength > 0 else { return }
        if let ch = buffer.floatChannelData?[0] {
            let n = Int(buffer.frameLength)
            var sum: Float = 0
            for i in 0..<n { sum += ch[i] * ch[i] }
            let rms = (sum / Float(n)).squareRoot()
            smoothedLevel = smoothedLevel * 0.8 + rms * 0.2
        }
        let output: AVAudioPCMBuffer
        if buffer.format == outFormat {
            output = buffer
        } else {
            if converter == nil || converter?.inputFormat != buffer.format {
                converter = AVAudioConverter(from: buffer.format, to: outFormat)
            }
            guard let converter else { return }
            let ratio = outFormat.sampleRate / buffer.format.sampleRate
            let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 1024
            guard let converted = AVAudioPCMBuffer(pcmFormat: outFormat, frameCapacity: capacity) else { return }
            let handed = HandedFlag()
            var error: NSError?
            _ = converter.convert(to: converted, error: &error) { _, status in
                if handed.done {
                    status.pointee = .noDataNow
                    return nil
                }
                handed.done = true
                status.pointee = .haveData
                return buffer
            }
            guard error == nil, converted.frameLength > 0 else { return }
            output = converted
        }
        listen(output)
        frames += Int64(output.frameLength)
        continuation.yield(AnalyzerInput(buffer: output))
    }

    /// Adds the microphone to the call, and hands the sound to whoever follows the voices.
    private func listen(_ b: AVAudioPCMBuffer) {
        var mine: Bool?
        #if os(macOS)
        if let microphone {
            let words = microphone.next(Int(b.frameLength))
            mine = SoundSamples.isMine(microphone: SoundSamples.loudness(words), call: SoundSamples.loudness(SoundSamples.floats(b)))
            SoundSamples.mix(words, into: b)
        }
        #endif
        guard let voices else { return }
        voices.feed(SoundSamples.resampled(SoundSamples.floats(b), from: outFormat.sampleRate), at: Double(frames) / outFormat.sampleRate, mine: mine)
    }

    func finish() {
        lock.lock(); defer { lock.unlock() }
        guard !finished else { return }
        finished = true
        continuation.finish()
    }
}

/// iOS 26 and later: Apple's SpeechAnalyzer, built for long meetings and distant voices. On the iPhone only.
///
/// Text arrives as volatile drafts that settle into final pieces. A lap asks the analyzer to finalize
/// everything up to the tap, so no words are lost or counted twice at a lap boundary.
@available(iOS 26.0, macOS 26.0, *)
@MainActor
final class ModernEngine {
    /// Said while it downloads; whoever stops listening first takes it down (0.27: it stayed on screen).
    static let preparing = "Getting Apple's speech model ready. This happens once."
    enum EngineError: LocalizedError {
        case unsupported
        var errorDescription: String? { "The new speech engine doesn't support English on this iPhone." }
    }

    private(set) var finals: [TimedText] = []
    private(set) var draft = ""
    var onUpdate: (() -> Void)?
    var onProblem: ((String?) -> Void)?

    /// The microphone even when the Mac is set to hear what it plays (0.9.7).
    var microphoneOnly = false
    /// Names and words from the user's own work, for talking to Jonas (0.41). Apple's meeting model takes none; its dictation model does.
    var terms: [String] = []
    private let engine = AVAudioEngine()
    private var analyzer: SpeechAnalyzer?
    private var feeder: AudioFeeder?
    private var resultsTask: Task<Void, Never>?
    private var observers: [NSObjectProtocol] = []
    private var running = false
    /// Follows who is talking, when asked to (0.14).
    var voices: VoiceFollower?
    #if os(macOS)
    private var microphone: MacMicrophone?
    #endif

    var fedSeconds: Double { feeder?.fedSeconds ?? 0 }
    var level: Float { feeder?.level ?? 0 }

    static func supportedLocale() async -> Locale? {
        await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: "en-US"))
    }

    func start() async throws {
        guard let locale = await Self.supportedLocale() else { throw EngineError.unsupported }
        let known = Self.vocabulary(terms)
        if !known.isEmpty, let words = await DictationTranscriber.supportedLocale(equivalentTo: Locale(identifier: "en-US")) {
            let dictation = DictationTranscriber(locale: words, contentHints: [], transcriptionOptions: [.punctuation], reportingOptions: [.volatileResults], attributeOptions: [])
            // Anything that goes wrong here falls back to the model meetings use.
            do {
                try await open(dictation, known: known) { [weak self] in
                    for try await r in dictation.results { self?.receive(text: String(r.text.characters), start: r.range.start.seconds, end: r.range.end.seconds, isFinal: r.isFinal) }
                }
                return
            } catch { await undo() }
        }
        let transcriber = SpeechTranscriber(locale: locale,
                                            transcriptionOptions: [],
                                            reportingOptions: [.volatileResults],
                                            attributeOptions: [])
        try await open(transcriber, known: []) { [weak self] in
            for try await r in transcriber.results { self?.receive(text: String(r.text.characters), start: r.range.start.seconds, end: r.range.end.seconds, isFinal: r.isFinal) }
        }
    }

    /// At most 100, Apple's limit, each once.
    nonisolated static func vocabulary(_ terms: [String]) -> [String] {
        var seen = Set<String>()
        return Array(terms.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { $0.count > 1 && $0.count < 60 && seen.insert($0.lowercased()).inserted }.prefix(100))
    }

    /// Takes down a start that failed part way.
    private func undo() async {
        resultsTask?.cancel()
        resultsTask = nil
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        feeder?.finish()
        await analyzer?.cancelAndFinishNow()
        analyzer = nil
        feeder = nil
        onProblem?(nil)
    }

    private func open(_ transcriber: any SpeechModule, known: [String], results: @escaping @MainActor () async throws -> Void) async throws {
        // First use downloads Apple's speech model; later meetings start straight away.
        if let request = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
            onProblem?(Self.preparing)
            try await request.downloadAndInstall()
            onProblem?(nil)
        }
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber]) else {
            throw EngineError.unsupported
        }
        let analyzer = SpeechAnalyzer(modules: [transcriber])
        if !known.isEmpty {
            let context = AnalysisContext()
            context.contextualStrings = [.general: known]
            try await analyzer.setContext(context)
        }
        let (stream, continuation) = AsyncStream.makeStream(of: AnalyzerInput.self)
        let feeder = AudioFeeder(outFormat: format, continuation: continuation)
        self.analyzer = analyzer
        self.feeder = feeder
        feeder.voices = voices
        #if os(macOS)
        if !microphoneOnly, MacListenSource.current == .both, let mic = MacMicrophone(rate: format.sampleRate) {
            // Without the microphone the call is still heard.
            do { try mic.start(); microphone = mic; feeder.microphone = mic }
            catch { onProblem?("Only the call is heard: the microphone didn't start.") }
        }
        #endif

        resultsTask = Task { [weak self] in
            do {
                try await results()
            } catch is CancellationError {
            } catch {
                self?.onProblem?("Speech recognition stopped. End the meeting and start again.")
            }
        }

        try await analyzer.start(inputSequence: stream)
        // A car or a headset takes a moment to hand over its microphone.
        for n in 1...4 {
            do { try startAudio(); break } catch {
                if n == 4 { throw error }
                try await Task.sleep(nanoseconds: 350_000_000)
            }
        }
        running = true
        observe()
    }

    /// Finalizes everything heard up to `seconds`, then waits briefly for those results to arrive.
    func finalize(through seconds: Double) async {
        guard let analyzer else { return }
        try? await analyzer.finalize(through: CMTime(seconds: seconds, preferredTimescale: 600))
        for _ in 0..<15 {
            let caughtUp = (finals.last?.end ?? 0) >= seconds - 0.25
            if caughtUp || draft.isEmpty { break }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
    }

    /// `throwAway`: the recording is being discarded, so nobody waits for its last words (0.72).
    func stop(throwAway: Bool = false) async {
        guard running else { return }
        running = false
        for o in observers { NotificationCenter.default.removeObserver(o) }
        observers = []
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        #if os(macOS)
        microphone?.stop()
        microphone = nil
        #endif
        feeder?.finish()
        if throwAway {
            onUpdate = nil
            if let a = analyzer { Task { await a.cancelAndFinishNow() } }
        } else {
            try? await analyzer?.finalizeAndFinishThroughEndOfInput()
            try? await Task.sleep(nanoseconds: 300_000_000)
        }
        resultsTask?.cancel()
        resultsTask = nil
        analyzer = nil
    }

    // MARK: Private

    private func receive(text: String, start from: Double, end to: Double, isFinal: Bool) {
        let start = from.isFinite ? from : 0, end = to.isFinite ? to : 0
        if isFinal {
            let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if !t.isEmpty { finals.append(TimedText(start: start, end: end, text: t)) }
            draft = ""
        } else {
            draft = text.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        onUpdate?()
    }

    private func startAudio() throws {
        guard let feeder else { return }
        #if os(macOS)
        if !microphoneOnly { try MacAudioSource.shared.attach(to: engine) }
        #endif
        try Microphone.open(engine, size: 4096, block: Self.makeTap(feeder))
    }

    nonisolated private static func makeTap(_ feeder: AudioFeeder) -> AVAudioNodeTapBlock {
        return { buffer, _ in feeder.feed(buffer) }
    }

    private func observe() {
        let center = NotificationCenter.default
        #if os(iOS)
        observers.append(center.addObserver(forName: AVAudioSession.interruptionNotification,
                                            object: AVAudioSession.sharedInstance(), queue: .main) { [weak self] note in
            let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            Task { @MainActor in self?.interrupted(ended: raw == AVAudioSession.InterruptionType.ended.rawValue) }
        })
        #endif
        observers.append(center.addObserver(forName: .AVAudioEngineConfigurationChange,
                                            object: engine, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.restartAudio() }
        })
    }

    private func interrupted(ended: Bool) {
        guard running else { return }
        if ended {
            #if os(iOS)
            try? AVAudioSession.sharedInstance().setActive(true)
            #endif
            restartAudio()
        } else {
            onProblem?("Listening paused by another app or a call.")
        }
    }

    private func restartAudio() {
        guard running else { return }
        engine.stop()
        do {
            try startAudio()
            onProblem?(nil)
        } catch {
            onProblem?("Couldn't restart the microphone. End the meeting and start again.")
        }
    }
}

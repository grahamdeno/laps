import AVFoundation
import Combine
import Foundation
import Speech

/// Live speech to text for a meeting. Uses Apple's SpeechAnalyzer on iOS 26 and later, and the older
/// recognizer before that. The session sees one interface: settled text and a draft since the last lap.
@MainActor
final class LiveTranscriber: ObservableObject {
    enum Permission { case granted, deniedMicrophone, deniedSpeech, unavailable }

    /// Finished text since the last lap.
    @Published private(set) var settled = ""

    /// Demo mode only: shows sample words as if heard, without the microphone.
    func showDemo(_ text: String) {
        settled = text
        isRunning = true
        lastHeardAt = Date()
    }
    /// The same text as the phrases it was heard in.
    @Published private(set) var settledPieces: [String] = []
    /// Words still being worked out; they may change.
    @Published private(set) var draft = ""
    @Published private(set) var isRunning = false
    /// Which engine is listening, for the live screen.
    @Published private(set) var engineLabel = ""
    @Published var problem: String?
    /// When words last arrived or changed.
    @Published private(set) var lastHeardAt = Date()
    /// Microphone loudness, 0 to 1 (new engine only; nil on the older engine).
    @Published private(set) var level: Float?
    private var levelTimer: Timer?

    /// The loudness right now, for the wave (0.9.7). `level` is read once a second. Nil on the older engine.
    var levelNow: Float? {
        if #available(iOS 26.0, macOS 26.0, *), let engine = modern as? ModernEngine { return engine.level }
        return nil
    }

    enum Hearing: Equatable { case clear, quiet, soundNoWords }

    /// Plain hearing state for the live screen: words in the last 15 seconds means all is well.
    func hearing(at now: Date = Date()) -> Hearing {
        Self.hearing(secondsSinceWords: now.timeIntervalSince(lastHeardAt), level: level)
    }

    nonisolated static func hearing(secondsSinceWords: TimeInterval, level: Float?) -> Hearing {
        guard secondsSinceWords > 15 else { return .clear }
        if let level, level >= 0.004 { return .soundNoWords }
        return .quiet
    }

    /// Team terms that help the older engine spell jargon. The new engine doesn't take hints.
    var contextualStrings: [String] = [] {
        didSet { legacy?.contextualStrings = contextualStrings }
    }

    /// Who has been heard so far (0.14). Nil when voices aren't followed.
    @Published private(set) var heard: VoiceFollower.Heard?
    private var follower: VoiceFollower?
    /// Where the phrases of the last closed lap, and of the one going on, sit on the audio clock. Empty on the older engine.
    private(set) var closedTimes: [TimedText] = []
    private(set) var settledTimes: [TimedText] = []

    private var modern: AnyObject?
    private var legacy: LegacyTranscriber?
    private var legacyWatch: AnyCancellable?
    private var lapMarkSeconds: Double = 0
    private var lapMarkSegment = 0

    static func requestMicrophone() async -> Bool {
        await AVAudioApplication.requestRecordPermission()
    }

    nonisolated static func requestSpeech() async -> Bool {
        let status: SFSpeechRecognizerAuthorizationStatus = await withCheckedContinuation { cont in
            SFSpeechRecognizer.requestAuthorization { cont.resume(returning: $0) }
        }
        return status == .authorized
    }

    /// `forVoice`: the user talking to Jonas (0.9.7), always through the microphone. A meeting stops that first.
    func start(forVoice: Bool = false) async throws {
        guard !isRunning else { return }
        self.forVoice = forVoice
        Self.micOpen = true
        guard !forVoice else {
            do { return try await open() } catch { Self.micOpen = Self.meetingOwnsAudio; throw error }
        }
        // From here the microphone is the meeting's: talking can't start, and a talk that ends late leaves it alone.
        Self.meetingOwnsAudio = true
        await VoiceTalk.stopAll()
        do {
            try await open()
        } catch {
            Self.meetingOwnsAudio = false
            Self.micOpen = false
            throw error
        }
    }

    /// True from the moment a meeting starts to open the microphone until it has let go of it (0.9.7).
    static var meetingOwnsAudio = false
    /// True while any microphone is open, a meeting's or a talk's: nothing makes a sound then (0.19).
    static var micOpen = false
    private var forVoice = false

    private func open() async throws {
        #if os(iOS)
        let session = AVAudioSession.sharedInstance()
        // Default mode keeps the iPhone's automatic gain, which helps with speakers across a desk.
        // Reading briefs aloud needs playback too; output goes only to headphones (see BriefSpeaker).
        if AppSettings.speakBriefs, !forVoice {
            try session.setCategory(.playAndRecord, mode: .default, options: [.allowBluetoothA2DP])
        } else {
            try session.setCategory(.record, mode: .default, options: [])
        }
        try session.setActive(true, options: .notifyOthersOnDeactivation)
        #endif

        if #available(iOS 26.0, macOS 26.0, *), await ModernEngine.supportedLocale() != nil {
            let engine = ModernEngine()
            engine.microphoneOnly = forVoice
            if forVoice { engine.terms = contextualStrings }
            heard = nil
            if !forVoice, AppSettings.tellVoices {
                let f = VoiceFollower()
                f.onChange = { [weak self] h in Task { @MainActor in self?.heard = h } }
                engine.voices = f
                follower = f
            }
            engine.onUpdate = { [weak self] in self?.refresh() }
            engine.onProblem = { [weak self] message in self?.problem = message }
            do {
                try await engine.start()
                modern = engine
                engineLabel = "New speech engine"
                isRunning = true
                lastHeardAt = Date()
                levelTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self, weak engine] _ in
                    Task { @MainActor in
                        guard let self, let engine else { return }
                        self.level = engine.level
                    }
                }
                refresh()
                return
            } catch {
                // Fall back to the older engine below.
            }
        }

        guard await Self.requestSpeech() else {
            throw NSError(domain: "RecapLaps", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "Jonas needs Speech Recognition on this iPhone. Turn it on in Settings, Privacy, Speech Recognition."])
        }
        let l = LegacyTranscriber()
        l.contextualStrings = contextualStrings
        l.microphoneOnly = forVoice
        try l.start()
        legacy = l
        legacyWatch = l.objectWillChange.sink { [weak self] _ in
            DispatchQueue.main.async { self?.refresh() }
        }
        engineLabel = l.onDevice ? "On iPhone" : "Apple speech"
        isRunning = true
        lastHeardAt = Date()
        refresh()
    }

    /// Ends the current lap and returns its phrases. Everything said before the tap belongs to this lap.
    func closeLap() async -> [String] {
        if #available(iOS 26.0, macOS 26.0, *), let engine = modern as? ModernEngine {
            let mark = engine.fedSeconds
            await engine.finalize(through: mark)
            let pieces = LapSlicer.pieces(engine.finals, from: lapMarkSeconds, to: mark)
            closedTimes = LapSlicer.timed(engine.finals, from: lapMarkSeconds, to: mark)
            lapMarkSeconds = mark
            refresh()
            return pieces
        }
        if let l = legacy {
            l.rotate()
            let pieces = Array(l.segments.dropFirst(min(lapMarkSegment, l.segments.count)))
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
            lapMarkSegment = l.segments.count
            refresh()
            return pieces
        }
        return []
    }

    /// Stops listening and returns the phrases heard since the last lap.
    @discardableResult func stop(throwAway: Bool = false) async -> [String] {
        guard isRunning else { return [] }
        var rest: [String] = []
        if #available(iOS 26.0, macOS 26.0, *), let engine = modern as? ModernEngine {
            await engine.stop(throwAway: throwAway)
            rest = LapSlicer.pieces(engine.finals, from: lapMarkSeconds, to: nil)
            closedTimes = LapSlicer.timed(engine.finals, from: lapMarkSeconds, to: nil)
            if let f = follower, !throwAway { heard = await f.finish() }
            follower = nil
        } else if let l = legacy {
            l.stop()
            rest = Array(l.segments.dropFirst(min(lapMarkSegment, l.segments.count)))
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
            lapMarkSegment = l.segments.count
            legacyWatch = nil
        }
        isRunning = false
        levelTimer?.invalidate()
        levelTimer = nil
        BriefSpeaker.shared.stop()
        draft = ""
        settled = ""
        settledPieces = []
        #if os(iOS)
        if !forVoice || (!Self.meetingOwnsAudio && !VoiceTalk.holdsSound) {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
        #else
        if !forVoice { MacAudioSource.shared.release() }
        #endif
        if !forVoice { Self.meetingOwnsAudio = false }
        // A talk that ends late doesn't say the meeting's microphone is closed.
        Self.micOpen = Self.meetingOwnsAudio
        return rest
    }

    private func refresh() {
        let before = settled + "|" + draft
        defer { if settled + "|" + draft != before { lastHeardAt = Date() } }
        if #available(iOS 26.0, macOS 26.0, *), let engine = modern as? ModernEngine {
            settledTimes = LapSlicer.timed(engine.finals, from: lapMarkSeconds, to: nil)
            settledPieces = LapSlicer.pieces(engine.finals, from: lapMarkSeconds, to: nil)
            settled = settledPieces.joined(separator: " ")
            draft = engine.draft
        } else if let l = legacy {
            settledPieces = Array(l.segments.dropFirst(min(lapMarkSegment, l.segments.count)))
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
            settled = settledPieces.joined(separator: " ")
            draft = l.partial
            if let p = l.problem { problem = p }
        }
    }
}

/// A microphone that isn't there, or isn't ready (a car or headphones connecting), has no format, and asking Apple's engine to listen to it then
/// quits the app. So it's checked first (0.29).
enum Microphone {
    static func format(_ input: AVAudioInputNode) throws -> AVAudioFormat {
        let f = input.outputFormat(forBus: 0)
        #if os(iOS)
        let there = AVAudioSession.sharedInstance().isInputAvailable && isUsable(input.inputFormat(forBus: 0))
        #else
        let there = true
        #endif
        guard there, isUsable(f) else {
            throw NSError(domain: "RecapLaps", code: 2, userInfo: [NSLocalizedDescriptionKey: "The microphone isn't ready. Try again in a moment."])
        }
        return tapFormat(offered: f, hardware: input.inputFormat(forBus: 0))
    }

    /// Joining a car or a headset changes how fast the microphone samples, and for a moment the engine still offers the old rate. A tap at any other rate
    /// than the microphone's own closes the app, so the microphone's wins (0.51).
    static func tapFormat(offered: AVAudioFormat, hardware: AVAudioFormat) -> AVAudioFormat {
        isUsable(hardware) && hardware.sampleRate != offered.sampleRate ? hardware : offered
    }

    /// Opens the microphone. What Apple's audio refuses comes back as an error, never as a closed app (0.51: the car's screen did nothing).
    static func open(_ engine: AVAudioEngine, size: AVAudioFrameCount, block: @escaping AVAudioNodeTapBlock) throws {
        let input = engine.inputNode
        input.removeTap(onBus: 0)
        let heard = try format(input)
        var failed: Error?
        let refused = refusal {
            input.installTap(onBus: 0, bufferSize: size, format: heard, block: block)
            engine.prepare()
            do { try engine.start() } catch { failed = error }
        }
        if refused == nil, failed == nil { return }
        _ = refusal { input.removeTap(onBus: 0); engine.stop(); engine.reset() }
        throw failed ?? NSError(domain: "RecapLaps", code: 3, userInfo: [NSLocalizedDescriptionKey: "The microphone changed while it was opening. Try again in a moment."])
    }

    /// Why Apple refused, or nil when it went well.
    static func refusal(_ work: () -> Void) -> String? { CarefulTry(work) }

    static func isUsable(_ f: AVAudioFormat) -> Bool { f.sampleRate > 0 && f.channelCount > 0 }
}

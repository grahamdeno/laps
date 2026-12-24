import AVFoundation
import Foundation
import Speech

/// Holds the current recognition request so the audio thread can feed it safely.
final class RequestBox: @unchecked Sendable {
    private let lock = NSLock()
    private var request: SFSpeechAudioBufferRecognitionRequest?

    func swap(_ new: SFSpeechAudioBufferRecognitionRequest?) -> SFSpeechAudioBufferRecognitionRequest? {
        lock.lock(); defer { lock.unlock() }
        let old = request
        request = new
        return old
    }

    func append(_ buffer: AVAudioPCMBuffer) {
        lock.lock(); defer { lock.unlock() }
        request?.append(buffer)
    }
}

/// Weak link back to the transcriber, for callbacks that arrive off the main thread.
final class WeakTranscriber: @unchecked Sendable {
    weak var value: LegacyTranscriber?
    init(_ value: LegacyTranscriber) { self.value = value }
}

/// Fallback for iOS 18 to 25: Apple's older speech recognizer (on the iPhone when it supports it).
/// `LiveTranscriber` sets up the audio session and decides which engine runs.
///
/// Text arrives in segments. A segment closes when the speaker pauses after about 20 seconds,
/// when Lap is tapped (`rotate()`), or when the recognizer finishes a request. Closed segments
/// never change, so a lap is simply the segments since the previous lap.
@MainActor
final class LegacyTranscriber: ObservableObject {

    enum TranscriberError: LocalizedError {
        case unavailable
        var errorDescription: String? {
            "Speech recognition isn't available right now. Check that Siri and Dictation languages include English, then try again."
        }
    }

    @Published private(set) var segments: [String] = []
    @Published private(set) var partial: String = ""
    @Published private(set) var isRunning = false
    @Published private(set) var onDevice = false
    @Published var problem: String?

    /// Team terms that help the recognizer spell jargon.
    var contextualStrings: [String] = []

    /// The microphone even when the Mac is set to hear what it plays (0.9.7).
    var microphoneOnly = false
    private let engine = AVAudioEngine()
    private let box = RequestBox()
    private var recognizer: SFSpeechRecognizer?
    private var task: SFSpeechRecognitionTask?
    private var generation = 0
    private var segmentStartedAt = Date()
    private var lastChangeAt = Date()
    private var tick: Timer?
    private var quickFailures = 0
    private var observers: [NSObjectProtocol] = []

    func start() throws {
        guard !isRunning else { return }
        let rec = SFSpeechRecognizer(locale: Locale(identifier: "en-US")) ?? SFSpeechRecognizer()
        guard let rec, rec.isAvailable else { throw TranscriberError.unavailable }
        recognizer = rec
        onDevice = rec.supportsOnDeviceRecognition

        try startEngine()
        isRunning = true
        problem = nil
        startTask()
        tick = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.checkRotation() }
        }
        observeSession()
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false
        tick?.invalidate()
        tick = nil
        commitPartial()
        generation += 1
        _ = box.swap(nil)?.endAudio()
        task?.cancel()
        task = nil
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        for o in observers { NotificationCenter.default.removeObserver(o) }
        observers = []
    }

    /// Closes the current segment now and starts a new one. Called on Lap.
    func rotate() {
        commitPartial()
        if isRunning { startTask() }
    }

    // MARK: Private

    private func startEngine() throws {
        #if os(macOS)
        if !microphoneOnly { try MacAudioSource.shared.attach(to: engine) }
        #endif
        let input = engine.inputNode
        input.removeTap(onBus: 0)
        let format = input.outputFormat(forBus: 0)
        input.installTap(onBus: 0, bufferSize: 1024, format: format, block: Self.makeTap(box))
        engine.prepare()
        try engine.start()
    }

    nonisolated private static func makeTap(_ box: RequestBox) -> AVAudioNodeTapBlock {
        return { buffer, _ in box.append(buffer) }
    }

    nonisolated private static func makeHandler(generation: Int, owner: WeakTranscriber)
        -> @Sendable (SFSpeechRecognitionResult?, Error?) -> Void {
        return { result, error in
            let text = result?.bestTranscription.formattedString
            let isFinal = result?.isFinal ?? false
            let failed = error != nil
            Task { @MainActor in
                owner.value?.handle(generation: generation, text: text, isFinal: isFinal, failed: failed)
            }
        }
    }

    private func startTask() {
        guard let recognizer else { return }
        generation += 1
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.addsPunctuation = true
        if recognizer.supportsOnDeviceRecognition { request.requiresOnDeviceRecognition = true }
        request.contextualStrings = Array(contextualStrings.prefix(100))
        _ = box.swap(request)?.endAudio()
        task?.cancel()
        segmentStartedAt = Date()
        lastChangeAt = Date()
        task = recognizer.recognitionTask(with: request,
                                          resultHandler: Self.makeHandler(generation: generation, owner: WeakTranscriber(self)))
    }

    private func handle(generation gen: Int, text: String?, isFinal: Bool, failed: Bool) {
        guard gen == generation, isRunning else { return }
        if let text, text != partial {
            partial = text
            lastChangeAt = Date()
            quickFailures = 0
        }
        guard isFinal || failed else { return }
        let hadText = !partial.trimmingCharacters(in: .whitespaces).isEmpty
        commitPartial()
        if failed && !hadText && Date().timeIntervalSince(segmentStartedAt) < 2 {
            quickFailures += 1
        }
        if quickFailures >= 5 {
            problem = "Speech recognition keeps stopping. Lap still works for what was heard. Try ending and starting again."
            quickFailures = 0
        }
        // Start fresh after a short pause so a failing recognizer can't spin.
        let delay: Double = failed ? 0.4 : 0.05
        let current = generation
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, self.isRunning, self.generation == current else { return }
            self.startTask()
        }
    }

    private func checkRotation() {
        guard isRunning else { return }
        let age = Date().timeIntervalSince(segmentStartedAt)
        let quiet = Date().timeIntervalSince(lastChangeAt)
        // Close long segments at a pause; Apple's server recognizer also stops near one minute.
        if (age >= 20 && quiet >= 1.2 && !partial.isEmpty) || (!onDevice && age >= 55) {
            rotate()
        }
    }

    private func commitPartial() {
        let t = partial.trimmingCharacters(in: .whitespacesAndNewlines)
        if !t.isEmpty { segments.append(t) }
        partial = ""
    }

    private func observeSession() {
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
            Task { @MainActor in self?.restartEngine() }
        })
    }

    private func interrupted(ended: Bool) {
        guard isRunning else { return }
        if ended {
            #if os(iOS)
            try? AVAudioSession.sharedInstance().setActive(true)
            #endif
            restartEngine()
        } else {
            commitPartial()
            problem = "Listening paused by another app or a call."
        }
    }

    private func restartEngine() {
        guard isRunning else { return }
        engine.stop()
        do {
            try startEngine()
            problem = nil
            rotate()
        } catch {
            problem = "Couldn't restart the microphone. End the meeting and start again."
        }
    }
}

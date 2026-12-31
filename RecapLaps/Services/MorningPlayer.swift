import AVFoundation
import Combine
import Foundation
#if os(iOS)
import MediaPlayer
#endif

/// Says the morning in one voice (0.24; two until 0.71), Jonas's own or Apple's, a line at a time, also with the phone locked. Never while a microphone is open: a meeting,
/// or talking to Jonas, pauses it first (`VoiceTalk.stopAll`, `begin`).
@MainActor
final class MorningPlayer: NSObject, ObservableObject {
    static let shared = MorningPlayer()

    @Published private(set) var show: MorningShow?
    @Published private(set) var cues: [MorningShow.Cue] = []
    @Published private(set) var index = 0
    @Published private(set) var playing = false
    @Published private(set) var finished = false
    @Published var problem: String?
    /// The next line is still being made in Jonas's own voice (0.71).
    @Published private(set) var gettingReady = false

    private let synth = AVSpeechSynthesizer()
    private var saying: ObjectIdentifier?
    private var kept: AVSpeechUtterance?
    private var turn = 0
    private var lastBeat = Date.distantPast
    /// The lines in Jonas's own voice: made ahead while the one before is said. Nil where it couldn't be made, so Apple's voice says that one.
    private var made: [Int: Data?] = [:]
    private var making: Task<Void, Never>?
    private var own: AVAudioPlayer?
    private static let ahead = 4
    #if os(iOS)
    private var buttonsReady = false
    #endif

    override init() {
        super.init()
        synth.delegate = self
        #if os(iOS)
        let n = NotificationCenter.default
        n.addObserver(self, selector: #selector(interrupted), name: AVAudioSession.interruptionNotification, object: nil)
        n.addObserver(self, selector: #selector(routeChanged), name: AVAudioSession.routeChangeNotification, object: nil)
        #endif
    }

    var now: MorningShow.Cue? { cues.indices.contains(index) ? cues[index] : nil }
    var loudness: Double {
        if let own, own.isPlaying { own.updateMeters(); return min(1, 0.2 + pow(10, Double(own.averagePower(forChannel: 0)) / 20) * 3) }
        return gettingReady ? 0.1 : playing ? 0.25 + 0.65 * exp(-4 * max(0, Date().timeIntervalSince(lastBeat))) : 0
    }

    func load(_ s: MorningShow) {
        guard s != show else { return }
        pause()
        making?.cancel()
        making = nil
        made = [:]
        show = s
        cues = s.cues(pace: Double(AppSettings.voiceRate) / 0.5)
        index = 0
        finished = false
    }

    func toggle() { playing ? pause() : play() }

    func play(at i: Int? = nil) {
        guard !cues.isEmpty else { return }
        guard !VoiceTalk.meetingIsRecording else {
            problem = "Not while a meeting is recording."
            Platform.announce("Not while a meeting is recording.")
            return
        }
        problem = nil
        if let i { index = min(max(i, 0), cues.count - 1) } else if finished { index = 0 }
        finished = false
        turn += 1
        let mine = turn
        halt()
        playing = true
        Task { [weak self] in
            // Whoever is talking or listening lets go of the sound first.
            await VoiceTalk.stopTalking()
            guard let self, self.turn == mine else { return }
            guard !VoiceTalk.meetingIsRecording, !LiveTranscriber.micOpen else { self.pause(); return }
            #if os(iOS)
            let session = AVAudioSession.sharedInstance()
            try? session.setCategory(.playback, mode: .spokenAudio, options: [])
            try? session.setActive(true)
            self.readyButtons()
            #endif
            self.say()
        }
    }

    func pause() {
        turn += 1
        guard playing else { return }
        playing = false
        halt()
        letGo()
        tellLockScreen()
    }

    func back() { move(MorningShow.back(index, in: cues)) }
    func skip() { if let n = MorningShow.skip(index, in: cues) { move(n) } else { end() } }
    func chapter(_ c: Int) { if let n = cues.firstIndex(where: { $0.chapter == c }) { play(at: n) } }

    private func move(_ i: Int) {
        if playing { play(at: i) } else { index = i; finished = false; tellLockScreen() }
    }

    private func halt() {
        saying = nil
        kept = nil
        own?.stop()
        own = nil
        gettingReady = false
        if synth.isSpeaking { synth.stopSpeaking(at: .immediate) }
    }

    private func say() {
        guard playing, let cue = now else { return }
        guard !VoiceTalk.meetingIsRecording, !LiveTranscriber.micOpen else { pause(); return }
        if OwnVoiceMaker.isWanted {
            makeAhead()
            guard let ready = made[index] else { wait(for: index); return }
            if let ready, let p = try? AVAudioPlayer(data: ready) { sayOwn(p, cue); return }
        }
        apple(cue)
    }

    // MARK: Jonas's own voice (0.71)

    /// Opening the page starts on the first lines, so they're ready when Play is pressed.
    func getReady() { if OwnVoiceMaker.isWanted, !cues.isEmpty { makeAhead() } }

    /// Another voice was picked: what was made is only for Jonas's own.
    func voiceChanged() {
        if !OwnVoiceMaker.isWanted { making?.cancel(); making = nil; made = [:] }
        if playing { play(at: index) } else { getReady() }
    }

    private func makeAhead() {
        guard making == nil else { return }
        making = Task { [weak self] in
            while let self, !Task.isCancelled, OwnVoiceMaker.isWanted, let n = self.nextToMake {
                let words = self.cues[n].line.text
                let m = try? await OwnVoiceMaker.shared.make(words)
                guard !Task.isCancelled, self.cues.indices.contains(n), self.cues[n].line.text == words else { return }
                self.made[n] = .some(m?.sound)
                if self.gettingReady, self.playing, self.index == n { self.gettingReady = false; self.say() }
            }
            if !Task.isCancelled { self?.making = nil }
        }
    }
    private var nextToMake: Int? { cues.indices.filter { $0 >= index }.prefix(Self.ahead).first { made[$0] == nil } }

    /// Not ready yet: it says so, and after a while Apple's voice says this line rather than leaving silence.
    private func wait(for n: Int) {
        gettingReady = true
        let mine = turn
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 25_000_000_000)
            guard let self, self.turn == mine, self.gettingReady, self.playing, self.index == n, let cue = self.now else { return }
            self.gettingReady = false
            self.apple(cue)
        }
    }

    private func sayOwn(_ p: AVAudioPlayer, _ cue: MorningShow.Cue) {
        p.delegate = self
        p.isMeteringEnabled = true
        own = p
        let gap = index > 0 && cues[index - 1].chapter != cue.chapter ? 0.6 : 0.0
        guard gap > 0 ? p.play(atTime: p.deviceCurrentTime + gap) : p.play() else { own = nil; apple(cue); return }
        tellLockScreen()
    }

    private func apple(_ cue: MorningShow.Cue) {
        let u = AVSpeechUtterance(string: cue.line.text)
        u.voice = VoiceList.chosen()
        u.rate = AppSettings.voiceRate
        if index > 0, cues[index - 1].chapter != cue.chapter { u.preUtteranceDelay = 0.6 }
        saying = ObjectIdentifier(u)
        kept = u
        synth.speak(u)
        tellLockScreen()
    }

    private func said(_ id: ObjectIdentifier) {
        guard playing, id == saying else { return }
        if index + 1 < cues.count { index += 1; say() } else { end() }
    }

    private func end() {
        pause()
        index = 0
        finished = true
        Platform.announce("That's your morning")
    }

    private func letGo() {
        #if os(iOS)
        if !VoiceTalk.meetingIsRecording, !LiveTranscriber.micOpen { try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation) }
        #endif
    }

    private func beat() { lastBeat = Date() }

    // MARK: The lock screen, headphones and the car's buttons

    #if os(iOS)
    @objc nonisolated private func interrupted(_ n: Notification) {
        let began = (n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt) == AVAudioSession.InterruptionType.began.rawValue
        if began { Task { @MainActor [weak self] in self?.pause() } }
    }

    /// Headphones pulled out: it doesn't carry on through the speaker.
    @objc nonisolated private func routeChanged(_ n: Notification) {
        let gone = (n.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt) == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue
        if gone { Task { @MainActor [weak self] in self?.pause() } }
    }

    private func readyButtons() {
        guard !buttonsReady else { return }
        buttonsReady = true
        let c = MPRemoteCommandCenter.shared()
        func on(_ command: MPRemoteCommand, _ run: @escaping @MainActor (MorningPlayer) -> Void) {
            command.addTarget { _ in
                Task { @MainActor in run(MorningPlayer.shared) }
                return .success
            }
        }
        on(c.playCommand) { $0.play() }
        on(c.pauseCommand) { $0.pause() }
        on(c.togglePlayPauseCommand) { $0.toggle() }
        on(c.nextTrackCommand) { $0.skip() }
        on(c.previousTrackCommand) { $0.back() }
    }
    #endif

    private func tellLockScreen() {
        #if os(iOS)
        let center = MPNowPlayingInfoCenter.default()
        guard let show, let cue = now, playing || index > 0 else { center.nowPlayingInfo = nil; return }
        // The lock screen names the morning, never a project: anyone can see it.
        center.nowPlayingInfo = [MPMediaItemPropertyTitle: "Your morning", MPMediaItemPropertyArtist: "Part \(cue.chapter + 1) of \(show.chapters.count)",
                                 MPNowPlayingInfoPropertyElapsedPlaybackTime: cue.start, MPNowPlayingInfoPropertyPlaybackRate: playing ? 1.0 : 0.0,
                                 MPMediaItemPropertyPlaybackDuration: (cues.last?.start ?? 0) + MorningShow.seconds(cues.last?.line.text ?? "")]
        #endif
    }
}

extension MorningPlayer: AVAudioPlayerDelegate {
    nonisolated func audioPlayerDidFinishPlaying(_ p: AVAudioPlayer, successfully ok: Bool) {
        Task { @MainActor [weak self] in
            guard let self, self.playing, p === self.own else { return }
            self.own = nil
            if self.index + 1 < self.cues.count { self.index += 1; self.say() } else { self.end() }
        }
    }
}

extension MorningPlayer: AVSpeechSynthesizerDelegate {
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, willSpeakRangeOfSpeechString characterRange: NSRange, utterance: AVSpeechUtterance) {
        Task { @MainActor [weak self] in self?.beat() }
    }
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor [weak self] in self?.said(id) }
    }
}

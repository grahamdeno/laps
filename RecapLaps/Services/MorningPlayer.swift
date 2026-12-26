import AVFoundation
import Combine
import Foundation
#if os(iOS)
import MediaPlayer
#endif

/// Says the morning in two of Apple's voices (0.24), a line at a time, also with the phone locked. Never while a microphone is open: a meeting,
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

    private let synth = AVSpeechSynthesizer()
    private var saying: ObjectIdentifier?
    private var kept: AVSpeechUtterance?
    private var turn = 0
    private var lastBeat = Date.distantPast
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
    var loudness: Double { playing ? 0.25 + 0.65 * exp(-4 * max(0, Date().timeIntervalSince(lastBeat))) : 0 }

    func load(_ s: MorningShow) {
        guard s != show else { return }
        pause()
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
        if synth.isSpeaking { synth.stopSpeaking(at: .immediate) }
    }

    private func say() {
        guard playing, let cue = now else { return }
        guard !VoiceTalk.meetingIsRecording, !LiveTranscriber.micOpen else { pause(); return }
        let u = AVSpeechUtterance(string: cue.line.text)
        let pair = VoiceList.pair()
        u.voice = cue.line.second ? pair.second : pair.first
        u.rate = AppSettings.voiceRate
        // One voice on the device: the second is the same one, a little lower, so the turns can still be heard.
        if cue.line.second, pair.first?.identifier == pair.second?.identifier { u.pitchMultiplier = 0.85 }
        if index > 0, cues[index - 1].chapter != cue.chapter { u.preUtteranceDelay = 0.6 }
        else if index > 0, cues[index - 1].line.second != cue.line.second { u.preUtteranceDelay = 0.15 }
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

extension MorningPlayer: AVSpeechSynthesizerDelegate {
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, willSpeakRangeOfSpeechString characterRange: NSRange, utterance: AVSpeechUtterance) {
        Task { @MainActor [weak self] in self?.beat() }
    }
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor [weak self] in self?.said(id) }
    }
}

extension VoiceList {
    /// Two voices to talk to each other: the user's own choices, else the best one and the best that sounds different from it.
    @MainActor static func pair() -> (first: AVSpeechSynthesisVoice?, second: AVSpeechSynthesisVoice?) {
        let first = chosen()
        if let id = AppSettings.secondVoiceID, let v = AVSpeechSynthesisVoice(identifier: id) { return (first, v) }
        if let p = other, p.first == first?.identifier { return (first, AVSpeechSynthesisVoice(identifier: p.second) ?? first) }
        let rest = available().filter { $0.name != first?.name }
        let second = rest.first { $0.gender != first?.gender && $0.gender != .unspecified } ?? rest.first ?? first
        if let first, let second { other = (first.identifier, second.identifier) }
        return (first, second)
    }
    /// Looking through every voice is slow, so the pair is kept.
    @MainActor private static var other: (first: String, second: String)?
}

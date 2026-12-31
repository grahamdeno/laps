import AVFoundation
import Foundation

/// Where read-aloud plays, said in the three places it matters (0.9.5).
enum ReadAloudNote {
    static let settings = "On the device that's recording, through headphones only, so the microphone never hears them. Takes effect at the next meeting."
    static let companion = "Read aloud plays on the recording device."
    static let headphones = "Connect headphones to hear briefs."

    /// On the recording device: read-aloud is on, no headphones, and it hasn't been said in this meeting.
    static func needsHeadphones(on: Bool, headphones: Bool, alreadySaid: Bool) -> Bool { on && !headphones && !alreadySaid }
}

/// Reads briefs aloud, only into headphones, so the iPhone's microphone never hears them.
@MainActor
final class BriefSpeaker: NSObject, AVAudioPlayerDelegate {
    static let shared = BriefSpeaker()
    private let synth = AVSpeechSynthesizer()
    /// Jonas's own voice (0.69): one brief being made, one playing, and at most one waiting its turn.
    private var making: Task<Void, Never>?
    private var player: AVAudioPlayer?
    private var next: AVAudioPlayer?

    override init() {
        super.init()
        #if os(iOS)
        NotificationCenter.default.addObserver(self, selector: #selector(routeChanged), name: AVAudioSession.routeChangeNotification, object: nil)
        #endif
    }

    #if os(iOS)
    /// Headphones pulled out: it doesn't carry on through the speaker, where the microphone would hear it.
    @objc nonisolated private func routeChanged(_ n: Notification) {
        let gone = (n.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt) == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue
        if gone { Task { @MainActor in if !Self.headphonesConnected { BriefSpeaker.shared.stop() } } }
    }
    #endif

    /// True when sound goes to headphones or earbuds, not the iPhone's speaker.
    static var headphonesConnected: Bool {
        #if os(macOS)
        // On Mac the app may be hearing everything the Mac plays, so it never speaks there.
        return false
        #else
        let ports: Set<AVAudioSession.Port> = [.headphones, .bluetoothA2DP, .bluetoothLE, .bluetoothHFP, .usbAudio]
        return AVAudioSession.sharedInstance().currentRoute.outputs.contains { ports.contains($0.portType) }
        #endif
    }

    func speakIfWanted(_ brief: String) {
        guard AppSettings.speakBriefs, Self.headphonesConnected else { return }
        guard OwnVoiceMaker.isWanted else { apple(brief); return }
        // A newer brief takes the place of one that's still being made.
        making?.cancel()
        making = Task { [weak self] in
            let made = try? await OwnVoiceMaker.shared.make(brief)
            guard let self, !Task.isCancelled, Self.headphonesConnected else { return }
            // Anything that goes wrong, and Apple's voice reads it instead.
            guard let made, let p = try? AVAudioPlayer(data: made.sound) else { self.apple(brief); return }
            p.delegate = self
            if self.player?.isPlaying == true { self.next = p } else { self.start(p, brief) }
        }
    }

    private func start(_ p: AVAudioPlayer, _ brief: String? = nil) {
        player = p
        if !p.play() { player = nil; if let brief { apple(brief) } }
    }

    nonisolated func audioPlayerDidFinishPlaying(_ p: AVAudioPlayer, successfully ok: Bool) {
        Task { @MainActor in
            guard p === self.player else { return }
            self.player = nil
            if let n = self.next { self.next = nil; if Self.headphonesConnected { self.start(n) } }
        }
    }

    private func apple(_ brief: String) {
        let utterance = AVSpeechUtterance(string: Self.spoken(brief))
        utterance.voice = VoiceList.chosen()
        utterance.rate = AppSettings.voiceRate
        synth.speak(utterance)
    }

    func stop() {
        making?.cancel()
        making = nil
        next = nil
        player?.stop()
        player = nil
        synth.stopSpeaking(at: .immediate)
    }

    /// Plain words for speech: no Markdown marks, no glossary section.
    static func spoken(_ brief: String) -> String {
        brief
            .replacingOccurrences(of: "**", with: "")
            .replacingOccurrences(of: "*", with: "")
            .replacingOccurrences(of: "#", with: "")
    }
}

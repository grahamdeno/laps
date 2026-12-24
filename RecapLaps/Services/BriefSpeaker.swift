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
final class BriefSpeaker {
    static let shared = BriefSpeaker()
    private let synth = AVSpeechSynthesizer()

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
        let utterance = AVSpeechUtterance(string: Self.spoken(brief))
        utterance.voice = VoiceList.chosen()
        utterance.rate = AppSettings.voiceRate
        synth.speak(utterance)
    }

    func stop() {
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

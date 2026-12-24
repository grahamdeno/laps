import AVFoundation
import Foundation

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
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate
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

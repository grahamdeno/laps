import AudioToolbox
import AVFoundation
import Foundation
#if os(iOS)
import CoreHaptics
#endif

/// Tube drums (0.19): short original sounds, like a plastic tube struck on its end, with a thump on every hit. They mark what the user did.
/// The sounds are made by code, not sampled from anyone. Never a sound while the microphone is open: it would end up in the transcript.
enum Drum: String, CaseIterable, Identifiable {
    case done, right, undo, merge, empty, start, end, name
    var id: String { rawValue }

    struct Hit: Equatable { var at: Double; var strength: Float; var pitch: Float }

    var title: String {
        switch self {
        case .done: return "Done"
        case .right: return "Looks right"
        case .undo: return "Undo"
        case .merge: return "Merge"
        case .empty: return "Inbox empty"
        case .start: return "Start recording"
        case .end: return "End meeting"
        case .name: return "Your name was said"
        }
    }

    /// The hits of each sound: when, how hard, and how high (0 is the longest tube).
    var hits: [Hit] {
        func h(_ l: [(Double, Float, Float)]) -> [Hit] { l.map { Hit(at: $0.0, strength: $0.1, pitch: $0.2) } }
        switch self {
        case .done: return h([(0, 0.8, 0.3), (0.09, 1, 0.45)])
        case .right: return h([(0, 0.7, 0.5)])
        case .undo: return h([(0, 0.8, 0.45), (0.1, 0.8, 0.3)])
        case .merge: return h([(0, 0.7, 0.3), (0.07, 0.7, 0.35), (0.2, 1, 0.1)])
        case .empty: return h([(0, 0.9, 0), (0.11, 0.7, 0.3), (0.22, 0.8, 0.45), (0.33, 0.7, 0.5), (0.44, 0.9, 0), (0.55, 0.8, 0.6), (0.66, 0.9, 0.7), (0.8, 1, 0)])
        case .start: return h([(0, 0.8, 0), (0.11, 0.85, 0.3), (0.22, 1, 0.45)])
        case .end: return h([(0, 0.85, 0.45), (0.12, 0.85, 0.3), (0.24, 1, 0)])
        case .name: return h([(0, 0.9, 0.9), (0.14, 1, 0.9)])
        }
    }

    /// Your name is said only while a meeting records, so it's felt and never heard.
    var file: String? { self == .name ? nil : "drum-" + rawValue }

    /// When one tap does several things, the drum that says the most wins.
    var weight: Int {
        switch self {
        case .right: return 0
        case .done: return 1
        case .merge: return 2
        case .undo: return 3
        case .empty: return 4
        case .start, .end, .name: return 5
        }
    }
}

@MainActor
enum TubeDrums {
    static var soundOn: Bool {
        get { UserDefaults.standard.object(forKey: "drumSound") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "drumSound") }
    }
    static var feelOn: Bool {
        get { UserDefaults.standard.object(forKey: "drumFeel") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "drumFeel") }
    }
    /// Only an iPhone can be felt.
    static var canFeel: Bool {
        #if os(iOS)
        return CHHapticEngine.capabilitiesForHardware().supportsHaptics
        #else
        return false
        #endif
    }

    private static var waiting: Drum?
    /// The last thing the user did, so an Inbox that empties by itself (another device, a sync) stays quiet.
    private static var last: (drum: Drum, at: Date)?

    /// Plays a moment later than asked, so one tap that does several things is one drum.
    static func play(_ d: Drum) {
        guard !Demo.isOn else { return }
        if let w = waiting {
            if d.weight > w.weight { waiting = d }
            return
        }
        waiting = d
        Task {
            try? await Task.sleep(nanoseconds: 30_000_000)
            guard let now = waiting else { return }
            waiting = nil
            last = (now, Date())
            strike(now)
        }
    }

    /// The Inbox just went to nothing waiting. A riff, when the user did it.
    static func inboxEmptied() {
        let mine: [Drum] = [.done, .right]
        guard waiting.map(mine.contains) == true || last.map({ mine.contains($0.drum) && Date().timeIntervalSince($0.at) < 5 }) == true else { return }
        play(.empty)
    }

    /// Before the microphone opens: long enough for the drums to finish, so they aren't in the recording. No wait with the sound off.
    static func beforeRecording() async {
        guard !Demo.isOn else { return }
        waiting = nil
        strike(.start)
        guard soundOn else { return }
        try? await Task.sleep(nanoseconds: 700_000_000)
    }

    /// At once, for Settings.
    static func strike(_ d: Drum) {
        if feelOn { feel(d) }
        if soundOn, !LiveTranscriber.micOpen { sound(d) }
    }

    // MARK: Sound

    private static var loaded: [Drum: SystemSoundID] = [:]

    /// As a system sound: silent mode mutes it, and music or a call playing carries on.
    private static func sound(_ d: Drum) {
        guard let f = d.file, let url = Bundle.main.url(forResource: f, withExtension: "wav") else { return }
        if loaded[d] == nil {
            var id: SystemSoundID = 0
            guard AudioServicesCreateSystemSoundID(url as CFURL, &id) == kAudioServicesNoError else { return }
            loaded[d] = id
        }
        if let id = loaded[d] { AudioServicesPlaySystemSound(id) }
    }

    // MARK: Feel

    #if os(iOS)
    private static var engine: CHHapticEngine?

    private static func feel(_ d: Drum) {
        guard canFeel else { return }
        do {
            if engine == nil {
                let e = try CHHapticEngine()
                e.playsHapticsOnly = true
                e.isAutoShutdownEnabled = true
                engine = e
            }
            guard let engine else { return }
            // iOS holds haptics back while a microphone is open. Let these through, then close it again so no other sound gets in.
            if LiveTranscriber.micOpen {
                try? AVAudioSession.sharedInstance().setAllowHapticsAndSystemSoundsDuringRecording(true)
                Task {
                    try? await Task.sleep(nanoseconds: 700_000_000)
                    try? AVAudioSession.sharedInstance().setAllowHapticsAndSystemSoundsDuringRecording(false)
                }
            }
            try engine.start()
            let player = try engine.makePlayer(with: CHHapticPattern(events: d.hits.flatMap(events), parameters: []))
            try player.start(atTime: CHHapticTimeImmediate)
        } catch {
            engine = nil   // made again next time
        }
    }

    /// The slap, then the air in the tube: a longer tube rumbles longer and duller.
    private static func events(_ h: Drum.Hit) -> [CHHapticEvent] {
        let slap = CHHapticEvent(eventType: .hapticTransient, parameters: [
            .init(parameterID: .hapticIntensity, value: h.strength), .init(parameterID: .hapticSharpness, value: 0.15 + 0.4 * h.pitch)], relativeTime: h.at)
        let air = CHHapticEvent(eventType: .hapticContinuous, parameters: [
            .init(parameterID: .hapticIntensity, value: h.strength * 0.55), .init(parameterID: .hapticSharpness, value: 0.05 + 0.2 * h.pitch),
            .init(parameterID: .attackTime, value: 0), .init(parameterID: .decayTime, value: 0.1), .init(parameterID: .sustained, value: 0)],
            relativeTime: h.at, duration: 0.07 + 0.06 * Double(1 - h.pitch))
        return [slap, air]
    }
    #else
    private static func feel(_ d: Drum) {}
    #endif
}

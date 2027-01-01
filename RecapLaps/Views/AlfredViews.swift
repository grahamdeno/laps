import AVFoundation
import SwiftUI

/// The test spot for Alfred, in Settings, Voice (0.54.1): the user's latest brief (0.69), or the sample beside the approved recording it should match.
@MainActor
final class AlfredTester: NSObject, ObservableObject, AVAudioPlayerDelegate {
    enum Playing { case made, recording }
    @Published private(set) var working = false
    @Published private(set) var playing: Playing?
    @Published private(set) var made: AlfredVoice.Made?
    @Published private(set) var problem: String?
    private var player: AVAudioPlayer?

    /// The words of approved.mp3, the recording the voice was approved on (2027-01-01).
    static let sample = "Good morning, Graham. It's a quiet day. You have one meeting, and it starts at two o'clock. Nothing is late. Nobody is waiting on you. The Jira board is up to date, so leave it alone. This afternoon is clear. Use it to finish the training plan you started last week."

    func make(_ brief: String) {
        guard !working else { return }
        stop()
        working = true
        problem = nil
        Task {
            let r: Result<AlfredVoice.Made, Error> = await Task.detached(priority: .userInitiated) {
                do { return .success(try await AlfredMaker.shared.make(brief)) } catch { return .failure(error) }
            }.value
            working = false
            switch r {
            case .success(let m): made = m; play(.made)
            case .failure(let e): problem = "It didn\u{2019}t work: \(e.localizedDescription)"
            }
        }
    }

    func play(_ what: Playing) {
        stop()
        guard ActiveMeeting.shared.session == nil, !LiveTranscriber.meetingOwnsAudio else { problem = "Not while a meeting is recording."; return }
        do {
            #if os(iOS)
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio, options: [])
            try AVAudioSession.sharedInstance().setActive(true)
            #endif
            let p: AVAudioPlayer
            switch what {
            case .made: guard let m = made else { return }; p = try AVAudioPlayer(data: m.sound)
            case .recording: guard let f = AlfredVoice.file("approved.mp3") else { return }; p = try AVAudioPlayer(contentsOf: f)
            }
            p.delegate = self
            player = p
            p.play()
            playing = what
        } catch { problem = "It couldn\u{2019}t play: \(error.localizedDescription)" }
    }

    func stop() { player?.stop(); player = nil; playing = nil }
    nonisolated func audioPlayerDidFinishPlaying(_ p: AVAudioPlayer, successfully ok: Bool) { Task { @MainActor in self.playing = nil } }
}

/// Who speaks (0.71): Alfred, with Oliver as the only other choice for now. And how fast.
struct WhoSpeaks: View {
    @State private var oliver = AppSettings.oliver
    @State private var pace = AppSettings.voicePace
    @State private var hasOliver = false
    @StateObject private var voice = VoiceTalk()

    var body: some View {
        let own = AlfredVoice.isHere || Demo.isOn
        Section {
            if own { row("Alfred", "Made on this \(Platform.deviceWord). Nothing is sent.", picked: !oliver) { pick(false) } }
            row("Oliver", hasOliver ? "From Apple" : "From Apple. Download it first", picked: !own || oliver) { pick(true) }.disabled(!hasOliver)
        } header: { Text("WHO SPEAKS").sectionLabel() } footer: {
            VStack(alignment: .leading, spacing: 8) {
                if own { Text("For everything said out loud. Now and then Alfred can\u{2019}t speak, like when memory is short. Then Apple\u{2019}s voice says it.") }
                else { Text("Alfred isn\u{2019}t in this build. This \(Platform.deviceWord) uses Oliver, or Apple\u{2019}s best voice until Oliver is here.") }
                if !hasOliver { Text("To get Oliver: in the \(Platform.deviceWord)\u{2019}s Settings, open Accessibility, then Read & Speak, then Voices, then English, and download Oliver.") }
                if let p = voice.problem { Text(p).foregroundStyle(Theme.warning) }
            }
        }
        .onAppear { VoiceList.refresh(); hasOliver = VoiceList.oliver() != nil || Demo.isOn }
        .onDisappear { voice.cancel() }
        Section {
            Picker("Pace", selection: $pace) { ForEach(AppSettings.VoicePace.allCases) { Text($0.label).tag($0) } }
                .onChange(of: pace) { _, v in AppSettings.voicePace = v; voice.stopSpeaking(); voice.say("This is how I'll sound.") }
        } footer: {
            Text("Hold the microphone in Ask, or in a chat about an action, to talk. Questions you speak are answered out loud. Your words are turned into text the way a meeting\u{2019}s are; the sound isn\u{2019}t kept. Talking is off while a meeting is recording.")
        }
    }

    private func pick(_ v: Bool) {
        oliver = v
        AppSettings.oliver = v
        voice.stopSpeaking()
        voice.say("Hi. Here's where things stand.")
    }
    private func row(_ title: String, _ line: String, picked: Bool, _ go: @escaping () -> Void) -> some View {
        Button(action: go) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).foregroundStyle(Theme.ink)
                    Text(line).font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                }
                Spacer(minLength: 0)
                if picked { Image(systemName: "checkmark").foregroundStyle(Theme.accentText) }
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(picked ? [.isButton, .isSelected] : .isButton)
    }
}

struct AlfredTest: View {
    /// The newest brief on this device, to hear in Alfred's voice.
    var latest: String?
    @StateObject private var test = AlfredTester()
    @ObservedObject private var guessed = GuessedWords.shared

    var body: some View {
        if AlfredVoice.isHere {
            Section {
                if let latest { row(test.working ? "Making it. This can take a while" : test.playing == .made ? "Stop" : "Say my latest brief") { if test.playing == .made { test.stop() } else { test.make(latest) } }.disabled(test.working) }
                if !test.working, test.playing != .made { row("Make the sample, to compare") { test.make(AlfredTester.sample) } }
                if test.made != nil, test.playing != .made { row("Play it again") { test.play(.made) } }
                row(test.playing == .recording ? "Stop" : "Play the approved recording") { if test.playing == .recording { test.stop() } else { test.play(.recording) } }.disabled(test.working)
            } header: { Text("TRY IT ON YOUR OWN BRIEF").sectionLabel() } footer: {
                VStack(alignment: .leading, spacing: 8) {
                    if let p = test.problem { Text(p).foregroundStyle(Theme.warning) }
                    if let m = test.made { Text("\(one(m.seconds)) seconds of speech. Opening the voice took \(one(m.opening)), speaking \(one(m.speaking)), evening it out \(one(m.shaping)). \(Int(m.memory)) MB in use.") }
                    if !guessed.words.isEmpty { Text("Words it had to guess since the app opened: \(guessed.words.joined(separator: ", ")).") }
                }
            }
            .onDisappear { test.stop() }
        }
    }

    private func one(_ v: Double) -> String { String(format: "%.1f", v) }
    private func row(_ t: String, _ go: @escaping () -> Void) -> some View {
        Button(action: go) { Text(t).foregroundStyle(Theme.accentText).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle()) }.buttonStyle(.plain)
    }
}

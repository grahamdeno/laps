import AVFoundation
import SwiftUI

/// The test spot for Jonas's own voice, in Settings, Voice (0.54.1): the user's latest brief (0.69), or brief 0 beside the recording it should match.
@MainActor
final class OwnVoiceTester: NSObject, ObservableObject, AVAudioPlayerDelegate {
    enum Playing { case made, recording }
    @Published private(set) var working = false
    @Published private(set) var playing: Playing?
    @Published private(set) var made: JonasOwnVoice.Made?
    @Published private(set) var problem: String?
    private var player: AVAudioPlayer?

    /// `brief`: words to say. Nil: the kit's ready-made brief 0, which has a recording to compare with.
    func make(_ brief: String? = nil) {
        guard !working else { return }
        stop()
        working = true
        problem = nil
        Task {
            let r: Result<JonasOwnVoice.Made, Error> = await Task.detached(priority: .userInitiated) {
                if let brief { do { return .success(try await OwnVoiceMaker.shared.make(brief)) } catch { return .failure(error) } }
                return Result {
                    guard let f = JonasOwnVoice.file("brief-0.json") else { throw JonasOwnVoice.Problem.missing }
                    let p = try JSONDecoder().decode(VoicePiece.self, from: Data(contentsOf: f))
                    return try JonasOwnVoice().say(p)
                }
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
            case .recording: guard let f = JonasOwnVoice.file("brief-0.mp3") else { return }; p = try AVAudioPlayer(contentsOf: f)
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

/// Who reads briefs (0.69): Apple's voice, or Jonas's own, made on this device. Apple's until the user picks the other.
struct BriefVoiceChoice: View {
    @State private var own = AppSettings.ownVoice

    var body: some View {
        if JonasOwnVoice.isHere || (Demo.isOn && !Platform.isMac) {
            Section {
                row("Apple\u{2019}s voice", "The one chosen below. Starts at once.", picked: !own) { pick(false) }
                row("Jonas\u{2019}s own voice", "Sounds more like a person, at its own pace. Takes a few seconds to get ready.", picked: own) { pick(true) }
            } header: { Text("WHO READS YOUR BRIEFS").sectionLabel() } footer: {
                Text("For briefs read into your headphones, the brief before a meeting, and Today read out loud. It\u{2019}s made on this \(Platform.deviceWord), and nothing is sent. If it can\u{2019}t be made, Apple\u{2019}s voice reads the brief. Answers to your questions and the morning for two voices still use Apple\u{2019}s.")
            }
        }
    }

    private func pick(_ v: Bool) { own = v; AppSettings.ownVoice = v }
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

struct OwnVoiceTest: View {
    /// The newest brief on this device, to hear in Jonas's own voice.
    var latest: String?
    @StateObject private var test = OwnVoiceTester()
    @ObservedObject private var guessed = GuessedWords.shared

    var body: some View {
        if JonasOwnVoice.isHere {
            Section {
                if let latest { row(test.working ? "Making it. This can take a while" : test.playing == .made ? "Stop" : "Say my latest brief") { if test.playing == .made { test.stop() } else { test.make(latest) } }.disabled(test.working) }
                if !test.working, test.playing != .made { row("Make brief 0, to compare") { test.make() } }
                if test.made != nil, test.playing != .made { row("Play it again") { test.play(.made) } }
                row(test.playing == .recording ? "Stop" : "Play the kit\u{2019}s recording of brief 0") { if test.playing == .recording { test.stop() } else { test.play(.recording) } }.disabled(test.working)
            } header: { Text("TRY JONAS\u{2019}S OWN VOICE").sectionLabel() } footer: {
                VStack(alignment: .leading, spacing: 8) {
                    if let p = test.problem { Text(p).foregroundStyle(Theme.warning) }
                    if let m = test.made { Text("\(one(m.seconds)) seconds of speech, said \(m.tries == 1 ? "once" : "\(m.tries) times") to get the pace right. Opening the voice took \(one(m.opening)), speaking \(one(m.speaking)), evening it out \(one(m.shaping)). \(Int(m.memory)) MB in use.") }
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

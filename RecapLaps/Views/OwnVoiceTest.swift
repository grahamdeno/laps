import AVFoundation
import SwiftUI

/// The test spot for Jonas's own voice, in Settings, Voice (0.54.1): made here beside the recording it should match. Apple's voices still do all the talking.
@MainActor
final class OwnVoiceTester: NSObject, ObservableObject, AVAudioPlayerDelegate {
    enum Playing { case made, recording }
    @Published private(set) var working = false
    @Published private(set) var playing: Playing?
    @Published private(set) var made: JonasOwnVoice.Made?
    @Published private(set) var problem: String?
    private var player: AVAudioPlayer?

    func make() {
        guard !working else { return }
        stop()
        working = true
        problem = nil
        Task {
            let r: Result<JonasOwnVoice.Made, Error> = await Task.detached(priority: .userInitiated) {
                Result {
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

struct OwnVoiceTest: View {
    @StateObject private var test = OwnVoiceTester()

    var body: some View {
        if JonasOwnVoice.isHere {
            Section {
                row(test.working ? "Making it. This can take a while" : test.playing == .made ? "Stop" : "Make brief 0 on this \(Platform.deviceWord)") { if test.playing == .made { test.stop() } else { test.make() } }.disabled(test.working)
                if test.made != nil, test.playing != .made { row("Play it again") { test.play(.made) } }
                row(test.playing == .recording ? "Stop" : "Play the recording it should match") { if test.playing == .recording { test.stop() } else { test.play(.recording) } }.disabled(test.working)
            } header: { Text("JONAS\u{2019}S OWN VOICE, A TEST").sectionLabel() } footer: {
                VStack(alignment: .leading, spacing: 8) {
                    if let p = test.problem { Text(p).foregroundStyle(Theme.warning) }
                    if let m = test.made { Text("\(one(m.seconds)) seconds of speech. Opening the voice took \(one(m.opening)), speaking \(one(m.speaking)), evening it out \(one(m.shaping)). \(Int(m.memory)) MB in use.") }
                    Text("R6b says one brief here, so you can check it sounds the same. Everything else still uses the voice you chose above. Nothing leaves this \(Platform.deviceWord).")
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

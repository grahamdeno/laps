import AVFoundation
import SwiftUI

/// Hold to talk, let go to send; slide up first to cancel. A quick tap keeps listening until the next tap, so holding
/// is never needed (0.9.7).
struct TalkButton: View {
    @ObservedObject var voice: VoiceTalk
    /// A wide button with these words, before and while listening, instead of the round one (0.21).
    var words: (idle: String, hearing: String)? = nil
    /// Names and terms the recognizer may hear.
    let terms: () -> [String]
    let send: (String) -> Void
    /// Inside a bar: the picture's own microphone, without a circle of its own (0.31).
    var plain = false
    @GestureState private var pressed = false
    @State private var pressedAt = Date()
    @State private var slidUp = false
    /// This press ends what an earlier tap began.
    @State private var ending = false

    var body: some View {
        face
            .gesture(DragGesture(minimumDistance: 0)
                .updating($pressed) { _, now, _ in now = true }
                .onChanged { slidUp = $0.translation.height < -80 })
            .onChange(of: pressed) { _, down in if down { press() } else { release() } }
            .help("Ask Jonas out loud (⇧⌘T)")
            .accessibilityElement()
            .accessibilityLabel(voice.isHearing ? "Send what I said" : words == nil ? "Ask Jonas out loud" : "Answer out loud")
            .accessibilityHint(voice.isHearing ? "" : "Starts listening. Tap again to send.")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { toggle() }
            .background {
                Button("") { toggle() }.keyboardShortcut("t", modifiers: [.command, .shift])
                    .opacity(0).frame(width: 0, height: 0).accessibilityHidden(true)
            }
    }

    @ViewBuilder private var face: some View {
        if let words {
            Text(!voice.isHearing ? words.idle : voice.latched ? "Tap again to send" : words.hearing).font(Theme.lapButton).foregroundStyle(Theme.onAccent)
                .frame(maxWidth: .infinity, minHeight: 58)
                .background(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).fill(Theme.accent)).platinumRail(cornerRadius: Theme.Radius.card)
                .contentShape(Rectangle())
        } else if plain, !voice.isHearing {
            Pic(.mic, 20, color: Theme.inkSecondary).frame(width: 48, height: 50).contentShape(Rectangle())
        } else {
            Image(systemName: voice.isHearing ? "waveform" : "mic.fill")
                .font(Theme.iconLarge)
                .foregroundStyle(voice.isHearing ? Theme.onAccent : Theme.accentText)
                .frame(width: 48, height: 48)
                .background(Circle().fill(voice.isHearing ? Theme.accent : Theme.surfaceRaised))
                .contentShape(Circle())
        }
    }

    private func press() {
        pressedAt = Date()
        slidUp = false
        ending = voice.isHearing
        if !ending { Task { await voice.begin(terms: terms()) } }
    }

    private func release() {
        if slidUp { voice.cancel(); return }
        if ending { finish(); return }
        // In a Task, so it runs after `begin` has started.
        if Date().timeIntervalSince(pressedAt) < 0.4 { Task { voice.latch() } } else { finish() }
    }

    private func toggle() {
        if voice.isHearing { finish(); return }
        Task {
            await voice.begin(terms: terms())
            voice.latch()
        }
    }

    private func finish() {
        Task { if let said = await voice.end() { send(said) } }
    }
}

/// Over an empty box that isn't being typed in: a tap types, a hold talks (0.82, drawing 103).
struct HoldBox: View {
    @ObservedObject var voice: VoiceTalk
    let terms: () -> [String]
    let tap: () -> Void
    let send: (String) -> Void
    @GestureState private var pressed = false
    @State private var slidUp = false
    @State private var down: Date?
    @State private var held = false

    var body: some View {
        ZStack {
            if held { Capsule().fill(Theme.accent); TalkWave(voice: voice).padding(.horizontal, 18) } else { Color.clear }
        }
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 0).updating($pressed) { _, now, _ in now = true }.onChanged { slidUp = $0.translation.height < -80 })
        .onChange(of: pressed) { _, on in if on { press() } else { release() } }
        .accessibilityHidden(true)
        .background {
            Button("") { Task { await voice.begin(terms: terms()); voice.latch() } }.keyboardShortcut("t", modifiers: [.command, .shift]).opacity(0).frame(width: 0, height: 0).accessibilityHidden(true)
        }
    }

    private func press() {
        let at = Date()
        (down, slidUp) = (at, false)
        Task {
            try? await Task.sleep(nanoseconds: 250_000_000)
            guard down == at else { return }
            held = true
            await voice.begin(terms: terms())
        }
    }
    private func release() {
        down = nil
        guard held else { tap(); return }
        held = false
        if slidUp { voice.cancel() } else { Task { if let said = await voice.end() { send(said) } } }
    }
}

/// What the voice is doing, above the reply bar. Nothing shows when it's quiet.
struct VoiceStatus: View {
    @ObservedObject var voice: VoiceTalk
    /// The wave is already under the question (0.27), so it isn't drawn twice.
    var onStage = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if voice.phase != .idle, !(onStage && voice.phase == .thinking) {
                JonasWave(mood: mood, loudness: { voice.loudness }).frame(height: 140)
            }
            switch voice.phase {
            case .idle:
                EmptyView()
            case .thinking:
                line("Thinking", button: "Mute") { voice.stopSpeaking() }
            case .starting:
                line("Getting ready…", button: "Cancel") { voice.cancel() }
            case .listening:
                line("Listening", button: "Cancel") { voice.cancel() }
                if !voice.words.isEmpty {
                    Text(voice.words).font(Theme.callout).foregroundStyle(Theme.ink).lineLimit(4).truncationMode(.head)
                }
                Text(voice.latched ? "Tap the button again to send." : "Let go to send. Slide up to cancel.")
                    .font(Theme.caption).foregroundStyle(Theme.inkSecondary)
            case .finishing:
                Text("Got it…").font(Theme.callout).foregroundStyle(Theme.inkSecondary)
            case .speaking:
                line("Speaking", button: "Stop") { voice.stopSpeaking() }
            }
            if let p = voice.problem {
                Text(p).font(Theme.caption).foregroundStyle(p.hasPrefix("Getting Apple") ? Theme.inkSecondary : Theme.warning).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, voice.phase == .idle && voice.problem == nil ? 0 : 8)
        .frame(maxWidth: 760, alignment: .leading)
        .frame(maxWidth: .infinity)
    }

    private var mood: JonasWave.Mood {
        switch voice.phase {
        case .listening: return .listening
        case .speaking: return .speaking
        case .thinking, .starting, .finishing: return .thinking
        case .idle: return .resting
        }
    }

    private func line(_ text: String, button: String, action: @escaping () -> Void) -> some View {
        HStack {
            Label(text, systemImage: "waveform").font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.accentText)
            Spacer()
            Button(button, action: action).font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.accentText)
                .frame(minWidth: 44, minHeight: 44)
        }
    }
}

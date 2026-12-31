import AVFoundation
import SwiftUI

/// Your morning, out loud (0.24): made when it's opened, once a day; one voice (0.71), chapters, and the words as they're said.
struct MorningPage: View {
    var wide = false
    @EnvironmentObject private var store: MeetingStore
    @ObservedObject private var player = MorningPlayer.shared
    @AppStorage("morningMinutes") private var minutes = MorningShow.Length.five.rawValue
    @AppStorage("voiceID") private var firstVoice = ""
    /// The same choice as in Settings, Jonas's voice.
    @AppStorage("ownVoice") private var ownVoice = false
    @State private var voices: [AVSpeechSynthesisVoice] = []
    @State private var making = false
    @State private var note: String?
    @State private var reading = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                deskTitle("Your morning, out loud", "Up to \(minutes) minutes. Made when you open it.")
                if wide { DeskColumns(rightWidth: 400) { stage } right: { chapters; choices } } else { stage; chapters; choices }
            }
            .padding(wide ? 24 : 16).frame(maxWidth: .infinity, alignment: .leading)
        }
        .screenBackground().deskPageTitle("Your morning")
        .task {
            VoiceList.refresh()
            voices = VoiceList.available()
            // Coming back to it while it plays leaves it playing.
            if show != nil, player.playing { return }
            if let s = store.morningShow(), s.length == minutes { player.load(s); player.getReady() } else { await make() }
        }
    }

    private var show: MorningShow? { player.show?.day == MorningShow.day(Date()) ? player.show : nil }

    @ViewBuilder private var stage: some View {
        JonasWave(mood: making ? .thinking : player.playing ? .speaking : .resting, loudness: { player.loudness }).frame(height: wide ? 220 : 150)
        if making { Text("Putting your morning together\u{2026}").font(Theme.callout).foregroundStyle(Theme.inkSecondary).frame(maxWidth: .infinity) }
        if show != nil, !making {
            HStack(spacing: 24) {
                Button { player.back() } label: { Text("Back 15").font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.ink).frame(minWidth: 72, minHeight: 44) }
                    .buttonStyle(.plain).accessibilityLabel("Back 15 seconds")
                Button { player.toggle() } label: {
                    Image(systemName: player.playing ? "pause.fill" : "play.fill").font(Theme.iconLarge).foregroundStyle(Theme.onAccent)
                        .frame(width: 72, height: 72).background(Circle().fill(Theme.accent)).platinumRailCircle()
                }
                .buttonStyle(.plain).accessibilityLabel(player.playing ? "Pause" : "Play").keyboardShortcut(.space, modifiers: [])
                Button { player.skip() } label: { Text("Skip").font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.ink).frame(minWidth: 72, minHeight: 44) }
                    .buttonStyle(.plain).accessibilityLabel("Skip to the next part")
            }
            .frame(maxWidth: .infinity)
            if player.gettingReady { Text("Getting the next line ready").font(Theme.callout).foregroundStyle(Theme.inkSecondary).frame(maxWidth: .infinity) }
            if let line = player.now?.line.text, player.playing || player.index > 0 {
                Text(line).font(Theme.body).foregroundStyle(Theme.ink).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, minHeight: 76, alignment: .top).accessibilityHidden(player.playing)
            }
        }
        if let p = player.problem ?? note { Text(p).font(Theme.callout).foregroundStyle(show == nil ? Theme.ink : Theme.warning).fixedSize(horizontal: false, vertical: true) }
    }

    @ViewBuilder private var chapters: some View {
        if let show, !making {
            DeskCard {
                ForEach(Array(show.chapters.enumerated()), id: \.offset) { n, c in
                    let on = player.now?.chapter == n
                    Button { player.chapter(n) } label: {
                        HStack(alignment: .firstTextBaseline) {
                            Text(c.title).font(on ? Theme.callout.weight(.semibold) : Theme.callout).foregroundStyle(on ? Theme.accentText : Theme.ink).multilineTextAlignment(.leading)
                            Spacer(minLength: 12)
                            Text(MorningShow.clock(player.cues.first { $0.chapter == n }?.start ?? 0)).font(Theme.callout).foregroundStyle(Theme.inkSecondary)
                        }
                        .frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : []).accessibilityHint("Plays from here")
                }
                DisclosureGroup("Read it instead", isExpanded: $reading) {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(Array(player.cues.enumerated()), id: \.offset) { _, c in
                            ReadingText(c.line.text, color: Theme.ink).frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .padding(.top, 8)
                }
                .font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.accentText).tint(Theme.accentText)
            }
        }
    }

    @ViewBuilder private var choices: some View {
        DeskCard {
            row("Voice") { menu(VoiceList.chosen(), own: true) { firstVoice = $0.identifier; if ownVoice { ownVoice = false; player.voiceChanged() } } }
            row("Length") {
                Menu { ForEach(MorningShow.Length.allCases) { l in Button(l.words) { if minutes != l.rawValue { minutes = l.rawValue; Task { await make() } } } } } label: { value("\(minutes) minutes") }
                    .disabled(making)
            }
        }
        if !ownVoice, !(voices.first.map(VoiceList.isGood) ?? false) {
            Text("The most natural voices are free from Apple: in the \(Platform.deviceWord)'s Settings, open Accessibility, then Read & Speak, then Voices, and download one marked Premium or Enhanced.")
                .font(Theme.caption).foregroundStyle(Theme.inkSecondary).fixedSize(horizontal: false, vertical: true)
        }
        Button("Make it again") { Task { await make() } }.buttonStyle(SmallButtonStyle(primary: false)).disabled(making)
        Text("Your projects' status, what's new, what you owe and what went quiet go to the AI once to write it. Today's meetings are added on this \(Platform.deviceWord).")
            .font(Theme.caption).foregroundStyle(Theme.inkSecondary).fixedSize(horizontal: false, vertical: true)
    }

    private func row(_ title: String, @ViewBuilder _ right: () -> some View) -> some View {
        HStack { Text(title).font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.ink); Spacer(minLength: 12); right() }.frame(minHeight: 44)
    }
    private func value(_ s: String) -> some View {
        HStack(spacing: 6) { Text(s).lineLimit(1); Image(systemName: "chevron.up.chevron.down").font(Theme.caption2).accessibilityHidden(true) }
            .font(Theme.callout).foregroundStyle(Theme.accentText).frame(minHeight: 44).contentShape(Rectangle())
    }
    private func menu(_ now: AVSpeechSynthesisVoice?, own: Bool = false, _ pick: @escaping (AVSpeechSynthesisVoice) -> Void) -> some View {
        let has = own && (JonasOwnVoice.isHere || Demo.isOn && !Platform.isMac)
        return Menu {
            if has { Button("Jonas\u{2019}s own voice") { ownVoice = true; player.voiceChanged() } }
            ForEach(voices, id: \.identifier) { v in
                Button(VoiceList.label(v)) {
                    pick(v)
                    if player.playing { player.play(at: player.index) }
                }
            }
        } label: { value(has && ownVoice ? "Jonas\u{2019}s own voice" : now.map(VoiceList.label) ?? "Apple's voice") }
    }

    private func make() async {
        guard !making else { return }
        making = true
        note = nil
        player.pause()
        let r = await store.makeMorning(minutes: minutes)
        if let s = r.show { player.load(s); player.getReady() }
        note = r.note
        making = false
    }
}

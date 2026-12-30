import SwiftUI

/// Voices without a name (0.60, drawing 56 approved 2026-12-30): finished meetings that have some, good guesses first. iPhone opens a meeting's Who was talking; iPad and Mac name them beside the list.
struct UnnamedVoicesPage: View {
    var wide = false
    @EnvironmentObject private var store: MeetingStore
    @State private var list: [UnnamedVoices]?
    @State private var picked: UUID?
    @State private var naming: Naming?
    private struct Naming: Identifiable { let id: UUID }

    var body: some View {
        ScrollView {
            Group {
                if wide {
                    HStack(alignment: .top, spacing: 20) {
                        VStack(alignment: .leading, spacing: 14) { left }.frame(maxWidth: .infinity, alignment: .leading)
                        VStack(alignment: .leading, spacing: 14) { if let id = shown { MeetingVoiceAsks(meetingID: id).id(id) } }.frame(maxWidth: .infinity, alignment: .leading)
                    }
                } else { VStack(alignment: .leading, spacing: 14) { left } }
            }
            .padding(wide ? 24 : 18).frame(maxWidth: .infinity, alignment: .leading)
        }
        .screenBackground().inlineTitle()
        .sheet(item: $naming) { VoiceNamesView(meetingID: $0.id).environmentObject(store).sheetStyle() }
        .task(id: store.activeMeetings.map { "\($0.id)\(UnnamedVoices.open($0).map(\.label))" }) { await look() }
    }

    /// The one chosen, or the first when it has no more to name.
    private var shown: UUID? { list?.first { $0.id == picked }?.id ?? list?.first?.id }

    @ViewBuilder private var left: some View {
        deskTitle("Voices without a name", list?.isEmpty == true ? nil : "In meetings you already have")
        if let list {
            if list.isEmpty { Text("Every voice has a name.").font(Theme.callout).foregroundStyle(Theme.inkSecondary) } else {
                LazyVStack(alignment: .leading, spacing: 9) {
                    ForEach(Array(list.enumerated()), id: \.element.id) { i, x in
                        Button { if wide { picked = x.id } else { naming = Naming(id: x.id) } } label: {
                            PicRow(title: "\(x.title), \(x.date.formatted(.dateTime.month(.abbreviated).day()))", detail: x.detail, first: i == 0, mark: { EmptyView() }, end: {
                                Image(systemName: "chevron.right").font(Theme.caption.weight(.semibold)).foregroundStyle(wide && x.id == shown ? Theme.link : Theme.inkSecondary).accessibilityHidden(true)
                            })
                            .padding(.horizontal, 8).padding(.vertical, 4)
                            .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(wide && x.id == shown ? Theme.selected : Color.clear))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).accessibilityAddTraits(wide && x.id == shown ? .isSelected : [])
                    }
                }
                .glassCard()
                Text("A name goes on that voice in that meeting only. \u{201C}Speaker 2\u{201D} in another file can be someone else.").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).fixedSize(horizontal: false, vertical: true)
            }
        } else { HStack(spacing: 10) { ProgressView().tint(Theme.accentText); Text("Looking through them\u{2026}").font(Theme.callout).foregroundStyle(Theme.inkSecondary) } }
    }

    private func look() async {
        let all = store.activeMeetings, people = store.people.map(\.name), me = AppSettings.userName
        var no: [String: Set<String>] = [:]
        for m in all { for v in UnnamedVoices.open(m) { no["\(m.id)|\(v.label)"] = VoiceNo.names(m.id, v.label) } }
        let refused = no
        // Off the main thread: every word of every meeting.
        let got = await Task.detached(priority: .userInitiated) { UnnamedVoices.all(all, people: people, me: me, no: { refused["\($0)|\($1)"] ?? [] }) }.value
        if !Task.isCancelled { list = got }
    }
}

/// One meeting's voices without a name, with the words behind a guess under them.
private struct MeetingVoiceAsks: View {
    let meetingID: UUID
    @EnvironmentObject private var store: MeetingStore
    @State private var why: String?
    @State private var no = 0

    var body: some View {
        if let m = store.meeting(meetingID) {
            let lines = m.voiceLines, people = store.people.map(\.name), past = store.voicePast(m)
            let asks = guesses(m, lines, people, past)
            DeskCard(title: "\(m.title), \(m.startedAt.formatted(.dateTime.month(.abbreviated).day()))".uppercased()) {
                ForEach(Array(asks.enumerated()), id: \.element.voice.id) { i, a in
                    if i > 0 { Divider().overlay(Theme.hairline) }
                    UnnamedVoiceRow(voice: a.voice, quote: m.quote(a.voice.label), guess: a.guess, names: store.voiceChoices(m, for: a.voice.label), reasons: a.guess == nil ? store.voiceRanked(m, a.voice.label).0 : [:],
                                    why: a.guess == nil || why == a.voice.label ? .hidden : .beside { withAnimation { why = a.voice.label } },
                                    refuse: { VoiceNo.add($0, meetingID); no += 1; why = nil }) { store.nameVoice(a.voice.label, $0, in: meetingID); why = nil }
                }
            }
            if let g = asks.first(where: { $0.voice.label == why })?.guess {
                DeskCard(title: "WHY I THINK IT\u{2019}S \(VoiceGuess.first(g.name).uppercased())") { VoiceProof(guess: g, lines: lines) }
            }
        }
    }

    private func guesses(_ m: Meeting, _ lines: [VoiceLine], _ people: [String], _ past: VoiceHistory) -> [(voice: MeetingVoice, guess: VoiceGuess?)] {
        _ = no
        let all = UnnamedVoices.open(m).map { v in
            (voice: v, guess: VoiceGuess.about(v.label, lines: lines, invited: m.attendees ?? [], people: people, me: AppSettings.userName, voices: m.voices ?? [], not: VoiceNo.names(m.id, v.label), past: past))
        }
        return all.filter { $0.guess != nil } + all.filter { $0.guess == nil }
    }
}

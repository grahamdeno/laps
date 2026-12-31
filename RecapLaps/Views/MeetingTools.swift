import SwiftUI

/// What sits behind the live screen's menu (0.31): what the meeting is about and what goes with briefs, who's talking, photos and files, and what's
/// still open. The recording carries on.
struct MeetingTools: View {
    @ObservedObject var session: MeetingSession
    @ObservedObject var transcriber: LiveTranscriber
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if session.unnamedVoice != nil { talking }
                    VStack(alignment: .leading, spacing: 10) { PicLabel("WHAT THIS IS ABOUT"); FocusBar(session: session, showsStillOpen: false) }.glassCard()
                    if session.unnamedVoice == nil { talking }
                    VStack(alignment: .leading, spacing: 10) {
                        PicLabel("PHOTOS AND FILES")
                        let n = session.pendingPhotos.count + (session.meeting.files ?? []).filter { $0.seen != true }.count
                        Text(n == 0 ? "They go with the next brief." : n == 1 ? "1 is waiting for the next brief." : "\(n) are waiting for the next brief.").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
                        AddButton(addPhoto: { session.addPhoto($0) }, addFile: { session.addFile(name: $0, type: $1, data: $2) }, waiting: n, words: "Add a photo or file")
                    }
                    .glassCard()
                    VStack(alignment: .leading, spacing: 10) { PicLabel("STILL OPEN"); StillOpenList(session: session) }.glassCard()
                }
                .padding(18)
            }
            .screenBackground()
            .navigationTitle("In this meeting").inlineTitle()
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }

    private var talking: some View { VStack(alignment: .leading, spacing: 10) { PicLabel("WHO IS TALKING"); TalkingPart(session: session, transcriber: transcriber) }.glassCard() }
}

/// Names to tap, or the voices told apart.
struct TalkingPart: View {
    @ObservedObject var session: MeetingSession
    @ObservedObject var transcriber: LiveTranscriber
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if (session.meeting.voices ?? []).isEmpty {
                if session.speakerChoices.isEmpty { Text("Names show here when the meeting has an invite, or once you have people.").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary) }
                SpeakerRow(names: session.speakerChoices, selected: session.pendingSpeakers, all: true) { session.tagSpeaker($0) }
            } else { TalkingPanel(session: session, transcriber: transcriber, wide: true) }
        }
    }
}

/// iPad and Mac: the briefs so far, newest first. Tap one to read it; the magnifier finds one by words or topic.
struct SoFar: View {
    let rows: [TimelineRow]
    let selected: UUID?
    let newWaiting: Bool
    let select: (UUID) -> Void
    let latest: () -> Void
    @State private var searching = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                PicLabel("SO FAR")
                Spacer()
                if rows.count > 3 || searching {
                    Button { searching.toggle() } label: { Pic(.find, 18, color: Theme.inkSecondary).frame(width: 44, height: 44).contentShape(Rectangle()) }
                        .buttonStyle(.plain).padding(.vertical, -14).accessibilityLabel(searching ? "Close search" : "Find a brief")
                }
            }
            if searching { BriefTimeline(rows: rows, selected: selected, newWaiting: newWaiting, select: select, latest: latest) } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(rows.reversed()) { r in
                            Button { if r.kind != .note { select(r.id) } } label: {
                                PicRow(r.headline, r.at.clock + (r.kind == .note ? ", your note" : "")).opacity(selected == nil || r.id == selected || r.kind == .note ? 1 : 0.72).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain).accessibilityAddTraits(r.id == selected ? .isSelected : [])
                        }
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
            }
        }
    }
}

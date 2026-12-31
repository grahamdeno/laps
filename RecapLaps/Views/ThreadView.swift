import SwiftUI

/// The full thread of the live meeting: every brief and what's being heard now. Opened from the ••• menu.
struct ThreadView: View {
    @ObservedObject var session: MeetingSession
    @ObservedObject var transcriber: LiveTranscriber
    /// Inside the ••• page, which has its own title and way back (0.67).
    var bare = false
    @EnvironmentObject private var store: MeetingStore
    @Environment(\.dismiss) private var dismiss

    private enum Item: Identifiable {
        case lap(Lap)
        case rebrief(Rebrief)
        var id: UUID {
            switch self {
            case .lap(let l): return l.id
            case .rebrief(let r): return r.id
            }
        }
        var date: Date {
            switch self {
            case .lap(let l): return l.endedAt
            case .rebrief(let r): return r.createdAt
            }
        }
    }

    private var items: [Item] {
        (session.meeting.laps.map(Item.lap) + session.meeting.rebriefs.map(Item.rebrief)).sorted { $0.date < $1.date }
    }

    var body: some View {
        if bare { thread } else {
            NavigationStack {
                thread
                    .screenBackground()
                    .navigationTitle("Full thread")
                    .inlineTitle()
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
                    }
            }
        }
    }

    private var thread: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    ForEach(items) { item in
                        itemView(item).id(item.id)
                    }
                    nowSection.id("now")
                }
                .padding(.horizontal, bare ? 0 : 16)
                .padding(.bottom, 12)
            }
            .onAppear { proxy.scrollTo("now", anchor: .bottom) }
        }
    }

    // MARK: Thread

    @ViewBuilder
    private func itemView(_ item: Item) -> some View {
        switch item {
        case .lap(let lap):
            VStack(alignment: .leading, spacing: 8) {
                LapDivider(text: "LAP \(String(format: "%02d", lap.number)) · \(Self.clock(lap.endedAt))")
                BriefCard(title: "BRIEF",
                          subtitle: nil,
                          brief: lap.brief,
                          data: lap.briefData,
                          error: lap.briefError,
                          pieces: lap.threadPieces,
                          notes: lap.notes ?? [],
                          speakers: lap.speakers ?? [],
                          isWorking: session.working.contains(lap.id),
                          retry: { session.brief(lapID: lap.id) },
                          people: store.people,
                          onTag: { session.tagSpeakers(lapID: lap.id, speakers: $0) })
            }
        case .rebrief(let r):
            BriefCard(title: "RE-BRIEF",
                      subtitle: r.label.uppercased(),
                      brief: r.text,
                      data: r.briefData,
                      error: r.error,
                      isWorking: session.working.contains(r.id),
                      retry: { session.runRebrief(id: r.id) })
        }
    }

    private var nowSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            LapDivider(text: "NOW · LAP \(String(format: "%02d", session.nextLapNumber))")
            if session.closingLap {
                HStack(spacing: 8) {
                    ProgressView().tint(Theme.accentText)
                    Text("Closing the lap…").font(Theme.callout).foregroundStyle(Theme.inkSecondary)
                }
            }
            let pieces = transcriber.settledPieces
            if pieces.isEmpty && transcriber.draft.isEmpty && session.pendingNotes.isEmpty {
                Text(transcriber.isRunning ? "Listening…" : "Getting ready…")
                    .font(Theme.callout)
                    .foregroundStyle(Theme.inkSecondary)
                    .padding(.vertical, 4)
            }
            ForEach(Array(pieces.enumerated()), id: \.offset) { _, p in
                Bubble(text: p)
            }
            if !transcriber.draft.isEmpty {
                Bubble(text: "", draft: transcriber.draft, live: true)
            }
            ForEach(Array(session.pendingNotes.enumerated()), id: \.offset) { _, n in
                Bubble(text: n, mine: true)
            }
            if let problem = transcriber.problem {
                Label(problem, systemImage: "exclamationmark.triangle")
                    .font(Theme.callout)
                    .foregroundStyle(Theme.warning)
            }
            if transcriber.isRunning {
                Text(transcriber.engineLabel)
                    .font(Theme.caption2)
                    .foregroundStyle(Theme.inkSecondary)
            }
        }
    }

    static func clock(_ d: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f.string(from: d)
    }
}

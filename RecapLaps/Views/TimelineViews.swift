import SwiftUI

// Going back through a meeting's briefs without losing the live one (0.9.2).

/// One line in the meeting's timeline: a brief, a question asked, or a note.
struct TimelineRow: Identifiable, Equatable, Codable {
    enum Kind: String, Codable { case brief, asked, note }
    var id: UUID
    var kind: Kind
    var at: Date
    var headline: String
    var topics: [String] = []

    /// A note's id, the same on every render (from its lap or entry and its place), so the list keeps its scroll
    /// and VoiceOver position (Fable 0.9.2 #14).
    static func noteID(_ base: UUID, _ index: Int) -> UUID {
        var b = base.uuid
        b.14 ^= UInt8(truncatingIfNeeded: index >> 8)
        b.15 ^= UInt8(truncatingIfNeeded: index &+ 1)
        return UUID(uuid: b)
    }
}

enum TimelineFilter {
    /// Rows matching a topic (case aside) and words typed in search (in the headline or topics).
    static func rows(_ rows: [TimelineRow], topic: String?, search: String) -> [TimelineRow] {
        let q = search.trimmingCharacters(in: .whitespaces).lowercased()
        return rows.filter { r in
            (topic.map { t in r.topics.contains { MeetingTopics.sameTopic($0, t) } } ?? true)
                && (q.isEmpty || (r.headline + " " + r.topics.joined(separator: " ")).lowercased().contains(q))
        }
    }

    static func topics(_ rows: [TimelineRow]) -> [String] {
        var seen: [String] = []
        for t in rows.flatMap(\.topics) where !seen.contains(where: { MeetingTopics.sameTopic($0, t) }) { seen.append(t) }
        return seen
    }
}

/// iPad and Mac: every brief, question and note by time, down the side. Tap to read; the live brief stays a tap away.
struct BriefTimeline: View {
    let rows: [TimelineRow]
    let selected: UUID?
    let newWaiting: Bool
    let select: (UUID) -> Void
    let latest: () -> Void
    @State private var topic: String?
    @State private var search = ""

    var body: some View {
        let shown = TimelineFilter.rows(rows, topic: topic, search: search)
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("THIS MEETING").sectionLabel()
                Spacer()
                if newWaiting {
                    Button("New brief", action: latest).buttonStyle(SmallButtonStyle(primary: true))
                }
            }
            TextField("Search briefs", text: $search)
                .padding(8)
                .background(RoundedRectangle(cornerRadius: Theme.Radius.control).fill(Theme.surfaceRaised))
            let topics = TimelineFilter.topics(rows)
            if !topics.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(topics, id: \.self) { t in
                            Button(t) { topic = topic.map { MeetingTopics.sameTopic($0, t) } == true ? nil : t }
                                .buttonStyle(SmallButtonStyle(primary: topic.map { MeetingTopics.sameTopic($0, t) } == true))
                        }
                    }
                }
            }
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 2) {
                        if shown.isEmpty {
                            Text(rows.isEmpty ? "Briefs show here as they come." : "Nothing matches.")
                                .font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                        }
                        ForEach(shown) { r in
                            Button { if r.kind != .note { select(r.id) } } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(r.at.formatted(date: .omitted, time: .shortened) + (r.kind == .asked ? " · You asked" : r.kind == .note ? " · Note" : ""))
                                        .font(Theme.caption2).foregroundStyle(Theme.inkSecondary)
                                    Text(r.headline).font(Theme.callout).foregroundStyle(r.kind == .note ? Theme.inkSecondary : Theme.ink)
                                        .lineLimit(3).multilineTextAlignment(.leading)
                                }
                                .padding(8)
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                .background(RoundedRectangle(cornerRadius: Theme.Radius.small)
                                    .fill(r.id == selected ? Theme.surfaceRaised : Theme.surface))
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(r.id == selected ? .isSelected : [])
                            .id(r.id)
                        }
                    }
                }
                .onChange(of: rows.count) { _, _ in
                    if !newWaiting, let last = rows.last?.id { withAnimation { proxy.scrollTo(last, anchor: .bottom) } }
                }
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).fill(Theme.surface))
    }
}


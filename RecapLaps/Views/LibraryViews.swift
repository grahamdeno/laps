import SwiftUI

/// One shelf on Home: a project, series or person, with the last thing said and what's still open. From 0.5.
struct ShelfCard: View {
    let shelf: MeetingLibrary.Shelf

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(shelf.name).font(Theme.heading()).foregroundStyle(Theme.ink)
                Spacer(minLength: 8)
                Text(shelf.meetingIDs.count == 1 ? "1 meeting" : "\(shelf.meetingIDs.count) meetings")
                    .font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                Image(systemName: "chevron.right").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
            }
            if !shelf.lastLine.isEmpty {
                (Text("Last time: ").foregroundColor(Theme.inkSecondary) + Text(shelf.lastLine).foregroundColor(Theme.ink))
                    .font(Theme.subheadline).lineLimit(2)
            }
            HStack(spacing: 6) {
                if shelf.openCount > 0 {
                    Text("\(shelf.openCount) open").font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.warning)
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(Capsule().fill(Theme.warning.opacity(0.14)))
                }
                if shelf.includesShared {
                    Text("includes shared meetings").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .overlay(Capsule().strokeBorder(Theme.hairline, lineWidth: 0.5))
                }
            }
        }
        .glassCard()
        .accessibilityElement(children: .combine)
    }
}

/// A project (or series, or person) page: last time, still open, decided, its meetings, and Ask. From 0.5.
struct ShelfView: View {
    let kind: MeetingLibrary.Kind
    let name: String
    let open: (UUID) -> Void
    let ask: (String) -> Void
    /// Opens the project's status page (0.8). Projects only.
    var status: ((String) -> Void)? = nil
    @EnvironmentObject private var store: MeetingStore
    @Environment(\.dismiss) private var dismiss
    @State private var renaming = false
    @State private var newName = ""

    private var shelf: MeetingLibrary.Shelf? {
        MeetingLibrary.shelves(store.keptMeetings, kind: kind).first { MeetingLibrary.key($0.name) == MeetingLibrary.key(name) }
    }
    private var meetings: [Meeting] {
        (shelf?.meetingIDs ?? []).compactMap { store.meeting($0) }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if kind == .projects, name != MeetingLibrary.shared, let status {
                    Button { status(name) } label: {
                        StatusSummaryCard(status: store.project(named: name), name: name)
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Opens the project's status page.")
                }
                if let last = meetings.first {
                    section("LAST TIME · \(last.title.uppercased()), \(Self.day(last.startedAt).uppercased())") {
                        Button { open(last.id) } label: {
                            Text(BriefCard.markdown(last.summary.map { OneDay.dated($0, said: last.startedAt) } ?? "No summary yet."))
                                .font(Theme.callout).foregroundStyle(Theme.ink)
                                .multilineTextAlignment(.leading)
                                .glassCard()
                        }
                        .buttonStyle(.plain)
                    }
                }
                let openItems = MeetingLibrary.stillOpen(meetings)
                if !openItems.isEmpty {
                    section("STILL OPEN") {
                        ForEach(openItems.prefix(8), id: \.self) { o in
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Circle().fill(Theme.warning).frame(width: 7, height: 7).accessibilityHidden(true)
                                Text("\(o.text) ").foregroundColor(Theme.ink)
                                    + Text("(since \(Self.day(o.since)))").foregroundColor(Theme.inkSecondary)
                            }
                            .font(Theme.subheadline)
                        }
                    }
                }
                let decided = MeetingLibrary.decided(meetings)
                if !decided.isEmpty {
                    section("DECIDED") {
                        ForEach(decided.prefix(6), id: \.self) { d in
                            (Text("\(d.text) ").foregroundColor(Theme.ink) + Text("(\(Self.day(d.since)))").foregroundColor(Theme.inkSecondary))
                                .font(Theme.subheadline)
                        }
                    }
                }
                section("MEETINGS") {
                    ForEach(meetings) { m in
                        Button { open(m.id) } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(m.title).font(Theme.body).foregroundStyle(Theme.ink)
                                    let others = MeetingLibrary.projects(of: m).filter { MeetingLibrary.key($0) != MeetingLibrary.key(name) }
                                    if kind == .projects, !others.isEmpty {
                                        Text("Also " + others.joined(separator: ", ")).font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                                    }
                                }
                                Spacer(minLength: 8)
                                Text(Self.day(m.startedAt)).font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                            }
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        Divider().overlay(Theme.hairline)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
        }
        .safeAreaInset(edge: .bottom) {
            Button { ask("About \(name): ") } label: {
                Label("Ask about \(name)", systemImage: "sparkles")
                    .font(Theme.callout.weight(.semibold))
                    .foregroundStyle(Theme.onAccent)
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .background(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).fill(Theme.accent))
                    .platinumRail(cornerRadius: Theme.Radius.card)
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 16).padding(.bottom, 8)
        }
        .screenBackground()
        .navigationTitle(name)
        .inlineTitle()
        .toolbar {
            if kind == .series {
                ToolbarItem(placement: .primaryAction) {
                    Button("Rename") { newName = name; renaming = true }
                        .accessibilityHint("Gives this series a shorter name, for past and future meetings.")
                }
            }
        }
        .alert("Rename series", isPresented: $renaming) {
            TextField("Short name", text: $newName)
            Button("Rename") { store.renameSeries(name, to: newName); dismiss() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Every meeting in this series takes the new name, and future meetings from this calendar invite start with it. Use a name you already have to join two series.")
        }
    }

    private func section<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).sectionLabel()
            content()
        }
    }

    static func day(_ d: Date) -> String {
        Calendar.current.isDateInToday(d) ? "Today" : d.formatted(.dateTime.month(.abbreviated).day())
    }
}

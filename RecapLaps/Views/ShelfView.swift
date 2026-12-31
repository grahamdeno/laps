import SwiftUI

/// Every time a meeting was held (or a project's meetings), on one page the user can clean up from (0.36, approved 2026-12-28): what's still open first, then what was
/// decided, last time and each meeting. One question or decision opens at a time.
struct ShelfView: View {
    let kind: MeetingLibrary.Kind
    let name: String
    var wide = false
    let open: (UUID) -> Void
    /// Opens the project's status page (0.8). Projects only.
    var status: ((String) -> Void)? = nil
    /// Opens the decision log (0.55).
    var log: () -> Void = {}
    @EnvironmentObject private var store: MeetingStore
    @Environment(\.dismiss) private var dismiss
    @State private var opened: String?
    @State private var asked: Set<String> = []
    @State private var allActions = false
    @State private var allAsks = false
    @State private var allDecided = false
    @State private var renaming = false
    @State private var answering = false
    @State private var rewording = false
    @State private var typed = ""
    /// The question or decision the words are for.
    @State private var about = ""

    private var meetings: [Meeting] {
        let shelf = MeetingLibrary.shelves(store.keptMeetings, kind: kind).first { MeetingLibrary.key($0.name) == MeetingLibrary.key(name) }
        return (shelf?.meetingIDs ?? []).compactMap { store.meeting($0) }
    }

    var body: some View {
        let all = meetings, actions = MeetingLibrary.openActions(all), asks = MeetingLibrary.openAsks(all)
        let next = CalendarReminders.shared.todaysMeetings().first { $0.start > Date() && kind == .series && MeetingLibrary.key(store.seriesName(forCalendarTitle: $0.title) ?? $0.title) == MeetingLibrary.key(name) }
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .top, spacing: 12) {
                    BigTitle(name, wide: wide)
                    if kind == .series {
                        Menu {
                            Button { typed = name; renaming = true } label: { Label("Rename", systemImage: "pencil") }
                        } label: { Image(systemName: "ellipsis").font(Theme.icon).foregroundStyle(Theme.ink).frame(width: 44, height: 44).contentShape(Rectangle()) }
                            .accessibilityLabel("More")
                    }
                }
                if wide {
                    HStack(alignment: .top, spacing: 16) {
                        VStack(alignment: .leading, spacing: 14) { stillOpen(actions, asks, all, next) }.frame(maxWidth: .infinity, alignment: .topLeading)
                        VStack(alignment: .leading, spacing: 14) { settled(all) }.frame(maxWidth: .infinity, alignment: .topLeading)
                    }
                } else { stillOpen(actions, asks, all, next); settled(all) }
            }
            .padding(.horizontal, wide ? 28 : 18).padding(.top, wide ? 22 : 8).padding(.bottom, 20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .screenBackground()
        .navigationTitle("").inlineTitle()
        .alert("Rename this meeting", isPresented: $renaming) {
            TextField("Short name", text: $typed)
            Button("Rename") { store.renameSeries(name, to: typed); dismiss() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Every time it was held takes the new name, and so do future ones from this calendar invite. Use a name you already have to join the two.")
        }
        .alert("What\u{2019}s the answer?", isPresented: $answering) {
            TextField("Leave it empty if you don\u{2019}t need to keep it", text: $typed)
            Button("Save") { store.settleQuestion(about, in: all, answer: typed); opened = nil }
            Button("Cancel", role: .cancel) {}
        } message: { Text(about + (store.answerProject(for: about, in: all).map { "\n\nKept with \($0)." } ?? "")) }
        .alert("Fix the words", isPresented: $rewording) {
            TextField("What was decided", text: $typed, axis: .vertical)
            Button("Save") { store.reword(decision: about, to: typed, in: all); opened = nil }
            Button("Cancel", role: .cancel) {}
        }
    }

    // MARK: Still open

    @ViewBuilder private func stillOpen(_ actions: [MeetingLibrary.OpenAction], _ asks: [MeetingLibrary.Dated], _ all: [Meeting], _ next: UpcomingMeeting?) -> some View {
        let count = actions.count + asks.count
        if kind == .projects, let status, name != MeetingLibrary.shared {
            Button { status(name) } label: { StatusSummaryCard(status: store.project(named: name), name: name) }
                .buttonStyle(.plain).accessibilityHint("Opens the project's status page.")
        }
        PicLabel(count == 0 ? "NOTHING STILL OPEN" : "STILL OPEN, \(count)")
        if !actions.isEmpty {
            card {
                ForEach(allActions ? actions : Array(actions.prefix(8))) { a in
                    if a.id != actions.first?.id { line }
                    ActionRow(item: a.item, meeting: a.meeting, since: a.since)
                }
                more(actions.count, 8, $allActions)
            }
        }
        if !asks.isEmpty {
            card {
                ForEach(allAsks ? asks : Array(asks.prefix(8)), id: \.self) { q in
                    if q != asks.first { line }
                    ask(q, all, next)
                }
                more(asks.count, 8, $allAsks)
            }
        }
    }

    private func ask(_ q: MeetingLibrary.Dated, _ all: [Meeting], _ next: UpcomingMeeting?) -> some View {
        let id = "q" + MeetingLibrary.key(q.text), who = store.whoCanAnswer(OpenQuestion(text: q.text, projects: store.answerProject(for: q.text, in: all).map { [$0] } ?? [])).map(\.name).first { !store.isMe($0) }
        return row(id, q.text, (who.map { "\(MeetingBrief.first($0)) can answer. " } ?? "") + "Since \(Self.day(q.since))", "questionmark.circle") {
            Button("Answered") { about = q.text; typed = ""; answering = true }.buttonStyle(SmallButtonStyle(primary: true))
            if let next {
                let meeting = MeetingBrief.id(next.title, next.start), on = asked.contains(id) || AskAt.questions(meeting).contains(q.text)
                Button(on ? "In today\u{2019}s brief" : "Ask it today") {
                    AskAt.set(q.text, meeting, !on)
                    if on { asked.remove(id) } else { asked.insert(id) }
                    Platform.announce(on ? "Taken out of the brief" : "Added to the brief")
                }
                .buttonStyle(SmallButtonStyle(primary: false))
                .accessibilityHint(on ? "Takes it out of the brief for \(next.title)" : "Puts it in the brief for \(next.title)")
            } else if let who {
                Button("Ask \(MeetingBrief.first(who))") { UndoCenter.shared.telling = Tell.question(q.text, who: who, project: store.answerProject(for: q.text, in: all)) }.buttonStyle(SmallButtonStyle(primary: false))
            }
            Button("Not needed") { store.settleQuestion(q.text, in: all, answer: nil); opened = nil }.buttonStyle(SmallButtonStyle(primary: false))
            Button("Not mine to ask") { store.settleQuestion(q.text, in: all, answer: nil); opened = nil }.buttonStyle(SmallButtonStyle(primary: false))
        }
    }

    // MARK: Decided, last time, meetings

    @ViewBuilder private func settled(_ all: [Meeting]) -> some View {
        let entries = DecisionLog.entries(all).filter { $0.kind != .not }
        if !entries.isEmpty {
            // Small calls and what was replaced are in the log (0.55).
            let stand = entries.filter { $0.stands && $0.kind != .small }, replaced = entries.filter { !$0.stands }.count, small = entries.filter { $0.stands && $0.kind == .small }.count
            PicLabel("DECIDED, \(stand.count) THAT STAND")
            card {
                ForEach(allDecided ? stand : Array(stand.prefix(6))) { d in
                    if d.id != stand.first?.id { line }
                    row("d" + d.ref.key, d.text, DecisionLog.line(d), "checkmark") {
                        Button("Fix the words") { about = d.original; typed = about; rewording = true }.buttonStyle(SmallButtonStyle(primary: true))
                        Button("No longer true") { store.noLongerTrue(d.original, in: all); opened = nil }.buttonStyle(SmallButtonStyle(primary: false))
                    }
                }
                more(stand.count, 6, $allDecided)
                if !stand.isEmpty { line }
                Button(action: log) {
                    PicRow(title: "The decision log", detail: [replaced > 0 ? "\(replaced) replaced" : nil, small > 0 ? "\(small) small \(small == 1 ? "call" : "calls")" : nil].compactMap { $0 }.joined(separator: ", ")) { EmptyView() } end: { chevron(false) }
                        .frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityHint("By kind, with who, why and what was replaced")
            }
        }
        if let last = all.first {
            PicLabel("LAST TIME, \(Self.day(last.startedAt).uppercased())")
            card {
                ReadingText(BriefCard.markdown((last.summary.map { OneDay.dated($0, said: last.startedAt) } ?? "No summary yet.").replacingOccurrences(of: "(?m)^- ", with: "\u{2022} ", options: .regularExpression)), .subheadline)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        PicLabel("MEETINGS")
        card {
            ForEach(all) { m in
                if m.id != all.first?.id { line }
                let others = MeetingLibrary.projects(of: m).filter { MeetingLibrary.key($0) != MeetingLibrary.key(name) }
                Button { open(m.id) } label: {
                    PicRow(title: kind == .series ? Self.day(m.startedAt) : m.title,
                           detail: kind == .series ? "" : Self.day(m.startedAt) + (kind == .projects && !others.isEmpty ? ". Also " + others.joined(separator: ", ") : "")) { EmptyView() } end: { chevron(false) }
                        .frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityHint("Opens the meeting")
            }
        }
    }

    // MARK: Pieces

    private func row<B: View>(_ id: String, _ title: String, _ detail: String, _ symbol: String, @ViewBuilder _ buttons: () -> B) -> some View {
        let on = opened == id
        return VStack(alignment: .leading, spacing: 10) {
            Button { withAnimation(.easeOut(duration: 0.2)) { opened = on ? nil : id } } label: {
                PicRow(title: title, detail: detail) { Image(systemName: symbol).font(Theme.icon).foregroundStyle(Theme.link).frame(width: 26).accessibilityHidden(true) } end: { chevron(on) }
                    .frame(minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : []).accessibilityHint(on ? "Closes it" : "Shows what you can do with it")
            if on { FlowButtons { buttons() } }
        }
    }

    private func chevron(_ down: Bool) -> some View {
        Image(systemName: down ? "chevron.up" : "chevron.right").font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.inkSecondary).accessibilityHidden(true)
    }

    private var line: some View { Rectangle().fill(Theme.hairline).frame(height: 1) }

    private func card<C: View>(@ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 9) { content() }.frame(maxWidth: .infinity, alignment: .leading).glassCard()
    }

    @ViewBuilder private func more(_ count: Int, _ most: Int, _ all: Binding<Bool>) -> some View {
        if count > most {
            Button(all.wrappedValue ? "Show fewer" : "Show \(count - most) more") { withAnimation(.easeOut(duration: 0.2)) { all.wrappedValue.toggle() } }
                .font(Theme.Pic.button).foregroundStyle(Theme.link).buttonStyle(.plain).frame(maxWidth: .infinity, minHeight: 44)
        }
    }

    static func day(_ d: Date) -> String {
        Calendar.current.isDateInToday(d) ? "Today" : d.formatted(.dateTime.month(.abbreviated).day())
    }
}

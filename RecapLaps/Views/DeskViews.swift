import SwiftUI

// Pieces the pages share, and the iPad and Mac pages for discussions, today's calendar and prep.

enum DeskRoute: Hashable {
    /// Risks that aren't risks (0.25).
    case cleanRisks
    /// The morning, out loud (0.24).
    case morning
    /// Getting ready for a meeting on today's calendar (0.31): its `MeetingBrief.id`.
    case ready(String)
    /// What Jonas uses, in dollars and tokens (0.67).
    case usage
    /// People still to tell after a meeting (0.31).
    case tellLater
    /// Everything a page knows, to read and to change (0.84): what the page itself showed before.
    indirect case details(DeskRoute)
    case meeting(UUID)
    case status(String)
    case area(String)
    case person(String)
    case discussion(UUID)
    /// A new discussion: the first question (may be empty) and the scope's raw value.
    case newDiscussion(String, String)
    case archived
    case deleted
    /// Jira (0.9): an item, the overview of a project ("" for the first), and Send to Jira.
    case jiraItem(String)
    case jiraProject(String)
    case jiraSend
    /// Each change waiting for Jira, to undo one or share a file (0.31: the email has its own page).
    case jiraChanges
    /// Every suggestion about Jira, one at a time (0.30).
    case jiraReview
    /// What the last import moved, closed and couldn't settle (0.70).
    case jiraImport
    /// One thing with everything that goes with it (0.71): a `ThingRef`'s kind and id.
    case thing(String, String)
    case oldMeetings
    /// Finished meetings with voices nobody has named (0.60).
    case voices
    case project(String)
    /// One group of a project's page (0.75).
    case projectGroup(String, UUID)
    /// One functional area's part of a product (0.13): the product's name and the area's id. And who is on what.
    case productArea(String, String)
    case whoOnWhat
    /// Every project at once, the user's maps, and one of them (0.15).
    case across
    case maps
    case map(UUID)
    /// Explain my work (0.32), and on iPhone one of its three drawings.
    case explain
    /// What the user follows (0.37).
    case follows, notFollowed
    /// Everyone, team by team (0.63): People starts with what's between the user and them.
    case everyone
    /// What Jonas wrote after a meeting, and what can close (0.38).
    case started, closeOut
    /// One of the user's own reports (0.39).
    case report(UUID)
    /// End of sprint: a report for each project (0.46).
    case sprintReports
    /// One thing that needs the user, with everything it rests on (0.49).
    case matter(String)
    /// Why this is the one to push, and one true line for each project (0.56).
    case whyPush, tellAll
    /// A folded part of Today, on iPhone (0.54): a `DayPart`.
    case todayPart(String)
    /// The decision log of a series or a project (0.55): the kind's raw value and its name.
    case decisions(String, String)
    /// An action talked through, and everything to ask one person (0.50).
    case sheet(UUID)
    case askPerson(String)
    /// A project planned back from a date (0.41).
    case planBack(String)
    case myWork(String)
    case find
    case askAbout(String)
    case inbox
    case settle
    case update(String)
    case allMeetings
    /// The filing cabinet's meetings, what the user gave, old reports, one of them, and a report's recipe; and the lists across every project (0.77).
    case meetings, given, oldReports, work
    case filed(UUID)
    /// What one thing on Today sets free, step by step (0.77).
    case frees(String)
    case recipe(UUID?)
    case shelf(String, String)
    case prep
    case people
    case questions
    case discussions
    case jira
    /// Quick checks and what Jonas has learned (0.18); changing risks by talking, for a scope.
    case checks
    case learned
    /// Everything gone quiet (0.20).
    case quiet
    case changeRisks(String)
    /// Something made from a project (0.21).
    case make(MakeKind, String)
    /// Everything a project can tell someone (0.31).
    case share(String)
    /// Everything else about Jira, behind the first page (0.31).
    case jiraMore
    /// Jobs (0.22): the page, a ready-made one about to start (its project may be empty), one result, and a project's one conversation.
    case jobs
    case jobStart(JobKind, String)
    case job(UUID)
    case thread(String)
    /// Jira triage and the PI plan (0.23).
    case triage
    case piPlan
}

// MARK: Shared pieces

enum DeskStyle {
    static func color(_ l: ProjectStatus.Level) -> Color {
        switch l {
        case .onTrack: return Theme.live
        case .atRisk, .offTrack: return Theme.warning
        case .unknown: return Theme.inkSecondary
        }
    }
}

/// A desk card: surface, hairline, standard corner.
struct DeskCard<Content: View>: View {
    var title: String?
    var trailing: AnyView? = nil
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if title != nil || trailing != nil {
                HStack {
                    if let title { Text(title).sectionLabel() }
                    Spacer()
                    if let trailing { trailing }
                }
            }
            content
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).fill(Theme.surface))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 1))
    }
}

/// Two columns when there's room, one when there isn't.
struct DeskColumns<A: View, B: View>: View {
    var rightWidth: CGFloat = 360
    @ViewBuilder var left: A
    @ViewBuilder var right: B

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 16) {
                VStack(alignment: .leading, spacing: 16) { left }
                    // A long line used to count as too wide for two columns; it wraps instead (0.12).
                    .frame(minWidth: 380, idealWidth: 380, maxWidth: .infinity, alignment: .topLeading)
                VStack(alignment: .leading, spacing: 16) { right }.frame(width: rightWidth, alignment: .topLeading)
            }
            VStack(alignment: .leading, spacing: 16) { left; right }
        }
    }
}

/// Buttons that wrap onto more lines when there isn't room.
struct FlowButtons<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        WrapRow { content }
    }
}

/// Buttons side by side, going on to a next line only when they don't fit (0.12.1: they went one under the other).
struct WrapRow: Layout {
    var gap: CGFloat = 9
    /// From one line to the next. Nil: the same.
    var between: CGFloat? = nil

    private func rows(_ width: CGFloat, _ subviews: Subviews) -> (spots: [CGRect], size: CGSize) {
        var spots: [CGRect] = []
        var x: CGFloat = 0, y: CGFloat = 0, tall: CGFloat = 0, wide: CGFloat = 0
        for s in subviews {
            var size = s.sizeThatFits(.unspecified)
            if size.width > width { size = s.sizeThatFits(ProposedViewSize(width: width, height: nil)) }
            if x > 0, x + size.width > width { x = 0; y += tall + (between ?? gap); tall = 0 }
            spots.append(CGRect(origin: CGPoint(x: x, y: y), size: size))
            wide = max(wide, x + size.width)
            x += size.width + gap
            tall = max(tall, size.height)
        }
        return (spots, CGSize(width: wide, height: y + tall))
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        rows(proposal.width ?? .infinity, subviews).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (s, r) in zip(subviews, rows(bounds.width, subviews).spots) {
            s.place(at: CGPoint(x: bounds.minX + r.minX, y: bounds.minY + r.minY), proposal: ProposedViewSize(r.size))
        }
    }
}

func deskTitle(_ title: String, _ sub: String? = nil) -> some View {
    VStack(alignment: .leading, spacing: 2) {
        if !title.isEmpty { BigTitle(title) }
        if let sub { Text(sub).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary) }
    }
}

private func linkButton(_ title: String, action: @escaping () -> Void) -> some View {
    Button(action: action) { Text(title).font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.accentText) }
        .buttonStyle(.plain)
        .frame(minHeight: 44)
        .accessibilityLabel(title.replacingOccurrences(of: " ›", with: ""))
}

extension MeetingStore {
    /// Open actions from a project's meetings, in the ranked order.
    func rankedActions(for name: String) -> [RankedActions.Row] {
        let r = RankedActions(store: self, mineOnly: false)
        // By each action's own project (the user can move one, 0.9.2), else its meeting's.
        let page = project(named: name)
        return r.list.compactMap { r.rows[$0] }.filter { row in
            row.item.counts(toward: name, in: row.meeting)
                || (page.map { p in row.item.projects(in: row.meeting).contains { p.matches($0) } } ?? false)
        }
    }
}

// MARK: Discussions

struct DeskDiscussionsView: View {
    @EnvironmentObject private var store: MeetingStore
    @State private var selected: UUID?
    @State private var fresh = UUID()

    var body: some View {
        HStack(spacing: 0) {
            List {
                Section {
                    Button { selected = nil; fresh = UUID() } label: {
                        Label("New discussion", systemImage: "plus.bubble").font(Theme.callout.weight(.semibold))
                            .foregroundStyle(Theme.accentText).frame(minHeight: 44)
                    }
                    .buttonStyle(.plain)
                    .keyboardShortcut("n", modifiers: [.command, .shift])
                }
                Section {
                    // Buttons, not a list selection: the system's dark selection made the words unreadable (0.9.8).
                    ForEach(store.askDiscussions) { d in
                        Button { selected = d.id } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(d.title).font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(2)
                                    .multilineTextAlignment(.leading)
                                Text("\(d.turns.count == 1 ? "1 question" : "\(d.turns.count) questions") · \(d.scopeValue.words(store.keptMeetings))")
                                    .font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                            }
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .listRowBackground(selected == d.id ? Theme.hairline : Theme.surface)
                        .accessibilityAddTraits(selected == d.id ? .isSelected : [])
                        .contextMenu { Button(role: .destructive) { store.deleteDiscussion(d.id) } label: { Label("Delete", systemImage: "trash") } }
                        .accessibilityAction(named: "Delete") { store.deleteDiscussion(d.id) }
                    }
                } header: { if !store.askDiscussions.isEmpty { Text("RECENT").sectionLabel() } }
                if let id = selected {
                    Section {
                        Button(role: .destructive) { store.deleteDiscussion(id); selected = nil } label: {
                            Label("Delete this discussion", systemImage: "trash").frame(minHeight: 44)
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .frame(minWidth: 260, idealWidth: 320, maxWidth: 380)
            Rectangle().fill(Theme.hairline).frame(width: 0.5)
            Group {
                if let id = selected, let d = store.discussions.first(where: { $0.id == id }) {
                    DiscussionView(discussion: d).id(id)
                } else {
                    DiscussionView().id(fresh)
                }
            }
            .frame(maxWidth: .infinity)
        }
        .screenBackground()
        .navigationTitle("Discussions")
        .inlineTitle()
    }
}

// MARK: Meetings and Prep

/// Today's calendar with a prep sheet for the selected meeting, and past meetings to open.
struct DeskMeetingsView: View {
    let push: (DeskRoute) -> Void
    let record: () -> Void
    @EnvironmentObject private var store: MeetingStore
    @State private var selected: UpcomingMeeting?
    @State private var today: [UpcomingMeeting] = []
    @State private var query = ""

    var body: some View {
        HStack(spacing: 0) {
            List {
                Section {
                    if today.isEmpty {
                        Text(CalendarReminders.shared.hasCalendarAccess ? "No more meetings on your calendar today."
                             : "Turn on meeting reminders in Settings to see today's meetings and prep here.")
                            .font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                    }
                    ForEach(Array(today.enumerated()), id: \.offset) { _, m in
                        Button { selected = m } label: {
                            HStack(alignment: .top, spacing: 10) {
                                Text(m.start.formatted(date: .omitted, time: .shortened)).font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                                    .frame(minWidth: 64, alignment: .leading)
                                Text(m.title).font(Theme.callout.weight(selected == m ? .semibold : .regular)).foregroundStyle(Theme.ink)
                                Spacer(minLength: 0)
                            }
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .listRowBackground(selected == m ? Theme.surfaceRaised : Color.clear)
                    }
                } header: { Text("TODAY").sectionLabel() }
                Section {
                    Button { push(.archived) } label: { Label("Archived", systemImage: "archivebox").frame(minHeight: 44) }
                        .buttonStyle(.plain).foregroundStyle(Theme.ink)
                    Button { push(.deleted) } label: { Label("Recently Deleted", systemImage: "trash").frame(minHeight: 44) }
                        .buttonStyle(.plain).foregroundStyle(Theme.ink)
                    TextField("Search past meetings", text: $query)
                        .textFieldStyle(.plain)
                        .frame(minHeight: 44)
                    ForEach((query.isEmpty ? store.activeMeetings : store.search(query)).prefix(60)) { m in
                        Button { push(.meeting(m.id)) } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(m.title).font(Theme.callout).foregroundStyle(Theme.ink)
                                Text(m.startedAt.formatted(date: .abbreviated, time: .shortened)).font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                            }
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                } header: { Text("PAST").sectionLabel() }
            }
            .scrollContentBackground(.hidden)
            .frame(minWidth: 280, idealWidth: 320, maxWidth: 380)
            Rectangle().fill(Theme.hairline).frame(width: 0.5)
            ScrollView {
                if let m = selected {
                    PrepView(meeting: m, push: push, record: record).padding(24)
                } else {
                    VStack(alignment: .leading, spacing: 8) {
                        deskTitle("Prep")
                        Text("Pick a meeting on today's calendar to see what to bring: last time, questions to ask, what's open with these people.")
                            .font(Theme.callout).foregroundStyle(Theme.inkSecondary)
                    }
                    .padding(24)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .frame(maxWidth: .infinity)
        }
        .screenBackground()
        .navigationTitle("Meetings")
        .inlineTitle()
        .onAppear {
            today = CalendarReminders.shared.todaysMeetings()
            if selected == nil {
                let now = Date()
                selected = today.first { ($0.end ?? $0.start.addingTimeInterval(1800)) > now } ?? today.first
            }
        }
    }
}

/// What to walk into a meeting with. Built on the device; nothing is sent until you record or discuss.
struct PrepView: View {
    let meeting: UpcomingMeeting
    let push: (DeskRoute) -> Void
    let record: () -> Void
    @EnvironmentObject private var store: MeetingStore

    var body: some View {
        let title = store.seriesName(forCalendarTitle: meeting.title) ?? meeting.title
        let prep = PrepSheet.build(title: title, attendees: meeting.attendees, meetings: store.keptMeetings,
                                   projects: store.projects, glossary: store.glossary)
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(([NextMeetingCard.detail(meeting)] + (meeting.attendees.isEmpty ? [] : [meeting.attendees.prefix(4).joined(separator: ", ")])).joined(separator: " · ").uppercased())
                        .sectionLabel()
                    Text(title).font(Theme.title()).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
                    if !prep.projects.isEmpty { Text(prep.projects.joined(separator: " · ")).font(Theme.callout).foregroundStyle(Theme.accentText) }
                }
                Spacer()
                Button(action: record) { Label("Record", systemImage: "record.circle") }
                    .buttonStyle(PrimaryButtonStyle()).fixedSize()
            }
            DeskColumns(rightWidth: 340) {
                if let last = prep.last {
                    DeskCard(title: "LAST TIME · \(last.startedAt.formatted(.dateTime.month(.abbreviated).day()).uppercased())",
                             trailing: AnyView(linkButton("Open ›") { push(.meeting(last.id)) })) {
                        Text(last.summary.map { NextMeetingCard.firstSentences($0, count: 3) } ?? "No summary yet.")
                            .font(Theme.callout).foregroundStyle(Theme.ink)
                    }
                } else {
                    DeskCard(title: "LAST TIME") {
                        Text("First time recording this meeting.").font(Theme.callout).foregroundStyle(Theme.inkSecondary)
                    }
                }
                DeskCard(title: "ASK THESE") {
                    if prep.asks.isEmpty { Text("Nothing open to ask.").font(Theme.callout).foregroundStyle(Theme.inkSecondary) }
                    ForEach(Array(prep.asks.enumerated()), id: \.offset) { _, a in
                        // Report gaps get Asked, Answered, Not needed and Later; unasked questions Asked and Not needed (0.9.3).
                        GapRow(text: a.text, why: a.why, projects: a.meetingID == nil ? a.projects : [], meetingID: a.meetingID,
                               discuss: { push(.newDiscussion(a.text, a.project.map { DiscussionScope.project($0).raw } ?? DiscussionScope.all.raw)) })
                    }
                }
            } right: {
                DeskCard(title: "OPEN WITH THESE PEOPLE") {
                    if prep.open.isEmpty { Text("Nothing open.").font(Theme.callout).foregroundStyle(Theme.inkSecondary) }
                    ForEach(prep.open, id: \.item.id) { o in
                        if let m = store.meeting(o.meetingID) { ActionRow(item: o.item, meeting: m, showSource: true) }
                    }
                }
                if !prep.terms.isEmpty {
                    DeskCard(title: "TERMS THAT MAY COME UP") {
                        ForEach(prep.terms) { t in
                            VStack(alignment: .leading, spacing: 1) {
                                Text(t.term).font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.ink)
                                Text(t.meaning).font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                            }
                        }
                    }
                }
            }
            Text("Built on this device from past meetings, status pages and your calendar. Nothing is sent until you record or discuss.")
                .font(Theme.caption).foregroundStyle(Theme.inkSecondary)
        }
    }
}

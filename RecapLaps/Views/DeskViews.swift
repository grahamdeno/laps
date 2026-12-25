import SwiftUI

/// The iPad and Mac desk (0.8.5): the iPhone captures meetings; iPad and Mac are for working
/// through what they produced, deciding, finding the next thing to do and reporting. A sidebar of sections, each
/// with its own screen; ⌘1 to ⌘9 switch between them. Recording is one button away.
enum DeskSection: String, CaseIterable, Identifiable {
    case today, inbox, actions, projects, questions, discussions, reports, meetings, jira
    var id: String { rawValue }

    var title: String {
        switch self {
        case .today: return "Today"
        case .inbox: return "Inbox"
        case .actions: return "Actions"
        case .projects: return "Projects"
        case .questions: return "Questions"
        case .discussions: return "Discussions"
        case .reports: return "Reports"
        case .meetings: return "Meetings"
        case .jira: return "Jira"
        }
    }

    var symbol: String {
        switch self {
        case .today: return "sun.max"
        case .inbox: return "tray.and.arrow.down"
        case .actions: return "checklist"
        case .projects: return "square.grid.2x2"
        case .questions: return "questionmark.bubble"
        case .discussions: return "bubble.left.and.bubble.right"
        case .reports: return "doc.plaintext"
        case .meetings: return "calendar"
        case .jira: return "list.bullet.indent"
        }
    }
}

enum DeskRoute: Hashable {
    case meeting(UUID)
    case status(String)
    case discussion(UUID)
    /// A new discussion: the first question (may be empty) and the scope's raw value.
    case newDiscussion(String, String)
    case archived
    case deleted
    /// Jira (0.9): an item, the overview of a project ("" for the first), and Send to Jira.
    case jiraItem(String)
    case jiraProject(String)
    case jiraSend
}

struct DeskView: View {
    let record: () -> Void
    let follow: () -> Void
    let settings: () -> Void
    @EnvironmentObject private var store: MeetingStore
    @AppStorage("deskSection") private var selection = DeskSection.today.rawValue
    @State private var path = NavigationPath()
    @StateObject private var jira = JiraChat()
    /// Whether the sidebar shows. Kept here so there is always a button to bring it back (0.9.8).
    @State private var columns: NavigationSplitViewVisibility = .automatic
    private var sidebarHidden: Bool { columns == .detailOnly }

    var body: some View {
        NavigationSplitView(columnVisibility: $columns) {
            sidebar
                .navigationSplitViewColumnWidth(min: 210, ideal: 240, max: 300)
                #if os(iOS)
                .toolbar(removing: .sidebarToggle)
                #endif
        } detail: {
            NavigationStack(path: $path) {
                detail
                    .navigationDestination(for: DeskRoute.self) { route in
                        switch route {
                        case .meeting(let id): MeetingDetailView(meetingID: id)
                        case .status(let name): ProjectStatusView(name: name)
                        case .discussion(let id):
                            if let d = store.discussions.first(where: { $0.id == id }) { DiscussionView(discussion: d) }
                        case .newDiscussion(let q, let scope): DiscussionView(start: q, scope: DiscussionScope(raw: scope))
                        case .archived: MeetingListView(kind: .archived)
                        case .deleted: MeetingListView(kind: .deleted)
                        case .jiraItem(let key): JiraItemView(key: key, push: push)
                        case .jiraProject(let p): DeskJiraView(push: push, initialProject: p)
                        case .jiraSend: JiraSendView(push: push)
                        }
                    }
                    .navigationDestination(for: HomeView.Route.self) { route in
                        if case .meeting(let id) = route { MeetingDetailView(meetingID: id) }
                    }
            }
            .id(selection)
            // Talk it through sits beside whatever Jira screen is open (0.9).
            .inspector(isPresented: $jira.visible) {
                JiraChatPanel().inspectorColumnWidth(min: 320, ideal: 380, max: 520)
            }
            .toolbar {
                #if os(iOS)
                // Our own button, always here: the system's went away with the sidebar (0.9.8).
                ToolbarItem(placement: .topBarLeading) {
                    if sidebarHidden { sidebarButton }
                }
                #endif
                // Record is in reach with the sidebar hidden too (Fable, 0.8.5). While the sidebar shows, its own
                // Record button is the only one, so it can't be taken for the microphone that talks to Jonas (0.9.8).
                ToolbarItem(placement: .primaryAction) {
                    if sidebarHidden {
                        Button(action: record) { Label("Record", systemImage: "record.circle") }
                            .accessibilityHint("Starts listening at once")
                    }
                }
            }
        }
        #if os(iOS)
        // Say plainly whether the sidebar shows, so the button above always knows: beside the page on a wide window,
        // hidden on a narrow one.
        .background {
            GeometryReader { geo in
                Color.clear.onAppear { if columns == .automatic { columns = geo.size.width >= 1000 ? .all : .detailOnly } }
            }
        }
        #endif
        .environmentObject(jira)
        .onAppear { jira.open = { key in path.append(DeskRoute.jiraItem(key)) } }
        // A change nobody can see any more is a no (0.9.6).
        .onDisappear { jira.decide(false) }
        .overlay(alignment: .bottom) { PutAsideUndo().padding(.horizontal, 16).padding(.bottom, 12).frame(maxWidth: 520) }
        .background {
            // ⌘1 to ⌘9 switch sections, ⇧⌘R records, ⌘, opens Settings, whether or not the sidebar shows.
            ForEach(Array(DeskSection.allCases.enumerated()), id: \.offset) { i, s in
                Button("") { go(s) }
                    .keyboardShortcut(KeyEquivalent(Character("\(i + 1)")), modifiers: .command)
                    .opacity(0).frame(width: 0, height: 0).accessibilityHidden(true)
            }
            Button("", action: record).keyboardShortcut("r", modifiers: [.command, .shift])
                .opacity(0).frame(width: 0, height: 0).accessibilityHidden(true)
            Button("", action: settings).keyboardShortcut(",", modifiers: .command)
                .opacity(0).frame(width: 0, height: 0).accessibilityHidden(true)
        }
    }

    #if os(iOS)
    private var sidebarButton: some View {
        Button { withAnimation { columns = sidebarHidden ? .all : .detailOnly } } label: { Image(systemName: "sidebar.leading") }
            .accessibilityLabel(sidebarHidden ? "Show sidebar" : "Hide sidebar")
    }
    #endif

    private func push(_ r: DeskRoute) { path.append(r) }
    private func go(_ s: DeskSection) { select(s.rawValue) }
    /// Clears the old screen's path in the same change, so a route can't be rebuilt and sent twice (Fable, 0.8.5).
    private func select(_ v: String) {
        guard v != selection else { return }
        path = NavigationPath()
        selection = v
    }

    // MARK: Sidebar

    private var inboxCount: Int {
        Inbox.needYou(Inbox.sections(Inbox.groups(meetings: store.keptMeetings, projects: store.projects, glossary: store.glossary,
                                                  decided: Set(store.ranking.decided), jira: store.jiraNudges)))
    }

    private var sidebar: some View {
        List(selection: Binding<String?>(get: { selection }, set: { if let v = $0 { select(v) } })) {
            Section {
                ForEach(DeskSection.allCases) { s in
                    Label(s.title, systemImage: s.symbol)
                        .badge(s == .inbox ? inboxCount : 0)
                        .tag(s.rawValue)
                }
            }
            if !store.projects.isEmpty {
                Section {
                    ForEach(store.projects.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }) { p in
                        Label { Text(p.name) } icon: {
                            Image(systemName: p.level.symbol).foregroundStyle(DeskStyle.color(p.level))
                        }
                        .tag("project:" + p.name)
                        .accessibilityLabel("\(p.name), \(p.level.words)")
                    }
                } header: { Text("PROJECTS").sectionLabel() }
            }
        }
        .navigationTitle("Jonas")
        .scrollContentBackground(.hidden)
        .background(Theme.surface)
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 8) {
                Button(action: record) {
                    Label("Record", systemImage: "record.circle")
                        .font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.onAccent)
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(Theme.accent))
                        .platinumRail(cornerRadius: Theme.Radius.control)
                }
                .buttonStyle(.plain)
                .accessibilityHint("Starts listening at once")
                Button(action: follow) {
                    Label("Follow iPhone", systemImage: "ipad.and.iphone")
                        .font(Theme.callout).foregroundStyle(Theme.ink)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(Theme.surfaceRaised))
                }
                .buttonStyle(.plain)
            }
            .padding(12)
            .background(Theme.surface)
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button(action: settings) { Image(systemName: "gearshape") }
                    .accessibilityLabel("Settings")
            }
            #if os(iOS)
            ToolbarItem(placement: .primaryAction) { sidebarButton }
            #endif
        }
    }

    // MARK: Detail

    @ViewBuilder private var detail: some View {
        if selection.hasPrefix("project:") {
            DeskProjectPage(name: String(selection.dropFirst(8)), push: push)
        } else {
            switch DeskSection(rawValue: selection) ?? .today {
            case .today: DeskTodayView(go: go, openProject: { select("project:" + $0) }, push: push, record: record)
            case .inbox: DeskInboxView(push: push)
            case .actions: ActionItemsView()
            case .projects: DeskProjectsView(open: { select("project:" + $0) })
            case .questions: DeskQuestionsView(push: push)
            case .discussions: DeskDiscussionsView()
            case .reports: DeskReportsView()
            case .meetings: DeskMeetingsView(push: push, record: record)
            case .jira: DeskJiraView(push: push)
            }
        }
    }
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
        VStack(alignment: .leading, spacing: 8) {
            if title != nil || trailing != nil {
                HStack {
                    if let title { Text(title).sectionLabel() }
                    Spacer()
                    if let trailing { trailing }
                }
            }
            content
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).fill(Theme.surface))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 0.5))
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
                VStack(alignment: .leading, spacing: 16) { left }.frame(minWidth: 380, maxWidth: .infinity, alignment: .topLeading)
                VStack(alignment: .leading, spacing: 16) { right }.frame(width: rightWidth, alignment: .topLeading)
            }
            VStack(alignment: .leading, spacing: 16) { left; right }
        }
    }
}

private func deskTitle(_ title: String, _ sub: String? = nil) -> some View {
    VStack(alignment: .leading, spacing: 2) {
        Text(title).font(Theme.title()).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
        if let sub { Text(sub).font(Theme.callout).foregroundStyle(Theme.inkSecondary) }
    }
}

private func linkButton(_ title: String, action: @escaping () -> Void) -> some View {
    Button(action: action) { Text(title).font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.accentText) }
        .buttonStyle(.plain)
        .frame(minHeight: 44)
        .accessibilityLabel(title.replacingOccurrences(of: " ›", with: ""))
}

// MARK: Today

struct DeskTodayView: View {
    let go: (DeskSection) -> Void
    let openProject: (String) -> Void
    let push: (DeskRoute) -> Void
    let record: () -> Void
    @EnvironmentObject private var store: MeetingStore

    var body: some View {
        let r = RankedActions(store: store, mineOnly: false)
        let mine = r.list.filter { r.rows[$0]?.item.mine == true }
        let top = Array((mine.isEmpty ? r.list : mine).prefix(3))
        let changes = DeskToday.changes(projects: store.projects, meetings: store.keptMeetings)
        let inbox = Inbox.sections(Inbox.groups(meetings: store.keptMeetings, projects: store.projects, glossary: store.glossary,
                                                decided: Set(store.ranking.decided), jira: store.jiraNudges))
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                deskTitle("Today", Date().formatted(.dateTime.weekday(.wide).month(.wide).day()))
                if Keychain.readAPIKey() == nil {
                    Label("Add your Claude key in Settings to get briefs, summaries and discussions. Transcription works without it.", systemImage: "key")
                        .font(Theme.callout).foregroundStyle(Theme.ink).glassCard(highlight: Theme.accentText)
                }
                DeskColumns {
                    DeskCard(title: "TOP 3 TODAY", trailing: AnyView(linkButton("All actions ›") { go(.actions) })) {
                        if top.isEmpty {
                            Text("No open actions. Claude lists them when it writes a meeting's summary.")
                                .font(Theme.callout).foregroundStyle(Theme.inkSecondary)
                        }
                        ForEach(Array(top.enumerated()), id: \.element) { i, id in
                            if let row = r.rows[id] {
                                HStack(alignment: .top, spacing: 8) {
                                    Text("\(i + 1)").font(Theme.heading()).foregroundStyle(Theme.accentText)
                                        .frame(minWidth: 22, alignment: .leading).padding(.top, 12)
                                    ActionRow(item: row.item, meeting: row.meeting, showSource: true,
                                              reason: ActionRank.reason(row.input), size: row.input.size)
                                }
                                if i < top.count - 1 { Divider().overlay(Theme.hairline) }
                            }
                        }
                    }
                    DeskCard(title: "SINCE YESTERDAY") {
                        if changes.isEmpty {
                            Text("Nothing moved. Status changes, decisions, overdue items and report gaps show here.")
                                .font(Theme.callout).foregroundStyle(Theme.inkSecondary)
                        }
                        ForEach(changes.prefix(8)) { c in
                            Button { if let p = c.project { openProject(p) } else { go(.actions) } } label: {
                                HStack(alignment: .top, spacing: 10) {
                                    Image(systemName: symbol(c.kind)).foregroundStyle(color(c.kind)).frame(width: 20)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(c.title).font(Theme.callout).foregroundStyle(Theme.ink).multilineTextAlignment(.leading)
                                        Text(c.detail).font(Theme.caption).foregroundStyle(Theme.inkSecondary).lineLimit(2)
                                            .multilineTextAlignment(.leading)
                                    }
                                    Spacer(minLength: 0)
                                }
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    if !store.jira.isEmpty || !store.jira.emptyProjects.isEmpty {
                        JiraAdviceCard(push: push, openJira: { go(.jira) })
                    }
                } right: {
                    TimelineView(.periodic(from: .now, by: 60)) { ctx in
                        if let next = CalendarReminders.shared.upcomingMeeting(now: ctx.date) {
                            DeskCard(title: NextMeetingCard.when(next, now: ctx.date).uppercased()) {
                                Text(next.title).font(Theme.heading()).foregroundStyle(Theme.ink)
                                Text(NextMeetingCard.detail(next)).font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                                HStack(spacing: 8) {
                                    Button { go(.meetings) } label: { Text("Open prep") }.buttonStyle(PrimaryButtonStyle())
                                    Button(action: record) { Text("Record") }.buttonStyle(SecondaryButtonStyle())
                                }
                            }
                        }
                    }
                    DeskCard(title: "INBOX · \(Inbox.needYou(inbox)) NEED YOU", trailing: AnyView(linkButton("Open ›") { go(.inbox) })) {
                        if inbox.isEmpty {
                            Text("Nothing waiting. Everything your meetings produced has a place.")
                                .font(Theme.callout).foregroundStyle(Theme.inkSecondary)
                        } else {
                            ForEach(inbox) { g in
                                Text("\(g.title): \(g.entries.count)").font(Theme.callout).foregroundStyle(Theme.ink)
                            }
                        }
                    }
                    DeskCard(title: "DISCUSSIONS", trailing: AnyView(linkButton("New ›") { push(.newDiscussion("", "all")) })) {
                        if store.askDiscussions.isEmpty {
                            Text("Ask your meetings anything; follow-ups keep the thread.").font(Theme.callout).foregroundStyle(Theme.inkSecondary)
                        }
                        ForEach(store.askDiscussions.prefix(3)) { d in
                            Button { push(.discussion(d.id)) } label: {
                                Text(d.title).font(Theme.callout).foregroundStyle(Theme.ink).lineLimit(2)
                                    .multilineTextAlignment(.leading)
                                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                // Every project's risks, red first, so unhandled ones stand out (0.9.2).
                RiskPortfolio(projects: store.projects, open: openProject)
            }
            .padding(24)
        }
        .screenBackground()
        .deskPageTitle("Today")
    }

    private func symbol(_ k: DeskToday.Change.Kind) -> String {
        switch k {
        case .status(let l): return l.symbol
        case .overdue: return "exclamationmark.triangle.fill"
        case .gap: return "questionmark.circle"
        case .decided: return "checkmark.seal"
        }
    }

    private func color(_ k: DeskToday.Change.Kind) -> Color {
        switch k {
        case .status(let l): return DeskStyle.color(l)
        case .overdue: return Theme.warning
        case .gap: return Theme.inkSecondary
        case .decided: return Theme.live
        }
    }
}

// MARK: Inbox

/// Everything meetings produced that needs a decision, one at a time, with a key for each choice.
///
/// Keys (0.9.2 fix: ⏎ M N E worked only sometimes). One handler on the whole Inbox reads every key,
/// whatever has focus, so nothing else takes them first:
/// - The list used to be a `List`: once clicked it held focus, and it took Return (open) and letters (jump to a row
///   starting with that letter) before the buttons' shortcuts saw them.
/// - Each shortcut sat inside `FlowButtons`, which builds its buttons twice (a row and a column, to see which fits),
///   so every key was registered twice and could go to the copy that isn't shown.
/// - Letters were matched exactly, so Caps Lock or Shift stopped them.
/// - After the edit sheet closed, nothing had focus.
struct DeskInboxView: View {
    let push: (DeskRoute) -> Void
    @EnvironmentObject private var store: MeetingStore
    @State private var selected: String?
    @State private var editing: EditTarget?
    /// Folded sections the user opened, for as long as the Inbox is on screen.
    @State private var opened: Set<String> = []
    @FocusState private var keysFocused: Bool

    struct EditTarget: Identifiable { var id: UUID { item.id }; let item: ActionItem; let meetingID: UUID }

    private var sections: [Inbox.Section] {
        Inbox.sections(Inbox.groups(meetings: store.keptMeetings, projects: store.projects, glossary: store.glossary,
                                    decided: Set(store.ranking.decided), jira: store.jiraNudges))
    }

    private func isOpen(_ s: Inbox.Section) -> Bool { !s.foldable || opened.contains(s.id) }

    var body: some View {
        let all = sections
        // The keys move through what shows; a folded section is passed over until it's opened.
        let flat = all.filter(isOpen).flatMap(\.entries)
        let need = Inbox.needYou(all)
        let current = flat.first(where: { $0.id == selected }) ?? flat.first
        HStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        deskTitle("Inbox", all.isEmpty ? "Nothing to decide" : need == 0 ? "Nothing needs you now. The rest can wait."
                                    : "\(need) \(need == 1 ? "needs" : "need") you. The rest can wait.")
                        ForEach(all) { s in section(s, current: current?.id) }
                    }
                    .padding(20)
                }
                .onChange(of: selected) { _, id in if let id { withAnimation { proxy.scrollTo(id) } } }
            }
            .frame(minWidth: 300, idealWidth: 400, maxWidth: 460)
            Rectangle().fill(Theme.hairline).frame(width: 0.5)
            ScrollView {
                Group {
                    if let e = current {
                        detail(e, index: (flat.firstIndex(of: e) ?? 0) + 1, of: flat.count, next: next(after: e, in: flat))
                    } else {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(all.isEmpty ? "All decided" : "Nothing needs you").font(Theme.title()).foregroundStyle(Theme.ink)
                            Text(all.isEmpty ? "Every action and status change from your recent meetings has a place. New ones arrive here after each summary."
                                    : "Open a section on the left to go through the rest.")
                                .font(Theme.callout).foregroundStyle(Theme.inkSecondary)
                        }
                    }
                }
                .padding(24)
                .frame(maxWidth: 720, alignment: .leading)
            }
            .frame(maxWidth: .infinity)
        }
        // A click anywhere in the Inbox gives the keys back to it (the sidebar list would otherwise keep them).
        .simultaneousGesture(TapGesture().onEnded { keysFocused = true })
        .focusable()
        .focusEffectDisabled()
        .focused($keysFocused)
        .defaultFocus($keysFocused, true)
        .onKeyPress(phases: .down) { press in
            // ⌘, ⌃ and ⌥ combinations belong to the menus, not to the Inbox (Fable review).
            guard press.modifiers.isDisjoint(with: [.command, .control, .option]) else { return .ignored }
            guard editing == nil, let key = InboxKey(characters: press.characters, key: press.key) else { return .ignored }
            return handle(key, flat: flat) ? .handled : .ignored
        }
        .screenBackground()
        .deskPageTitle("Inbox")
        .onAppear { if selected == nil { selected = flat.first?.id } }
        // A moment after arriving, so the sidebar list the user just clicked lets go of the keyboard (Fable review).
        .task {
            try? await Task.sleep(nanoseconds: 80_000_000)
            keysFocused = true
        }
        .onChange(of: flat.count) { _, _ in keysFocused = true }
        .onChange(of: editing == nil) { _, closed in if closed { keysFocused = true } }
        .disabled(editing != nil)
        .sheet(item: $editing) { t in ActionEditSheet(item: t.item, meetingID: t.meetingID).environmentObject(store).sheetStyle() }
    }

    @ViewBuilder private func section(_ s: Inbox.Section, current: String?) -> some View {
        let count = s.entries.count
        let words = "\(s.title.uppercased()) · \(count)\(s.kind == .projects ? (count == 1 ? " PROJECT" : " PROJECTS") : "")"
        VStack(alignment: .leading, spacing: 8) {
            if s.foldable {
                Button {
                    if opened.contains(s.id) { opened.remove(s.id) } else { opened.insert(s.id) }
                    keysFocused = true
                } label: {
                    HStack {
                        Text(words).sectionLabel()
                        Spacer()
                        Image(systemName: isOpen(s) ? "chevron.down" : "chevron.right").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(s.title), \(count)")
                .accessibilityValue(isOpen(s) ? "Open" : "Folded")
            } else {
                Text(words).sectionLabel().accessibilityAddTraits(.isHeader)
            }
            if isOpen(s) {
                ForEach(s.groups) { g in
                    if !g.title.isEmpty {
                        Text(g.title + (g.date.map { " · " + $0.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()) } ?? ""))
                            .font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.inkSecondary)
                            .padding(.top, 4)
                    }
                    // Lazy, so a long list of ideas draws only what shows.
                    LazyVStack(spacing: 0) {
                        ForEach(g.entries) { e in
                            row(e, isCurrent: e.id == current).id(e.id)
                            if e.id != g.entries.last?.id { Rectangle().fill(Theme.hairline).frame(height: 0.5) }
                        }
                    }
                    .background(Theme.surface)
                    .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 0.5))
                }
            }
        }
    }

    /// The small line under an entry: where it came from, who has it, when it's due.
    private func subline(_ e: Inbox.Entry) -> String? {
        switch e {
        case .action(let mid, let a):
            if a.isMaybe { return nil }   // its meeting is the heading above
            let m = store.meeting(mid)
            return [a.mine == true ? nil : a.owner, m?.title, a.due].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
        case .project(_, let changes): return Inbox.changeLine(changes)
        case .jira(let n): return n.problem
        case .status, .term: return nil
        }
    }

    private func row(_ e: Inbox.Entry, isCurrent: Bool) -> some View {
        Button {
            selected = e.id
            keysFocused = true
        } label: {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title(e)).font(Theme.callout).foregroundStyle(Theme.ink).lineLimit(3).multilineTextAlignment(.leading)
                    if let line = subline(e), !line.isEmpty {
                        Text(line).font(Theme.caption).foregroundStyle(Theme.inkSecondary).lineLimit(2).multilineTextAlignment(.leading)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if case .project(_, let changes) = e {
                    Text("\(changes.count)").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                        .accessibilityLabel(changes.count == 1 ? "1 change" : "\(changes.count) changes")
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .frame(minHeight: 48)
            .background(isCurrent ? Theme.hairline : Theme.surface)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
    }

    private func title(_ e: Inbox.Entry) -> String {
        if case .jira(let n) = e { return "\(n.key) \(n.summary)" }
        return e.text
    }

    private func next(after e: Inbox.Entry, in flat: [Inbox.Entry]) -> String? {
        guard let i = flat.firstIndex(of: e) else { return nil }
        if i + 1 < flat.count { return flat[i + 1].id }
        return i > 0 ? flat[i - 1].id : nil
    }

    /// One key on the entry showing. Returns false when the key means nothing for it.
    private func handle(_ key: InboxKey, flat: [Inbox.Entry]) -> Bool {
        guard let e = flat.first(where: { $0.id == selected }) ?? flat.first else { return false }
        let i = flat.firstIndex(of: e) ?? 0
        switch key {
        case .up:
            guard i > 0 else { return true }
            selected = flat[i - 1].id
            return true
        case .down:
            guard i + 1 < flat.count else { return true }
            selected = flat[i + 1].id
            return true
        default:
            return perform(key, on: e, next: next(after: e, in: flat))
        }
    }

    /// What each choice does; the buttons and the keys both come here.
    @discardableResult
    private func perform(_ key: InboxKey, on e: Inbox.Entry, next: String?) -> Bool {
        switch (e, key) {
        case (.action(_, let a), .keep):
            store.decide([a.id], label: "Kept: \(a.text)")
        case (.action(let mid, let a), .done):
            // Already finished by the time it's reviewed: ticked done, with the usual Undo.
            store.setAction(meetingID: mid, actionID: a.id, done: true)
            store.decide([a.id], label: "Done: \(a.text)")
            Platform.announce("Done")
        case (.action(let mid, let a), .maybe):
            store.updateAction(meetingID: mid, actionID: a.id, label: a.isMaybe ? "Moved to Actions" : "Moved to Maybe") {
                $0.kind = a.isMaybe ? "action" : "maybe"
            }
            store.decide([a.id], label: "Decided")
        case (.action(let mid, let a), .mine):
            store.updateAction(meetingID: mid, actionID: a.id, label: a.mine == true ? "Not mine" : "This is mine") {
                $0.mine = !(a.mine == true)
            }
            store.decide([a.id], label: "Decided")
        case (.action(let mid, let a), .notAction):
            store.dismissAction(meetingID: mid, actionID: a.id, reason: "discussion")
        case (.action(let mid, let a), .edit):
            editing = EditTarget(item: a, meetingID: mid)
            return true   // stays on this one
        case (.project(let name, let changes), .keep):
            guard let page = store.project(named: name) else { return false }
            let ids = Self.together(changes, on: page)
            guard !ids.isEmpty else { return false }
            store.confirmAll(page, only: ids)
            Platform.announce("\(ids.count) confirmed")
            // A status the user set themselves still waits for its own answer: stay on the project.
            if ids.count < changes.count { keysFocused = true; return true }
        case (.status(let p, let prop), .keep):
            act(p, prop, confirm: true)
        case (.status(let p, let prop), .notAction):
            act(p, prop, confirm: false)
        case (.term(let t), .keep):
            store.changeGlossary("Checked \(t.term)", store.glossary.map { g -> GlossaryTerm in
                var x = g
                if x.id == t.id { x.checked = true }
                return x
            })
        case (.term(let t), .notAction):
            store.changeGlossary("Removed \(t.term)", store.glossary.filter { $0.id != t.id })
        case (.jira(let n), .keep):
            // The question goes where it will be asked: the project's questions, or the clipboard when it has no page.
            if let page = n.page {
                store.addQuestion(n.question, toProject: page)
                Platform.announce("Added to \(page) questions")
            } else {
                Platform.pasteboardString = n.question
                Platform.announce("Question copied")
            }
            store.jiraSnooze(n.id)
        case (.jira(let n), .notAction):
            store.jiraSnooze(n.id)
        case (.jira(let n), .edit):
            push(.jiraItem(n.key))
            return true
        default:
            return false
        }
        selected = next
        keysFocused = true
        return true
    }

    @ViewBuilder private func detail(_ e: Inbox.Entry, index: Int, of total: Int, next: String?) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("\(heading(e)) · \(index) OF \(total)").sectionLabel()
            switch e {
            case .action(let mid, let a):
                actionDetail(e, a, meetingID: mid, next: next)
            case .status(let p, let prop):
                statusDetail(e, project: p, prop, next: next)
            case .term(let t):
                termDetail(e, t, next: next)
            case .jira(let n):
                jiraDetail(e, n, next: next)
            case .project(let name, let changes):
                projectDetail(e, name: name, changes, next: next)
            }
            Text("↑ ↓ to move · every choice can be undone").font(Theme.caption).foregroundStyle(Theme.inkFaint)
        }
    }

    private func heading(_ e: Inbox.Entry) -> String {
        switch e {
        case .action(_, let a): return a.isMaybe ? "MAYBE" : a.mine == true ? "YOUR ACTION" : "ACTION"
        case .project: return "PROJECT CHANGES"
        default: return e.kindWords
        }
    }

    /// What "Looks right: all" covers. When the user set the status themselves, the AI's idea of it is left for its own
    /// tap, so one button never replaces their choice (0.9.8).
    nonisolated static func together(_ changes: [ProjectStatus.Proposal], on page: ProjectStatus?) -> Set<UUID> {
        Set(changes.filter { !($0.action == .status && page?.levelSetByUser == true) }.map(\.id))
    }

    private func projectDetail(_ e: Inbox.Entry, name: String, _ changes: [ProjectStatus.Proposal], next: String?) -> some View {
        let page = store.project(named: name)
        let all = Self.together(changes, on: page).count
        return VStack(alignment: .leading, spacing: 14) {
            Text(name).font(Theme.title()).foregroundStyle(Theme.ink)
            if let from = changes.first {
                let meetings = Set(changes.map(\.meetingID)).count
                Text(meetings == 1 ? "\(from.meetingTitle), \(from.date.formatted(date: .abbreviated, time: .omitted))" : "From \(meetings) meetings")
                    .font(Theme.caption).foregroundStyle(Theme.inkSecondary)
            }
            if all > 1 {
                Button { perform(.keep, on: e, next: next) } label: { Text("Looks right: all \(all)  ⏎").accessibilityLabel("Looks right: all \(all)") }
                    .buttonStyle(PrimaryButtonStyle())
            }
            DeskCard {
                ForEach(changes) { p in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(p.label).font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.inkSecondary)
                        Text(p.text).font(Theme.callout).foregroundStyle(Theme.ink)
                        if let h = p.heard, !h.isEmpty {
                            Text("\u{201C}\(h)\u{201D}").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                        }
                        if p.action == .status, page?.levelSetByUser == true {
                            Text("You set this project's status yourself. Looks right uses the AI's instead.")
                                .font(Theme.caption).foregroundStyle(Theme.warning)
                        }
                        HStack(spacing: 8) {
                            Button("Looks right") { answer(name, p, confirm: true, last: changes.count == 1, next: next) }
                                .buttonStyle(SmallButtonStyle(primary: false))
                                .accessibilityLabel("Looks right: \(p.text)")
                            Button("Not right") { answer(name, p, confirm: false, last: changes.count == 1, next: next) }
                                .buttonStyle(SmallButtonStyle(primary: false))
                                .accessibilityLabel("Not right: \(p.text)")
                        }
                    }
                    .padding(.vertical, 6)
                    if p.id != changes.last?.id { Rectangle().fill(Theme.hairline).frame(height: 0.5) }
                }
            }
        }
    }

    /// One line of a project's changes. The project stays open until its last line is answered.
    private func answer(_ name: String, _ p: ProjectStatus.Proposal, confirm: Bool, last: Bool, next: String?) {
        act(name, p, confirm: confirm)
        if last { selected = next }
        keysFocused = true
    }

    private func actionDetail(_ e: Inbox.Entry, _ a: ActionItem, meetingID: UUID, next: String?) -> some View {
        let m = store.meeting(meetingID)
        let r = RankedActions(store: store, mineOnly: false)
        let due = m.flatMap { ActionDue.date(from: a.due, meetingDate: $0.startedAt) }
        return VStack(alignment: .leading, spacing: 14) {
            Text(a.text).font(Theme.title()).foregroundStyle(Theme.ink).textSelection(.enabled)
            HStack(spacing: 8) {
                DueBadge(due: due)
                Text((ActionSize(words: a.size) ?? ActionSize.guess(a.text)).words).font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                Text(a.mine == true ? "Yours" : "Owner: \(a.owner ?? "unknown")").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
            }
            if let m {
                DeskCard(title: "FROM") {
                    Button { push(.meeting(m.id)) } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(m.title).font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.ink)
                            Text(m.startedAt.formatted(date: .abbreviated, time: .shortened)).font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                        }
                        .frame(minHeight: 44, alignment: .leading)
                    }
                    .buttonStyle(.plain)
                }
            }
            if let m { SaidNearby(meeting: m, text: a.originalText ?? a.text).id(a.id) }
            if let row = r.rows[a.id], r.list.contains(a.id) {
                DeskCard(title: "WHERE IT GOES") {
                    Text("Ranked \(r.listRank(a.id)) of \(r.list.count) · \(r.quadrant(a.id).words)").font(Theme.callout).foregroundStyle(Theme.ink)
                    Text(ActionRank.reason(row.input)).font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                }
            } else if a.isMaybe {
                DeskCard(title: "WHERE IT GOES") {
                    Text("Maybe: an idea nobody took on. Keep it there, or move it to Actions.").font(Theme.callout).foregroundStyle(Theme.ink)
                }
            }
            // Two even columns: every choice is as easy to hit as the next (0.9.8).
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible())], spacing: 10) {
                Button { perform(.keep, on: e, next: next) } label: { Text("Keep  ⏎").frame(maxWidth: .infinity).accessibilityLabel("Keep") }
                    .buttonStyle(PrimaryButtonStyle())
                Button { perform(.done, on: e, next: next) } label: { Text("Done  D").accessibilityLabel("Done") }
                    .buttonStyle(SecondaryButtonStyle())
                Button { perform(.maybe, on: e, next: next) } label: {
                    Text(a.isMaybe ? "To Actions  M" : "Maybe  M").accessibilityLabel(a.isMaybe ? "To Actions" : "Maybe")
                }
                .buttonStyle(SecondaryButtonStyle())
                Button { perform(.mine, on: e, next: next) } label: {
                    Text(a.mine == true ? "Not mine  N" : "Mine  N").accessibilityLabel(a.mine == true ? "Not mine" : "Mine")
                }
                .buttonStyle(SecondaryButtonStyle())
                Button { perform(.notAction, on: e, next: next) } label: { Text("Not an action  X").accessibilityLabel("Not an action") }
                    .buttonStyle(SecondaryButtonStyle())
                Button { perform(.edit, on: e, next: next) } label: { Text("Edit  E").accessibilityLabel("Edit") }
                    .buttonStyle(SecondaryButtonStyle())
            }
        }
    }

    private func statusDetail(_ e: Inbox.Entry, project: String, _ p: ProjectStatus.Proposal, next: String?) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(p.label).font(Theme.caption.weight(.bold)).foregroundStyle(Theme.warning)
            Text("\(project): \(p.text)").font(Theme.title()).foregroundStyle(Theme.ink)
            if let h = p.heard {
                DeskCard(title: "HEARD") { Text("\u{201C}\(h)\u{201D}").font(Theme.callout).foregroundStyle(Theme.inkSecondary) }
            }
            Text("\(p.meetingTitle), \(p.date.formatted(date: .abbreviated, time: .omitted))").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
            FlowButtons {
                Button { perform(.keep, on: e, next: next) } label: { Text("Looks right  ⏎").accessibilityLabel("Looks right") }
                    .buttonStyle(PrimaryButtonStyle())
                Button { perform(.notAction, on: e, next: next) } label: { Text("Not right  X").accessibilityLabel("Not right") }
                    .buttonStyle(SecondaryButtonStyle())
            }
        }
    }

    private func act(_ project: String, _ p: ProjectStatus.Proposal, confirm: Bool) {
        guard let s = store.project(named: project) else { return }
        store.changeProject(confirm ? "Confirmed: \(p.text)" : "Put back: \(p.text)", from: s,
                            to: confirm ? StatusBook.confirm(p.id, in: s) : StatusBook.reject(p.id, in: s))
        Platform.announce(confirm ? "Confirmed" : "Put back")
    }

    private func jiraDetail(_ e: Inbox.Entry, _ n: JiraNudge, next: String?) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(n.problem).font(Theme.caption.weight(.bold)).foregroundStyle(Theme.warning)
            Text("\(n.key) \(n.summary)").font(Theme.title()).foregroundStyle(Theme.ink)
            Text(n.detail).font(Theme.callout).foregroundStyle(Theme.inkSecondary)
            DeskCard(title: "ASK") { Text(n.question).font(Theme.callout).foregroundStyle(Theme.ink) }
            FlowButtons {
                Button { perform(.keep, on: e, next: next) } label: {
                    Text(n.page.map { "Add to \($0) questions  ⏎" } ?? "Copy the question  ⏎")
                        .accessibilityLabel(n.page.map { "Add to \($0) questions" } ?? "Copy the question")
                }
                .buttonStyle(PrimaryButtonStyle())
                Button { perform(.notAction, on: e, next: next) } label: { Text("Not now  X").accessibilityLabel("Not now") }
                    .buttonStyle(SecondaryButtonStyle())
                    .accessibilityHint("Hides this until your next import")
                Button { perform(.edit, on: e, next: next) } label: { Text("Open \(n.key)  E").accessibilityLabel("Open \(n.key)") }
                    .buttonStyle(SecondaryButtonStyle())
            }
        }
    }

    private func termDetail(_ e: Inbox.Entry, _ t: GlossaryTerm, next: String?) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(t.term).font(Theme.title()).foregroundStyle(Theme.ink)
            Text(t.meaning).font(Theme.body).foregroundStyle(Theme.ink)
            if let from = t.addedFrom { Text("Added by Claude · \(from)").font(Theme.caption).foregroundStyle(Theme.inkSecondary) }
            FlowButtons {
                Button { perform(.keep, on: e, next: next) } label: { Text("Looks right  ⏎").accessibilityLabel("Looks right") }
                    .buttonStyle(PrimaryButtonStyle())
                Button { perform(.notAction, on: e, next: next) } label: { Text("Remove  X").accessibilityLabel("Remove") }
                    .buttonStyle(SecondaryButtonStyle())
            }
        }
    }
}

/// The words around where an action seems to have come up, found on the device by its wording (0.9.8). Shows nothing when
/// nothing in the transcript is close enough.
private struct SaidNearby: View {
    let meeting: Meeting
    let text: String
    @State private var lines: [HeardContext.Line] = []

    var body: some View {
        Group {
            if !lines.isEmpty {
                DeskCard(title: "SAID AROUND THEN") {
                    Text(lines.map(\.text).joined(separator: " "))
                        .font(Theme.callout).foregroundStyle(Theme.ink).lineLimit(6).textSelection(.enabled)
                }
            }
        }
        .task {
            let m = meeting, t = text
            lines = await Task.detached { HeardContext.window(m, heard: t, before: 1, after: 1).lines }.value
        }
    }
}

/// The Inbox's keys, read the same with Caps Lock or Shift on.
enum InboxKey: Equatable {
    case keep, done, maybe, mine, notAction, edit, up, down

    init?(characters: String, key: KeyEquivalent) {
        if key == .return || key == .init("\r") || characters == "\r" || characters == "\n" { self = .keep; return }
        if key == .upArrow { self = .up; return }
        if key == .downArrow { self = .down; return }
        switch characters.lowercased() {
        case "d": self = .done
        case "m": self = .maybe
        case "n": self = .mine
        case "x": self = .notAction
        case "e": self = .edit
        default: return nil
        }
    }
}

/// Buttons that wrap onto more lines when there isn't room.
struct FlowButtons<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { content }.fixedSize(horizontal: true, vertical: false)
            VStack(alignment: .leading, spacing: 8) { content }
        }
    }
}

// MARK: Projects

struct DeskProjectsView: View {
    let open: (String) -> Void
    @EnvironmentObject private var store: MeetingStore

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                deskTitle("Projects", store.projects.count == 1 ? "1 status page" : "\(store.projects.count) status pages")
                // Red, yellow, green, grey: every project's risks by ROAM column, most unhandled first (0.9.2).
                RiskPortfolio(projects: store.projects, open: open)
                if store.projects.isEmpty {
                    Text("A project's status page starts after Claude writes the summary of a meeting about it.")
                        .font(Theme.callout).foregroundStyle(Theme.inkSecondary)
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 260), spacing: 16)], alignment: .leading, spacing: 16) {
                    ForEach(store.projects.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }) { p in
                        Button { open(p.name) } label: { card(p) }.buttonStyle(.plain)
                    }
                }
            }
            .padding(24)
        }
        .screenBackground()
        .deskPageTitle("Projects")
    }

    private func card(_ p: ProjectStatus) -> some View {
        let open = DeskProjectPage.actions(for: p.name, store: store).count
        return DeskCard {
            HStack { Text(p.name).font(Theme.heading()).foregroundStyle(Theme.ink); Spacer(); StatusPill(level: p.level) }
            let line = StatusReport.why(p, signals: store.statusSignals(p)) ?? StatusReport.firstSentence(p.note)
            if !line.isEmpty {
                Text(line).font(Theme.callout).foregroundStyle(Theme.inkSecondary).lineLimit(3)
                    .multilineTextAlignment(.leading)
            }
            Text([open == 1 ? "1 open action" : "\(open) open actions",
                  p.openGaps.isEmpty ? nil : "\(p.openGaps.count) can't say yet",
                  p.proposals.isEmpty ? nil : "\(p.proposals.count) to confirm"].compactMap { $0 }.joined(separator: " · "))
                .font(Theme.caption).foregroundStyle(Theme.accentText)
            if !p.open(.risk).isEmpty { RoamBar(status: p, most: RiskBoard.mostOpen(store.projects)) }
        }
        .frame(minHeight: 140, alignment: .top)
    }
}

/// One project as a working page: status and gaps, open actions in ranked order, decisions, and its meetings.
struct DeskProjectPage: View {
    let name: String
    let push: (DeskRoute) -> Void
    @EnvironmentObject private var store: MeetingStore
    @State private var showReport = false
    @State private var showConfirm = false
    @State private var showSnapshot = false

    /// Open actions from this project's meetings, in the ranked order.
    @MainActor static func actions(for name: String, store: MeetingStore) -> [RankedActions.Row] {
        let r = RankedActions(store: store, mineOnly: false)
        // By each action's own project (the user can move one, 0.9.2), else its meeting's.
        let page = store.project(named: name)
        return r.list.compactMap { r.rows[$0] }.filter { row in
            row.item.counts(toward: name, in: row.meeting)
                || (page.map { p in row.item.projects(in: row.meeting).contains { p.matches($0) } } ?? false)
        }
    }

    var body: some View {
        let page = store.project(named: name)
        let meetings = DiscussionScope.project(name).meetings(store.keptMeetings).sorted { $0.startedAt > $1.startedAt }
        let acts = Self.actions(for: name, store: store)
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .bottom) {
                    deskTitle(page?.name ?? name, page.map { p in p.aliases.isEmpty ? (meetings.count == 1 ? "1 meeting" : "\(meetings.count) meetings") : "Also called \(p.aliases.joined(separator: ", "))" })
                    Spacer()
                    Button { showSnapshot = true } label: { Text("Snapshot") }
                        .buttonStyle(SecondaryButtonStyle()).fixedSize()
                        .disabled(page == nil)
                        .accessibilityHint("The project on one screen, to show or send.")
                    Button { push(.newDiscussion("", DiscussionScope.project(page?.name ?? name).raw)) } label: { Text("Discuss") }
                        .buttonStyle(SecondaryButtonStyle()).fixedSize()
                    Button { showReport = true } label: { Text("Write report") }
                        .buttonStyle(PrimaryButtonStyle()).fixedSize()
                        .disabled(page == nil)
                }
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: 16) {
                        statusColumn(page).frame(minWidth: 260, maxWidth: .infinity, alignment: .top)
                        actionsColumn(acts).frame(minWidth: 260, maxWidth: .infinity, alignment: .top)
                        decidedColumn(page, meetings).frame(minWidth: 240, maxWidth: .infinity, alignment: .top)
                    }
                    VStack(alignment: .leading, spacing: 16) {
                        statusColumn(page); actionsColumn(acts); decidedColumn(page, meetings)
                    }
                }
            }
            .padding(24)
        }
        .screenBackground()
        .deskPageTitle(page?.name ?? name)
        .sheet(isPresented: $showReport) { StatusReportView(name: name).environmentObject(store).sheetStyle() }
        .sheet(isPresented: $showConfirm) { StatusConfirmView(name: name).environmentObject(store).sheetStyle() }
        .sheet(isPresented: $showSnapshot) { SnapshotView(name: page?.name ?? name).environmentObject(store).sheetStyle() }
    }

    @ViewBuilder private func statusColumn(_ page: ProjectStatus?) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            DeskCard(title: "STATUS") {
                if let p = page {
                    // Level, who set it, why, signals from your records, and Change (0.9.3).
                    StatusCard(status: p, framed: false)
                    let n = StatusBook.confirmedCount(p)
                    Text("\(n.confirmed) of \(n.total) lines confirmed").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                    if !p.proposals.isEmpty {
                        Button { showConfirm = true } label: {
                            Label("\(p.proposals.count) to confirm", systemImage: "checkmark.circle").font(Theme.callout.weight(.semibold))
                        }
                        .foregroundStyle(Theme.accentText).frame(minHeight: 44)
                    }
                    linkButton("Full status page ›") { push(.status(p.name)) }
                } else {
                    Text("No status page yet.").font(Theme.callout).foregroundStyle(Theme.inkSecondary)
                }
            }
            if let p = page { PositionCard(status: p) }
            if let p = page, !p.open(.risk).isEmpty { RiskSection(status: p) }
            if let p = page, !p.openGaps.isEmpty {
                DeskCard(title: "REPORT CAN'T SAY YET") {
                    ForEach(p.openGaps, id: \.self) { g in
                        GapRow(text: g, projects: [p.name], discuss: { push(.newDiscussion(g, DiscussionScope.project(p.name).raw)) })
                    }
                }
            }
        }
    }

    private func actionsColumn(_ acts: [RankedActions.Row]) -> some View {
        DeskCard(title: "OPEN ACTIONS · RANKED") {
            if acts.isEmpty { Text("None open.").font(Theme.callout).foregroundStyle(Theme.inkSecondary) }
            ForEach(Array(acts.prefix(12).enumerated()), id: \.element.id) { i, row in
                HStack(alignment: .top, spacing: 6) {
                    Text("\(i + 1)").font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.accentText)
                        .frame(minWidth: 20, alignment: .leading).padding(.top, 12)
                    ActionRow(item: row.item, meeting: row.meeting, reason: ActionRank.reason(row.input), size: row.input.size)
                }
            }
        }
    }

    @ViewBuilder private func decidedColumn(_ page: ProjectStatus?, _ meetings: [Meeting]) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            if let p = page {
                let decided = p.items.filter { $0.kind == .decision && !$0.closed }.sorted { $0.updatedAt > $1.updatedAt }
                let next = p.open(.milestone)
                // In the order they happen: dated first with their date, then the rest as first heard.
                if !next.isEmpty {
                    list("NEXT", MilestoneOrder.rows(next).map { r in r.due.map { "\(ActionDue.badge($0)) · \(r.item.text)" } ?? r.item.text })
                }
                if !decided.isEmpty { DecisionList(items: Array(decided.prefix(12))) }
            }
            DeskCard(title: "MEETINGS · \(meetings.count)") {
                ForEach(meetings.prefix(10)) { m in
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
            }
        }
    }

    private func list(_ title: String, _ lines: [String]) -> some View {
        DeskCard(title: title) {
            ForEach(lines, id: \.self) { Text($0).font(Theme.callout).foregroundStyle(Theme.ink) }
        }
    }
}

// MARK: Questions

/// What reports can't say yet, by project, and questions suggested in recent meetings that weren't asked.
struct DeskQuestionsView: View {
    let push: (DeskRoute) -> Void
    @EnvironmentObject private var store: MeetingStore

    var body: some View {
        let pages = store.projects.filter { !$0.openGaps.isEmpty }.sorted { $0.name < $1.name }
        let since = Date().addingTimeInterval(-14 * 24 * 3600)
        let recent = store.keptMeetings.filter { $0.startedAt >= since }.sorted { $0.startedAt > $1.startedAt }
            .map { (meeting: $0, questions: Array(MeetingTopics.unasked($0).prefix(5))) }.filter { !$0.questions.isEmpty }
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                deskTitle("Questions", "What your reports can't say yet, and what went unasked")
                if pages.isEmpty && recent.isEmpty {
                    Text("No open questions. Report gaps and unasked questions from your meetings show here.")
                        .font(Theme.callout).foregroundStyle(Theme.inkSecondary)
                }
                ForEach(pages) { p in
                    DeskCard(title: "\(p.name.uppercased()) · REPORT CAN'T SAY YET") {
                        ForEach(p.openGaps, id: \.self) { g in
                            GapRow(text: g, projects: [p.name], discuss: { push(.newDiscussion(g, DiscussionScope.project(p.name).raw)) })
                        }
                    }
                }
                ForEach(recent, id: \.meeting.id) { r in
                    DeskCard(title: "NOT ASKED · \(r.meeting.title.uppercased()), \(r.meeting.startedAt.formatted(.dateTime.month(.abbreviated).day()).uppercased())") {
                        ForEach(r.questions, id: \.self) { q in
                            GapRow(text: q, projects: [], meetingID: r.meeting.id,
                                   discuss: { push(.newDiscussion(q, DiscussionScope.meeting(r.meeting.id).raw)) })
                        }
                    }
                }
            }
            .padding(24)
            .frame(maxWidth: 820, alignment: .leading)
        }
        .screenBackground()
        .deskPageTitle("Questions")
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

// MARK: Reports

/// A report across projects: pick the kind and the projects, read it, edit it, copy it into Teams or email.
struct DeskReportsView: View {
    @EnvironmentObject private var store: MeetingStore
    @State private var format: StatusReport.Format = .weekly
    @AppStorage("reportLeftOut") private var leftOutRaw = ""
    @State private var text = ""
    @State private var edited = false
    @State private var copied = false

    private var leftOut: Set<String> { Set(leftOutRaw.split(separator: "\n").map(String.init)) }
    private var pages: [ProjectStatus] { store.projects.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending } }
    private var chosen: [ProjectStatus] { pages.filter { !leftOut.contains(MeetingLibrary.key($0.name)) } }

    static func compose(_ pages: [ProjectStatus], format: StatusReport.Format, now: Date = Date(),
                        signals: (ProjectStatus) -> [String] = { _ in [] }) -> String {
        guard !pages.isEmpty else { return "" }
        if format == .oneLine { return pages.map { StatusReport.text($0, format: .oneLine, now: now, signals: signals($0)) }.joined(separator: "\n") }
        let week = now.formatted(.dateTime.month(.abbreviated).day())
        let head = format == .leadership ? "Leadership update, week of \(week)" : "Weekly report, week of \(week)"
        return head + "\n\n" + pages.map { StatusReport.text($0, format: format, now: now, signals: signals($0)) }.joined(separator: "\n")
    }

    var body: some View {
        HStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    deskTitle("Reports")
                    Text("KIND").sectionLabel()
                    Picker("Kind", selection: $format) { ForEach(StatusReport.Format.allCases) { Text($0.rawValue).tag($0) } }
                        .pickerStyle(.segmented)
                    Text("PROJECTS").sectionLabel()
                    ForEach(pages) { p in
                        Toggle(isOn: Binding(get: { !leftOut.contains(MeetingLibrary.key(p.name)) }, set: { on in
                            var s = leftOut
                            if on { s.remove(MeetingLibrary.key(p.name)) } else { s.insert(MeetingLibrary.key(p.name)) }
                            leftOutRaw = s.sorted().joined(separator: "\n")
                        })) {
                            HStack { Text(p.name).font(Theme.callout); Spacer(); StatusPill(level: p.level) }
                        }
                        .tint(Theme.switchOn)
                        .frame(minHeight: 44)
                    }
                    Text("Leaving one out is your choice; the app never guesses.").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                }
                .padding(20)
            }
            .frame(minWidth: 280, idealWidth: 320, maxWidth: 360)
            Rectangle().fill(Theme.hairline).frame(width: 0.5)
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Text(edited ? "EDITED · YOUR WORDS" : "WRITTEN ON THIS DEVICE FROM YOUR STATUS PAGES").sectionLabel()
                    Spacer()
                    if edited { Button("Write it again") { rebuild() }.font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.accentText).frame(minHeight: 44) }
                    ShareLink(item: text) { Image(systemName: "square.and.arrow.up").frame(width: 44, height: 44) }
                        .accessibilityLabel("Share report")
                    Button {
                        Platform.pasteboardString = text
                        copied = true
                        Platform.announce("Report copied")
                    } label: { Text(copied ? "Copied" : "Copy") }
                        .buttonStyle(PrimaryButtonStyle()).fixedSize()
                        .keyboardShortcut("c", modifiers: [.command, .shift])
                }
                TextEditor(text: Binding(get: { text }, set: { text = $0; edited = true; copied = false }))
                    .font(Theme.body)
                    .scrollContentBackground(.hidden)
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).fill(Theme.surface))
                    .overlay(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 0.5))
                    .accessibilityLabel("Report text")
                let gaps = chosen.flatMap { p in p.openGaps.map { "\(p.name): \($0)" } }
                if !gaps.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("CAN'T SAY YET · \(gaps.count)").font(Theme.caption.weight(.bold)).foregroundStyle(Theme.warning)
                        ForEach(gaps.prefix(6), id: \.self) { Text($0).font(Theme.caption).foregroundStyle(Theme.ink) }
                        Text("These are on your Questions list.").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(Theme.warning.opacity(0.12)))
                }
            }
            .padding(20)
            .frame(maxWidth: .infinity)
        }
        .screenBackground()
        .deskPageTitle("Reports")
        .onAppear { if text.isEmpty { rebuild() } }
        .onChange(of: format) { _, _ in if !edited { rebuild() } }
        .onChange(of: leftOutRaw) { _, _ in if !edited { rebuild() } }
        .onChange(of: store.projects) { _, _ in if !edited { rebuild() } }
    }

    private func rebuild() {
        text = Self.compose(chosen, format: format, signals: { store.statusSignals($0) })
        edited = false
        copied = false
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

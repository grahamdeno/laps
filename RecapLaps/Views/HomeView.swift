import SwiftUI

struct HomeView: View {
    @EnvironmentObject private var store: MeetingStore
    @State private var showSettings = false
    @ObservedObject private var startRequest = StartRequest.shared
    @State private var session: MeetingSession?
    @State private var hasKey = Keychain.readAPIKey() != nil
    @State private var query = ""
    @State private var undoID: UUID?
    @State private var undoTask: Task<Void, Never>?
    @State private var path = NavigationPath()
    @AppStorage("deskSection") private var deskSection = DeskSection.today.rawValue
    @AppStorage("todayAsList") private var todayAsList = false
    @AppStorage("setupDone") private var setupDone = false
    @AppStorage(NewLayout.key) private var newLayout = NewLayout.byDefault
    @State private var showSetup = false
    @State private var showJoin = false
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    #endif
    /// iPhone records; iPad and Mac usually follow. On iPhone, Follow lives in the menu (0.6).
    private var isPhone: Bool {
        #if os(iOS)
        return sizeClass == .compact
        #else
        return false
        #endif
    }
    /// How the library is arranged: Projects (default), Series, People or By date (0.5).
    @AppStorage("libraryKind") private var libraryKind = MeetingLibrary.Kind.projects.rawValue

    private var kind: MeetingLibrary.Kind { MeetingLibrary.Kind(rawValue: libraryKind) ?? .projects }
    private var shelves: [MeetingLibrary.Shelf] {
        kind == .date ? [] : MeetingLibrary.shelves(store.activeMeetings, kind: kind)
    }
    /// Shelves show when browsing (no search) and there's at least one; otherwise the plain list by date.
    private var showShelves: Bool { query.trimmingCharacters(in: .whitespaces).isEmpty && !shelves.isEmpty }

    @State private var rewriting = 0

    /// Writes again every summary that looks cut off, one at a time, oldest first (0.8.1).
    private func rewriteSummaries(_ ids: [UUID]) async {
        rewriting = ids.count
        for id in ids {
            if await Summarizer.summarize(meetingID: id, store: store) == nil { SummaryRepair.markDone(id) }
            rewriting -= 1
        }
        rewriting = 0
        store.removeOrphanPages()
    }

    /// Demo screens shown over whichever layout is on.
    private static let overHome: Set<String> = ["setup", "settings", "live", "questions", "ask", "topic", "summary", "answer"]

    enum Route: Hashable {
        case meeting(UUID)
        case ask(String)
        case today
        case actions
        case inbox
        case people
        case area(String)
        case person(String)
        case questions
        case archived
        case deleted
        case shelf(String, String)
        case status(String)
        case discussions
        case discussion(UUID)
        case newDiscussion
    }

    private var openActions: [(meeting: Meeting, item: ActionItem)] {
        // The reader's own actions first (0.6.1), then everyone else's, newest meeting first.
        // Not done, not dismissed, not under Maybe (0.8.3); soonest due first, then mine first.
        let learned = ActionLearning.examples
        return store.keptMeetings.flatMap { m in
            (m.actions ?? []).filter { a in !a.done && !a.isDismissed && !ActionLearning.showsAsMaybe(a, examples: learned) }
                .map { a in (meeting: m, item: a) }
        }
        .sorted {
            let b0 = ActionDue.bucket(ActionDue.date(from: $0.item.due, meetingDate: $0.meeting.startedAt))
            let b1 = ActionDue.bucket(ActionDue.date(from: $1.item.due, meetingDate: $1.meeting.startedAt))
            return b0 != b1 ? b0 < b1 : ($0.item.mine == true ? 0 : 1) < ($1.item.mine == true ? 0 : 1)
        }
    }

    private var shown: [Meeting] {
        query.trimmingCharacters(in: .whitespaces).isEmpty ? store.activeMeetings : store.search(query)
    }

    var body: some View {
        Group {
            if newLayout {
                // Three places, with Record and Find or ask always in reach (0.12). The switch is in Settings, Appearance.
                PlacesView(phone: isPhone, hasKey: hasKey, record: { session = MeetingSession(store: store) }, follow: { showJoin = true },
                           settings: { showSettings = true })
                    .disabled(session != nil || showSettings || showJoin || showSetup)
            } else if isPhone {
                phoneHome
            } else {
                // iPad and Mac: the desk (0.8.5). Recording, following and Settings work the same way.
                DeskView(record: { session = MeetingSession(store: store) }, follow: { showJoin = true },
                         settings: { showSettings = true })
                    // No desk keys while something is shown over it (Fable, 0.8.5).
                    .disabled(session != nil || showSettings || showJoin || showSetup)
            }
        }
        .tint(Theme.accentText)
        .sheet(isPresented: $showSettings, onDismiss: { hasKey = Keychain.readAPIKey() != nil }) {
            SettingsView().environmentObject(store).sheetStyle()
        }
        .onChange(of: startRequest.title) { _, title in
            guard let title, session == nil else { return }
            startRequest.title = nil
            session = MeetingSession(store: store, title: title)
        }
        .onChange(of: startRequest.today, initial: true) { _, open in
            guard open, session == nil, !newLayout else { return }   // the new layout opens Today itself
            startRequest.today = false
            if isPhone { path = NavigationPath([Route.today]) } else { deskSection = DeskSection.today.rawValue; todayAsList = false }
        }
        .coverOrSheet(isPresented: $showJoin) { CompanionView() }
        .coverOrSheet(isPresented: $showSetup) {
            SetupView {
                setupDone = true
                hasKey = Keychain.readAPIKey() != nil
                showSetup = false
            }
            .environmentObject(store)
        }
        .onAppear {
            if Demo.isOn {
                // Screens inside the new layout are opened there.
                if newLayout, !Self.overHome.contains(Demo.screen) { return }
                switch Demo.screen {
                case "setup": showSetup = true
                case "settings": showSettings = true
                case "meeting": path.append(Route.meeting(Demo.pastID))
                case "status", "snapshot": path.append(Route.status("ORION"))
                case "today", "brief": path.append(Route.today)
                case "inbox": path.append(Route.inbox)
                case "people": path.append(Route.people)
                case "area": path.append(Route.area(Subject.key("Security")))
                case "person": path.append(Route.person("Owen Clark"))
                case "tasks": path.append(Route.questions)
                case "report": path.append(Route.status("ORION")); Demo.openReport = true
                case "live", "questions", "ask", "topic", "summary", "answer": session = MeetingSession(store: store)
                default: break
                }
                return
            }
            // First run only: anyone with a key or meetings already set up the app before 0.2.1.
            if !setupDone {
                if hasKey || !store.meetings.isEmpty { setupDone = true } else { showSetup = true }
            }
            if let title = startRequest.title, session == nil {
                startRequest.title = nil
                session = MeetingSession(store: store, title: title)
            }
        }
        // A firm tap when recording starts, so a mistaken start is felt at once (0.8.1).
        .sensoryFeedback(.impact(weight: .heavy), trigger: session != nil) { _, started in started }
        .coverOrSheet(item: $session) { s in
            LiveMeetingView(session: s, transcriber: s.transcriber).environmentObject(store)
        }
    }


    private var phoneHome: some View {
        NavigationStack(path: $path) {
            List {
                Section {
                    // Only when there is a meeting to show, so no empty band sits under search (0.6.1).
                    if query.isEmpty, CalendarReminders.shared.upcomingMeeting(now: Date()) != nil {
                        TimelineView(.periodic(from: .now, by: 60)) { context in
                            NextMeetingCard(now: context.date)
                        }
                    }
                    if !hasKey {
                        Button { showSettings = true } label: {
                            Label("Add your Claude key to get briefs. Transcription works without it.", systemImage: "key")
                                .font(Theme.callout)
                                .foregroundStyle(Theme.ink)
                                .glassCard(highlight: Theme.accentText)
                        }
                        .buttonStyle(.plain)
                    }
                    if !query.isEmpty {
                        Button { path.append(Route.ask(query)) } label: {
                            Label("Ask your meetings: \u{201C}\(query)\u{201D}", systemImage: "sparkles")
                                .font(Theme.callout.weight(.medium))
                                .foregroundStyle(Theme.accentText)
                                .glassCard(highlight: Theme.accentText)
                        }
                        .buttonStyle(.plain)
                    }
                    if query.isEmpty, !store.keptMeetings.isEmpty {
                        Button { path.append(Route.today) } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("TODAY").sectionLabel()
                                Text(store.todayOpening(now: Date())).font(Theme.callout).foregroundStyle(Theme.ink)
                                    .lineLimit(3).multilineTextAlignment(.leading)
                            }
                            .glassCard()
                        }
                        .buttonStyle(.plain)
                    }
                    if query.isEmpty, !store.inbox.isEmpty {
                        let need = Inbox.needYou(store.inbox)
                        Button { path.append(Route.inbox) } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("INBOX").sectionLabel()
                                Text(need == 0 ? "Nothing needs you now" : Inbox.needWords(need)).font(Theme.callout).foregroundStyle(Theme.ink)
                            }
                            .glassCard()
                        }
                        .buttonStyle(.plain)
                    }
                    if query.isEmpty && !openActions.isEmpty {
                        Button { path.append(Route.actions) } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("OPEN ACTIONS · \(openActions.count)").sectionLabel()
                                Text(openActions.first?.item.text ?? "")
                                    .font(Theme.callout).foregroundStyle(Theme.ink).lineLimit(2)
                            }
                            .glassCard()
                        }
                        .buttonStyle(.plain)
                    }
                }
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)

                if query.isEmpty && !store.activeMeetings.isEmpty {
                    Section {
                        Picker("Arrange meetings", selection: $libraryKind) {
                            ForEach(MeetingLibrary.Kind.allCases) { k in Text(k.rawValue).tag(k.rawValue) }
                        }
                        .pickerStyle(.segmented)
                        if kind != .date && shelves.isEmpty {
                            Text(kind == .projects ? "Projects appear after Claude writes a meeting's summary."
                                 : "A series appears when a meeting name repeats.")
                                .font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                        }
                        let repair = SummaryRepair.candidates(store.keptMeetings)
                        if kind == .projects, !repair.isEmpty {
                            Button { Task { await rewriteSummaries(repair) } } label: {
                                HStack(spacing: 8) {
                                    if rewriting > 0 { ProgressView().tint(Theme.accentText) }
                                    Text(rewriting > 0 ? "Rewriting \(rewriting) summaries…"
                                         : repair.count == 1 ? "Rewrite 1 summary that looks cut off or off-target"
                                         : "Rewrite \(repair.count) summaries that look cut off or off-target")
                                }
                                .font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.accentText)
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).strokeBorder(Theme.line, lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                            .disabled(rewriting > 0)
                            .accessibilityHint("Claude writes each one again, with its projects. One call per meeting.")
                        }
                    }
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                }
                if showShelves {
                    Section {
                        ForEach(shelves) { s in
                            Button { path.append(Route.shelf(s.kind.rawValue, s.name)) } label: { ShelfCard(shelf: s) }
                                .buttonStyle(.plain)
                        }
                        if kind == .projects {
                            Text("A meeting about more than one project sits on each of its shelves, and on \(MeetingLibrary.shared).")
                                .font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                        }
                    }
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                }
                if !showShelves {
                Section {
                    if shown.isEmpty {
                        Text(query.isEmpty
                             ? "Tap Start recording, then Brief me whenever you want to know what's being said and how you can help."
                             : "No meetings match. Ask your meetings to search what was said and meant.")
                            .font(Theme.callout)
                            .foregroundStyle(Theme.inkSecondary)
                    }
                    ForEach(shown) { m in
                        Button { path.append(Route.meeting(m.id)) } label: {
                            MeetingRow(meeting: m).glassCard()
                        }
                        .buttonStyle(.plain)
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            Button(role: .destructive) { delete(m.id) } label: { Label("Delete", systemImage: "trash") }
                            Button { store.setArchived(m.id, true) } label: { Label("Archive", systemImage: "archivebox") }
                                .tint(Theme.inkFaint)
                        }
                        .contextMenu {
                            Button { store.setArchived(m.id, true) } label: { Label("Archive", systemImage: "archivebox") }
                            Button(role: .destructive) { delete(m.id) } label: { Label("Delete", systemImage: "trash") }
                        }
                    }
                } header: {
                    if !shown.isEmpty {
                        Text(query.isEmpty ? "MEETINGS" : "MATCHES").sectionLabel()
                    }
                }
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
                .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                }
            }
            .listStyle(.plain)
            .compactSections()
            .environment(\.defaultMinListRowHeight, 0)
            .scrollContentBackground(.hidden)
            .screenBackground()
            .modifier(TopSearch(query: $query))
            .inlineTitle()
            .toolbar {
                ToolbarItemGroup(placement: .primaryAction) {
                    Menu {
                        Button { showJoin = true } label: { Label("Follow a meeting on another device", systemImage: "ipad.and.iphone") }
                        Button { path.append(Route.actions) } label: { Label("Action items", systemImage: "checklist") }
                        Button { path.append(Route.inbox) } label: { Label("Inbox", systemImage: "tray.and.arrow.down") }
                        Button { path.append(Route.questions) } label: { Label("Questions", systemImage: "questionmark.bubble") }
                        Button { path.append(Route.people) } label: { Label("People", systemImage: "person.2") }
                        Button { path.append(Route.discussions) } label: { Label("Discussions", systemImage: "bubble.left.and.bubble.right") }
                        Button { path.append(Route.archived) } label: { Label("Archived", systemImage: "archivebox") }
                        Button { path.append(Route.deleted) } label: { Label("Recently Deleted", systemImage: "trash") }
                    } label: {
                        Image(systemName: "tray.full")
                    }
                    .accessibilityLabel("More lists")
                    Button { showSettings = true } label: { Image(systemName: "gearshape") }
                        .accessibilityLabel("Settings")
                }
            }
            .safeAreaInset(edge: .bottom) { bottomBar }
            .navigationDestination(for: Route.self) { route in
                switch route {
                case .meeting(let id): MeetingDetailView(meetingID: id)
                case .ask(let q): AskView(initialQuestion: q)
                case .today:
                    TodayTalkView(listTitle: "See all actions", showList: { path.append(Route.actions) }, ask: { path.append(Route.ask($0)) })
                        .navigationTitle("").inlineTitle()
                case .actions: ActionItemsView()
                case .inbox: PhoneInboxView(openArea: { path.append(Route.area($0)) }, openStatus: { path.append(Route.status($0)) })
                case .people: OrgView(openArea: { path.append(Route.area($0)) }, openPerson: { path.append(Route.person($0)) })
                case .area(let id): AreaView(id: id) { path.append(Route.person($0)) }
                case .person(let name): PersonView(name: name)
                case .questions: QuestionsHome(discuss: { path.append(Route.ask($0.text)) })
                case .archived: MeetingListView(kind: .archived)
                case .deleted: MeetingListView(kind: .deleted)
                case .shelf(let k, let name):
                    ShelfView(kind: MeetingLibrary.Kind(rawValue: k) ?? .projects, name: name,
                              open: { path.append(Route.meeting($0)) }, ask: { path.append(Route.ask($0)) },
                              status: { path.append(Route.status($0)) })
                case .status(let name): ProjectStatusView(name: name)
                case .discussions:
                    DiscussionListView { d in path.append(d.map { Route.discussion($0.id) } ?? Route.newDiscussion) }
                case .discussion(let id):
                    if let d = store.discussions.first(where: { $0.id == id }) { DiscussionView(discussion: d) }
                case .newDiscussion: DiscussionView()
                }
            }
        }
    }

    private var bottomBar: some View {
        VStack(spacing: 8) {
            if let id = undoID {
                HStack {
                    Text("Meeting deleted").font(Theme.callout).foregroundStyle(Theme.ink)
                    Spacer()
                    Button("Undo") {
                        store.restore(id)
                        undoID = nil
                    }
                    .font(Theme.callout.weight(.semibold))
                    .foregroundStyle(Theme.accentText)
                    .frame(minHeight: 44)
                }
                .padding(.horizontal, 14)
                .background(RoundedRectangle(cornerRadius: Theme.Radius.control).fill(Theme.surfaceRaised))
                .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control).strokeBorder(Theme.hairline, lineWidth: 0.5))
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
            PutAsideUndo()
            Button { session = MeetingSession(store: store) } label: {
                Label("Start recording", systemImage: "mic.fill")
                    .font(Theme.lapButton)
                    .foregroundStyle(Theme.onAccent)
                    .frame(maxWidth: .infinity, minHeight: 64)
                    .background(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).fill(Theme.accent))
                    .platinumRail(cornerRadius: Theme.Radius.card)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Starts listening at once. A meeting on your calendar now gives it its name.")
            if !isPhone {
                Button { showJoin = true } label: {
                    Label("Follow a meeting on another device", systemImage: "ipad.and.iphone")
                        .font(Theme.callout.weight(.semibold))
                        .foregroundStyle(Theme.accentText)
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal)
        .padding(.top, 8)
        .padding(.bottom, 8)
        // Solid behind the buttons, so the list never shows through or overlaps them (0.5.1).
        .background(Theme.ground.ignoresSafeArea(edges: .bottom))
        .animation(.easeOut(duration: 0.2), value: undoID)
        .animation(.easeOut(duration: 0.2), value: store.recentlyPutAside)
    }

    private func delete(_ id: UUID) {
        store.softDelete(id)
        undoID = id
        undoTask?.cancel()
        undoTask = Task {
            try? await Task.sleep(nanoseconds: 6_000_000_000)
            if !Task.isCancelled, undoID == id { undoID = nil }
        }
    }
}

/// A very short recording just moved to Recently Deleted, with Undo for 6 seconds (0.8.1). On the iPhone's Home
/// and on the iPad and Mac desk (0.8.5).
struct PutAsideUndo: View {
    @EnvironmentObject private var store: MeetingStore
    var body: some View {
    if let aside = store.recentlyPutAside {
            HStack {
                Text("Very short recording moved to Recently Deleted").font(Theme.callout).foregroundStyle(Theme.ink)
                Spacer()
                Button("Undo") {
                    store.restore(aside)
                    store.recentlyPutAside = nil
                    SummaryQueue.add(aside)
                    SummaryQueue.resume(store: store)
                }
                .font(Theme.callout.weight(.semibold))
                .foregroundStyle(Theme.accentText)
                .frame(minHeight: 44)
            }
            .padding(.horizontal, 14)
            .background(RoundedRectangle(cornerRadius: Theme.Radius.control).fill(Theme.surfaceRaised))
            .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control).strokeBorder(Theme.hairline, lineWidth: 0.5))
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .task(id: aside) {
                try? await Task.sleep(nanoseconds: 6_000_000_000)
                if store.recentlyPutAside == aside { store.recentlyPutAside = nil }
            }
        }
    }
}

extension MeetingSession: Identifiable {
    nonisolated var id: ObjectIdentifier { ObjectIdentifier(self) }
}

/// The meeting on now or next from the calendar, and what happened last time in a meeting with the same name.
struct NextMeetingCard: View {
    @EnvironmentObject private var store: MeetingStore
    let now: Date

    var body: some View {
        if let next = CalendarReminders.shared.upcomingMeeting(now: now) {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(Self.when(next, now: now)).sectionLabel()
                    Text(next.title).font(Theme.title()).foregroundStyle(Theme.ink)
                    Text(Self.detail(next)).font(Theme.callout).foregroundStyle(Theme.inkSecondary)
                }
                .accessibilityElement(children: .combine)
                if let last = store.lastMeeting(named: next.title), let summary = last.summary {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Last time in \(next.title)").sectionLabel()
                        Text(Self.firstSentences(summary)).font(Theme.callout).foregroundStyle(Theme.ink)
                        let open = (last.actions ?? []).filter { !$0.done }.count
                        if open > 0 {
                            Text(open == 1 ? "1 action still open" : "\(open) actions still open")
                                .font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                        }
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).fill(Theme.surface))
                    .overlay(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).stroke(Theme.hairline, lineWidth: 0.5))
                    .accessibilityElement(children: .combine)
                }
            }
            .padding(.vertical, 8)
        }
    }

    static func when(_ m: UpcomingMeeting, now: Date) -> String {
        let mins = Int((m.start.timeIntervalSince(now) / 60).rounded(.up))
        if mins <= 0 { return "On now" }
        if mins < 60 { return "Next meeting · in \(mins) min" }
        let f = DateFormatter()
        f.timeStyle = .short
        return "Next meeting · \(f.string(from: m.start))"
    }

    static func detail(_ m: UpcomingMeeting) -> String {
        let f = DateFormatter()
        f.timeStyle = .short
        var parts = [m.end.map { "\(f.string(from: m.start)) to \(f.string(from: $0))" } ?? f.string(from: m.start)]
        if m.people > 0 { parts.append(m.people == 1 ? "1 other person" : "\(m.people) other people") }
        return parts.joined(separator: " · ")
    }

    /// The first two sentences of a summary, so the card stays short.
    static func firstSentences(_ text: String, count: Int = 2) -> String {
        var out = "", n = 0
        for ch in text {
            out.append(ch)
            if ".!?".contains(ch) { n += 1; if n == count { break } }
        }
        return out.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// A past meeting on the home screen: when, what it was, and what's still yours to do.
struct MeetingRow: View {
    let meeting: Meeting

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(when).font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.inkSecondary)
            Text(meeting.title).font(Theme.heading()).foregroundStyle(Theme.ink)
            if let summary = meeting.summary {
                Text(NextMeetingCard.firstSentences(summary, count: 1))
                    .font(Theme.callout).foregroundStyle(Theme.inkSecondary).lineLimit(2)
            }
            Text(actions).font(Theme.caption).foregroundStyle(open > 0 ? Theme.accentText : Theme.inkSecondary)
        }
        .accessibilityElement(children: .combine)
    }

    private var open: Int { (meeting.actions ?? []).filter { !$0.done }.count }

    private var when: String {
        let f = DateFormatter()
        f.dateFormat = Calendar.current.isDateInToday(meeting.startedAt) ? "'Today' h:mm a" : "EEE MMM d, h:mm a"
        return f.string(from: meeting.startedAt) + (meeting.endedAt == nil ? " · not ended" : "")
    }

    private var actions: String {
        open == 0 ? "No open actions" : (open == 1 ? "1 open action" : "\(open) open actions")
    }
}


/// Search (and Ask, once there's a query) at the top of Home, not floating at the bottom (0.6).
struct TopSearch: ViewModifier {
    @Binding var query: String
    func body(content: Content) -> some View {
        #if os(iOS)
        content.searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search or ask your meetings")
        #else
        content.searchable(text: $query, prompt: "Search or ask your meetings")
        #endif
    }
}

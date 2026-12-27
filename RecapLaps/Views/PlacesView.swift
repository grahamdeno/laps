import SwiftUI

/// The app's frame (0.12; the only one from 0.15): Today, Work and Projects, the same three on every device. On iPhone they're tabs, with Find or ask
/// and Record above them; on iPad and Mac a sidebar holds them with the projects by name. Every other screen opens from one of these
/// (docs/feature-map.md).
enum Place: String, CaseIterable, Identifiable {
    case today, work, projects
    var id: String { rawValue }
    var title: String { rawValue.prefix(1).uppercased() + rawValue.dropFirst() }
    var symbol: String {
        switch self { case .today: return "sun.max"; case .work: return "checklist"; case .projects: return "square.grid.2x2" }
    }
}

struct PlacesView: View {
    let phone: Bool
    let hasKey: Bool
    let record: () -> Void
    let follow: () -> Void
    let settings: () -> Void
    @EnvironmentObject private var store: MeetingStore
    @ObservedObject private var startRequest = StartRequest.shared
    @StateObject private var jira = JiraChat()
    @ObservedObject private var ask = AskAnywhere.shared
    /// "today", "work", "projects", "find" (iPad and Mac) or "project:NAME".
    @AppStorage("place") private var selection = Place.today.rawValue
    @State private var paths: [String: NavigationPath] = [:]
    @State private var columns: NavigationSplitViewVisibility = .automatic
    @State private var isWide = true
    @State private var putAway = false

    private static let find = "find"
    private static let projectPrefix = "project:"
    private static let across = "across"

    private var tab: String { Place(rawValue: selection) == nil ? (selection.hasPrefix(Self.projectPrefix) || selection == Self.across ? Place.projects.rawValue : Place.today.rawValue) : selection }
    private func path(_ key: String) -> Binding<NavigationPath> {
        Binding(get: { paths[key] ?? NavigationPath() }, set: { paths[key] = $0 })
    }
    private var here: String { phone ? tab : selection }
    private func push(_ r: DeskRoute) { paths[here, default: NavigationPath()].append(r) }
    /// Goes to a place's first page; the one you're in goes back to it.
    private func select(_ v: String) {
        paths[v] = NavigationPath()
        if v != selection { selection = v }
    }
    /// A page that isn't a place, from anywhere.
    private func open(_ r: DeskRoute, in place: Place = .today) { selection = place.rawValue; paths[place.rawValue] = NavigationPath([r]) }

    var body: some View {
        Group {
            if phone { tabs } else {
                #if os(iOS)
                // Beside the whole split view: the system's inspector doesn't show on a page opened from another (0.28).
                HStack(spacing: 0) {
                    split
                    if jira.visible || ask.open {
                        Rectangle().fill(Theme.hairline).frame(width: 1).ignoresSafeArea()
                        sidePanel.frame(width: 380).transition(.move(edge: .trailing))
                    }
                }
                .animation(.snappy(duration: 0.25), value: jira.visible || ask.open)
                #else
                split
                #endif
            }
        }
            .environmentObject(jira)
            .onAppear {
                jira.open = { key in push(.jiraItem(key)) }
                openDemo()
            }
            .onDisappear { jira.decide(false) }
            // One conversation beside the page at a time.
            .onChange(of: jira.visible) { _, on in if on, ask.open { ask.putDown(store) } }
            .onChange(of: ask.open) { _, on in if on { jira.visible = false } }
            .sheet(isPresented: Binding(get: { phone && ask.open }, set: { if !$0 { ask.putDown(store) } })) {
                AskPanel().environmentObject(store).presentationDetents([.fraction(0.6), .large]).presentationDragIndicator(.visible).sheetStyle()
            }
            .onChange(of: Inbox.needYou(store.inbox)) { was, now in if was > 0, now == 0 { TubeDrums.inboxEmptied() } }
            .onChange(of: startRequest.today, initial: true) { _, open in
                guard open else { return }
                startRequest.today = false
                select(Place.today.rawValue)
            }
    }

    // MARK: iPhone

    private var tabs: some View {
        TabView(selection: Binding(get: { tab }, set: { v in
            // A tap on the tab you're in goes back to its first page.
            if v == tab { paths[v] = NavigationPath() }
            selection = v
        })) {
            ForEach(Place.allCases) { p in
                NavigationStack(path: path(p.rawValue)) {
                    root(p)
                        .modifier(AskSpot(about: AskAbout(), phone: true))
                        .safeAreaInset(edge: .bottom, spacing: 0) { phoneBar }
                        .navigationTitle("").inlineTitle()
                        .toolbar {
                            ToolbarItem(placement: .primaryAction) {
                                Button(action: settings) { Image(systemName: "gearshape") }.accessibilityLabel("Settings")
                            }
                        }
                        .modifier(PlaceRoutes(phone: true, push: push, record: record, follow: follow))
                }
                .inspector(isPresented: chat(for: p.rawValue)) { JiraChatPanel() }
                .tabItem { Label(p.title, systemImage: p.symbol) }
                .badge(p == .today ? Inbox.needYou(store.inbox) : 0)
                .tag(p.rawValue)
            }
        }
    }

    /// Talk it through opens over the tab that asked for it, not over all three.
    private func chat(for key: String) -> Binding<Bool> {
        Binding(get: { jira.visible && here == key }, set: { if here == key { jira.visible = $0 } })
    }

    private var phoneBar: some View {
        VStack(spacing: 8) {
            PutAsideUndo()
            HStack(spacing: 10) {
                Button { push(.find) } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass").accessibilityHidden(true)
                        Text("Find or ask").lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .font(Theme.callout).foregroundStyle(Theme.inkSecondary)
                    .padding(.horizontal, 14).frame(maxWidth: .infinity, minHeight: 52)
                    .background(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).fill(Theme.surfaceRaised))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Button(action: record) {
                    Label("Record", systemImage: "record.circle").font(Theme.heading()).foregroundStyle(Theme.onAccent).lineLimit(1)
                        .padding(.horizontal, 20).frame(minHeight: 52)
                        .background(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).fill(Theme.accent))
                        .platinumRail(cornerRadius: Theme.Radius.card)
                }
                .buttonStyle(.plain)
                .layoutPriority(1)
                .accessibilityHint("Starts listening at once. A meeting on your calendar now gives it its name.")
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 8)
        .background(Theme.ground)
        .animation(.easeOut(duration: 0.2), value: store.recentlyPutAside)
    }

    // MARK: iPad and Mac

    @ViewBuilder private var sidePanel: some View { if ask.open { AskPanel() } else { JiraChatPanel() } }

    private var split: some View {
        NavigationSplitView(columnVisibility: $columns) {
            sidebar.navigationSplitViewColumnWidth(min: 220, ideal: 250, max: 300)
        } detail: {
            NavigationStack(path: path(selection)) {
                detail.modifier(AskSpot(about: detailAbout, phone: false))
                    .modifier(PlaceRoutes(phone: false, push: push, record: record, follow: follow))
            }
            .id(selection)
            #if os(macOS)
            .inspector(isPresented: Binding(get: { jira.visible || ask.open }, set: { on in if !on { jira.visible = false; if ask.open { ask.putDown(store) } } })) {
                sidePanel.inspectorColumnWidth(min: 320, ideal: 400, max: 560)
            }
            #endif
            .toolbar {
                if columns == .detailOnly {
                    #if os(iOS)
                    ToolbarItem(placement: Self.leading) {
                        Button { withAnimation { columns = .all } } label: { Label("Show sidebar", systemImage: "sidebar.leading") }
                    }
                    #endif
                    ToolbarItem(placement: Self.leading) { placeMenu }
                    ToolbarItemGroup(placement: .primaryAction) {
                        Button { select(Self.find) } label: { Label("Find or ask", systemImage: "magnifyingglass") }
                        Button(action: record) { Label("Record", systemImage: "record.circle") }.accessibilityHint("Starts listening at once")
                    }
                }
            }
        }
        #if os(iOS)
        .onGeometryChange(for: Bool.self) { $0.size.width >= 1100 } action: { wide in
            isWide = wide
            columns = wide && !putAway ? .all : .detailOnly
        }
        .onChange(of: columns) { _, now in if isWide { putAway = now == .detailOnly } }
        #endif
        .overlay(alignment: .bottom) { PutAsideUndo().padding(.horizontal, 16).padding(.bottom, 12).frame(maxWidth: 520) }
        .background { keys }
    }

    private static var leading: ToolbarItemPlacement {
        #if os(iOS)
        return .topBarLeading
        #else
        return .navigation
        #endif
    }

    /// The same keys as before (⌘1 to ⌘0), each opening what it always did, and ⌘F for Find or ask.
    private var keys: some View {
        Group {
            key("1") { select(Place.today.rawValue) }
            key("2") { open(.inbox) }
            key("3") { UserDefaults.standard.set(WorkPlace.Part.actions.rawValue, forKey: "workPart"); select(Place.work.rawValue) }
            key("4") { select(Place.projects.rawValue) }
            key("5") { open(.people) }
            key("6") { UserDefaults.standard.set(WorkPlace.Part.questions.rawValue, forKey: "workPart"); select(Place.work.rawValue) }
            key("7") { open(.discussions) }
            key("8") { open(.update("")) }
            key("9") { open(.prep) }
            Group {
                key("0") { open(.jira, in: .projects) }
                key("f") { select(Self.find) }
                key("j") { if ask.open { ask.putDown(store) } else { ask.start(store) } }
                key("r", [.command, .shift]) { record() }
                key(",") { settings() }
            }
        }
    }

    private func key(_ k: Character, _ m: EventModifiers = .command, _ go: @escaping () -> Void) -> some View {
        Button("", action: go).keyboardShortcut(KeyEquivalent(k), modifiers: m).opacity(0).frame(width: 0, height: 0).accessibilityHidden(true)
    }

    private var projects: [ProjectStatus] { store.products }

    private var placeMenu: some View {
        let name = Place(rawValue: selection)?.title ?? (selection == Self.find ? "Find or ask" : selection == Self.across ? "Across projects" : String(selection.dropFirst(Self.projectPrefix.count)))
        return Menu {
            ForEach(Place.allCases) { p in Button { select(p.rawValue) } label: { Label(p.title, systemImage: p.symbol) } }
            if !projects.isEmpty { Menu("Projects by name") { ForEach(projects) { p in Button(p.name) { select(Self.projectPrefix + p.name) } } } }
            if store.hasSharedMeetings { Button("Across projects") { select(Self.across) } }
            Divider()
            Button(action: follow) { Label("Follow iPhone", systemImage: "ipad.and.iphone") }
            Button(action: settings) { Label("Settings", systemImage: "gearshape") }
        } label: {
            HStack(spacing: 4) {
                Text(name).font(Theme.callout.weight(.semibold)).lineLimit(1)
                Image(systemName: "chevron.down").font(Theme.caption2.weight(.semibold)).accessibilityHidden(true)
            }
            .foregroundStyle(Theme.ink)
        }
        .menuOrder(.fixed)
        .accessibilityLabel("Place: \(name)")
    }

    private var sidebar: some View {
        List(selection: Binding<String?>(get: { selection }, set: { v in
            if let v, v != selection { select(v) }
            if v != nil, !isWide { columns = .detailOnly }
        })) {
            Section { Label("Find or ask", systemImage: "magnifyingglass").tag(Self.find) }
            Section {
                ForEach(Place.allCases) { p in
                    Label(p.title, systemImage: p.symbol).badge(p == .today ? Inbox.needYou(store.inbox) : 0).tag(p.rawValue)
                }
            }
            if !projects.isEmpty {
                Section {
                    ForEach(projects) { p in
                        Label { Text(p.name) } icon: { Image(systemName: p.level.symbol).foregroundStyle(DeskStyle.color(p.level)) }
                            .tag(Self.projectPrefix + p.name)
                            .accessibilityLabel("\(p.name), \(p.level.words)")
                    }
                    if store.hasSharedMeetings { Label("Across projects", systemImage: "arrow.triangle.branch").tag(Self.across) }
                } header: { Text("PROJECTS").sectionLabel() }
            }
        }
        // No app name on the screen: whoever opened it knows (0.12.2).
        .navigationTitle("").inlineTitle()
        .scrollContentBackground(.hidden)
        .background(Theme.surface)
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 8) {
                Button(action: record) {
                    Label("Record", systemImage: "record.circle").font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.onAccent)
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(Theme.accent))
                        .platinumRail(cornerRadius: Theme.Radius.control)
                }
                .buttonStyle(.plain)
                .accessibilityHint("Starts listening at once")
                Button(action: follow) {
                    Label("Follow iPhone", systemImage: "ipad.and.iphone").font(Theme.callout).foregroundStyle(Theme.ink)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(Theme.surfaceRaised))
                }
                .buttonStyle(.plain)
            }
            .padding(12)
            .background(Theme.surface)
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) { Button(action: settings) { Image(systemName: "gearshape") }.accessibilityLabel("Settings") }
            #if os(iOS)
            // Apple's own button came out black on the dark sidebar, so this is ours, in the same colour as Settings (0.15).
            ToolbarItem(placement: .primaryAction) {
                Button { withAnimation { columns = .detailOnly } } label: { Image(systemName: "sidebar.leading") }
                    .accessibilityLabel("Hide sidebar")
            }
            #endif
        }
        #if os(iOS)
        .toolbar(removing: .sidebarToggle)
        .toolbarBackground(Theme.surface, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        #endif
    }

    /// What the first page of a place is about.
    private var detailAbout: AskAbout? {
        if selection.hasPrefix(Self.projectPrefix) { return AskAbout.page(.project(String(selection.dropFirst(Self.projectPrefix.count))), store) }
        return selection == Self.find ? nil : AskAbout()
    }

    @ViewBuilder private var detail: some View {
        if selection.hasPrefix(Self.projectPrefix) {
            ProjectPlace(name: String(selection.dropFirst(Self.projectPrefix.count)), wide: true, push: push)
        } else if selection == Self.across {
            AcrossProjectsView(wide: true, push: push)
        } else if selection == Self.find {
            FindPlace(wide: true, push: push, follow: follow)
        } else {
            let p = Place(rawValue: selection) ?? .today
            root(p).deskPageTitle(p.title)
        }
    }

    @ViewBuilder private func root(_ p: Place) -> some View {
        switch p {
        case .today:
            TodayTalkView(wide: !phone, ask: { push(.newDiscussion($0, "all")) }, push: push,
                          extra: AnyView(TodayMore(hasKey: hasKey, push: push, settings: settings)))
        case .work: WorkPlace(wide: !phone, push: push)
        case .projects: ProjectsPlace(wide: !phone, push: push)
        }
    }

    // MARK: Sample screens for pictures

    private func openDemo() {
        guard Demo.isOn, paths.isEmpty else { return }
        switch Demo.screen {
        case "work": selection = "work"
        case "projects": selection = "projects"
        case "project", "status", "snapshot", "history": if phone { open(.project("ORION"), in: .projects) } else { selection = Self.projectPrefix + "ORION" }
        case "meeting": open(.meeting(Demo.pastID))
        case "report": open(.update("Weekly"))
        case "update": open(.update("Evening"))
        case "inbox": open(.inbox)
        case "settle": open(.settle)
        case "people": open(.people)
        case "area": open(.area(Subject.key("Security")))
        case "person": open(.person("Owen Clark"))
        case "tracks": if phone { open(.project("LYRA"), in: .projects) } else { selection = Self.projectPrefix + "LYRA" }
        case "productarea": open(.productArea("LYRA", Subject.key("Infrastructure")), in: .projects)
        case "who": open(.whoOnWhat, in: .projects)
        case "across": if phone { open(.across, in: .projects) } else { selection = Self.across }
        case "teamupdate", "personupdate": open(.update("Evening"))
        case "maps": open(.maps)
        case "orgmap": open(.map(Demo.orgMapID))
        case "processmap": open(.map(Demo.processMapID))
        case "jiraplan": open(.jira, in: .projects)
        case "jirareview": open(.jiraReview, in: .projects)
        case "oldmeetings", "oldmeetings-split", "oldmeetings-done": open(.oldMeetings)
        case "jirasend": open(.jiraSend, in: .projects)
        case "team": if phone { open(.project("OPS TEAM"), in: .projects) } else { selection = Self.projectPrefix + "OPS TEAM" }
        case "find": if phone { open(.find) } else { selection = Self.find }
        case "tasks": UserDefaults.standard.set("Questions", forKey: "workPart"); selection = "work"
        case "mergecard", "manycards": open(.discussion(Demo.changesID))
        case "checks": open(.checks)
        case "learned": open(.learned)
        case "drums", "followset": settings()
        case "quiet": open(.quiet)
        case "triage", "triagenoplan": open(.triage, in: .projects)
        case "morning": open(.morning)
        case "asking", "asking-answer", "asking-done": open(.discussion(Demo.askingID))
        case "askanywhere": if phone { open(.project("ORION"), in: .projects) } else { selection = Self.projectPrefix + "ORION" }
        case "cleanrisks": open(.cleanRisks)
        case "piplan": open(.piPlan, in: .projects)
        case "jobs": open(.jobs)
        case "jobstart": open(.jobStart(.premortem, "ORION"))
        case "job-premortem", "job-agenda", "job-themes", "job-audiences", "job-retro":
            if let r = store.work.runs.first(where: { "job-" + $0.kind.rawValue == Demo.screen }) { open(.job(r.id)) }
        case "thread": open(.thread("ORION"), in: .projects)
        case "features": settings()
        case "slides": open(.make(.slides, "ORION"), in: .projects)
        case "onepage": open(.make(.page, "ORION"), in: .projects)
        case "story": open(.make(.story, "ORION"), in: .projects)
        case "practice": open(.make(.practice, "ORION"), in: .projects)
        case "risks", "risktalk", "notrisk": UserDefaults.standard.set("Risks", forKey: "workPart"); selection = "work"
        default: selection = "today"
        }
    }
}

/// Every page that opens from a place.
private struct PlaceRoutes: ViewModifier {
    let phone: Bool
    let push: (DeskRoute) -> Void
    let record: () -> Void
    let follow: () -> Void
    @EnvironmentObject private var store: MeetingStore

    func body(content: Content) -> some View {
        content
            .navigationDestination(for: DeskRoute.self) { r in page(r).modifier(AskSpot(about: AskAbout.page(r, store), phone: phone)) }
            .navigationDestination(for: HomeView.Route.self) { route in
                if case .meeting(let id) = route { MeetingDetailView(meetingID: id).modifier(AskSpot(about: AskAbout.page(.meeting(id), store), phone: phone)) }
            }
    }

    @ViewBuilder private func page(_ route: DeskRoute) -> some View {
        switch route {
        case .meeting(let id): MeetingDetailView(meetingID: id)
        case .status(let name): ProjectStatusView(name: name)
        case .project(let name): ProjectPlace(name: name, wide: !phone, push: push)
        case .productArea(let p, let a): ProductAreaView(project: p, areaID: a, push: push)
        case .whoOnWhat: WhoOnWhat(wide: !phone, push: push)
        case .across: AcrossProjectsView(wide: !phone, push: push)
        case .maps: MapsView(wide: !phone, push: push)
        case .map(let id): MapPage(id: id, wide: !phone)
        case .area(let id): AreaView(id: id) { push(.person($0)) }
        case .person(let name): PersonView(name: name)
        case .people: OrgView(beside: !phone, openArea: { push(.area($0)) }, openPerson: { push(.person($0)) }, openMaps: { push(.maps) })
        case .questions:
            QuestionsHome(beside: !phone, discuss: { q in push(.newDiscussion(q.text, q.projects.first.map { DiscussionScope.project($0).raw } ?? "all")) })
        case .discussion(let id): if let d = store.discussions.first(where: { $0.id == id }) { DiscussionView(discussion: d) }
        case .newDiscussion(let q, let scope): DiscussionView(start: q, scope: DiscussionScope(raw: scope))
        case .changeRisks(let scope): DiscussionView(scope: DiscussionScope(raw: scope), risks: true)
        case .checks: ChecksPage(push: push)
        case .learned: LearnedView(wide: !phone)
        case .quiet: QuietPage(wide: !phone, push: push)
        case .make(let k, let p): MakePage(kind: k, project: p, wide: !phone)
        case .jobs: JobsPage(wide: !phone, push: push)
        case .jobStart(let k, let p): JobStart(kind: k, project: p, push: push)
        case .job(let id): JobPage(id: id, wide: !phone, push: push)
        case .thread(let p): ThreadPage(project: p)
        case .cleanRisks: CleanRisksPage(wide: !phone)
        case .morning: MorningPage(wide: !phone)
        case .triage: TriagePage(wide: !phone, push: push)
        case .piPlan: PlanPage(wide: !phone, push: push)
        case .discussions:
            if phone { DiscussionListView { d in push(d.map { DeskRoute.discussion($0.id) } ?? DeskRoute.newDiscussion("", "all")) } } else { DeskDiscussionsView() }
        case .inbox:
            if phone { PhoneInboxView(openArea: { push(.area($0)) }, openStatus: { push(.project($0)) }) } else { DeskInboxView(push: push) }
        case .settle: SettlePage()
        case .update(let k): UpdateView(kind: DailyUpdate.Kind(rawValue: k))
        case .allMeetings: AllMeetingsView(push: push)
        case .shelf(let k, let name):
            ShelfView(kind: MeetingLibrary.Kind(rawValue: k) ?? .projects, name: name, open: { push(.meeting($0)) },
                      ask: { q in push(.askAbout(q)) },
                      status: { push(.project($0)) })
        case .askAbout(let q): AskView(initialQuestion: q)
        case .prep: DeskMeetingsView(push: push, record: record)
        case .find: FindPlace(wide: !phone, push: push, follow: follow)
        case .archived: MeetingListView(kind: .archived)
        case .deleted: MeetingListView(kind: .deleted)
        case .jira: JiraPlanView(wide: !phone, push: push)
        case .jiraItem(let key): JiraItemView(key: key, push: push)
        case .jiraProject(let p): JiraPlanView(wide: !phone, push: push, initialProject: p)
        case .jiraSend: JiraSendView(push: push)
        case .oldMeetings: OldMeetingsView(wide: !phone, push: push)
        case .jiraReview: JiraReviewView(wide: !phone, push: push)
        }
    }
}

/// Everything that needs the user, one project at a time, as a page.
private struct SettlePage: View {
    @Environment(\.dismiss) private var dismiss
    var body: some View { SettleView(source: .all) { dismiss() }.deskPageTitle("What changed") }
}

/// Under Today's conversation: what waits to be checked, and the updates to send (0.12).
private struct TodayMore: View {
    let hasKey: Bool
    let push: (DeskRoute) -> Void
    let settings: () -> Void
    @ObservedObject private var follow = FollowUps.shared
    @EnvironmentObject private var store: MeetingStore

    var body: some View {
        let inbox = store.inbox
        let steps = store.settleSteps(.all)
        let checks = store.checksToday
        let rest = inbox.filter { $0.kind != .yours && $0.kind != .projects }.reduce(0) { $0 + $1.entries.count }
        VStack(alignment: .leading, spacing: 12) {
            if !hasKey {
                Button(action: settings) { PlaceRow(title: "Add your Claude key", detail: "For briefs, summaries and answers. Transcription works without it.", symbol: "key") }.buttonStyle(.plain)
            }
            InboxPrompts()
            NewProjectNames()
            if !checks.isEmpty {
                Button { push(.checks) } label: {
                    PlaceRow(title: checks.count == 1 ? "One quick check" : "\(checks.count) quick checks", detail: "So what Jonas knows stays true", symbol: "lightbulb")
                }
                .buttonStyle(.plain)
            }
            if !steps.isEmpty {
                Button { push(.settle) } label: {
                    PlaceRow(title: "What changed", detail: NextStep.list(steps.map { $0.project ?? "Your actions" }.prefix(4).map { $0 }), symbol: "checkmark.circle", count: Inbox.needYou(inbox))
                }
                .buttonStyle(.plain)
                .accessibilityHint("Goes through them one project at a time")
            }
            KeepQuestion()
            if store.isOn(.aloud), !store.projects.isEmpty, Calendar.current.component(.hour, from: Date()) < 13 || store.morningShow() != nil {
                Button { push(.morning) } label: { PlaceRow(title: "Your morning, out loud", detail: "Two voices, a few minutes. For the car or a walk", symbol: "headphones") }.buttonStyle(.plain)
            }
            if store.isOn(.triage), !store.jira.isEmpty { TriageRow(push: push) }
            if store.isOn(.jobs) {
                let ready = store.work.runs.max { $0.madeAt < $1.madeAt }
                Button { push(.jobs) } label: { PlaceRow(title: "Give Jonas a job", detail: ready.map { "Last: \($0.title)" } ?? "A pre-mortem, an agenda, or anything you need done", symbol: "sparkles") }.buttonStyle(.plain)
            }
            if store.isOn(.quiet), !follow.items.isEmpty {
                Button { push(.quiet) } label: { PlaceRow(title: "Gone quiet", detail: "What nobody has mentioned for a while", symbol: "moon.zzz", count: follow.items.count) }.buttonStyle(.plain)
            }
            if rest > 0 {
                Button { push(.inbox) } label: { PlaceRow(title: "To check when you have time", detail: "Ideas, other people's actions and dates", symbol: "tray.and.arrow.down", count: rest) }.buttonStyle(.plain)
            }
            if !store.projects.isEmpty {
                let morning = Calendar.current.component(.hour, from: Date()) < 13
                Button { push(.update(morning ? "Morning" : "Evening")) } label: {
                    PlaceRow(title: morning ? "Morning update" : "Evening update", detail: "Written and ready to change or copy", symbol: "doc.plaintext")
                }
                .buttonStyle(.plain)
            }
        }
        .asksWhoCovers(store)
        .task { store.finishScheduled() }
    }
}

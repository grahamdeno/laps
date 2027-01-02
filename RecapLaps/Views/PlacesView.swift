import SwiftUI
#if os(iOS)
import UIKit
#endif

/// The app's frame (0.12): Today, Projects and Reports, the same three on every device (0.77, drawings 94 to 97, approved 2026-12-31). Meetings are in the filing cabinet in
/// Reports, and the lists of work across every project open from Projects. On iPhone they're along the bottom of every page, with Ask
/// or find and Record above them; on iPad and Mac a sidebar holds them with the projects by name and People, and Ask or find is at the top. Every other screen opens from one of these
/// (docs/feature-map.md).
enum Place: String, CaseIterable, Identifiable {
    case today, projects, reports
    var id: String { rawValue }
    var title: String { rawValue.prefix(1).uppercased() + rawValue.dropFirst() }
    var symbol: String {
        switch self { case .today: return "sun.max"; case .projects: return "square.grid.2x2"; case .reports: return "tray.full" }
    }
    var pic: PicIcon { switch self { case .today: return .sun; case .projects: return .line; case .reports: return .work } }
}

struct PlacesView: View {
    let phone: Bool
    let hasKey: Bool
    let record: () -> Void
    let follow: () -> Void
    let settings: () -> Void
    /// Settings was open: the key may be new.
    var settled: () -> Void = {}
    @EnvironmentObject private var store: MeetingStore
    @ObservedObject private var startRequest = StartRequest.shared
    @StateObject private var jira = JiraChat()
    @ObservedObject private var call = JonasCall.shared
    @ObservedObject private var ask = AskAnywhere.shared
    @ObservedObject private var sheetTalk = SheetTalk.shared
    @ObservedObject private var undo = UndoCenter.shared
    @ObservedObject private var beside = BesidePage.shared
    /// The tabs sink as a page is scrolled (0.77). Not watched here: that drew every page again each time a thumb changed direction, and the scroll stood still for a fifth of a second (0.81). `SinkFollower` watches it.
    private var sink: TabSink { TabSink.shared }
    /// "today", "projects", "reports", "find" (iPad and Mac) or "project:NAME".
    @AppStorage(PlacesView.placeKey) private var selection = Place.today.rawValue
    @State private var paths: [String: NavigationPath] = [:]
    #if os(macOS)
    /// What the one stack shows, and the place under it: a step behind the sidebar while it changes.
    @State private var live = NavigationPath()
    @State private var shownAt: String?
    /// A new stack each time a place is gone back to the start of.
    @State private var rounds = 0
    #endif
    @State private var columns: NavigationSplitViewVisibility = .automatic
    @State private var isWide = true
    @State private var putAway = false
    @State private var typing = false
    @State private var settling = false
    @AppStorage("workPart") private var workPart = WorkPlace.Part.actions.rawValue
    @AppStorage("workFront") private var workFront = true
    /// Pinned to the sidebar on this device, by key, and whether the rest are open (0.63).
    @AppStorage("sidePinned") private var pinnedRaw = ""
    @AppStorage("sideRest") private var restOpen = false

    private static let placeKey = "place"
    private static let find = "find"
    private static let projectPrefix = "project:"
    private static let across = "across"
    private static let people = "people"
    private static let settingsPage = "settings"

    /// Something is beside the page, with its own way to ask or close.
    private var panelOpen: Bool { !phone && (jira.visible || ask.open || undo.telling != nil || beside.page != nil) }
    private var tab: String { tab(selection) }
    private func tab(_ at: String) -> String { Place(rawValue: at) == nil ? (at.hasPrefix(Self.projectPrefix) || at == Self.across ? Place.projects.rawValue : Place.today.rawValue) : at }
    private func path(_ key: String) -> Binding<NavigationPath> {
        Binding(get: { paths[key] ?? NavigationPath() }, set: { paths[key] = $0 })
    }
    /// The place on screen now, read from where it's kept (0.85). A page keeps the actions it was first drawn with, and `selection` in those could still be the place from
    /// then: what was tapped in Reports opened unseen in Projects, and the tap looked dead.
    private var here: String {
        let at = UserDefaults.standard.string(forKey: Self.placeKey) ?? Place.today.rawValue
        return phone ? tab(at) : at
    }
    /// A tapped name (0.76): the next page on iPhone, beside the page on iPad and Mac.
    private func closePanel() { undo.telling = nil; jira.visible = false; beside.close(); if ask.open { ask.putDown(store) } }
    private func openName(_ to: NameLinks.To) {
        if phone {
            switch to { case .person(let n): push(.person(n)); case .team(let n): push(.area(Subject.key(n))) }
        } else {
            beside.show(UUID(), AnyView(NamePanel(first: to) { BesidePage.shared.close() }.environmentObject(store))) {}
        }
    }
    private func push(_ r: DeskRoute) {
        #if os(iOS)
        // After a meeting there's nothing beside it, as drawn (0.31).
        if r == .settle { settling = true; return }
        #endif
        paths[here, default: NavigationPath()].append(r)
    }
    /// Goes to a place's first page; the one you're in goes back to it.
    private func select(_ v: String) {
        paths[v] = NavigationPath()
        if v != selection { selection = v }
    }
    /// A page that isn't a place, from anywhere.
    private func open(_ r: DeskRoute, in place: Place = .today) { selection = place.rawValue; paths[place.rawValue] = NavigationPath([r]) }
    /// One of the lists across every project (0.77): they open from Projects.
    private func openWork(_ part: WorkPlace.Part? = nil) {
        workFront = part == nil
        if let part { workPart = part.rawValue }
        open(.work, in: .projects)
    }

    var body: some View {
        Group {
            if phone { tabs } else {
                #if os(iOS)
                // Beside the whole split view: the system's inspector doesn't show on a page opened from another (0.28).
                HStack(spacing: 0) {
                    split.environment(\.opensBeside, true)
                    if jira.visible || ask.open || undo.telling != nil || beside.page != nil {
                        Rectangle().fill(Theme.hairline).frame(width: 1).ignoresSafeArea()
                        sidePanel.frame(width: 356).transition(.move(edge: .trailing))
                    }
                }
                .animation(.snappy(duration: 0.25), value: jira.visible || ask.open || undo.telling != nil || beside.page != nil)
                // By the whole window: a panel beside the page doesn't put the sidebar away.
                .onGeometryChange(for: Bool.self) { $0.size.width >= 1000 } action: { wide in
                    isWide = wide
                    columns = wide && !putAway ? .all : .detailOnly
                }
                #else
                split
                #endif
            }
        }
            .modifier(GiveHost(drops: !phone))
            #if os(macOS)
            .modifier(MacPics(go: { g in
                let b = g.split(separator: "|").map(String.init)
                switch b[0] {
                case "thing": push(.thing(b[1], b[2]))
                case "det": AskAnywhere.shared.go = .details(.thing(b[1], b[2]))
                case "detperson": AskAnywhere.shared.go = .details(.person("Ravi Shah"))
                case "back": if !(paths[selection] ?? NavigationPath()).isEmpty { paths[selection]?.removeLast() }
                case "ask": ask.start(store)
                case "putdown": ask.putDown(store)
                case "person": push(.person("Ravi Shah"))
                default: select(g)
                }
            }, say: { "at \(selection), path \(paths[selection]?.count ?? 0), live \(live.count)" }))
            #endif
            .opensNames(openName)
            .environmentObject(jira)
            .alert("The call ended", isPresented: Binding(get: { call.problem != nil }, set: { if !$0 { call.problem = nil } })) { Button("OK", role: .cancel) {} } message: { Text(call.problem ?? "") }
            #if os(iOS)
            .fullScreenCover(isPresented: $settling) { SettleView(source: Demo.isOn && Demo.screen.hasPrefix("p-settle") ? Demo.settling(store) : .all) { settling = false }.environmentObject(store).preferredColorScheme(.dark) }
            #endif
            .onAppear {
                if !Demo.isOn { workFront = true }
                // The places there were before 0.77, as this device remembers them.
                if selection == "work" { selection = Place.projects.rawValue } else if selection == "meetings" { selection = Place.reports.rawValue }
                jira.open = { key in push(.jiraItem(key)) }
                openDemo()
                TalkFiles.clearLeft(store.discussions)
            }
            .onDisappear { jira.decide(false) }
            // Reports that are due are written while the app is open (0.77).
            .task {
                ReportRunner.plan(store)
                while !Task.isCancelled { await ReportRunner.shared.tick(store); try? await Task.sleep(nanoseconds: 60_000_000_000) }
            }
            .onChange(of: selection) { _, now in if !now.hasPrefix(Self.projectPrefix), now != Self.across { ask.leftProjects(store) } }
            // One conversation beside the page at a time.
            .onChange(of: jira.visible) { _, on in if on { beside.close(); if ask.open { ask.putDown(store) } } }
            .onChange(of: ask.open) { _, on in if on { jira.visible = false; beside.close() } }
            // A page asked for from a conversation, which goes away first (0.33).
            .onChange(of: ask.go) { _, r in
                guard let r else { return }
                ask.go = nil
                let wait = phone && ask.open
                if ask.open { ask.putDown(store) }
                Task { if wait { try? await Task.sleep(nanoseconds: 450_000_000) }; push(r) }
            }
            .sheet(isPresented: Binding(get: { phone && ask.open }, set: { if !$0 { ask.putDown(store) } })) {
                AskPanel().environmentObject(store).presentationDetents([.fraction(0.6), .large]).presentationDragIndicator(.visible).sheetStyle()
            }
            .sheet(item: Binding(get: { phone ? undo.telling : nil }, set: { if $0 == nil { undo.telling = nil } })) { t in
                TellPanel(tell: t) { undo.telling = nil }.environmentObject(store).presentationDetents([.height(430), .large]).presentationDragIndicator(.visible).sheetStyle()
            }
            .onChange(of: Inbox.needYou(store.inbox)) { was, now in if was > 0, now == 0 { TubeDrums.inboxEmptied() } }
            .onChange(of: startRequest.due, initial: true) { _, open in
                guard open else { return }
                startRequest.due = false
                select(Place.today.rawValue)
            }
            .onChange(of: startRequest.today, initial: true) { _, open in
                guard open else { return }
                startRequest.today = false
                // The notice before a meeting opens that meeting's brief.
                let now = Date()
                if let m = MeetingBrief.focus(CalendarReminders.shared.todaysMeetings(now: now), now: now) { self.open(.ready(MeetingBrief.id(m.title, m.start))) }
                else { select(Place.today.rawValue) }
            }
    }

    /// A sheet on iPhone, a page on iPad and Mac.
    private func openSettings() { if phone { settings() } else { select(Self.settingsPage) } }

    // MARK: iPhone

    /// Apple's own tab bar (0.34): it answers a tap the way every other app does, a second tap goes back to the first page, and on iOS 26 it's glass. The bar to ask in and
    /// Record float above it, over the page.
    private var tabs: some View {
        TabView(selection: Binding(get: { tab }, set: { now in
            sink.up(); if now == tab { paths[now] = NavigationPath() }
            selection = now
        })) {
            ForEach(Place.allCases) { p in
                NavigationStack(path: path(p.rawValue)) {
                    StillPage(key: p.rawValue + (hasKey ? "" : "|nokey")) { root(p) }.equatable()
                        .modifier(RoomForBar(on: true))
                        // A scrolled page never shows through behind the clock.
                        .overlay(alignment: .top) { Color.clear.frame(height: 0).background(Theme.ground, ignoresSafeAreaEdges: .top) }
                        .modifier(AskSpot(about: AskAbout.place(p, store), phone: true))
                        .navigationTitle("").inlineTitle()
                        #if os(iOS)
                        .toolbar(.hidden, for: .navigationBar)
                        #endif
                        .modifier(PlaceRoutes(phone: true, push: push, record: record, follow: follow, settings: openSettings))
                }
                // Over the page, not an inset on the stack: iOS doesn't pass that on to the pages in it, so the last row ended behind the bar (0.48).
                .overlay { if !typing, !ask.boxOpen, tab == p.rawValue { AboveTabs { bottom } } }
                #if os(iOS)
                .toolbar(ask.full ? .hidden : .visible, for: .tabBar)
                #endif
                .inspector(isPresented: chat(for: p.rawValue)) { JiraChatPanel() }
                .tabItem { Label(p.title, systemImage: p.symbol).accessibilityLabel(p == .today && waiting > 0 ? "\(p.title), \(waiting) waiting" : p.title) }
                .tag(p.rawValue)
            }
        }
        .tint(Theme.link)
        .background(Theme.ground.ignoresSafeArea())
        #if os(iOS)
        .background(SinkWatch())
        .background(SinkFollower())
        .onChange(of: paths[tab]?.count ?? 0) { _, _ in sink.up() }
        .onReceive(NotificationCenter.default.publisher(for: UIAccessibility.voiceOverStatusDidChangeNotification)) { _ in sink.up() }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in typing = true; BarRoom.shared.typing = true }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in typing = false; BarRoom.shared.typing = false }
        #endif
    }

    /// Over every page on iPhone, above the tabs: what was just changed, and Ask or find with Record.
    private var bottom: some View {
        VStack(spacing: 0) {
            PutAsideUndo().padding(.horizontal, 14).padding(.bottom, 4)
            InlineUndo(around: true).padding(.horizontal, 14)
            if call.on { CallBar().padding(.horizontal, 14).padding(.vertical, 8) } else if let about = ask.here, !ask.full, !ask.finding {
                HStack(spacing: 10) {
                    Group {
                        AskField(text: sheetTalk.talking != nil ? "Say or type your answer" : ask.inline && !ask.unsent.isEmpty ? ask.unsent : about.field, gives: about.explains || sheetTalk.talking != nil ? nil : about, open: { if sheetTalk.talking != nil { sheetTalk.want = .type } else if about.explains { ExplainTalk.shared.start() } else if about.isEverything, about.says == nil { push(.find) } else { ask.start(store, about: about) } },
                                 talk: { if sheetTalk.talking != nil { sheetTalk.want = .listen } else if about.explains { ExplainTalk.shared.start(listen: true) } else { ask.start(store, about: about, listen: true) } },
                                 say: about.explains ? nil : { said in if sheetTalk.talking != nil { sheetTalk.want = .said(said) } else { ask.start(store, about: about, asking: said) } })
                    }
                    Button(action: record) { RecordRound() }.buttonStyle(.plain)
                        .accessibilityLabel("Record").accessibilityHint("Starts listening at once. A meeting on your calendar now gives it its name.")
                }
                .padding(.horizontal, 16).padding(.vertical, 8)
            }
        }
        .frame(maxWidth: .infinity)
        // The page fades out on its way under the bars, so its words never show through behind "Ask or find". With nothing here, nothing is drawn.
        .background {
            if ask.here != nil, !ask.full {
            LinearGradient(stops: [.init(color: Theme.ground.opacity(0), location: 0), .init(color: Theme.ground.opacity(0.92), location: 0.3), .init(color: Theme.ground, location: 1)], startPoint: .top, endPoint: .bottom)
                .padding(.top, -22).ignoresSafeArea(edges: .bottom).allowsHitTesting(false)
            }
        }
        .animation(.easeOut(duration: 0.2), value: store.recentlyPutAside)
    }

    /// How many cards wait on Today: the same number the page counts.
    private var waiting: Int { store.todayCount(now: Date(), hasKey: hasKey) }

    /// Talk it through opens over the tab that asked for it, not over all three.
    private func chat(for key: String) -> Binding<Bool> {
        Binding(get: { jira.visible && here == key }, set: { if here == key { jira.visible = $0 } })
    }

    // MARK: iPad and Mac

    @ViewBuilder private var sidePanel: some View { if let t = undo.telling { TellPanel(tell: t, beside: true) { undo.telling = nil }.id(t.id) } else if let p = beside.page { BesidePanel(page: p) } else if ask.open { AskPanel() } else { JiraChatPanel() } }

    /// The sidebar and the page. On iPad the sidebar is ours, flush with the edge as drawn (0.31; Apple's floats over the page); when there isn't room beside
    /// the page it slides over it.
    #if os(iOS)
    private var split: some View {
        HStack(spacing: 0) {
            if isWide, columns != .detailOnly {
                if #available(iOS 26.0, *) {
                    sidebar.frame(width: 216).floating(RoundedRectangle(cornerRadius: Theme.Radius.bar, style: .continuous), touch: false).padding(.leading, 10).padding(.vertical, 10)
                } else {
                    sidebar.frame(width: 216).background(Theme.surface.ignoresSafeArea())
                    Rectangle().fill(Theme.hairline).frame(width: 1).ignoresSafeArea()
                }
            }
            // Over the page, so it doesn't move (0.33).
            pages.overlay(alignment: .bottom) { InlineUndo(around: true).frame(maxWidth: 640).padding(.horizontal, 28).padding(.bottom, undo.showing == nil ? 0 : 20) }
        }
        .overlay(alignment: .leading) {
            if !isWide, columns != .detailOnly {
                ZStack(alignment: .leading) {
                    Theme.scrim.ignoresSafeArea().onTapGesture { withAnimation { columns = .detailOnly } }.accessibilityLabel("Close the sidebar").accessibilityAddTraits(.isButton)
                    sidebar.frame(width: 240).background(Theme.surface.ignoresSafeArea())
                }
                .transition(.opacity)
            }
        }
        .onChange(of: columns) { _, now in if isWide { putAway = now == .detailOnly } }
        .overlay(alignment: .bottom) { PutAsideUndo().padding(.horizontal, 16).padding(.bottom, 12).frame(maxWidth: 520) }
        .overlay(alignment: .bottomTrailing) { if call.on { CallBar().frame(maxWidth: 400).padding(20) } }
        .background { keys }
    }
    #else
    private var split: some View {
        NavigationSplitView(columnVisibility: $columns) {
            sidebar.navigationSplitViewColumnWidth(min: 216, ideal: 216, max: 300)
        } detail: {
            // In a view of its own that's made new for each place: handed straight to the split view, macOS 26 kept a page opened from another on the
            // screen after its place had changed. The panel beside it has to be inside too (tried 9 ways, 2026-12-31).
            MacBeside(open: panelOpen, close: closePanel) { ZStack { Color.clear; pages }.id(stackID) } panel: { sidePanel }
        }
        .overlay(alignment: .bottom) { PutAsideUndo().padding(.horizontal, 16).padding(.bottom, 12).frame(maxWidth: 520) }
        .overlay(alignment: .bottomTrailing) { if call.on { CallBar().frame(maxWidth: 400).padding(20) } }
        .background { keys }
    }
    #endif

    #if os(macOS)
    private var stackPath: Binding<NavigationPath> { Binding(get: { live }, set: { live = $0; if shownAt == nil || shownAt == selection { paths[selection] = $0 } }) }
    private var shownPage: String { shownAt ?? selection }
    private var stackID: String { "\(shownPage)#\(rounds)" }
    /// On the Mac a page opened from another stays on the screen when the place under it is swapped, below a sidebar that says otherwise (2026-12-31).
    /// So it's gone back from first, as pressing Back does; then the place changes, with a stack of its own; then what was open there opens.
    private func arrive() {
        let to = selection
        Task { @MainActor in
            if !live.isEmpty {
                var still = Transaction(); still.disablesAnimations = true
                withTransaction(still) { live = NavigationPath() }
                try? await Task.sleep(nanoseconds: 150_000_000)
            }
            guard to == selection else { return }
            shownAt = to
            let was = paths[to] ?? NavigationPath()
            guard !was.isEmpty else { return }
            try? await Task.sleep(nanoseconds: 60_000_000)
            if to == selection { live = paths[to] ?? NavigationPath() }
        }
    }
    #else
    private var stackPath: Binding<NavigationPath> { path(selection) }
    private var shownPage: String { selection }
    private var stackID: String { selection }
    #endif

    private var pages: some View {
        NavigationStack(path: stackPath) {
            detail(shownPage).id(shownPage).modifier(AskSpot(about: detailAbout, phone: false, own: panelOpen || selection == Place.today.rawValue, find: { select(Self.find) }))
                #if os(iOS)
                .toolbar(columns == .detailOnly ? .visible : .hidden, for: .navigationBar)
                #endif
                .modifier(PlaceRoutes(phone: false, push: push, record: record, follow: follow, settings: openSettings))
        }
        .environment(\.takesPages, true)
        .id(stackID)
        #if os(macOS)
        .onChange(of: selection, initial: true) { _, _ in arrive() }
        .onChange(of: paths[selection] ?? NavigationPath()) { _, p in
            guard shownAt == selection, p != live else { return }
            live = p
            // The place it's already on, pressed again: back to its first page, with a new stack for the same reason as above.
            if p.isEmpty { let at = selection; Task { try? await Task.sleep(nanoseconds: 150_000_000); if at == selection, live.isEmpty { rounds += 1 } } }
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
                    Button(action: record) { Label("Record", systemImage: "record.circle") }.accessibilityHint("Starts listening at once")
                }
            }
        }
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
            key("3") { openWork(.actions) }
            key("4") { select(Place.projects.rawValue) }
            key("5") { open(.people) }
            key("6") { openWork(.questions) }
            key("7") { open(.discussions) }
            key("8") { select(Place.reports.rawValue) }
            key("9") { open(.prep) }
            Group {
                key("0") { open(.jira, in: .projects) }
                key("f") { select(Self.find) }
                key("j") { if ask.open { ask.putDown(store) } else { ask.start(store) } }
                key("r", [.command, .shift]) { record() }
                key(",") { openSettings() }
            }
        }
    }

    private func key(_ k: Character, _ m: EventModifiers = .command, _ go: @escaping () -> Void) -> some View {
        Button("", action: go).keyboardShortcut(KeyEquivalent(k), modifiers: m).opacity(0).frame(width: 0, height: 0).accessibilityHidden(true)
    }

    /// The ones that need a look first.
    private var projects: [ProjectStatus] {
        store.productsInOrder
    }

    private var placeMenu: some View {
        let name = Place(rawValue: selection)?.title ?? (selection == Self.find ? "Ask or find" : selection == Self.settingsPage ? "Settings" : selection == Self.people ? "People" : selection == Self.across ? "Across projects" : String(selection.dropFirst(Self.projectPrefix.count)))
        return Menu {
            ForEach(Place.allCases) { p in Button { select(p.rawValue) } label: { Label(p.title, systemImage: p.symbol) } }
            if !projects.isEmpty { Menu("Projects by name") { ForEach(projects) { p in Button(p.name) { select(Self.projectPrefix + p.name) } } } }
            if store.hasSharedMeetings { Button("Across projects") { select(Self.across) } }
            Divider()
            Button(action: follow) { Label("Follow a meeting", systemImage: "ipad.and.iphone") }
            Button(action: openSettings) { Label("Settings", systemImage: "gearshape") }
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
        VStack(alignment: .leading, spacing: 3) {
            #if os(iOS)
            // Settings beside the sidebar's own button (0.74, his idea). On the Mac both are in the window's bar.
            HStack(spacing: 6) {
                Spacer()
                gear
                Button { withAnimation { columns = .detailOnly } } label: { Image(systemName: "sidebar.leading").font(Theme.icon).foregroundStyle(Theme.ink).frame(width: 44, height: 44).contentShape(Rectangle()) }
                    .buttonStyle(.plain).accessibilityLabel("Hide sidebar")
            }
            .padding(.top, -14)
            #endif
            ForEach(Place.allCases) { p in side(p.title, p.rawValue, count: p == .today ? waiting : 0) { Pic(p.pic, 22) } }
            if !projects.isEmpty { sideProjects }
            Spacer(minLength: 12)
            Button(action: record) {
                HStack(spacing: 10) {
                    ZStack { Circle().strokeBorder(Theme.onAccent, lineWidth: 3); Circle().fill(Theme.onAccent).padding(5) }.frame(width: 20, height: 20)
                    Text("Record").font(Theme.Pic.text)
                }
                .foregroundStyle(Theme.onAccent).frame(maxWidth: .infinity, minHeight: 53)
                .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(Theme.accent))
                .platinumRail(cornerRadius: Theme.Radius.control)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Starts listening at once")
            Button(action: follow) {
                Text("Follow a meeting").font(Theme.Pic.button).foregroundStyle(Theme.ink).lineLimit(1).minimumScaleFactor(0.8).frame(maxWidth: .infinity, minHeight: 48)
                    .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).strokeBorder(Theme.outline, lineWidth: 1.5)).contentShape(Rectangle())
            }
            .buttonStyle(.plain).padding(.top, 5)
            .accessibilityHint("Work on a meeting your other device is recording, with the code it shows")
        }
        // A fixed width: names stay whole, and holding one shows it large.
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .padding(.horizontal, 12).padding(.top, 26).padding(.bottom, 18)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        #if os(macOS)
        .background(Theme.surface.ignoresSafeArea())
        .toolbar { ToolbarItem { gear } }
        #endif
        .contextMenu { if isWide { Button("Hide the sidebar") { withAnimation { columns = .detailOnly } } } }
    }

    private var gear: some View {
        let on = selection == Self.settingsPage
        return Button {
            openSettings()
            if !isWide { columns = .detailOnly }
        } label: {
            Image(systemName: on ? "gearshape.fill" : "gearshape").font(Theme.icon).foregroundStyle(on ? Theme.link : Theme.ink)
                #if os(iOS)
                .frame(width: 44, height: 44).contentShape(Rectangle())
                #endif
        }
        #if os(iOS)
        .buttonStyle(.plain)
        #else
        .help("Settings")
        #endif
        .accessibilityLabel("Settings").accessibilityAddTraits(on ? .isSelected : [])
    }

    private var pinned: Set<String> { Set(pinnedRaw.split(separator: "\n").map(String.init)) }
    private func pin(_ name: String) {
        var p = pinned
        let k = ProjectStatus.key(name)
        if p.contains(k) { p.remove(k) } else { p.insert(k) }
        pinnedRaw = p.sorted().joined(separator: "\n")
    }

    /// The ones that need the user, the ones they pinned, and the rest in one line that stays open once it's opened (0.63).
    private var sideProjects: some View {
        let need = store.needed(), s = SideProjects.split(projects.map { p in (p.name, store.levelShown(p), store.stand(p).mark == .warn, need[p.name] != nil) }, pinned: pinned)
        return ScrollView {
            VStack(alignment: .leading, spacing: 3) {
                if !s.need.isEmpty { sideLabel("NEED YOU, \(s.need.count)"); ForEach(s.need, id: \.self) { sideProject($0, why: need[$0]?.word) } }
                if !s.pinned.isEmpty { sideLabel("YOU PINNED"); ForEach(s.pinned, id: \.self) { sideProject($0) } }
                if !s.rest.isEmpty {
                    Button { withAnimation(.easeOut(duration: 0.2)) { restOpen.toggle() } } label: {
                        HStack(spacing: 9) {
                            Image(systemName: "chevron.right").font(Theme.caption.weight(.bold)).rotationEffect(.degrees(restOpen ? 90 : 0)).accessibilityHidden(true)
                            Text(SideProjects.more(s)).font(Theme.Pic.button).multilineTextAlignment(.leading)
                            Spacer(minLength: 0)
                        }
                        .foregroundStyle(Theme.ink).padding(.horizontal, 13).frame(minHeight: 45).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).padding(.top, 16).accessibilityValue(restOpen ? "Open" : "Folded")
                    if restOpen { ForEach(s.rest, id: \.self) { sideProject($0) } }
                }
                if store.hasSharedMeetings, restOpen || s.rest.isEmpty { side("Across projects", Self.across) { Image(systemName: "arrow.triangle.branch").font(Theme.icon).foregroundStyle(Theme.ink).frame(width: 20) } }
            }
        }
        .scrollBounceBehavior(.basedOnSize)
        .layoutPriority(1)
    }

    private func sideLabel(_ t: String) -> some View { PicLabel(t).padding(.horizontal, 13).padding(.top, 20).padding(.bottom, 2).accessibilityAddTraits(.isHeader) }

    private func sideProject(_ name: String, why: String? = nil) -> some View {
        let to = Self.projectPrefix + name, level = store.project(named: name).map { store.levelShown($0) } ?? .unknown, look = store.project(named: name).map { store.stand($0).mark == .warn } ?? false, on = pinned.contains(ProjectStatus.key(name))
        return Button {
            select(to)
            if !isWide { columns = .detailOnly }
        } label: {
            VStack(alignment: .leading, spacing: 1) {
                Text(name).font(Theme.Pic.text).foregroundStyle(Theme.ink).lineLimit(1)
                if let why {
                    HStack(spacing: 6) {
                        Image(systemName: "triangle.fill").font(Theme.caption2).foregroundStyle(Theme.warning).accessibilityHidden(true)
                        Text(why).font(Theme.Pic.sub).foregroundStyle(Theme.warning).lineLimit(1)
                    }
                } else { LevelShape(level: level, look: look) }
            }
            .padding(.horizontal, 13).padding(.vertical, 6).frame(maxWidth: .infinity, minHeight: 45, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(selection == to ? Theme.selected : Color.clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu { Button { withAnimation(.easeOut(duration: 0.2)) { pin(name) } } label: { Label(on ? "Unpin" : "Pin to the sidebar", systemImage: on ? "pin.slash" : "pin") } }
        .accessibilityAction(named: on ? "Unpin" : "Pin to the sidebar") { pin(name) }
        .accessibilityLabel((store.place(of: name).map { "Number \($0), " } ?? "") + "\(name), \(why ?? LevelShape.words(level, look: look))").accessibilityAddTraits(selection == to ? .isSelected : [])
        .accessibilityShowsLargeContentViewer { Text(name) }
    }

    private var sideLine: some View { Rectangle().fill(Theme.hairline).frame(height: 1).padding(.horizontal, 13).padding(.vertical, 8) }

    private func side<Icon: View>(_ title: String, _ to: String, count: Int = 0, spoken: String? = nil, @ViewBuilder _ icon: () -> Icon) -> some View {
        Button {
            select(to)
            if !isWide { columns = .detailOnly }
        } label: {
            HStack(spacing: 12) {
                icon()
                Text(title).font(Theme.Pic.text).foregroundStyle(Theme.ink).lineLimit(1)
                Spacer(minLength: 0)
                if count > 0 { Text("\(count)").font(Theme.Pic.text).foregroundStyle(Theme.inkSecondary) }
            }
            .padding(.horizontal, 13).frame(minHeight: 45)
            .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(selection == to ? Theme.selected : Color.clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel((spoken ?? title) + (count > 0 ? ", \(count) waiting" : ""))
        .accessibilityAddTraits(selection == to ? .isSelected : [])
        .accessibilityShowsLargeContentViewer { Text(title) }
    }

    /// What the first page of a place is about.
    private var detailAbout: AskAbout? {
        if selection.hasPrefix(Self.projectPrefix) { return AskAbout.page(.project(String(selection.dropFirst(Self.projectPrefix.count))), store) }
        if selection == Self.people { return AskAbout.people }
        return selection == Self.find ? nil : Place(rawValue: selection).map { AskAbout.place($0, store) } ?? AskAbout()
    }

    private var topBar: some View {
        Group { AskField(text: "Ask or find", small: true, gives: AskAbout()) { select(Self.find) } talk: { ask.start(store, about: AskAbout(), listen: true) } say: { ask.start(store, about: AskAbout(), asking: $0) } }.frame(maxWidth: 230)
    }

    @ViewBuilder private func detail(_ at: String) -> some View {
        if at.hasPrefix(Self.projectPrefix) {
            ProjectPlace(name: String(at.dropFirst(Self.projectPrefix.count)), wide: true, push: push)
        } else if at == Self.across {
            AcrossProjectsView(wide: true, push: push)
        } else if at == Self.find {
            FindPlace(wide: true, push: push, follow: follow, settings: openSettings)
        } else if at == Self.settingsPage {
            SettingsView(wide: true).onDisappear(perform: settled)
        } else if at == Self.people {
            PeopleFront(wide: true, push: push)
        } else {
            let p = Place(rawValue: at) ?? .today
            root(p).deskPageTitle(p.title)
        }
    }

    @ViewBuilder private func root(_ p: Place) -> some View {
        switch p {
        case .today:
            TodayTalkView(wide: !phone, ask: { push(.newDiscussion($0, "all")) }, push: push, hasKey: hasKey, settings: openSettings)
        case .projects: ProjectsPlace(wide: !phone, push: push)
        case .reports: ReportsPlace(wide: !phone, push: push, follow: follow)
        }
    }

    // MARK: Sample screens for pictures

    private func openDemo() {
        guard Demo.isOn, paths.isEmpty else { return }
        if let n = UserDefaults.standard.string(forKey: "demoPerson") { open(.person(n)); return }
        switch Demo.screen {
        case "p-ready", "brief", "p-note-agenda": if let m = CalendarReminders.shared.todaysMeetings().first { open(.ready(MeetingBrief.id(m.title, m.start)), in: .reports) }
        case "p-projects", "p-ranked", "p-ordering", "p-push", "p-push-ask", "p-push-sent": selection = "projects"
        case "p-push-why": if phone { open(.whyPush, in: .projects) } else { selection = "projects" }
        case "p-usage": open(.usage)
        case "p-push-tell": open(.tellAll, in: .projects)
        case "p-risk": if let i = store.project(named: "Orion")?.open(.risk).first { open(.thing("line", i.id.uuidString), in: .projects) }
        case "p-decision": if let i = store.projects.lazy.compactMap({ $0.open(.decision).last }).first { open(.thing("line", i.id.uuidString), in: .projects) }
        case "p-onequestion": if let q = store.project(named: "Orion")?.openGaps.first { let r = ThingRef.question(q, project: "Orion"); open(.thing(r.kind, r.id), in: .projects) }
        case "p-persondetails": open(.details(.person("Ravi Shah")), in: .projects)
        case "p-teamdetails": if let a = store.knowHow.areas.first { open(.details(.area(a.id)), in: .projects) }
        case "p-riskdetails": if let i = store.project(named: "Orion")?.open(.risk).first { open(.details(.thing("line", i.id.uuidString)), in: .projects) }
        case "p-projectdetails": open(.details(.project("Orion")), in: .projects)
        case "p-call": JonasCall.shared.pose(.listening, said: "How\u{2019}s Orion doing?", answer: "")
        case "p-call-talk": open(.project("Orion"), in: .projects); JonasCall.shared.pose(.talking, said: "How\u{2019}s Orion doing?", answer: "It\u{2019}s at risk. The copy test is late, and the cutover waits on it.")
        case "p-call-change": open(.project("Orion"), in: .projects); JonasCall.shared.pose(.listening, said: "Move it to the 28th", answer: "Done. That\u{2019}s the day Vega tests. Want me to write to Kim?", lit: store.project(named: "Orion")?.open(.milestone).first?.id.uuidString)
        case "p-person": if phone { open(.person("Ravi Shah"), in: .projects) } else { selection = Self.people }
        case "p-follow": open(.follows)
        case "p-started": open(.started)
        case "p-planned", "p-planback": open(.planBack("Orion"))
        case "p-report", "p-reported": open(.update(""))
        case "p-close", "p-closing", "p-quiet", "p-quiet-after": open(.closeOut, in: .projects)
        case "p-follow-work": UserDefaults.standard.set("Actions", forKey: "workPart"); UserDefaults.standard.set(false, forKey: "workFront"); UserDefaults.standard.set(false, forKey: "actionsMineOnly"); open(.work, in: .projects)
        case "p-actionpage": if let r = store.rankedActions(for: "Orion").first { open(.thing("action", r.id.uuidString), in: .projects) }
        case "p-meetingpage": if let m = store.keptMeetings.first(where: { $0.title == "Orion sync" }) { open(.meeting(m.id), in: .reports) }
        case "p-teampage": if let a = store.knowHow.areas.first { open(.area(a.id), in: .projects) }
        case "p-ticket": open(.jiraItem("ORION-31"), in: .projects)
        case let s where s.hasPrefix("p-thing"): if let i = store.project(named: "Orion")?.items.first(where: { $0.text.hasPrefix("Monitoring") }) { open(.thing("line", i.id.uuidString), in: .projects) }
        case let s where s.hasPrefix("p-import"): open(.jiraImport, in: .projects)
        case let s where s.hasPrefix("p-jirafix") && s != "p-jirafix-today": open(.jiraReview, in: .projects)
        case "p-run": open(.project("Orion"))
        case "p-sheet", "p-sheet-talk": if let id = store.work.sheets.first?.id { open(.sheet(id), in: .projects) }
        case "p-askperson", "p-askperson-after": open(.askPerson("Ravi Shah"), in: .projects)
        case "p-sprint", "p-sprint-report": open(.sprintReports)
        case "p-voices": if let id = store.keptMeetings.first(where: { !($0.voices ?? []).isEmpty })?.id { open(.meeting(id), in: .reports) }
        case "p-question": open(.questions, in: .projects)
        case "p-planning": open(.meeting(Demo.planningID), in: .reports)
        case "p-team": open(.area(Subject.key("Database")), in: .projects)
        case "p-decisions": open(.decisions(MeetingLibrary.Kind.projects.rawValue, "Orion"), in: .projects)
        case "p-front": open(.work, in: .projects)
        case "p-between": if phone { open(.people) } else { selection = Self.people }
        case "p-everyone", "p-goesby": open(.everyone)
        case "p-people": if phone { open(.people) } else { selection = Self.people }
        case "p-work", "p-action", "p-tojira": UserDefaults.standard.set("Actions", forKey: "workPart"); UserDefaults.standard.set(false, forKey: "workFront"); UserDefaults.standard.set(false, forKey: "actionsMineOnly"); open(.work, in: .projects)
        case "p-jira", "p-jiraproof": UserDefaults.standard.set("Jira", forKey: "workPart"); UserDefaults.standard.set(false, forKey: "workFront"); UserDefaults.standard.removeObject(forKey: "jiraProofSeen"); open(.work, in: .projects)
        case "p-jiraone", "p-jiradone", "p-jiramail":
            UserDefaults.standard.set("Jira", forKey: "workPart"); UserDefaults.standard.set(false, forKey: "workFront"); UserDefaults.standard.set("yes", forKey: "jiraAdmin")
            if phone { open(Demo.screen == "p-jiramail" ? .jiraSend : .jiraReview, in: .projects) } else { open(.work, in: .projects) }
        case "p-risks": UserDefaults.standard.set("Risks", forKey: "workPart"); UserDefaults.standard.set(false, forKey: "workFront"); open(.work, in: .projects)
        case "p-share": if phone { open(.share("Orion"), in: .projects) } else { selection = Self.projectPrefix + "Orion"; paths[selection] = NavigationPath([DeskRoute.share("Orion")]) }
        case "p-settle", "p-settle-tell": settling = true
        case "p-give": Give.shared.draft = .words("From: Ravi Shah\nSent: Tuesday, December 29, 2026 1:12 PM\nSubject: Orion cutover moved\n\n" + Demo.giveEmail(Date()))
        case "p-give-found", "p-give-unsure": if let id = Demo.givenID { Give.shared.checking = .init(id: id) }
        case "p-teams", "p-teams-people", "p-teams-voices": open(.oldMeetings)
        case "p-unnamed": open(.voices, in: .reports)
        case "p-teams-meeting": if let id = Demo.givenID { open(.meeting(id)) }
        case "p-teams-person": open(.person("Kim Park"))
        case "p-give-source": open(.learned)
        case "p-give-list": open(.meetings, in: .reports)
        case let s where s.hasPrefix("p-meetings"): open(.meetings, in: .reports)
        case let s where s.hasPrefix("p-part-"): if phone { open(.project("Orion"), in: .projects) } else { selection = Self.projectPrefix + "Orion" }
        case "p-reports": selection = Place.reports.rawValue
        case "p-recipe": open(.recipe(store.work.reports.dropFirst().first?.id), in: .reports)
        case "p-filed": if let id = store.work.filed.last?.id { open(.filed(id), in: .reports) }
        case "p-frees": if let m = store.todayList(Date()).live.first { open(.frees(m.id)) }
        case "p-matter-project": if phone { open(.project("Orion"), in: .projects) } else { selection = Self.projectPrefix + "Orion" }
        case "p-project", "p-ask", "p-tell":
            if Demo.screen == "p-tell" { Task { try? await Task.sleep(nanoseconds: 1_500_000_000); Demo.moveCutover(store) } }
            if phone { open(.project("Orion"), in: .projects) } else { selection = Self.projectPrefix + "Orion" }
        case "work": open(.work, in: .projects)
        case "projects": selection = "projects"
        case "meetings": open(.meetings, in: .reports)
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
        case "p-explain", "p-explain-ask": open(.explain)
        case "p-mywork", "p-myteams", "p-myprojects": if phone { open(.explain); push(.myWork(Demo.workPart ?? "Teams")) } else { open(.explain) }
        case "orgmap": open(.map(Demo.orgMapID))
        case "processmap": open(.map(Demo.processMapID))
        case "jiraplan": open(.jira, in: .projects)
        case "jirareview": open(.jiraReview, in: .projects)
        case "oldmeetings", "oldmeetings-split", "oldmeetings-done": open(.oldMeetings)
        case "jirasend": open(.jiraSend, in: .projects)
        case "team": if phone { open(.project("OPS TEAM"), in: .projects) } else { selection = Self.projectPrefix + "OPS TEAM" }
        case "find": if phone { open(.find) } else { selection = Self.find }
        case "tasks": UserDefaults.standard.set("Questions", forKey: "workPart"); UserDefaults.standard.set(false, forKey: "workFront"); open(.work, in: .projects)
        case "mergecard", "manycards": open(.discussion(Demo.changesID))
        case "checks": open(.checks)
        case "learned": open(.learned)
        case "drums", "followset": openSettings()
        case "quiet": open(.quiet)
        case "triage", "triagenoplan": open(.triage, in: .projects)
        case "morning": open(.morning)
        case "asking", "asking-answer", "asking-done", "asking-message": open(.discussion(Demo.askingID))
        case "askanywhere": if phone { open(.project("ORION"), in: .projects) } else { selection = Self.projectPrefix + "ORION" }
        case "cleanrisks": open(.cleanRisks)
        case "piplan": open(.piPlan, in: .projects)
        case "jobs": open(.jobs)
        case "jobstart": open(.jobStart(.premortem, "ORION"))
        case "job-premortem", "job-agenda", "job-themes", "job-audiences", "job-retro":
            if let r = store.work.runs.first(where: { "job-" + $0.kind.rawValue == Demo.screen }) { open(.job(r.id)) }
        case "thread": open(.thread("ORION"), in: .projects)
        case "p-settings", "features": openSettings()
        case "slides": open(.make(.slides, "ORION"), in: .projects)
        case "onepage": open(.make(.page, "ORION"), in: .projects)
        case "story": open(.make(.story, "ORION"), in: .projects)
        case "practice": open(.make(.practice, "ORION"), in: .projects)
        case "risks", "risktalk", "notrisk": UserDefaults.standard.set("Risks", forKey: "workPart"); UserDefaults.standard.set(false, forKey: "workFront"); open(.work, in: .projects)
        default: selection = "today"
        }
    }
}

/// Every page that opens from a place.
/// How tall the bar over the pages is on iPhone, and where the tab bar under it really starts.
@MainActor
private final class BarFall: ObservableObject {
    /// How far the bar over the pages has gone down: into the tabs' place while they're away.
    @Published var drop: CGFloat = 0
}

@MainActor
private final class BarRoom: ObservableObject {
    static let shared = BarRoom()
    @Published var height: CGFloat = 0
    @Published var typing = false
    /// The tab bar's own top in the window, asked of the system. iOS can lose track of the room it takes after a chat or the keyboard, and what's above it then slid down behind it (0.49).
    @Published private(set) var tabsTop: CGFloat = .infinity

    /// Kept apart, so only the bar over the pages is drawn again while it moves, never the pages (0.81).
    let fall = BarFall()
    /// One slow, even move for the tabs and the bar over them (0.77.1: the first one was too sudden, and the button that stood for the tabs is gone).
    static let move: TimeInterval = 0.55

    /// The tabs glide down and fade, and the bar over them settles where they were; the page itself doesn't move.
    func sink(_ on: Bool) {
        #if os(iOS)
        guard let window = UIApplication.shared.connectedScenes.compactMap({ ($0 as? UIWindowScene)?.keyWindow }).first, let bar = Self.tabBar(window.rootViewController) else { return }
        look()
        let still = UIAccessibility.isReduceMotionEnabled, way = tabsTop == .infinity ? 49 : max(window.bounds.height - window.safeAreaInsets.bottom - tabsTop, 0)
        // What's drawn in it moves, not the bar: iOS puts the bar itself back whenever it lays the page out.
        let to = on && !still ? CATransform3DMakeTranslation(0, way + 24, 0) : CATransform3DIdentity
        let a = CABasicAnimation(keyPath: "sublayerTransform")
        a.fromValue = bar.layer.presentation()?.sublayerTransform ?? bar.layer.sublayerTransform
        a.toValue = to
        a.duration = Self.move
        a.timingFunction = CAMediaTimingFunction(controlPoints: 0.32, 0.72, 0.24, 1)
        bar.layer.sublayerTransform = to
        bar.layer.add(a, forKey: "sink")
        bar.isUserInteractionEnabled = !on
        UIView.animate(withDuration: Self.move * 0.8, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction, .curveEaseInOut]) { bar.alpha = on ? 0 : 1 }
        withAnimation(still ? nil : .timingCurve(0.32, 0.72, 0.24, 1, duration: Self.move)) { fall.drop = on ? way : 0 }
        #endif
    }

    func look() {
        #if os(iOS)
        guard let window = UIApplication.shared.connectedScenes.compactMap({ ($0 as? UIWindowScene)?.keyWindow }).first, let bar = Self.tabBar(window.rootViewController), !bar.isHidden, bar.alpha > 0.9, bar.window != nil else { return }
        let top = bar.convert(bar.bounds, to: nil).minY
        // Only a bar that's in its place: on its way in or out it says nothing.
        guard top > window.bounds.height * 0.6, top < window.bounds.height - 40, abs(top - tabsTop) > 0.5 || tabsTop == .infinity else { return }
        tabsTop = top
        #endif
    }
    #if os(iOS)
    private static func tabBar(_ v: UIViewController?) -> UITabBar? {
        guard let v else { return nil }
        if let t = v as? UITabBarController { return t.tabBar }
        for c in v.children { if let t = tabBar(c) { return t } }
        return tabBar(v.presentedViewController)
    }
    #endif
}

/// The tabs glide away while a page is scrolled down, with Ask or find and Record in their place, and come back when it's scrolled up (0.77, his recording,
/// 2026-12-31). Apple's own version didn't shrink on these pages and coloured Record (tried for 0.76), so this is ours. iPhone only.
@MainActor
final class TabSink: NSObject, ObservableObject {
    static let shared = TabSink()
    @Published private(set) var down = false
    func up() {
        #if os(iOS)
        atTop = nil
        #endif
        if down { down = false }
    }

    #if os(iOS)
    private weak var window: UIWindow?
    private weak var page: UIScrollView?
    private var from: CGFloat = 0
    private var atTop: NSKeyValueObservation?
    /// Watches the finger, not each page: every list and page moves the same way, and nothing on them has to know.
    func watch(_ w: UIWindow) {
        guard window !== w else { return }
        window = w
        let g = UIPanGestureRecognizer(target: self, action: #selector(moved))
        g.cancelsTouchesInView = false
        g.delaysTouchesBegan = false
        g.delaysTouchesEnded = false
        g.delegate = self
        w.addGestureRecognizer(g)
    }

    @objc private func moved(_ g: UIPanGestureRecognizer) {
        guard let w = window, !UIAccessibility.isVoiceOverRunning, UIDevice.current.userInterfaceIdiom == .phone else { up(); return }
        switch g.state {
        case .began:
            page = Self.page(under: g.location(in: w), in: w)
            from = g.translation(in: w).y
        case .changed:
            // A page with no more to scroll: pulling down still brings them back.
            guard let p = page else { if g.translation(in: w).y - from > 24 { up() }; return }
            let y = g.translation(in: w).y, top = p.contentOffset.y + p.adjustedContentInset.top
            if top < 12 { up(); from = y; return }
            // A little way the same way, so a resting thumb does nothing.
            if y - from < -24 { if !down { down = true; watchTop(p) }; from = y } else if y - from > 24 { up(); from = y }
        default: break
        }
    }

    /// Back at the top by any way, such as a tap on the clock, they're back too.
    private func watchTop(_ p: UIScrollView) {
        atTop = p.observe(\.contentOffset) { [weak self] p, _ in
            MainActor.assumeIsolated { if p.contentOffset.y + p.adjustedContentInset.top < 4 { self?.up() } }
        }
    }

    /// The page being scrolled: one that goes up and down, has more than fits, and isn't a sheet over it.
    private static func page(under at: CGPoint, in w: UIWindow) -> UIScrollView? {
        var v = w.hitTest(at, with: nil)
        while let x = v {
            if let s = x as? UIScrollView, !(s is UITextView), s.isScrollEnabled, s.bounds.height > w.bounds.height * 0.5, s.contentSize.height > s.bounds.height - s.adjustedContentInset.top - s.adjustedContentInset.bottom + 90 { return s }
            v = x.superview
        }
        return nil
    }
    #endif
}

#if os(iOS)
extension TabSink: UIGestureRecognizerDelegate {
    nonisolated func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
}

/// Finds the window once the page is in it.
private struct SinkWatch: UIViewRepresentable {
    final class Finder: UIView { override func didMoveToWindow() { super.didMoveToWindow(); if let window { TabSink.shared.watch(window) } } }
    func makeUIView(context: Context) -> Finder { let v = Finder(); v.isUserInteractionEnabled = false; v.isHidden = true; return v }
    func updateUIView(_ v: Finder, context: Context) {}
}
#endif

/// A place's first page, drawn again only when what it shows changes. A tap on another tab used to draw all three again, and iOS held the tab bar's glass mid-stretch while it waited (0.80).
private struct StillPage<Page: View>: View, Equatable {
    let key: String
    @ViewBuilder let page: () -> Page
    nonisolated static func == (a: Self, b: Self) -> Bool { a.key == b.key }
    var body: some View { page() }
}

#if os(iOS)
/// Moves the tabs when the thumb says so, without any page being drawn again. Only where the Ask bar is there to take their place.
private struct SinkFollower: View {
    @ObservedObject private var sink = TabSink.shared
    @ObservedObject private var ask = AskAnywhere.shared
    var body: some View {
        Color.clear.accessibilityHidden(true).onChange(of: sink.down && ask.here != nil && !ask.full) { _, on in BarRoom.shared.sink(on) }
    }
}
#endif

/// Holds the bar just above the tab bar, wherever iOS says the page ends.
private struct AboveTabs<Bar: View>: View {
    @ViewBuilder let bar: Bar
    @ObservedObject private var room = BarRoom.shared
    @ObservedObject private var fall = BarRoom.shared.fall

    var body: some View {
        GeometryReader { g in
            let end = g.frame(in: .global).maxY, under = end - room.tabsTop, lift = under > 4 ? under : 0
            bar
                .background(GeometryReader { b in Color.clear.onAppear { room.height = b.size.height + lift }.onChange(of: b.size.height + lift) { _, h in room.height = h } })
                .padding(.bottom, lift)
                .offset(y: fall.drop)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                .onAppear { room.look() }
                .onChange(of: end) { _, _ in
                    room.look()
                    Task { try? await Task.sleep(nanoseconds: 600_000_000); room.look() }
                }
        }
    }
}

/// Room at the end of a page for the bar over it, so its last row can always be read and tapped.
private struct RoomForBar: ViewModifier {
    let on: Bool
    @ObservedObject private var bar = BarRoom.shared
    func body(content: Content) -> some View {
        content.safeAreaInset(edge: .bottom, spacing: 0) { Color.clear.frame(height: on && !bar.typing ? bar.height : 0).allowsHitTesting(false).accessibilityHidden(true) }
    }
}

extension View {
    /// For a page another page opens by itself: the places give room only to the ones they open, so the last buttons sat under the bar (0.58).
    func roomForBar(_ on: Bool = true) -> some View { modifier(RoomForBar(on: on)) }
}

#if os(macOS)
/// The panel beside the page on the Mac (0.85). Apple's inspector on a stack inside a split view kept every page opened from another from being drawn: the button looked dead, and
/// then Back did. Dragging its edge makes it wider or narrower; where there isn't room for both, it lies over the page instead of squeezing it.
private struct MacBeside<Page: View, Panel: View>: View {
    let open: Bool
    let close: () -> Void
    @ViewBuilder let page: () -> Page
    @ViewBuilder let panel: () -> Panel
    @AppStorage("besideWidth") private var kept = 400.0
    @State private var room: CGFloat = 1000
    @State private var from: Double?

    private var width: CGFloat { min(max(kept, 320), 560) }
    private var over: Bool { room - width < 460 }

    var body: some View {
        HStack(spacing: 0) {
            page().frame(maxWidth: .infinity, maxHeight: .infinity)
            if open, !over { edge; panel().frame(width: width) }
        }
        .overlay(alignment: .trailing) {
            if open, over {
                ZStack(alignment: .trailing) {
                    Theme.scrim.ignoresSafeArea().onTapGesture(perform: close).accessibilityLabel("Close the side panel").accessibilityAddTraits(.isButton)
                    panel().frame(width: min(width, max(300, room - 40))).background(Theme.ground.ignoresSafeArea())
                }
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { room = $0 }
    }

    private var edge: some View {
        Rectangle().fill(Theme.hairline).frame(width: 1).ignoresSafeArea()
            .overlay {
                Color.clear.frame(width: 11).contentShape(Rectangle())
                    .onHover { $0 ? NSCursor.resizeLeftRight.push() : NSCursor.pop() }
                    .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global).onChanged { g in
                        let start = from ?? Double(width)
                        from = start; kept = min(max(start - g.translation.width, 320), 560)
                    }.onEnded { _ in from = nil })
                    .accessibilityElement().accessibilityLabel("Side panel width").accessibilityValue("\(Int(width))")
                    .accessibilityAdjustableAction { kept = min(max(Double(width) + ($0 == .increment ? 40 : -40), 320), 560) }
            }
            .zIndex(1)
    }
}
#endif

private struct PlaceRoutes: ViewModifier {
    let phone: Bool
    let push: (DeskRoute) -> Void
    let record: () -> Void
    let follow: () -> Void
    let settings: () -> Void
    @EnvironmentObject private var store: MeetingStore

    func body(content: Content) -> some View {
        let person: @MainActor (String) -> Void = { push(.person($0)) }
        content
            .environment(\.openPerson, person)
            .navigationDestination(for: DeskRoute.self) { r in page(r).modifier(RoomForBar(on: phone)).environment(\.openPerson, person).modifier(AskSpot(about: !phone && r == .explain ? nil : AskAbout.page(r, store), phone: phone, full: AskAbout.isFull(r), inBar: true)) }
            .navigationDestination(for: ShownPage.self) { $0.view.modifier(RoomForBar(on: phone)) }
            .navigationDestination(for: HomeView.Route.self) { route in
                if case .meeting(let id) = route { MeetingDetailView(meetingID: id).modifier(RoomForBar(on: phone)).environment(\.openPerson, person).modifier(AskSpot(about: AskAbout.page(.meeting(id), store), phone: phone, inBar: true)) }
            }
    }

    private func page(_ route: DeskRoute) -> AnyView {
        if case .details(let r) = route { return AnyView(shown(r).environment(\.showsDetails, true)) }
        return AnyView(shown(route))
    }

    @ViewBuilder private func shown(_ route: DeskRoute) -> some View {
        switch route {
        case .details: EmptyView()
        case .follows: FollowPage(wide: !phone)
        case .started: StartedPage(wide: !phone)
        case .closeOut: CloseOutPage(wide: !phone)
        case .notFollowed: NotFollowedPage(wide: !phone, push: push)
        case .tellLater: TellLaterPage(wide: !phone)
        case .ready(let id): ReadyPage(id: id, wide: !phone, push: push)
        case .meeting(let id): MeetingDetailView(meetingID: id)
        case .status(let name): ProjectStatusView(name: name)
        case .project(let name): ProjectPlace(name: name, wide: !phone, push: push)
        case .projectGroup(let n, let g): ProjectGroupPage(project: n, id: g, wide: !phone, push: push)
        case .productArea(let p, let a): ProductAreaView(project: p, areaID: a, push: push)
        case .whoOnWhat: WhoOnWhat(wide: !phone, push: push)
        case .across: AcrossProjectsView(wide: !phone, push: push)
        case .maps: MapsView(wide: !phone, push: push)
        case .map(let id): MapPage(id: id, wide: !phone)
        case .explain: ExplainWorkPage(wide: !phone, push: push)
        case .myWork(let p): MyWorkPage(part: p, push: push)
        case .area(let id): AreaView(id: id, wide: !phone, push: push) { push(.person($0)) }
        case .person(let name): PersonView(name: name, sort: { push(.across) })
        case .people: PeopleFront(wide: !phone, push: push)
        case .everyone: OrgView(beside: !phone, openArea: { push(.area($0)) }, openPerson: { push(.person($0)) }, openMaps: { push(.explain) }, openAcross: { push(.across) }, openWho: { push(.whoOnWhat) })
        case .questions:
            QuestionsHome(beside: !phone, discuss: { q in push(.newDiscussion(q.text, q.projects.first.map { DiscussionScope.project($0).raw } ?? "all")) })
        case .discussion(let id): if let d = store.discussions.first(where: { $0.id == id }) { DiscussionView(discussion: d) }
        case .newDiscussion(let q, let scope): OneTalkPage(start: q, about: AskAbout.scoped(DiscussionScope(raw: scope), store))
        case .changeRisks(let scope): DiscussionView(scope: DiscussionScope(raw: scope), risks: true)
        case .checks: ChecksPage(push: push)
        case .learned: LearnedView(wide: !phone)
        case .quiet: QuietPage(wide: !phone, push: push)
        case .make(let k, let p): MakePage(kind: k, project: p, wide: !phone)
        case .share(let p): ShareView(project: p, wide: !phone, push: push)
        case .jiraMore: JiraPlanView(wide: !phone, push: push)
        case .jobs: JobsPage(wide: !phone, push: push)
        case .jobStart(let k, let p): JobStart(kind: k, project: p, push: push)
        case .job(let id): JobPage(id: id, wide: !phone, push: push)
        case .thread(let p): OneTalkPage(start: "", about: AskAbout.scoped(.project(p), store), only: true)
        case .cleanRisks: CleanRisksPage(wide: !phone)
        case .morning: MorningPage(wide: !phone)
        case .triage: TriagePage(wide: !phone, push: push)
        case .piPlan: PlanPage(wide: !phone, push: push)
        case .discussions:
            if phone { DiscussionListView { d in push(d.map { DeskRoute.discussion($0.id) } ?? DeskRoute.newDiscussion("", "all")) } } else { DeskDiscussionsView() }
        case .inbox:
            if phone { PhoneInboxView(openArea: { push(.area($0)) }, openStatus: { push(.project($0)) }) } else { DeskInboxView(push: push) }
        case .settle: SettlePage()
        case .update(let k): UpdateView(kind: DailyUpdate.Kind(rawValue: k), wide: !phone)
        case .planBack(let p): PlanBackPage(project: p, wide: !phone)
        case .report(let id): UpdateView(report: id, wide: !phone)
        case .sprintReports: UpdateView(sprint: true, wide: !phone)
        case .allMeetings: AllMeetingsView(push: push)
        case .meetings: AllMeetingsView(wide: !phone, place: true, push: push, follow: follow)
        case .work: WorkPlace(wide: !phone, push: push)
        case .frees(let id): FreesPage(id: id, wide: !phone, push: push)
        case .filed(let id): FiledReportPage(id: id, wide: !phone, push: push)
        case .oldReports: OldReportsPage(wide: !phone, push: push)
        case .recipe(let id): RecipePage(id: id, wide: !phone, push: push)
        case .given: AllMeetingsView(wide: !phone, place: true, start: .given, push: push, follow: follow)
        case .shelf(let k, let name):
            ShelfView(kind: MeetingLibrary.Kind(rawValue: k) ?? .projects, name: name, wide: !phone, open: { push(.meeting($0)) },
                      status: { push(.project($0)) }, log: { push(.decisions(k, name)) })
        case .askAbout(let q): AskView(initialQuestion: q)
        case .prep: DeskMeetingsView(push: push, record: record)
        case .find: FindPlace(wide: !phone, push: push, follow: follow, settings: settings)
        case .archived: MeetingListView(kind: .archived)
        case .deleted: MeetingListView(kind: .deleted)
        case .jira: JiraPlanView(wide: !phone, push: push)
        case .jiraItem(let key): JiraItemView(key: key, push: push)
        case .jiraProject(let p): JiraPlanView(wide: !phone, push: push, initialProject: p)
        case .jiraSend: JiraEmailPage(wide: !phone, push: push)
        case .jiraChanges: JiraSendView(push: push)
        case .oldMeetings: OldMeetingsView(wide: !phone, push: push)
        case .voices: UnnamedVoicesPage(wide: !phone)
        case .jiraReview: JiraReviewView(wide: !phone, push: push)
        case .jiraImport: JiraImportPage(wide: !phone, push: push)
        case .thing("action", let id): if let a = store.action(ThingRef(kind: "action", id: id)) { ActionPage(actionID: a.action.id, meetingID: a.meeting.id, menu: AnyView(EmptyView()), hasMenu: false, full: true) } else { Text("This isn\u{2019}t kept any more.").foregroundStyle(Theme.inkSecondary).screenBackground() }
        case .thing(let k, let id): ThingPage(thing: ThingRef(kind: k, id: id), wide: !phone, push: push)
        case .matter(let id): MatterRoute(id: id, push: push)
        case .usage: UsagePage(wide: !phone)
        case .whyPush: WhyPushPage(wide: !phone, push: push)
        case .tellAll: TellAllPage(wide: !phone, push: push)
        case .decisions(let k, let n): DecisionLogPage(kind: MeetingLibrary.Kind(rawValue: k) ?? .projects, name: n, wide: !phone, push: push)
        case .todayPart(let p): TodayTalkView(ask: { push(.newDiscussion($0, "all")) }, push: push, hasKey: ClaudeClient.current() != nil, settings: settings, part: DayPart(rawValue: p) ?? .more)
        case .sheet(let id): SheetPage(id: id, wide: !phone, push: push)
        case .askPerson(let n): AskPersonPage(name: n, wide: !phone, push: push)
        }
    }
}

/// Everything that needs the user, one project at a time, as a page.
private struct SettlePage: View {
    @Environment(\.dismiss) private var dismiss
    var body: some View { SettleView(source: .all) { dismiss() }.deskPageTitle("What changed") }
}


import SwiftUI

extension MeetingStore {
    /// A project's meetings, whatever name it was called by, newest first.
    func projectMeetings(_ name: String) -> [Meeting] { once("meetings|" + name) { findMeetings(name) } }
    private func findMeetings(_ name: String) -> [Meeting] {
        let page = project(named: name)
        return keptMeetings.filter { m in
            MeetingLibrary.projects(of: m).contains { page?.matches($0) ?? (MeetingLibrary.key($0) == MeetingLibrary.key(name)) }
        }
        .sorted { $0.startedAt > $1.startedAt }
    }

    func line(for name: String) -> ProjectLine {
        once("line|" + name) { ProjectLine.build(project(named: name), meetings: projectMeetings(name), jira: jiraItems(forPage: name)) }
    }
}

/// Every project and how it stands, the ones that need a look first (0.12).
struct ProjectsPlace: View {
    var wide = false
    let push: (DeskRoute) -> Void
    @EnvironmentObject private var store: MeetingStore
    @State private var adding = false
    @State private var typed = ""

    @State private var ordering = Demo.isOn && Demo.screen == "p-ordering"

    var body: some View {
        if ordering { SetOrderPage(wide: wide) { ordering = false } } else { list }
    }

    private var list: some View {
        let teams = store.teamPages
        let pages = store.productsInOrder
        let heard = store.newProjectNames
        return ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .top, spacing: 12) {
                    BigTitle("Projects", wide: wide)
                    if pages.count > 1 { Button("Set order") { ordering = true }.buttonStyle(SmallButtonStyle(primary: false, compact: true)).fixedSize().accessibilityHint("Puts what matters most to you first") }
                }
                if let h = store.orderHeard { OrderHeardCard(heard: h) }
                if let g = store.portfolioGap { PortfolioGapCard(gap: g, open: { push(.project(g.project)) }) }
                TwoOrders(open: { push(.project($0)) }).frame(maxWidth: wide ? 620 : .infinity)
                NewProjectNames(most: 5)
                if pages.isEmpty, heard.isEmpty {
                    Text("Name a project, or record a meeting and Jonas asks about the names it hears.").font(Theme.callout).foregroundStyle(Theme.inkSecondary)
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: wide ? 320 : 280), spacing: 14, alignment: .top)], alignment: .leading, spacing: 14) {
                    ForEach(pages) { p in Button { push(.project(p.name)) } label: { card(p) }.buttonStyle(.plain) }
                }
                pulled
                if !teams.isEmpty {
                    Text("TEAMS").sectionLabel()
                    ForEach(teams) { t in
                        Button { push(.area(Subject.key(t.name))) } label: {
                            let w = store.wholeTeam(t.name).map { store.teamWork($0) }, n = (w?.own.count ?? 0) + t.items.filter { !$0.closed && $0.kind != .decision }.count
                            PlaceRow(title: t.name, detail: n == 0 ? "Work that isn't for one project" : "\(n) for the whole team", symbol: "person.3")
                        }
                        .buttonStyle(.plain)
                    }
                }
                VStack(spacing: 0) {
                    word("New project") { typed = ""; adding = true }
                    if !pages.isEmpty { word("Reports") { push(.update("")) } }
                    if store.hasSharedMeetings { word("Across projects") { push(.across) } }
                    if !pages.isEmpty, !store.knowHow.areas.isEmpty { word("Who is on what") { push(.whoOnWhat) } }
                    word(store.jira.isEmpty ? "Bring in Jira" : "Jira") { push(.jira) }
                }
                .frame(maxWidth: .infinity)
            }
            .padding(.horizontal, wide ? 28 : 18).padding(.top, wide ? 16 : 12).padding(.bottom, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .screenBackground()
        .alert("New project", isPresented: $adding) {
            TextField("Name", text: $typed)
            Button("Add") { store.addProject(typed) }
            Button("Cancel", role: .cancel) {}
        }
    }

    private func word(_ t: String, _ go: @escaping () -> Void) -> some View {
        Button(action: go) { Text(t).font(Theme.Pic.button).foregroundStyle(Theme.link).frame(minHeight: 44).padding(.horizontal, 20).contentShape(Rectangle()) }.buttonStyle(.plain)
    }

    /// Its name, its line, and the one thing to know.
    private func card(_ p: ProjectStatus) -> some View {
        let next = store.line(for: p.name).ahead.first
        let why = StatusReport.say(p, signals: store.statusSignals(p))
        let say = !why.isEmpty ? why : next.map { "\($0.late ? "Was due" : "Next:") \(ShelfView.day($0.date)), \($0.text)" } ?? "Nothing heard yet"
        return VStack(alignment: .leading, spacing: 10) {
            MiniLine(name: p.name, level: p.level, line: store.line(for: p.name), place: store.place(of: p.name)).frame(maxWidth: 300, alignment: .leading)
            Text(say.hasSuffix(".") ? String(say.dropLast()) : say).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).lineLimit(2).multilineTextAlignment(.leading)
        }
        .glassCard()
        .accessibilityElement(children: .combine)
    }

    /// Somebody two projects want at once.
    @ViewBuilder private var pulled: some View {
        ForEach(AcrossProjects.pulls(store.wanted()).filter { !store.learned.isSettled(MeetingStore.pullKey($0)) }.prefix(2)) { p in
            if p.items.filter({ store.place(of: $0.project) != nil }).count > 1 { PulledCard(pull: p, push: push) } else {
            Button { push(.person(p.name)) } label: {
                PicRow(title: "\(MeetingBrief.first(p.name)) is pulled two ways", detail: NextStep.list(p.items.map(\.project)) + ", " + TodayTalk.near(p.from, Date())) { EmptyView() } end: { Pic(.people, 24) }.glassCard()
            }
            .buttonStyle(.plain)
            }
        }
    }
}

/// Names heard in meetings that aren't one of the user's projects: only the user makes a project, and names it (0.13).
struct NewProjectNames: View {
    var most = 1
    @EnvironmentObject private var store: MeetingStore
    @State private var naming: String?
    @State private var typed = ""

    var body: some View {
        let list = store.newProjectNames
        ForEach(list.prefix(most), id: \.name) { h in
            DeskCard(title: "IS THIS A PROJECT?") {
                Text(h.name).font(Theme.heading()).foregroundStyle(Theme.ink)
                Text(h.meetings == 1 ? "Heard in 1 meeting" : "Heard in \(h.meetings) meetings").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                FlowButtons {
                    Button("Yes, name it") { typed = h.name; naming = h.name }.buttonStyle(SmallButtonStyle(primary: true))
                    if !store.products.isEmpty {
                        Menu {
                            ForEach(store.products) { p in
                                Button(p.name) { store.addName(h.name, to: p.name); Task { await StatusUpdater.catchUp(p.name, store: store) } }
                            }
                        } label: { Text("Part of…").font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.accentText).padding(.horizontal, 8).frame(minHeight: 44) }
                        .accessibilityLabel("\(h.name) is part of another project")
                    }
                    Button("No") { store.notAProject(h.name) }.buttonStyle(SmallButtonStyle(primary: false)).accessibilityLabel("No, \(h.name) isn't a project")
                }
            }
        }
        if list.count > most, most > 1 { Text("\(list.count - most) more after these.").font(Theme.caption).foregroundStyle(Theme.inkSecondary) }
        Color.clear.frame(height: 0).accessibilityHidden(true)
            .alert("Name the project", isPresented: Binding(get: { naming != nil }, set: { if !$0 { naming = nil } })) {
                TextField("Name", text: $typed)
                Button("Add") { add(naming) }
                Button("Cancel", role: .cancel) {}
            }
    }

    private func add(_ heard: String?) {
        guard let heard else { return }
        let n = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !n.isEmpty else { return }
        // A name they already use: it's that project.
        if let p = store.project(named: n) { store.addName(heard, to: p.name) } else { store.addProject(n, heardAs: heard) }
        Task { await StatusUpdater.catchUp(n, store: store) }
    }
}

/// A row that opens something: a name, a line about it, and a chevron.
struct PlaceRow: View {
    let title: String
    var detail: String?
    var symbol: String?
    var count: Int?
    var body: some View {
        HStack(spacing: 12) {
            if let symbol { Image(systemName: symbol).font(Theme.icon).foregroundStyle(Theme.accentText).frame(width: 26).accessibilityHidden(true) }
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.ink)
                if let detail, !detail.isEmpty { Text(detail).font(Theme.caption).foregroundStyle(Theme.inkSecondary).lineLimit(2) }
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 8)
            if let count { Text("\(count)").font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.accentText) }
            Image(systemName: "chevron.right").font(Theme.caption).foregroundStyle(Theme.inkSecondary).accessibilityHidden(true)
        }
        .frame(minHeight: 32)
        .glassCard()
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// One project (0.12): how it stands, its line, what's in the way, who does what, and everything else one tap away.
struct ProjectPlace: View {
    let name: String
    var wide = false
    let push: (DeskRoute) -> Void
    @EnvironmentObject private var store: MeetingStore
    @State private var checking = false
    @State private var showBoard = false
    @State private var adding = false
    @State private var said: ProjectStatus.Item?
    @State private var allActions = false
    @State private var moving = false
    @State private var step: WorkStep?
    /// Going through them one after another (0.47).
    @StateObject private var runner = StepRunner()
    @State private var notRisk: ProjectStatus.Item?
    /// The rest of the page. Each project starts folded (0.32).
    @State private var everything = false
    @State private var rewording = false
    @State private var merging = false
    @State private var deleting = false
    @State private var renaming = false
    @State private var newName = ""
    @State private var nameTaken = false
    @Environment(\.dismiss) private var dismiss

    private var page: ProjectStatus? { store.project(named: name) }
    private var title: String { page?.name ?? name }
    private func openStep(_ s: WorkStep) { runner.open(s, of: store.work(for: title).steps); step = s }

    var body: some View {
        let meetings = store.projectMeetings(name)
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .top, spacing: 12) {
                    BigTitle(title, wide: wide)
                    if page != nil {
                        Button("Share an update") { push(.share(title)) }
                            .buttonStyle(SmallButtonStyle(primary: false, compact: true)).fixedSize()
                    }
                }
                if let p = page { ProjectHead(page: p, wide: wide, push: push, openStep: openStep, openRisk: { said = $0 }, runner: runner) }
                if let o = store.oldStatus, o.project == page?.name {
                    VStack(alignment: .leading, spacing: 8) {
                        PicLabel("UPDATE WHY?")
                        Text(o.words).font(Theme.Pic.item).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
                        Text("The status above was written before you moved the date.").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
                        FlowButtons {
                            Button("Use this") { store.useStatusWords(o.words, in: o.project) }.buttonStyle(SmallButtonStyle(primary: true, compact: true))
                            Button("Write my own") { rewording = true }.buttonStyle(SmallButtonStyle(primary: false, compact: true))
                            Button("Keep it") { store.oldStatus = nil }.buttonStyle(SmallButtonStyle(primary: false, compact: true))
                        }
                    }
                    .glassCard()
                    .sheet(isPresented: $rewording, onDismiss: { store.oldStatus = nil }) { if let p = page { SetStatusSheet(status: p).environmentObject(store).sheetStyle() } }
                }
                if let p = page, !p.proposals.isEmpty {
                    Button { checking = true } label: {
                        PlaceRow(title: p.proposals.count == 1 ? "Check 1 change" : "Check \(p.proposals.count) changes", detail: "From your meetings. One tap confirms them together.", symbol: "checkmark.circle")
                    }
                    .buttonStyle(.plain)
                }
                if page == nil || everything { Group {
                if store.isOn(.roadmap), let p = page, !store.knowHow.isTeam(p) { actPage(p, meetings) } else {
                    if let p = page { StatusCard(status: p) } else {
                        Text("No status yet. It builds after each meeting about \(name).").font(Theme.callout).foregroundStyle(Theme.inkSecondary)
                        Button("Build it from past meetings") { push(.status(name)) }.buttonStyle(SmallButtonStyle(primary: true))
                    }
                    if page.map({ !store.knowHow.isTeam($0) }) ?? true { ProductAreas(name: title, wide: wide, push: push) }
                    if wide {
                        DeskColumns { actions } right: { others }
                    } else {
                        actions
                        others
                    }
                }
                if let page, store.isOn(.make) { Button { push(.make(.practice, page.name)) } label: { PlaceRow(title: MakeKind.practice.title, detail: MakeKind.practice.detail, symbol: MakeKind.practice.symbol) }.buttonStyle(.plain) }
                more(meetings)
                } }
                if page != nil {
                    Button { withAnimation(.easeOut(duration: 0.2)) { everything.toggle() } } label: {
                        HStack(spacing: 10) {
                            Text(everything ? "Show less" : "Show roadmap, decisions and meetings").font(Theme.Pic.button).multilineTextAlignment(.leading)
                            Spacer(minLength: 8)
                            Image(systemName: everything ? "chevron.up" : "chevron.down").font(Theme.callout).accessibilityHidden(true)
                        }
                        .foregroundStyle(Theme.link).frame(maxWidth: .infinity, minHeight: 32).glassCard().contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityHint("The roadmap, by team, decisions, your position and meetings")
                }
            }
            .padding(.horizontal, wide ? 28 : 18).padding(.top, wide ? 16 : 12).padding(.bottom, wide ? 24 : 14)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .screenBackground()
        .deskPageTitle(title)
        .sheet(isPresented: $checking) { NavigationStack { SettleView(source: .project(title)) { checking = false } }.environmentObject(store).sheetStyle() }
        .sheet(isPresented: $showBoard) { RiskBoardView(name: title).environmentObject(store).sheetStyle() }
        .alert("Rename \(title)", isPresented: $renaming) {
            TextField("Name", text: $newName)
            Button("Rename") {
                if store.canRename(title, to: newName) { store.renameProject(title, to: newName) }
                else if newName.trimmingCharacters(in: .whitespacesAndNewlines) != title { nameTaken = true }
            }
            Button("Cancel", role: .cancel) {}
        }
        .alert("That name can't be used", isPresented: $nameTaken) { Button("OK", role: .cancel) {} } message: {
            Text("It's empty, or another project has it. To make two projects one, use Merge.")
        }
        .confirmationDialog("Merge \(title) into…", isPresented: $merging, titleVisibility: .visible) {
            ForEach(store.projects.filter { $0.id != page?.id }.sorted { $0.name < $1.name }) { p in
                Button(p.name) { store.mergeProject(title, into: p.name); TubeDrums.play(.merge); push(.project(p.name)) }
            }
        } message: { Text("Everything on it joins the other project, and meetings that use this name land there too. You can undo it.") }
        .confirmationDialog("Delete \(title)?", isPresented: $deleting, titleVisibility: .visible) {
            Button("Delete project", role: .destructive) { store.deleteProject(title); dismiss() }
        } message: { Text("Its meetings and actions stay. Its status, dates, risks and decisions go. You can undo it.") }
        .sheet(isPresented: $moving) { TeamMoveView(name: title) { push(.project($0)) }.environmentObject(store).sheetStyle() }
        .sheet(isPresented: $adding) { NewActionView(project: title).environmentObject(store).sheetStyle() }
        .detail(item: $said) { HeardContextSheet(item: $0, project: title).environmentObject(store) }
        .detail(item: $step) { StepSheet(stepID: $0.id, project: title, push: push, runner: runner).environmentObject(store) }
        .onChange(of: step?.id) { _, now in if now == nil { runner.close() } }
        .sheet(item: $notRisk) { NotRiskSheet(item: $0, project: title).environmentObject(store).sheetStyle() }
    }

    @ViewBuilder private var actions: some View {
        let rows = store.rankedActions(for: title)
        DeskCard(title: "WHO DOES WHAT · \(rows.count)", trailing: AnyView(
            Button { adding = true } label: { Label("New action", systemImage: "plus").font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.accentText).frame(minHeight: 44) }.buttonStyle(.plain))) {
            if rows.isEmpty { Text("No open actions.").font(Theme.callout).foregroundStyle(Theme.inkSecondary) }
            ForEach(allActions ? rows : Array(rows.prefix(wide ? 8 : 4))) { r in
                ActionRow(item: r.item, meeting: r.meeting, reason: ActionRank.reason(r.input), size: r.input.size)
            }
            if rows.count > (wide ? 8 : 4) {
                Button(allActions ? "Show fewer" : "Show all \(rows.count)") { withAnimation { allActions.toggle() } }
                    .font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.accentText).frame(minHeight: 44)
            }
        }
    }

    @ViewBuilder private var others: some View {
        if let p = page {
            if !riskBeside { inTheWay(p) }
            others(p)
        }
    }

    /// On a page to act on, risks sit beside what needs the user when there's room.
    private var riskBeside: Bool { wide && store.isOn(.roadmap) && !(page.map { store.knowHow.isTeam($0) } ?? true) }

    /// The page to act on (0.26): how it stands and what needs the user, the roadmap, how it got here, then the work.
    @ViewBuilder private func actPage(_ p: ProjectStatus, _ meetings: [Meeting]) -> some View {
        let w = store.work(for: title)
        let needs = ProjectNeeds.build(p, signals: store.statusSignals(p), hasDate: { i in w.step(WorkStep.ref(i.id))?.date != nil })
        let loose = NeedsYouCard.loose(store.rankedActions(for: title))
        let card = NeedsYouCard(page: p, work: w, needs: needs, loose: loose, wide: wide)
        let story = TurningPointsCard(page: p, points: TurningPoints.build(p, meetings: meetings), ahead: store.line(for: name).ahead, push: push)
        if wide {
            if NeedsYouCard.count(needs, loose) > 0 || needs.backOnTrack != nil {
                DeskColumns(rightWidth: 440) { StatusCard(status: p); inTheWay(p) } right: { card }
            } else { StatusCard(status: p); inTheWay(p) }
            ProductAreas(name: title, wide: wide, act: true, push: push)
            story
            DeskColumns { actions; MilestonesCard(project: title, work: w) { openStep($0) } } right: { others }
        } else {
            StatusCard(status: p)
            card
            MilestonesCard(project: title, work: w) { openStep($0) }
            ProductAreas(name: title, wide: wide, act: true, push: push)
            story
            actions
            others
        }
    }

    @ViewBuilder private func inTheWay(_ p: ProjectStatus) -> some View {
            let risks = p.open(.risk).filter { $0.outOfPlan != true }
                .sorted { ($0.likelihood ?? 0) * ($0.impact ?? 0) > ($1.likelihood ?? 0) * ($1.impact ?? 0) }
            if !risks.isEmpty {
                DeskCard(title: "IN THE WAY · \(risks.count)", trailing: AnyView(link("All risks") { showBoard = true })) {
                    ForEach(risks.prefix(3)) { r in
                        Button { said = r } label: {
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Circle().fill(r.column.color).frame(width: 8, height: 8).accessibilityHidden(true)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(r.text).font(Theme.callout).foregroundStyle(Theme.ink).multilineTextAlignment(.leading)
                                    Text(r.holder.map { "\($0) has it" } ?? "Nobody has it").font(Theme.caption)
                                        .foregroundStyle(r.roamOwner == nil ? Theme.warning : Theme.inkSecondary)
                                }
                                Spacer(minLength: 0)
                            }
                            .frame(minHeight: 44).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint("Opens it to change or hand over")
                        if r.roamOwner == nil, store.isOn(.roadmap) {
                            FlowButtons {
                                Button("Give it to someone") { said = r }.buttonStyle(SmallButtonStyle(primary: false)).accessibilityLabel("Give \(r.text) to someone")
                                if store.isOn(.riskcheck) { Button("Not a risk") { notRisk = r }.buttonStyle(SmallButtonStyle(primary: false)).accessibilityLabel("\(r.text) isn't a risk") }
                            }
                        }
                    }
                }
            }
    }

    @ViewBuilder private func others(_ p: ProjectStatus) -> some View {
            if !p.openGaps.isEmpty {
                DeskCard(title: "NOT KNOWN YET · \(p.openGaps.count)") {
                    ForEach(p.openGaps.prefix(3), id: \.self) { g in
                        GapRow(text: g, projects: [p.name], discuss: { push(.newDiscussion(g, DiscussionScope.project(p.name).raw)) })
                    }
                    if p.openGaps.count > 3 { link("All questions") { push(.questions) } }
                }
            }
            let checks = store.everyCheck.filter { $0.project == p.name }.prefix(3)
            if !checks.isEmpty {
                Text("TO CHECK · \(checks.count)").sectionLabel()
                ForEach(checks) { CheckCard(check: $0) }
            }
            // Dates that moved, with what they were (0.18).
            let moved = p.open(.milestone).filter { ItemHistory.headline($0) != nil }
            if !moved.isEmpty {
                DeskCard(title: "DATES THAT MOVED · \(moved.count)") {
                    ForEach(moved.prefix(4)) { m in
                        VStack(alignment: .leading, spacing: 0) {
                            Text(m.text).font(Theme.callout).foregroundStyle(Theme.ink)
                            HistoryLink(item: m, project: p.name)
                        }
                    }
                }
            }
            let decided = p.items.filter { $0.kind == .decision && !$0.closed }.sorted { $0.updatedAt > $1.updatedAt }
            if !decided.isEmpty { DecisionList(items: Array(decided.prefix(12)), project: p.name) }
            PositionCard(status: p)
    }

    /// What's done to the project itself, at the end of the page.
    private var menu: some View {
        Menu {
            Section {
                Button { newName = title; renaming = true } label: { Label("Rename", systemImage: "pencil") }
                if store.projects.count > 1 {
                    Button { moving = true } label: { Label("This is a team, not a project", systemImage: "arrow.triangle.branch") }
                    Button { merging = true } label: { Label("Merge into another project", systemImage: "arrow.triangle.merge") }
                }
            }
            Section { Button(role: .destructive) { deleting = true } label: { Label("Delete", systemImage: "trash") } }
        } label: {
            PlaceRow(title: "Rename, merge or delete", detail: page.flatMap { $0.aliases.isEmpty ? nil : "Also called \($0.aliases.joined(separator: ", "))" }, symbol: "ellipsis.circle")
        }
        .buttonStyle(.plain)
        .menuOrder(.fixed)
        .accessibilityLabel("Rename, merge or delete \(title)")
    }

    private func more(_ meetings: [Meeting]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("MORE ABOUT \(title.uppercased())").sectionLabel()
            row("Decision log", "By kind, with who, why and what was replaced", "checkmark.seal") { push(.decisions(MeetingLibrary.Kind.projects.rawValue, title)) }
            row("Ask about it", "Anything said, decided or written about it", "sparkles") { push(store.isOn(.thread) ? .thread(title) : .newDiscussion("", DiscussionScope.project(title).raw)) }
            if page != nil, store.isOn(.premortem) { row(JobKind.premortem.title, "Imagine it failed, and work back to why", JobKind.premortem.symbol) { push(.jobStart(.premortem, title)) } }
            row("Everything on the page", "Dates and Jira links, all risks, closed items", "list.bullet.rectangle") { push(.status(title)) }
            if let j = store.jiraProject(forPage: title) { row("Jira plan", "Items, dates and advice", "list.bullet.indent") { push(.jiraProject(j)) } }
            if !meetings.isEmpty {
                row(meetings.count == 1 ? "1 meeting" : "\(meetings.count) meetings", "Last: \(meetings[0].title), \(ShelfView.day(meetings[0].startedAt))", "waveform") {
                    push(.shelf(MeetingLibrary.Kind.projects.rawValue, title))
                }
            }
            if page != nil { menu }
        }
        .disabled(page == nil && meetings.isEmpty)
    }

    private func row(_ t: String, _ d: String, _ s: String, _ go: @escaping () -> Void) -> some View {
        Button(action: go) { PlaceRow(title: t, detail: d, symbol: s) }.buttonStyle(.plain)
    }

    private func link(_ t: String, _ go: @escaping () -> Void) -> some View {
        Button(action: go) { Text(t).font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.accentText).frame(minHeight: 44) }.buttonStyle(.plain)
    }
}

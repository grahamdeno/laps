import SwiftUI

extension MeetingStore {
    /// A project's meetings, whatever name it was called by, newest first.
    func projectMeetings(_ name: String) -> [Meeting] {
        let page = project(named: name)
        return keptMeetings.filter { m in
            MeetingLibrary.projects(of: m).contains { page?.matches($0) ?? (MeetingLibrary.key($0) == MeetingLibrary.key(name)) }
        }
        .sorted { $0.startedAt > $1.startedAt }
    }

    func line(for name: String) -> ProjectLine {
        ProjectLine.build(project(named: name), meetings: projectMeetings(name), jira: jiraItems(forPage: name))
    }
}

/// Where a project has been and what's ahead, on one line (0.12). Tap a point to see what it is. At the largest text sizes it's a list.
struct ProjectLineView: View {
    let line: ProjectLine
    /// Opens a meeting, and a Jira item. Nil: the line only shows.
    var openMeeting: ((UUID) -> Void)? = nil
    var openJira: ((String) -> Void)? = nil
    @EnvironmentObject private var store: MeetingStore
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var picked: String?

    private struct Point: Identifiable {
        enum Kind { case past, now, ahead, late }
        var id: String
        var kind: Kind
        var day: String
        var title: String
        var meetingID: UUID?
        var key: String?
        var spoken: String {
            switch kind {
            case .past: return "Meeting, \(day): \(title)"
            case .now: return "Today"
            case .ahead: return "Ahead, \(day): \(title)"
            case .late: return "Late, \(day): \(title)"
            }
        }
    }

    private var points: [Point] {
        let late = line.ahead.filter(\.late), next = line.ahead.filter { !$0.late }
        func ahead(_ a: ProjectLine.Ahead) -> Point {
            Point(id: a.id, kind: a.late ? .late : .ahead, day: ShelfView.day(a.date), title: a.text, key: a.key)
        }
        var out: [Point] = line.past.map { Point(id: $0.id.uuidString, kind: .past, day: ShelfView.day($0.date), title: $0.title, meetingID: $0.id) }
        out += late.map { ahead($0) }
        out.append(Point(id: "now", kind: .now, day: "Now", title: ""))
        out += next.map { ahead($0) }
        return out
    }

    var body: some View {
        let all = points
        let chosen = all.first { $0.id == picked } ?? all.first { $0.kind == .ahead } ?? all.first { $0.kind == .late } ?? all.last { $0.kind == .past }
        VStack(alignment: .leading, spacing: 10) {
            if typeSize.isAccessibilitySize {
                ForEach(all) { p in
                    if p.kind != .now { detail(p, showDay: true) } else { Text("Now").sectionLabel() }
                }
            } else {
                HStack(alignment: .top, spacing: 0) {
                    ForEach(Array(all.enumerated()), id: \.element.id) { i, p in
                        slot(p, first: i == 0, last: i == all.count - 1, on: p.id == chosen?.id, passed: isPassed(i, in: all))
                    }
                }
                if let chosen { detail(chosen, showDay: false) }
            }
            if line.ahead.isEmpty { Text("No dates ahead yet.").font(Theme.caption).foregroundStyle(Theme.inkSecondary) }
        }
    }

    private func isPassed(_ i: Int, in all: [Point]) -> Bool { i <= (all.firstIndex { $0.kind == .now } ?? 0) }

    private func slot(_ p: Point, first: Bool, last: Bool, on: Bool, passed: Bool) -> some View {
        Button { if p.kind != .now { picked = p.id } } label: {
            VStack(spacing: 6) {
                ZStack {
                    HStack(spacing: 0) {
                        Rectangle().fill(first ? Color.clear : passed ? Theme.line : Theme.inkFaint)
                        Rectangle().fill(last ? Color.clear : passed && p.kind != .now ? Theme.line : Theme.inkFaint)
                    }
                    .frame(height: 2)
                    mark(p, on: on)
                }
                .frame(height: 28)
                Text(p.day).font(Theme.caption2.weight(on || p.kind == .now ? .bold : .regular))
                    .foregroundStyle(p.kind == .late ? Theme.warning : on || p.kind == .now ? Theme.ink : Theme.inkSecondary)
                    .lineLimit(1).minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity, minHeight: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(p.spoken)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    @ViewBuilder private func mark(_ p: Point, on: Bool) -> some View {
        switch p.kind {
        case .past:
            Circle().fill(Theme.line).frame(width: on ? 14 : 9, height: on ? 14 : 9)
        case .now:
            Circle().fill(Theme.accent).frame(width: 20, height: 20).overlay(Circle().strokeBorder(Theme.line, lineWidth: 2))
        case .ahead:
            Circle().fill(Theme.ground).frame(width: on ? 16 : 12, height: on ? 16 : 12).overlay(Circle().strokeBorder(Theme.line, lineWidth: on ? 3 : 2))
        case .late:
            Image(systemName: "exclamationmark.triangle.fill").font(Theme.icon).foregroundStyle(Theme.warning).background(Circle().fill(Theme.ground))
        }
    }

    @ViewBuilder private func detail(_ p: Point, showDay: Bool) -> some View {
        let words = HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(p.kind == .past ? "Meeting, \(p.day)" : p.kind == .late ? "Was due \(p.day)" : p.day)
                    .font(Theme.caption).foregroundStyle(p.kind == .late ? Theme.warning : Theme.inkSecondary)
                Text(p.title).font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.ink).multilineTextAlignment(.leading)
                if let k = p.key { store.jira.keyText(k).font(Theme.caption).foregroundStyle(Theme.accentText) }
            }
            Spacer(minLength: 0)
        }
        .frame(minHeight: 44).contentShape(Rectangle())
        if let id = p.meetingID, let openMeeting {
            Button { openMeeting(id) } label: { withChevron(words) }.buttonStyle(.plain).accessibilityHint("Opens the meeting")
        } else if let k = p.key, let openJira {
            Button { openJira(k) } label: { withChevron(words) }.buttonStyle(.plain).accessibilityHint("Opens the Jira item")
        } else { words }
    }

    private func withChevron(_ words: some View) -> some View {
        HStack { words; Image(systemName: "chevron.right").font(Theme.caption).foregroundStyle(Theme.inkSecondary) }
    }
}

/// Every project and how it stands, the ones that need a look first (0.12).
struct ProjectsPlace: View {
    var wide = false
    let push: (DeskRoute) -> Void
    @EnvironmentObject private var store: MeetingStore
    @State private var adding = false
    @State private var typed = ""

    private static func order(_ l: ProjectStatus.Level) -> Int {
        switch l { case .offTrack: return 0; case .atRisk: return 1; case .onTrack: return 2; case .unknown: return 3 }
    }

    var body: some View {
        let teams = store.teamPages
        let pages = store.products.sorted { a, b in
            let x = Self.order(a.level), y = Self.order(b.level)
            return x != y ? x < y : a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
        }
        let heard = store.newProjectNames
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                PicLabel("PROJECTS").accessibilityAddTraits(.isHeader)
                NewProjectNames(most: 5)
                if pages.isEmpty, heard.isEmpty {
                    Text("Name a project, or record a meeting and Jonas asks about the names it hears.").font(Theme.callout).foregroundStyle(Theme.inkSecondary)
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: wide ? 320 : 280), spacing: 14, alignment: .top)], alignment: .leading, spacing: 14) {
                    ForEach(pages) { p in Button { push(.project(p.name)) } label: { card(p) }.buttonStyle(.plain) }
                }
                pulled
                Button { typed = ""; adding = true } label: { PlaceRow(title: "New project", detail: nil, symbol: "plus") }.buttonStyle(.plain)
                Button { push(.update("")) } label: { PlaceRow(title: "Write an update", detail: "Morning, evening, weekly or for leaders", symbol: "doc.plaintext") }.buttonStyle(.plain).disabled(pages.isEmpty)
                if store.hasSharedMeetings {
                    Button { push(.across) } label: { PlaceRow(title: "Across projects", detail: "Who is wanted in two places, and your combined meetings", symbol: "arrow.triangle.branch") }.buttonStyle(.plain)
                }
                if !teams.isEmpty {
                    Text("TEAMS, NOT PROJECTS").sectionLabel()
                    ForEach(teams) { t in
                        Button { push(.project(t.name)) } label: {
                            let n = t.items.filter { !$0.closed }.count
                            PlaceRow(title: t.name, detail: n == 0 ? "Work that isn't for one project" : "\(n) \(n == 1 ? "line" : "lines") that \(n == 1 ? "isn't" : "aren't") on a project", symbol: "person.3")
                        }
                        .buttonStyle(.plain)
                    }
                }
                if !pages.isEmpty, !store.knowHow.areas.isEmpty {
                    Button { push(.whoOnWhat) } label: { PlaceRow(title: "Who is on what", detail: "Your teams across every project", symbol: "square.grid.3x3") }.buttonStyle(.plain)
                }
                Button { push(.jira) } label: {
                    PlaceRow(title: "Jira", detail: store.jira.isEmpty ? "Import your plan from Jira" : "Plan, dates to fix and advice, across projects", symbol: "list.bullet.indent")
                }
                .buttonStyle(.plain)
            }
            .padding(wide ? 24 : 16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .screenBackground()
        .alert("New project", isPresented: $adding) {
            TextField("Name", text: $typed)
            Button("Add") { store.addProject(typed) }
            Button("Cancel", role: .cancel) {}
        }
    }

    /// Its name, its line, and the one thing to know.
    private func card(_ p: ProjectStatus) -> some View {
        let next = store.line(for: p.name).ahead.first
        let why = StatusReport.reason(p, signals: store.statusSignals(p)) ?? StatusReport.firstSentence(p.note)
        let say = !why.isEmpty ? why : next.map { "\($0.late ? "Was due" : "Next:") \(ShelfView.day($0.date)), \($0.text)" } ?? "Nothing heard yet"
        return VStack(alignment: .leading, spacing: 10) {
            MiniLine(name: p.name, level: p.level, line: store.line(for: p.name))
            Text(say.hasSuffix(".") ? String(say.dropLast()) : say).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).lineLimit(2).multilineTextAlignment(.leading)
        }
        .glassCard()
        .accessibilityElement(children: .combine)
    }

    /// Somebody two projects want at once.
    @ViewBuilder private var pulled: some View {
        ForEach(AcrossProjects.pulls(store.wanted()).prefix(2)) { p in
            Button { push(.person(p.name)) } label: {
                PicRow(title: "\(MeetingBrief.first(p.name)) is pulled two ways", detail: NextStep.list(p.items.map(\.project)) + ", " + TodayTalk.near(p.from, Date())) { EmptyView() } end: { Pic(.people, 24) }.glassCard()
            }
            .buttonStyle(.plain)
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
    @State private var showSnapshot = false
    @State private var showReport = false
    @State private var adding = false
    @State private var said: ProjectStatus.Item?
    @State private var allActions = false
    @State private var moving = false
    @State private var step: WorkStep?
    @State private var notRisk: ProjectStatus.Item?
    @State private var merging = false
    @State private var deleting = false
    @State private var renaming = false
    @State private var newName = ""
    @State private var nameTaken = false
    @Environment(\.dismiss) private var dismiss

    private var page: ProjectStatus? { store.project(named: name) }
    private var title: String { page?.name ?? name }

    var body: some View {
        let meetings = store.projectMeetings(name)
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .top, spacing: 12) {
                    BigTitle(title, wide: wide)
                    if page != nil {
                        Menu { shareMenu } label: { Text("Share") }
                            .menuStyle(.button).buttonStyle(SmallButtonStyle(primary: false, compact: true)).fixedSize()
                    }
                }
                if let p = page { ProjectHead(page: p, wide: wide, push: push, openStep: { step = $0 }, openRisk: { said = $0 }) }
                if let p = page, !p.proposals.isEmpty {
                    Button { checking = true } label: {
                        PlaceRow(title: p.proposals.count == 1 ? "Check 1 change" : "Check \(p.proposals.count) changes", detail: "From your meetings. One tap confirms them together.", symbol: "checkmark.circle")
                    }
                    .buttonStyle(.plain)
                }
                if let p = page, store.knowHow.isTeam(p), !store.products.isEmpty, !p.items.allSatisfy(\.closed) {
                    Button { moving = true } label: {
                        PlaceRow(title: "\(p.name) is one of your teams", detail: "Move its work to the projects it's for", symbol: "arrow.triangle.branch")
                    }
                    .buttonStyle(.plain)
                }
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
                if let page, store.isOn(.make) { MakeRows(project: page.name, push: push) }
                more(meetings)
            }
            .padding(.horizontal, wide ? 28 : 18).padding(.top, wide ? 16 : 12).padding(.bottom, wide ? 24 : 14)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .screenBackground()
        .deskPageTitle(title)
        .sheet(isPresented: $checking) { NavigationStack { SettleView(source: .project(title)) { checking = false } }.environmentObject(store).sheetStyle() }
        .sheet(isPresented: $showBoard) { RiskBoardView(name: title).environmentObject(store).sheetStyle() }
        .sheet(isPresented: $showSnapshot) { SnapshotView(name: title).environmentObject(store).sheetStyle() }
        .sheet(isPresented: $showReport) { StatusReportView(name: title).environmentObject(store).sheetStyle() }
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
        .sheet(item: $said) { HeardContextSheet(item: $0, project: title).environmentObject(store).sheetStyle() }
        .sheet(item: $step) { StepSheet(stepID: $0.id, project: title, push: push).environmentObject(store).sheetStyle() }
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
            DeskColumns { actions; MilestonesCard(project: title, work: w) { step = $0 } } right: { others }
        } else {
            StatusCard(status: p)
            card
            MilestonesCard(project: title, work: w) { step = $0 }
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
                                Circle().fill(RiskBoard.Column(stored: r.roam).color).frame(width: 8, height: 8).accessibilityHidden(true)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(r.text).font(Theme.callout).foregroundStyle(Theme.ink).multilineTextAlignment(.leading)
                                    Text(r.roamOwner.map { "\($0) has it" } ?? "Nobody owns it").font(Theme.caption)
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

    /// Ways to send it.
    @ViewBuilder private var shareMenu: some View {
        Button { showReport = true } label: { Label("Status report", systemImage: "doc.plaintext") }
        Button { showSnapshot = true } label: { Label("On one screen", systemImage: "rectangle.grid.2x2") }
        ForEach([MakeKind.slides, .page, .story], id: \.self) { k in Button { push(.make(k, title)) } label: { Label(k.title, systemImage: k.symbol) } }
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

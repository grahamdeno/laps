import SwiftUI

// A project's page (0.77, drawing 94, approved 2026-12-31): how it stands and why, then five parts, each saying what needs the user: Work, Risks, Questions, Jira, Dates. Only what's under them changes.

enum ProjectPart: String, CaseIterable, Identifiable {
    case work = "Work", risks = "Risks", questions = "Questions", jira = "Jira", dates = "Dates"
    var id: String { rawValue }
}

/// How it stands, was and why, in the user's words or Jonas's.
struct ProjectStanding: View {
    let page: ProjectStatus
    @EnvironmentObject private var store: MeetingStore
    @State private var setting = false

    var body: some View {
        let look = store.stand(page).mark == .warn, warn = look || page.level == .atRisk || page.level == .offTrack
        let was = page.previousLevel.flatMap { p in p != page.level && p != .unknown ? page.levelChangedAt.map { ". Was \(p.words.lowercased()) until \(TodayTalk.near($0, Date()))" } : nil } ?? ""
        let why = StatusReport.say(page, signals: store.statusSignals(page)), lead = store.projectMap(page.name)?.lead ?? ""
        VStack(alignment: .leading, spacing: 8) {
            Button { setting = true } label: {
                HStack(alignment: .firstTextBaseline, spacing: 7) {
                    Image(systemName: warn ? "triangle.fill" : "circle.fill").font(Theme.caption2).accessibilityHidden(true)
                    Text(LevelShape.words(page.level, look: look) + was).font(Theme.Pic.subStrong).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                }
                .foregroundStyle(warn ? Theme.warning : Theme.inkSecondary).frame(minHeight: 32).contentShape(Rectangle().inset(by: -6))
            }
            .buttonStyle(.plain).accessibilityHint("Changes the status")
            let say = why.isEmpty ? lead : MeetingBrief.ended(why)
            if !say.isEmpty { Text(store.named(say)).font(Theme.Pic.say).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true).textSelection(.enabled) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .sheet(isPresented: $setting) { SetStatusSheet(status: page).environmentObject(store).sheetStyle() }
    }
}

/// The five parts across the top.
struct ProjectTabs: View {
    let page: ProjectStatus
    @Binding var part: ProjectPart
    /// The chosen part is open below.
    var shown = true
    @EnvironmentObject private var store: MeetingStore
    @Environment(\.dynamicTypeSize) private var typeSize

    private func says(_ p: ProjectPart) -> (words: String, warn: Bool) {
        let today = Calendar.current.startOfDay(for: Date())
        switch p {
        case .work:
            let mine = store.rankedActions(for: page.name).filter { $0.item.mine == true }.count
            return (mine == 0 ? "None on you" : "\(mine) on you", false)
        case .risks:
            let all = ProjectParts.risks(page, store), bare = all.filter { $0.holder == nil }.count
            return bare > 0 ? ("\(bare) no owner", true) : (all.isEmpty ? "None open" : "\(all.count) open", false)
        case .questions: return (page.openGaps.isEmpty ? "None open" : "\(page.openGaps.count) to ask", false)
        case .jira:
            guard store.jiraProject(forPage: page.name) != nil else { return ("Not linked", false) }
            let late = ProjectParts.late(page, store).count
            return late > 0 ? ("\(late) late", true) : ("Up to date", false)
        case .dates:
            let all = MilestoneOrder.rows(page.open(.milestone).filter { $0.outOfPlan != true }).compactMap(\.due), past = all.filter { $0 < today }.count
            return past > 0 ? ("\(past) passed", true) : (all.min().map { TodayTalk.near($0, Date()) } ?? "None yet", false)
        }
    }

    var body: some View {
        let big = typeSize >= .accessibility1
        LazyVGrid(columns: big ? [GridItem(.adaptive(minimum: 150), spacing: 8)] : Array(repeating: GridItem(.flexible(), spacing: 7), count: 5), spacing: 8) {
            ForEach(ProjectPart.allCases) { p in
                let s = says(p), on = shown && part == p
                Button { withAnimation(.easeOut(duration: 0.15)) { part = p } } label: {
                    VStack(spacing: 2) {
                        Text(p.rawValue).font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(1).minimumScaleFactor(0.7)
                        Text(s.words).font(Theme.caption).foregroundStyle(s.warn ? Theme.warning : Theme.inkSecondary).lineLimit(1).minimumScaleFactor(0.65)
                    }
                    .padding(.horizontal, 4).padding(.vertical, 9).frame(maxWidth: .infinity, minHeight: 54)
                    .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(on ? Theme.selected : Theme.surface))
                    .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).strokeBorder(on ? Theme.link : Theme.outline, lineWidth: on ? 2 : 1))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityLabel("\(p.rawValue), \(s.words)").accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }
}

/// What's under them.
struct ProjectParts: View {
    let page: ProjectStatus
    let part: ProjectPart
    let wide: Bool
    let push: (DeskRoute) -> Void
    let openStep: (WorkStep) -> Void
    let openRisk: (ProjectStatus.Item) -> Void
    let board: () -> Void
    let add: () -> Void
    @EnvironmentObject private var store: MeetingStore
    @ObservedObject private var writer = GroupWriter.shared
    @State private var all = false

    @MainActor static func risks(_ p: ProjectStatus, _ store: MeetingStore) -> [ProjectStatus.Item] {
        p.open(.risk).filter { $0.outOfPlan != true && $0.column != .resolved && store.follows($0, on: p) }.sorted { ($0.likelihood ?? 0) * ($0.impact ?? 0) > ($1.likelihood ?? 0) * ($1.impact ?? 0) }
    }
    @MainActor static func late(_ p: ProjectStatus, _ store: MeetingStore) -> [JiraItem] {
        let today = Calendar.current.startOfDay(for: Date())
        return store.jiraItems(forPage: p.name).filter { i in !i.isDone && i.targetEnd.map { $0 < today } ?? false }.sorted { ($0.targetEnd ?? .distantPast) < ($1.targetEnd ?? .distantPast) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            switch part {
            case .work: work
            case .risks: risks
            case .questions: questions
            case .jira: jira
            case .dates: MilestonesCard(project: page.name, work: store.work(for: page.name), open: openStep)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func label(_ t: String) -> some View { PicLabel(t).padding(.bottom, -10).accessibilityAddTraits(.isHeader) }
    private func quiet(_ t: String) -> some View { Text(t).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).fixedSize(horizontal: false, vertical: true) }
    private var hair: some View { Rectangle().fill(Theme.hairline).frame(height: 1) }
    private func card<C: View>(@ViewBuilder _ c: () -> C) -> some View { VStack(alignment: .leading, spacing: 0) { c() }.padding(.horizontal, 16).padding(.vertical, 4).background(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous).fill(Theme.surface)).overlay(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 1)) }

    // MARK: Work

    @ViewBuilder private var work: some View {
        let now = Date(), rows = store.rankedActions(for: page.name), mine = FrontLines.latestFirst(rows.filter { $0.item.mine == true }) { $0.input.due }, others = rows.filter { $0.item.mine != true }
        HStack { PicLabel("ON YOU").accessibilityAddTraits(.isHeader); Spacer(minLength: 8); WordButton("New action", add) }.padding(.bottom, -12)
        if mine.isEmpty { quiet("Nothing here is on you.") } else {
            card {
                ForEach(Array(mine.prefix(all ? 60 : 4).enumerated()), id: \.element.id) { n, r in
                    if n > 0 { hair }
                    let on = store.onToday([r.id], now: now) > 0
                    FrontRow(title: r.item.text, under: on ? "In today\u{2019}s plan" : FrontLines.due(r.input.due, now: now), warn: !on && FrontLines.daysLate(r.input.due, now: now) > 0, step: on ? nil : "Add to today", open: { push(.sheet(r.id)) },
                             act: on ? nil : { withAnimation(.easeOut(duration: 0.2)) { store.addToToday(r.item, in: r.meeting) } })
                }
                if mine.count > 4 { hair; WordButton(all ? "Show fewer" : "All \(mine.count) on you") { withAnimation(.easeOut(duration: 0.2)) { all.toggle() } } }
            }
        }
        if let m = store.projectMap(page.name), !m.groups.isEmpty {
            label("WHAT IT ADDS UP TO")
            ProjectGroups(page: page, map: m, wide: wide, push: push, bare: true)
        } else {
            if writer.writing == page.id { HStack(spacing: 9) { ProgressView().tint(Theme.accentText); quiet("Sorting this page into groups") }.accessibilityElement(children: .combine) }
            if !others.isEmpty {
                label("WITH OTHER PEOPLE")
                card {
                    ForEach(Array(others.prefix(8).enumerated()), id: \.element.id) { n, r in
                        if n > 0 { hair }
                        FrontRow(title: r.item.text, under: MeetingBrief.ended(MeetingStore.isNobodys(r.item) ? "Nobody has it" : TeamName.owner(r.item.owner ?? "")) + " " + FrontLines.due(r.input.due, now: now), warn: MeetingStore.isNobodys(r.item), open: { push(.sheet(r.id)) })
                    }
                }
            }
        }
    }

    // MARK: Risks

    @ViewBuilder private var risks: some View {
        let list = Self.risks(page, store), bare = list.filter { $0.holder == nil }, held = list.filter { $0.holder != nil }, over = page.items.filter { $0.kind == .risk && ($0.closed || $0.column == .resolved) }.count
        if list.isEmpty { quiet("No open risks.") }
        if !bare.isEmpty {
            label("NEEDS SOMEONE")
            card {
                ForEach(Array(bare.enumerated()), id: \.element.id) { n, r in
                    if n > 0 { hair }
                    let who = taker(r)
                    FrontRow(title: r.text, under: who.map { "Nobody has it. I\u{2019}d give it to \(TeamName.owner($0))" } ?? "Nobody has it, and I don\u{2019}t know who to give it to", warn: true, step: "Give it", open: { openRisk(r) })
                }
            }
        }
        if !held.isEmpty {
            label("SOMEONE HAS IT")
            card {
                ForEach(Array(held.prefix(all ? 60 : 6).enumerated()), id: \.element.id) { n, r in
                    if n > 0 { hair }
                    FrontRow(title: r.text, under: (r.holder.map { store.isMe($0) ? "You have it" : TeamName.owner($0) } ?? "") + ". Heard \(TodayTalk.near(r.updatedAt, Date()))", open: { openRisk(r) })
                }
                if held.count > 6 { hair; WordButton(all ? "Show fewer" : "All \(held.count)") { withAnimation(.easeOut(duration: 0.2)) { all.toggle() } } }
            }
        }
        WrapRow(gap: 16, between: 0) {
            WordButton("See the board \u{203A}", board)
            if over > 0 { WordButton(over == 1 ? "1 that is over \u{203A}" : "\(over) that are over \u{203A}") { push(.status(page.name)) } }
        }
    }
    private func taker(_ r: ProjectStatus.Item) -> String? {
        store.knowHow.area(for: r.text, tagged: r.area).flatMap { a in store.knowHow.whoToAsk(a, projects: [page.name]).map(\.name).first { !store.isMe($0) } }
    }

    // MARK: Questions, Jira

    @ViewBuilder private var questions: some View {
        let gaps = page.openGaps
        if gaps.isEmpty { quiet("Nothing is waiting for an answer.") }
        ForEach(gaps.prefix(all ? 60 : 5), id: \.self) { g in GapRow(text: g, projects: [page.name], discuss: { push(.newDiscussion(g, DiscussionScope.project(page.name).raw)) }) }
        if gaps.count > 5 { WordButton(all ? "Show fewer" : "All \(gaps.count)") { withAnimation(.easeOut(duration: 0.2)) { all.toggle() } } }
        WordButton("Answers you\u{2019}ve kept, and every project\u{2019}s questions \u{203A}") { push(.questions) }
    }

    @ViewBuilder private var jira: some View {
        if let j = store.jiraProject(forPage: page.name) {
            let items = store.jiraItems(forPage: page.name), late = Self.late(page, store), open = items.filter { !$0.isDone && $0.isWork }
            quiet("\(open.count) open in \(j)" + (store.jira.importedAt.map { ", from your export \(TodayTalk.near($0, Date()))." } ?? "."))
            if !late.isEmpty {
                label("LATE")
                card { tickets(Array(late.prefix(all ? 60 : 6))); if late.count > 6 { hair; WordButton(all ? "Show fewer" : "All \(late.count)") { withAnimation(.easeOut(duration: 0.2)) { all.toggle() } } } }
            }
            let soon = open.filter { i in i.targetEnd.map { $0 >= Calendar.current.startOfDay(for: Date()) } ?? false }.sorted { ($0.targetEnd ?? .distantFuture) < ($1.targetEnd ?? .distantFuture) }.prefix(5)
            if !soon.isEmpty { label("NEXT"); card { tickets(Array(soon)) } }
            WrapRow(gap: 16, between: 0) {
                WordButton("The whole plan \u{203A}") { push(.jiraProject(j)) }
                WordButton("What\u{2019}s off in Jira \u{203A}") { push(.jiraReview) }
            }
        } else {
            quiet(store.jira.isEmpty ? "Bring in a Jira export and this project\u{2019}s tickets show here." : "No Jira project goes by this name. Give this project Jira\u{2019}s name or key as another name, and its tickets show here.")
            WordButton("Open Jira \u{203A}") { push(.jira) }
        }
    }
    @ViewBuilder private func tickets(_ list: [JiraItem]) -> some View {
        ForEach(Array(list.enumerated()), id: \.element.id) { n, i in
            if n > 0 { hair }
            FrontRow(title: i.summary, under: [i.key, i.assignee.map { TeamName.owner($0) } ?? "Nobody has it", Tell.lower(FrontLines.due(i.targetEnd, now: Date()))].joined(separator: ", "), open: { push(.jiraItem(i.key)) })
        }
    }
}

/// A group's work as blocks, by shape as well as colour: yours, someone else's, and what can't start yet.
struct GroupBlocks: View {
    let group: ProjectGroup
    let things: [String: GroupThing]

    private enum Kind { case mine, others, later }
    private var list: [Kind] {
        func kind(_ r: String, _ later: Bool) -> Kind? {
            guard let t = things[r], t.kind != .risk, t.kind != .decision else { return nil }
            if case .gap = t { return nil }
            if later { return .later }
            if case .action(let a) = t, a.item.mine == true { return .mine }
            return .others
        }
        return (group.waits.compactMap { kind($0, false) } + group.others.compactMap { kind($0, false) }).sorted { a, b in a == .mine && b != .mine } + group.then.compactMap { kind($0, true) }
    }

    var body: some View {
        let l = Array(list.prefix(12))
        if l.count > 1 {
            HStack(spacing: 4) {
                ForEach(Array(l.enumerated()), id: \.offset) { _, k in
                    Capsule().fill(k == .mine ? Theme.name : Color.clear)
                        .overlay(Capsule().strokeBorder(k == .mine ? Theme.name : Theme.inkSecondary, style: StrokeStyle(lineWidth: 1.2, dash: k == .later ? [3, 3] : [])))
                        .overlay { if k == .mine { Circle().fill(Theme.ground).frame(width: 4, height: 4) } }
                        .frame(height: 11)
                }
            }
            .frame(maxWidth: 520).accessibilityHidden(true)
        }
    }
}

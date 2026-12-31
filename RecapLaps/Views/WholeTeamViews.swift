import SwiftUI

/// "Who is it for?": a whole team, or one project (0.44, drawing approved 2026-12-28).
struct ForWhomSheet: View {
    let item: String
    /// Where it is now; nil when it's on its meeting's projects.
    let now: String?
    /// Puts it back on its meeting's projects, when it was moved off them.
    var back: (() -> Void)?
    let pick: (String) -> Void
    @EnvironmentObject private var store: MeetingStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let p = store.placesForWork
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    BigTitle("Who is it for?", wide: false)
                    Text(item).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).fixedSize(horizontal: false, vertical: true)
                    if !p.teams.isEmpty { Text("A WHOLE TEAM").sectionLabel(); rows(p.teams, note: "Shows once, on the team\u{2019}s page") }
                    if !p.projects.isEmpty { Text("A PROJECT").sectionLabel(); rows(p.projects, note: "") }
                    if let back { Button("Back to its meeting\u{2019}s projects") { back(); dismiss() }.buttonStyle(SmallButtonStyle(primary: false)) }
                }
                .padding(18).frame(maxWidth: 620, alignment: .leading).frame(maxWidth: .infinity)
            }
            .screenBackground()
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
    }

    private func rows(_ names: [String], note: String) -> some View {
        VStack(spacing: 9) {
            ForEach(Array(names.enumerated()), id: \.element) { i, n in
                let on = now.map { MeetingLibrary.key($0) == MeetingLibrary.key(n) } ?? false
                Button { if !on { pick(n) }; dismiss() } label: {
                    PicRow(title: n, detail: on ? note : "", first: i == 0) {
                        Image(systemName: on ? "largecircle.fill.circle" : "circle").font(Theme.icon).foregroundStyle(on ? Theme.link : Theme.inkSecondary).frame(width: 26)
                    } end: { EmptyView() }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .glassCard()
    }
}

/// On a meeting's page, once for a series.
struct TeamQuestionCard: View {
    let meeting: Meeting
    let team: FunctionalArea
    @EnvironmentObject private var store: MeetingStore

    var body: some View {
        let n = MeetingLibrary.projects(of: meeting).count
        VStack(alignment: .leading, spacing: 10) {
            PicLabel("ONE QUESTION")
            Text("Is \(MeetingLibrary.seriesName(meeting) ?? meeting.title) for your whole \(team.name) team?").font(Theme.Pic.text).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
            Text((n > 1 ? "It covered \(n) projects. " : "") + "I\u{2019}ll ask once, then do the same every time it meets.").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).fixedSize(horizontal: false, vertical: true)
            FlowButtons {
                Button("Yes, the whole team") { store.setWholeTeam(meeting.id, team.name) }.buttonStyle(SmallButtonStyle(primary: true))
                Button("No, it\u{2019}s about projects") { store.notWholeTeam(meeting) }.buttonStyle(SmallButtonStyle(primary: false))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading).glassCard()
    }
}

/// A team's work: what's for the team itself, then what it has on every project.
struct TeamWorkCards: View {
    let area: FunctionalArea
    let wide: Bool
    let push: (DeskRoute) -> Void
    @EnvironmentObject private var store: MeetingStore
    @State private var all = false

    var body: some View {
        let w = store.teamWork(area), page = store.project(named: area.name)
        if wide {
            HStack(alignment: .top, spacing: 18) {
                VStack(alignment: .leading, spacing: 14) { own(w.own, page); report }.frame(maxWidth: .infinity)
                VStack(alignment: .leading, spacing: 14) { onProjects(w.projects) }.frame(maxWidth: .infinity)
            }
        } else {
            own(w.own, page); report; onProjects(w.projects)
        }
    }

    @ViewBuilder private func own(_ list: [(meeting: Meeting, item: ActionItem)], _ page: ProjectStatus?) -> some View {
        let risks: [ProjectStatus.Item] = page?.open(.risk) ?? [], dates: [ProjectStatus.Item] = page?.open(.milestone) ?? [], asks: [ProjectStatus.Item] = page?.open(.ask) ?? []
        let lines: [ProjectStatus.Item] = risks + dates + asks
        let gaps = page?.openGaps ?? []
        Text("FOR THE WHOLE TEAM").sectionLabel()
        VStack(alignment: .leading, spacing: 10) {
            if list.isEmpty, lines.isEmpty, gaps.isEmpty {
                Text("Nothing yet. After a meeting for the team, what isn\u{2019}t about one project shows here.").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).fixedSize(horizontal: false, vertical: true)
            }
            ForEach(Array(list.enumerated()), id: \.element.item.id) { i, x in
                if i > 0 { rule }
                ActionRow(item: x.item, meeting: x.meeting)
            }
            ForEach(Array(lines.enumerated()), id: \.element.id) { i, l in
                if i > 0 || !list.isEmpty { rule }
                line(l.text, (l.kind == .risk ? "A risk, " : l.kind == .milestone ? "A date, " : "An ask, ") + (l.roamOwner.map(RiskTrail.hasIt) ?? "no owner heard yet"))
            }
            ForEach(Array(gaps.enumerated()), id: \.element) { i, g in
                if i > 0 || !list.isEmpty || !lines.isEmpty { rule }
                line(g, "A question")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading).glassCard()
    }

    /// A line on the team's page opens that page, where it can be changed.
    private func line(_ t: String, _ under: String) -> some View {
        Button { push(.project(area.name)) } label: {
            PicRow(title: t, detail: under) { EmptyView() } end: { Image(systemName: "chevron.right").font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.inkSecondary) }.contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var report: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("What\u{2019}s open for this team?").font(Theme.Pic.text).foregroundStyle(Theme.ink)
            Text("A report on every project, the next 3 weeks, in your order. You can change what it asks.").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).fixedSize(horizontal: false, vertical: true)
            Button("Open the report") {
                ReportWriter.shared.draft = "For the \(area.name) team, across all projects, in my priority order: what\u{2019}s still open, what\u{2019}s late, what\u{2019}s due in the next 3 weeks, and who has what"
                push(.report(UUID()))
            }
            .buttonStyle(SmallButtonStyle(primary: true))
        }
        .frame(maxWidth: .infinity, alignment: .leading).glassCard()
    }

    @ViewBuilder private func onProjects(_ groups: [(name: String, items: [(meeting: Meeting, item: ActionItem)])]) -> some View {
        let n = groups.reduce(0) { $0 + $1.items.count }
        if n > 0 {
            Text("ON PROJECTS, IN YOUR ORDER \u{00B7} \(n)").sectionLabel()
            VStack(alignment: .leading, spacing: 10) {
                ForEach(Array(groups.enumerated()), id: \.element.name) { i, g in
                    if i > 0 { rule }
                    Text(g.name.isEmpty ? "On no project" : g.name).font(Theme.Pic.subStrong).foregroundStyle(Theme.link).accessibilityAddTraits(.isHeader)
                    ForEach(all ? g.items : Array(g.items.prefix(5)), id: \.item.id) { ActionRow(item: $0.item, meeting: $0.meeting) }
                    if !all, g.items.count > 5 { Button("\(g.items.count - 5) more") { withAnimation { all = true } }.font(Theme.Pic.subStrong).foregroundStyle(Theme.link).frame(minHeight: 44).buttonStyle(.plain) }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading).glassCard()
        }
    }

    private var rule: some View { Rectangle().fill(Theme.hairline).frame(height: 1) }
}

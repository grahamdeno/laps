import SwiftUI

/// How far along a risk is, in five dots, for a list.
struct TrailDots: View {
    let reached: Int
    var body: some View {
        HStack(spacing: 6) { ForEach(1...5, id: \.self) { n in Circle().fill(n <= reached ? Theme.link : Theme.outline).frame(width: 9, height: 9) } }
            .accessibilityElement(children: .ignore).accessibilityLabel("Step \(reached) of 5")
    }
}

/// One risk's whole story and its next step (0.40, drawing approved 2026-12-28).
struct RiskStory: View {
    let risk: ProjectStatus.Item
    let page: ProjectStatus
    @EnvironmentObject private var store: MeetingStore
    @ObservedObject private var steps = RiskSteps.shared

    var body: some View {
        let t = store.trail(risk, on: page), busy = steps.working.contains(risk.id)
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(t.steps.enumerated()), id: \.element.id) { i, s in row(s, last: i == t.steps.count - 1) }
            if busy {
                HStack(spacing: 10) { ProgressView(); Text("Going through your records").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary) }.frame(minHeight: 44)
            } else if !risk.closed {
                FlowButtons {
                    Button(t.steps.count > 2 && !t.moving ? "What\u{2019}s next?" : t.moving ? "Look again" : "Work out the next step") { Task { await steps.work(risk.id, in: page.name, store: store) } }
                        .buttonStyle(SmallButtonStyle(primary: !t.moving && !t.askOver && !t.steps.contains { $0.started != nil })).accessibilityHint("The risk and this project\u{2019}s records go to the AI")
                    addMenu
                }
                .padding(.top, 8)
            }
            if let p = steps.said[risk.id] { Text(p).font(Theme.Pic.sub).foregroundStyle(Theme.warning).fixedSize(horizontal: false, vertical: true).padding(.top, 6) }
        }
        .frame(maxWidth: .infinity, alignment: .leading).glassCard()
    }

    private func row(_ s: RiskTrail.Step, last: Bool) -> some View {
        HStack(alignment: .top, spacing: 13) {
            VStack(spacing: 0) {
                mark(s.state)
                if !last { Rectangle().fill(s.state == .done ? Theme.button : Theme.outline).frame(width: 2).frame(maxHeight: .infinity) }
            }
            .frame(width: 26)
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .top, spacing: 6) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(s.title).font(Theme.Pic.text).foregroundStyle(s.state == .ahead ? Theme.inkSecondary : Theme.ink)
                        if !s.detail.isEmpty { Text(s.detail).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary) }
                    }
                    .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .ignore).accessibilityLabel("\(s.state == .done ? "Done" : s.state == .now ? "Now" : "Ahead"): \(s.title). \(s.detail)")
                    if let l = s.link {
                        Menu {
                            if l.what == .action, let id = UUID(uuidString: l.ref), let m = l.meetingID, s.state == .now { Button("Mark it done") { store.setAction(meetingID: m, actionID: id, done: true) } }
                            Button("Not part of this risk") { store.unlinkRisk(risk.id, l.id, in: page.name) }
                        } label: { Image(systemName: "ellipsis").frame(width: 44, height: 32) }.foregroundStyle(Theme.inkSecondary).accessibilityLabel("More for \(s.title)")
                    }
                }
                if let id = s.started, let item = store.work.started.first(where: { $0.id == id }) { StartedCard(item: item) }
                if s.id == "over", s.state == .now {
                    Button("Yes, it\u{2019}s over") { store.moveRisk(risk.id, to: .resolved, in: page.name) }.buttonStyle(SmallButtonStyle(primary: true))
                }
            }
            .padding(.bottom, last ? 0 : 16)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private func mark(_ s: RiskTrail.State) -> some View {
        switch s {
        case .done: Image(systemName: "checkmark").font(Theme.caption.weight(.bold)).foregroundStyle(Theme.onButton).frame(width: 26, height: 26).background(Circle().fill(Theme.button)).accessibilityHidden(true)
        case .now: Circle().strokeBorder(Theme.link, lineWidth: 3).frame(width: 26, height: 26).accessibilityHidden(true)
        case .ahead: Circle().strokeBorder(Theme.outline, style: StrokeStyle(lineWidth: 2, dash: [4, 3])).frame(width: 26, height: 26).accessibilityHidden(true)
        }
    }

    /// For what the AI missed.
    private var addMenu: some View {
        let has = Set(risk.story.map(\.id))
        let acts = store.riskActions(page.name).filter { !$0.item.done && !has.contains(RiskLink(.action, $0.item.id.uuidString, at: Date()).id) }.prefix(20)
        let decided = page.items.filter { $0.kind == .decision && !has.contains(RiskLink(.decision, $0.id.uuidString, at: Date()).id) }.suffix(15)
        return Menu("Add to its story") {
            if !acts.isEmpty { Section("Actions") { ForEach(Array(acts), id: \.item.id) { x in Button(x.item.text) { add(RiskLink(.action, x.item.id.uuidString, text: x.item.text, at: x.meeting.startedAt, meetingID: x.meeting.id)) } } } }
            if !decided.isEmpty { Section("Decisions") { ForEach(Array(decided)) { d in Button(d.text) { add(RiskLink(.decision, d.id.uuidString, text: d.text, at: d.updatedAt, meetingID: d.sources.first?.meetingID)) } } } }
            let near = JiraFit.near(risk.text, in: store.jira, most: 10)
            if !near.isEmpty { Section("Jira") { ForEach(near) { i in Button("\(i.key) \(i.summary)") { add(RiskLink(.ticket, i.key, text: i.summary, at: Date())) } } } }
        }
        .menuStyle(.button).buttonStyle(SmallButtonStyle(primary: false))
    }

    private func add(_ l: RiskLink) { store.linkRisk(risk.id, [l], in: page.name, byUser: true) }
}

/// Risks by where they stand: the ones nobody is moving first.
struct RisksByStep: View {
    @EnvironmentObject private var store: MeetingStore
    struct One: Identifiable { var id: UUID { item.id }; let item: ProjectStatus.Item; let page: ProjectStatus; let trail: RiskTrail }
    let list: [One]
    let open: (One) -> Void

    var body: some View {
        let needs = list.filter { !$0.trail.moving }, moving = list.filter { $0.trail.moving && $0.item.column != .accepted }, accepted = list.filter { $0.item.column == .accepted }
        group("NEEDS A NEXT STEP", needs)
        group("MOVING", moving)
        group("LIVING WITH IT", accepted)
    }

    @ViewBuilder private func group(_ title: String, _ l: [One]) -> some View {
        if !l.isEmpty {
            Text("\(title) · \(l.count)").sectionLabel()
            VStack(spacing: 9) {
                ForEach(Array(l.enumerated()), id: \.element.id) { i, o in
                    Button { open(o) } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            if i > 0 { Rectangle().fill(Theme.hairline).frame(height: 1).padding(.bottom, 3) }
                            HStack(spacing: 8) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(o.item.text).font(Theme.Pic.text).foregroundStyle(Theme.ink)
                                    Text("\(NextStep.list([o.page.name] + store.twins(o.item.id).map(\.project))). \(o.trail.next)").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
                                    TrailDots(reached: o.trail.reached).padding(.top, 5)
                                }
                                .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                                Image(systemName: "chevron.right").font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.inkSecondary).accessibilityHidden(true)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityHint("Opens its story")
                    .contextMenu { ForEach(RiskBoard.Column.allCases.filter { $0 != .owned || !(o.item.roamOwner ?? "").isEmpty }) { c in RiskColumnButton(item: o.item, project: o.page.name, column: c) } }
                }
            }
            .glassCard()
        }
    }
}

private struct RiskColumnButton: View {
    let item: ProjectStatus.Item, project: String, column: RiskBoard.Column
    @EnvironmentObject private var store: MeetingStore
    var body: some View { Button {  store.moveRisk(item.id, to: column, in: project) } label: { Text(column.plain); Text(column.meaning) } }
}

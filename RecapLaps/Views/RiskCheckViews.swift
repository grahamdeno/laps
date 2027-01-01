import SwiftUI

/// "Not a risk" on one risk (0.25): what it really is, then where it goes.
struct NotRiskSheet: View {
    let item: ProjectStatus.Item
    let project: String
    var done: () -> Void = {}
    @EnvironmentObject private var store: MeetingStore
    @ObservedObject private var checker = RiskChecker.shared
    @Environment(\.dismiss) private var dismiss
    @State private var kind: NotRisk?
    @State private var text = ""
    @State private var owner = ""
    @State private var mine = false
    @State private var due = ""
    @State private var holds: UUID?
    @State private var keepLeft = false
    @State private var problem: String?

    private var advice: RiskAdvice? { checker.advice[item.id] }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    DeskCard(title: "RISK ON \(project.uppercased())") {
                        Text(item.text).font(Theme.heading()).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
                        if let s = item.sources.last {
                            Text("Heard in \(s.meetingTitle), \(ShelfView.day(s.date))" + (s.heard.map { ": \u{201C}\($0)\u{201D}" } ?? "")).font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        if let a = advice, !a.why.isEmpty { Text(a.why).font(Theme.callout).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true) }
                    }
                    if checker.working { HStack(spacing: 8) { ProgressView().tint(Theme.accentText); Text("Checking what it looks like\u{2026}").font(Theme.callout).foregroundStyle(Theme.inkSecondary) } }
                    Text("WHAT IS IT?").sectionLabel()
                    ForEach(NotRisk.allCases) { k in option(k) }
                    if let kind { details(kind) }
                    if let p = problem ?? checker.problem { Text(p).font(Theme.callout).foregroundStyle(Theme.warning).fixedSize(horizontal: false, vertical: true) }
                    Text("A risk hasn't happened yet, might not, and would hurt something. This risk goes to the AI once for a suggestion.").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(16).frame(maxWidth: .infinity, alignment: .leading)
            }
            .screenBackground().navigationTitle("Not a risk").inlineTitle()
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .task {
                owner = item.roamOwner ?? ""
                checker.problem = nil
                if advice == nil { await checker.check(store, only: item.id) }
                // The user may have picked already.
                if kind == nil, let k = advice?.kind { pick(k) }
            }
        }
    }

    private func option(_ k: NotRisk) -> some View {
        let on = kind == k
        return Button { pick(k) } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(k.title).font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.ink)
                    Text(k.about).font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 8)
                if advice?.kind == k { Text("Suggested").font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.accentText) }
                if on { Image(systemName: "checkmark").foregroundStyle(Theme.accentText).accessibilityHidden(true) }
            }
            .padding(.horizontal, 14).padding(.vertical, 10).frame(minHeight: 52)
            .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(Theme.surface))
            .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).strokeBorder(on ? Theme.accentText : Theme.hairline, lineWidth: on ? 2 : 0.5))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func pick(_ k: NotRisk) {
        let was = kind
        kind = k
        let suggested = advice?.kind == k ? advice?.text ?? "" : ""
        // Words the user typed stay when they only change their mind about the kind.
        if was == nil || text.isEmpty || text == item.text || text == advice?.text { text = suggested.isEmpty ? item.text : suggested }
        keepLeft = false
    }

    @ViewBuilder private func details(_ k: NotRisk) -> some View {
        if k != .worry {
            DeskCard(title: k.makesAction ? "NEW ACTION" : k == .question ? "OPEN QUESTION" : "WAITING FOR") {
                TextField("In your words", text: $text, axis: .vertical).font(Theme.body).foregroundStyle(Theme.ink).textFieldStyle(.plain).padding(10)
                    .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(Theme.surfaceRaised))
                if k.makesAction {
                    HStack {
                        Text("Owner").font(Theme.callout).foregroundStyle(Theme.ink)
                        Spacer(minLength: 12)
                        WhoButton(title: "Owner", now: mine ? AppSettings.userName : owner.isEmpty ? nil : owner, me: { mine = true; owner = "" }, nobody: ("Nobody yet", { mine = false; owner = "" }), pick: { mine = false; owner = $0 }) {
                            HStack(spacing: 4) { Text(mine ? "Me" : owner.isEmpty ? "Nobody yet" : GoesBy.shown(owner)); Image(systemName: "chevron.right").font(Theme.caption2).accessibilityHidden(true) }
                                .font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.accentText).frame(minHeight: 44).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    HStack {
                        Text("Due").font(Theme.callout).foregroundStyle(Theme.ink)
                        Spacer(minLength: 12)
                        TextField("Jan 5, or Friday", text: $due).font(Theme.callout).foregroundStyle(Theme.ink).textFieldStyle(.plain).multilineTextAlignment(.trailing).frame(maxWidth: 180, minHeight: 44)
                    }
                }
                if k == .dependency {
                    let ahead = store.project(named: project)?.open(.milestone) ?? []
                    if !ahead.isEmpty {
                        row("What it holds up", ahead.first { $0.id == holds }?.text ?? "Not sure") {
                            Button("Not sure") { holds = nil }
                            ForEach(ahead) { m in Button(m.text) { holds = m.id } }
                        }
                    }
                }
            }
        }
        if k == .issue, let left = advice?.leaves {
            DeskCard(title: "A RISK IT LEAVES BEHIND") {
                Text(left).font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
                Toggle("Add this risk", isOn: $keepLeft).font(Theme.callout).tint(Theme.switchOn).frame(minHeight: 44)
            }
        }
        Button(k == .worry ? "Drop it" : "Move it") {
            problem = store.notARisk(item.id, in: project, is: k, text: text, owner: owner.isEmpty ? nil : owner, mine: mine, due: due, holds: holds,
                                     leaves: keepLeft ? advice?.leaves : nil)
            if problem == nil { TubeDrums.play(.done); dismiss(); done() }
        }
        .buttonStyle(PrimaryButtonStyle())
        Text("What was said is kept with it, and you can undo it.").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
    }

    private func row(_ label: String, _ value: String, @ViewBuilder _ items: () -> some View) -> some View {
        HStack {
            Text(label).font(Theme.callout).foregroundStyle(Theme.ink)
            Spacer(minLength: 12)
            Menu { items() } label: {
                HStack(spacing: 4) { Text(value).multilineTextAlignment(.trailing); Image(systemName: "chevron.up.chevron.down").font(Theme.caption2).accessibilityHidden(true) }
                    .font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.accentText).frame(minHeight: 44)
            }
            .accessibilityLabel("\(label): \(value)")
        }
    }
}

/// Every open risk that doesn't look like one, a few at a time (0.25).
struct CleanRisksPage: View {
    var wide = false
    @EnvironmentObject private var store: MeetingStore
    @ObservedObject private var checker = RiskChecker.shared
    @State private var other: Row?
    @State private var problem: String?

    struct Row: Identifiable { let item: ProjectStatus.Item; let project: String; let advice: RiskAdvice; let kind: NotRisk; var id: UUID { item.id } }

    private var rows: [Row] {
        var out: [Row] = []
        for r in store.risksToCheck { if let a = checker.advice[r.item.id], let k = a.kind { out.append(Row(item: r.item, project: r.project, advice: a, kind: k)) } }
        return out
    }

    var body: some View {
        let all = store.risksToCheck.count, list = rows
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                deskTitle("Clean up risks")
                if checker.checkedAt == nil {
                    Text("A risk hasn't happened yet, might not, and would hurt a date, scope, cost or quality. Jonas checks each one against that and suggests what the others really are. You decide each one.")
                        .font(Theme.callout).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
                    if all == 0 { Text("There are no open risks to check.").font(Theme.callout).foregroundStyle(Theme.inkSecondary) } else if !checker.working {
                        Button("Check \(all) \(all == 1 ? "risk" : "risks")") { Task { await checker.check(store) } }.buttonStyle(SmallButtonStyle(primary: true))
                        Text("Your open risks, what was said about them and the projects' next dates go to the AI once.").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                    }
                } else { found(all, list) }
                if checker.working { HStack(spacing: 8) { ProgressView().tint(Theme.accentText); Text("Checking each risk\u{2026}").font(Theme.callout).foregroundStyle(Theme.inkSecondary) } }
                if let p = problem ?? checker.problem { Text(p).font(Theme.callout).foregroundStyle(Theme.warning).fixedSize(horizontal: false, vertical: true) }
            }
            .padding(wide ? 24 : 16).frame(maxWidth: 900, alignment: .leading).frame(maxWidth: .infinity, alignment: .leading)
        }
        .screenBackground().deskPageTitle("Clean up risks")
        .sheet(item: $other) { r in NotRiskSheet(item: r.item, project: r.project).environmentObject(store).sheetStyle() }
    }

    @ViewBuilder private func found(_ all: Int, _ list: [Row]) -> some View {
        let now = Array(list.prefix(wide ? 6 : 3))
        DeskCard(title: "YOUR RISKS") {
            HStack(alignment: .top) {
                number(all, "to check"); number(list.count, list.count == 1 ? "doesn't look like one" : "don't look like risks")
            }
        }
        if now.isEmpty {
            Text(all == 0 ? "Every risk is settled." : "The rest look like real risks.").font(Theme.callout).foregroundStyle(Theme.ink)
        } else {
            DeskCard {
                ForEach(now) { r in
                    if r.id != now.first?.id { Rectangle().fill(Theme.hairline).frame(height: 0.5) }
                    row(r)
                }
            }
            Button("Looks right: \(now.count == 1 ? "this one" : "these \(now.count)")") {
                UndoCenter.shared.together("Moved \(now.count) that \(now.count == 1 ? "wasn't a risk" : "weren't risks")") { for r in now { move(r) } }
                TubeDrums.play(.done)
            }
            .buttonStyle(SmallButtonStyle(primary: true))
            if list.count > now.count { Text("\(list.count - now.count) more after \(now.count == 1 ? "this" : "these").").font(Theme.caption).foregroundStyle(Theme.inkSecondary) }
        }
        if !checker.working { Button("Check again") { Task { await checker.check(store) } }.buttonStyle(SmallButtonStyle(primary: false)) }
    }

    private func number(_ n: Int, _ words: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("\(n)").font(Theme.title()).foregroundStyle(Theme.ink)
            Text(words).font(Theme.caption).foregroundStyle(Theme.inkSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
    }

    private func row(_ r: Row) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(r.item.text).font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
            Text("\(r.project). \(r.advice.why)").font(Theme.caption).foregroundStyle(Theme.inkSecondary).fixedSize(horizontal: false, vertical: true)
            if r.kind != .worry, !r.advice.text.isEmpty, r.advice.text != r.item.text {
                Text("Becomes: \(r.advice.text)").font(Theme.caption).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
            }
            FlowButtons {
                Button(r.kind.title) { move(r) }.buttonStyle(SmallButtonStyle(primary: true)).accessibilityHint(r.kind.about)
                Button("It is a risk") { store.isARisk(r.item.id, in: r.project) }.buttonStyle(SmallButtonStyle(primary: false))
                Button("Other") { other = r }.buttonStyle(SmallButtonStyle(primary: false)).accessibilityHint("Choose what it is, and who has it")
            }
        }
        .padding(.vertical, 4)
    }

    private func move(_ r: Row) {
        // The risk an issue leaves behind isn't added from here without being seen: Other shows it.
        problem = store.notARisk(r.item.id, in: r.project, is: r.kind, text: r.advice.text, owner: r.item.roamOwner)
    }
}

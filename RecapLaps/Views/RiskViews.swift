import SwiftUI

// Risks with ROAM and likelihood × impact, the user's position on a project, and what was said around a status
// line (0.9.2).

extension RiskBoard.Column {
    var color: Color {
        switch self {
        case .notRoamed: return Theme.riskRed
        case .owned: return Theme.riskYellow
        case .mitigated: return Theme.riskBlue
        case .accepted, .resolved: return Theme.riskGrey
        }
    }
}

/// The red, yellow, blue, grey bar: a project's open risks by ROAM column. Counts are written beside it.
struct RoamBar: View {
    let status: ProjectStatus
    var showCount = true
    /// The most open risks any project beside it has: the bar's length then shows how many, not just the mix (0.9.8).
    var most: Int?

    var body: some View {
        let c = RiskBoard.counts(status)
        let total = c.notRoamed + c.owned + c.mitigated + c.accepted
        let share = most.map { CGFloat(total) / CGFloat(max($0, total, 1)) } ?? 1
        HStack(spacing: 8) {
            GeometryReader { geo in
                HStack(spacing: 2) {
                    ForEach([(c.notRoamed, Theme.riskRed), (c.owned, Theme.riskYellow), (c.mitigated, Theme.riskBlue),
                             (c.accepted, Theme.riskGrey)].enumerated().map { $0 }, id: \.offset) { _, part in
                        if part.0 > 0 {
                            Rectangle().fill(part.1).frame(width: geo.size.width * share * CGFloat(part.0) / CGFloat(max(total, 1)))
                        }
                    }
                    if total == 0 { Rectangle().fill(Theme.hairline) }
                }
                .clipShape(Capsule())
                .frame(width: max(geo.size.width * share, 12), alignment: .leading)
            }
            .frame(height: 12)
            if showCount {
                Text(c.notRoamed > 0 ? "\(c.notRoamed) nobody has" : total == 0 ? "No open risks" : "Every one has someone")
                    .font(Theme.caption.weight(.semibold))
                    .foregroundStyle(c.notRoamed > 0 ? Theme.warning : Theme.inkSecondary)
                    .fixedSize()
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(total) open risks: \(c.notRoamed) nobody has, \(c.owned) someone has, \(c.mitigated) made smaller, \(c.accepted) we\u{2019}re living with")
    }
}

/// Risks on the status page: the bar, each open risk with its column, and the board.
struct RiskSection: View {
    static func openFor(_ it: ProjectStatus.Item) -> String {
        let d = RiskBoard.daysOpen(it)
        return d == 0 ? "open today" : d == 1 ? "open 1 day" : "open \(d) days"
    }

    static func metaLine(_ it: ProjectStatus.Item) -> String {
        let parts: [String?] = [it.column == .owned && it.holder != nil ? nil : it.column.plain, it.holder, openFor(it)]
        let line = parts.compactMap { $0 }.joined(separator: " · ")
        return it.roamSuggested == true ? line + " · suggested" : line
    }

    let status: ProjectStatus
    @EnvironmentObject private var store: MeetingStore
    @State private var showBoard = false
    @State private var context: ProjectStatus.Item?

    var body: some View {
        let open = status.open(.risk)
        let inPlan = open.filter { $0.outOfPlan != true }
        let outside = open.filter { $0.outOfPlan == true }
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("RISKS · \(inPlan.count)").sectionLabel()
                Spacer()
                Button("Risk board") { showBoard = true }.buttonStyle(SmallButtonStyle(primary: false))
            }
            RoamBar(status: status)
            ForEach(inPlan) { it in
                Button { context = it } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Circle().fill(it.column.color).frame(width: 8, height: 8).accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(it.text).font(Theme.subheadline).foregroundStyle(Theme.ink).multilineTextAlignment(.leading)
                            Text(Self.metaLine(it))
                                .font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                        }
                        Spacer(minLength: 0)
                    }
                    .frame(minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .contextMenu {
                    MergeRiskMenu(item: it, project: status.name)
                    MoveRiskMenu(ids: [it.id], project: status.name)
                }
            }
            ForEach(outside) { it in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(it.text).font(Theme.subheadline).foregroundStyle(Theme.inkSecondary)
                        Text("Outside your plan, by your position · left out of reports").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                    }
                    Spacer(minLength: 0)
                    Button("Put back") { store.editRisk(it.id, in: status.name, label: "Put back: \(it.text)") { $0.outOfPlan = false } }
                        .buttonStyle(SmallButtonStyle(primary: false))
                }
            }
        }
        .glassCard()
        .sheet(isPresented: $showBoard) { RiskBoardView(name: status.name).environmentObject(store).sheetStyle() }
        .sheet(item: $context) { it in HeardContextSheet(item: it, project: status.name).environmentObject(store).sheetStyle() }
    }
}

/// "Move to another project" for risks heard on the wrong page (0.10): every other project, by name.
struct MoveRiskMenu: View {
    let ids: [UUID]
    let project: String
    var done: () -> Void = {}
    @EnvironmentObject private var store: MeetingStore

    var body: some View {
        let here = store.project(named: project)?.id
        let others = store.products.filter { $0.id != here }.map(\.name).sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
        let teams = store.knowHow.areas.map(\.name).filter { MeetingLibrary.key($0) != MeetingLibrary.key(project) }
        if !others.isEmpty || !teams.isEmpty {
            Menu {
                if !teams.isEmpty { Section("A whole team") { ForEach(teams, id: \.self) { n in Button(n) { store.moveRisks(ids, from: project, to: n); done() } } } }
                Section("A project") {
                    ForEach(others, id: \.self) { n in Button(n) { store.moveRisks(ids, from: project, to: n); done() } }
                }
            } label: { Label("Who is it for?", systemImage: "folder") }
        }
    }
}

/// "Merge with another" by hand (0.17): the one tapped joins this one, which keeps its words and gets everything heard about both.
struct MergeRiskMenu: View {
    let item: ProjectStatus.Item
    let project: String
    @EnvironmentObject private var store: MeetingStore

    var body: some View {
        let others = (store.project(named: project)?.open(.risk) ?? []).filter { $0.id != item.id }
        if !others.isEmpty {
            Menu {
                ForEach(others) { o in
                    Button(o.text) {
                        store.mergeLines(item.id, with: [o.id], text: item.text, in: project)
                        TubeDrums.play(.merge)
                    }
                }
            } label: { Label("Merge another into this", systemImage: "arrow.triangle.merge") }
        }
    }
}

/// One project's ROAM board.
struct RiskBoardView: View {
    let name: String
    @EnvironmentObject private var store: MeetingStore
    @Environment(\.dismiss) private var dismiss
    @State private var showResolved = false
    @State private var context: ProjectStatus.Item?

    private var status: ProjectStatus? { store.project(named: name) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let s = status {
                        RoamBar(status: s)
                        board(s)
                    }
                }
                .padding()
            }
            .screenBackground()
            .navigationTitle("\(status?.name ?? name) · Risks")
            .inlineTitle()
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .sheet(item: $context) { it in HeardContextSheet(item: it, project: name).environmentObject(store).sheetStyle() }
        }
    }

    // MARK: Board

    @ViewBuilder private func board(_ s: ProjectStatus) -> some View {
        let cards = RiskBoard.cards(s)
        Text("Drag a card to another column, or use its menu. The AI suggests a column after each meeting; yours stick.")
            .font(Theme.caption).foregroundStyle(Theme.inkSecondary)
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: 10) {
                ForEach([RiskBoard.Column.notRoamed, .owned, .mitigated, .accepted]) { col in
                    column(col, cards[col] ?? [], s)
                }
            }
        }
        let resolved = cards[.resolved] ?? []
        if !resolved.isEmpty {
            DisclosureGroup(isExpanded: $showResolved) {
                ForEach(resolved) { it in card(it, s) }
            } label: { Text("RESOLVED · \(resolved.count)").sectionLabel() }
            .tint(Theme.inkSecondary)
        }
    }

    private func column(_ col: RiskBoard.Column, _ items: [ProjectStatus.Item], _ s: ProjectStatus) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Circle().fill(col.color).frame(width: 10, height: 10).accessibilityHidden(true)
                Text("\(col.plain.uppercased()) · \(items.count)").sectionLabel()
            }
            Text(col.meaning).font(Theme.caption).foregroundStyle(Theme.inkSecondary).fixedSize(horizontal: false, vertical: true)
            ForEach(items) { it in card(it, s) }
            if items.isEmpty {
                Text("Drop a risk here").font(Theme.caption).foregroundStyle(Theme.inkFaint)
                    .frame(maxWidth: .infinity, minHeight: 60)
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .frame(width: 250, alignment: .topLeading)
        .frame(minHeight: 320, alignment: .top)
        .background(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).fill(col.color.opacity(0.12)))
        .dropDestination(for: String.self) { ids, _ in
            for id in ids.compactMap(UUID.init(uuidString:)) { store.moveRisk(id, to: col, in: s.name) }
            return true
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(col.plain), \(items.count) risks")
    }

    private func card(_ it: ProjectStatus.Item, _ s: ProjectStatus) -> some View { RiskCard(it: it, s: s) { context = it } }
}

/// One risk: what it is, who has it, and everything that can be done with it. On a project's board, and across projects (0.12).
struct RiskCard: View {
    let it: ProjectStatus.Item
    let s: ProjectStatus
    var showProject = false
    let said: () -> Void
    @Environment(\.askSelected) private var askSelected
    @EnvironmentObject private var store: MeetingStore
    @State private var notRisk = false
    @State private var giving = false

    var body: some View {
        let nobody = it.holder == nil
        VStack(alignment: .leading, spacing: 10) {
            Button(action: said) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(it.text).font(Theme.Pic.text).foregroundStyle(Theme.ink)
                    Text(([showProject ? NextStep.list([s.name] + store.twins(it.id).map(\.project)) : nil, nobody ? nil : store.isMe(it.roamOwner ?? "") ? "You" : MeetingBrief.first(it.roamOwner ?? ""), it.column == .accepted ? "Living with it" : nil].compactMap { $0 }.joined(separator: ". ")))
                        .font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
                }
                .multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens it to change or hand over")
            if nobody { Button("Give it to someone") { giving = true }.buttonStyle(SmallButtonStyle(primary: false, compact: true)) }
            else if it.roamSuggested == true {
                Text("I heard this. Is it right?").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
                Button("Yes, that\u{2019}s right") { store.editRisk(it.id, in: s.name, label: "Confirmed: \(it.text)") { _ in } }.buttonStyle(SmallButtonStyle(primary: false, compact: true)) }
        }
        .glassCard()
        .contentShape(Rectangle())
        .contextMenu { Section(cardLine(it)) { menu } }
        .draggable(it.id.uuidString)
        .sheet(isPresented: $notRisk) { NotRiskSheet(item: it, project: s.name).environmentObject(store).sheetStyle() }
        .background {
            Color.clear.sheet(isPresented: $giving) {
                WhoSheet(title: "Who has it?", likely: store.likelyOwners(it, in: s.name), now: it.roamOwner, me: { store.setRiskOwner(it.id, store.myFullName, in: s.name) },
                         nobody: ("Nobody has it", { store.setRiskOwner(it.id, nil, in: s.name) }), pick: { store.setRiskOwner(it.id, $0, in: s.name) }).environmentObject(store).sheetStyle()
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityActions {
            ForEach(RiskBoard.Column.allCases) { c in
                Button("Move to \(c.plain)") { store.moveRisk(it.id, to: c, in: s.name) }
            }
        }
    }

    @ViewBuilder private var menu: some View {
        ForEach(RiskBoard.Column.allCases) { c in
            // With nobody on it, "Someone has it" is said by choosing who, under Owner.
            if c != (it.closed ? .resolved : it.column), c != .owned || !(it.roamOwner ?? "").isEmpty {
                Button { store.moveRisk(it.id, to: c, in: s.name) } label: { Text(c.plain); Text(c.meaning) }
            }
        }
        Button("Owner\u{2026}") { giving = true }
        Menu("Likelihood") {
            ForEach([(3, "Likely"), (2, "Possible"), (1, "Unlikely")], id: \.0) { v in
                Button(v.1) { store.editRisk(it.id, in: s.name, label: "Likelihood: \(v.1)") { $0.likelihood = v.0 } }
            }
        }
        Menu("Impact") {
            ForEach([(3, "High"), (2, "Medium"), (1, "Low")], id: \.0) { v in
                Button(v.1) { store.editRisk(it.id, in: s.name, label: "Impact: \(v.1)") { $0.impact = v.0 } }
            }
        }
        Button("Open: change, hand over, what was said", action: said)
        if let askSelected { Button("Ask about this") { askSelected("The risk: \(it.text)") } }
        if store.isOn(.riskcheck) { Button("Not a risk\u{2026}") { notRisk = true } }
        MergeRiskMenu(item: it, project: s.name)
        MoveRiskMenu(ids: [it.id], project: s.name)
        Button("Outside our plan") { store.editRisk(it.id, in: s.name, label: "Outside your plan: \(it.text)") { $0.outOfPlan = true } }
    }

    private func cardLine(_ it: ProjectStatus.Item) -> String {
        let parts: [String?] = [it.roamOwner ?? "No owner", RiskSection.openFor(it), score(it)]
        return parts.compactMap { $0 }.joined(separator: " · ")
    }

    private func score(_ it: ProjectStatus.Item) -> String? {
        guard let l = it.likelihood, let i = it.impact, (1...3).contains(l), (1...3).contains(i) else { return nil }
        return "\(["", "unlikely", "possible", "likely"][l]), \(["", "low", "medium", "high"][i]) impact"
    }
}

/// The user's own up-to-date position on a project. Claude reads it first; it wins over what's heard.
struct PositionCard: View {
    let status: ProjectStatus
    @EnvironmentObject private var store: MeetingStore
    @State private var adding = false
    @State private var text = ""
    @State private var editing: ProjectStatus.PositionNote?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("YOUR POSITION").sectionLabel()
                    Text("The AI reads this first").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                }
                Spacer()
                Button("Add") { text = ""; adding = true }.buttonStyle(SmallButtonStyle(primary: true))
            }
            if status.position.isEmpty {
                Text("What you know that meetings don't say, or how you see it, such as \"The neighbour's fence schedule doesn't change ours.\" Briefs, summaries, the status and reports follow it.")
                    .font(Theme.caption).foregroundStyle(Theme.inkSecondary)
            }
            ForEach(status.position) { n in
                Button { editing = n; text = n.text } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(n.text).font(Theme.subheadline).foregroundStyle(Theme.ink).multilineTextAlignment(.leading)
                        Text("Yours · \(n.addedAt.formatted(date: .abbreviated, time: .omitted))").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(Theme.surfaceRaised))
                }
                .buttonStyle(.plain)
                .accessibilityHint("Edit or remove")
            }
        }
        .glassCard()
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).strokeBorder(Theme.line, lineWidth: 1.5))
        .sheet(isPresented: $adding) { editor(nil).sheetStyle() }
        .sheet(item: $editing) { n in editor(n).sheetStyle() }
    }

    private func editor(_ note: ProjectStatus.PositionNote?) -> some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Your position", text: $text, axis: .vertical).lineLimit(3...10)
                } footer: {
                    Text("Goes to the AI with every brief, summary and status update for \(status.name), ahead of what's heard. Risks it rules out are left out of reports.")
                }
                if note != nil {
                    Section {
                        Button("Remove", role: .destructive) {
                            if let n = note { store.editPosition(n.id, text: "", in: status.name) }
                            editing = nil
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .screenBackground()
            .navigationTitle(note == nil ? "Add to your position" : "Your position")
            .inlineTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { adding = false; editing = nil } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        if let n = note { store.editPosition(n.id, text: text, in: status.name) }
                        else { store.addPosition(text, to: status.name) }
                        adding = false; editing = nil
                    }
                    .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
}

/// What was said around a status line: the transcript before and after the words Claude heard.
struct HeardContextSheet: View {
    let item: ProjectStatus.Item
    let project: String
    var fromHistory = false
    @EnvironmentObject private var store: MeetingStore
    @Environment(\.dismiss) private var leave
    @Environment(\.closeDetail) private var closeDetail
    @State private var before = 4
    @State private var after = 4
    @State private var wording = false
    @State private var typed = ""

    private var source: ProjectStatus.Source? { item.sources.last(where: { $0.heard != nil }) ?? item.sources.last }

    /// In the panel beside the page there's nothing to dismiss: the panel closes (0.33).
    private func dismiss() { if let closeDetail { closeDetail() } else { leave() } }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    let now = store.project(named: project)?.items.first { $0.id == item.id }
                    Text("\(item.kind.single) · \(project)".uppercased()).sectionLabel()
                    ReadingText((now ?? item).text, .title)
                    if let now {
                        Button { typed = now.text; wording = true } label: { Label("Change the wording", systemImage: "pencil") }
                            .font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.accentText).buttonStyle(.plain).frame(minHeight: 44)
                        if now.kind != .risk, !fromHistory { HistoryLink(item: now, project: project) }
                        if now.kind == .risk, let page = store.project(named: project) { RiskStory(risk: now, page: page) }
                        if now.kind == .risk { RiskEditor(it: now, project: project, moved: { dismiss() }) }
                    }
                    if store.keptMeetings.contains(where: { $0.given?.about?.id == item.id }) { HappenedList(id: item.id) }
                    if item.kind == .risk { Text("WHAT WAS SAID").sectionLabel().padding(.top, 6) }
                    if let src = source, let m = store.meeting(src.meetingID) {
                        Text("\(src.meetingTitle) · \(src.date.formatted(date: .abbreviated, time: .shortened))")
                            .font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                        let w = HeardContext.window(m, heard: src.heard ?? item.text, before: before, after: after)
                        if w.found {
                            ForEach(w.lines) { l in
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(l.at.formatted(date: .omitted, time: .shortened) + (l.speakers.isEmpty ? "" : " · " + l.speakers.joined(separator: ", ")))
                                        .font(Theme.caption.weight(.bold)).foregroundStyle(Theme.inkSecondary)
                                    ReadingText(l.text, .body, color: l.isHeard ? Theme.ink : Theme.inkSecondary)
                                }
                                .padding(l.isHeard ? 12 : 0)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous)
                                    .fill(l.isHeard ? Theme.surfaceRaised : Color.clear))
                                .overlay(alignment: .leading) { if l.isHeard { Rectangle().fill(Theme.line).frame(width: 3) } }
                                .accessibilityElement(children: .combine)
                                .accessibilityAddTraits(l.isHeard ? .isSelected : [])
                            }
                            FlowButtons {
                                Button("Show more before") { before += 6 }.buttonStyle(SmallButtonStyle(primary: true))
                                Button("Show more after") { after += 6 }.buttonStyle(SmallButtonStyle(primary: false))
                                NavigationLink("Open the meeting") { MeetingDetailView(meetingID: m.id) }
                                    .buttonStyle(SmallButtonStyle(primary: false))
                            }
                            Text("The words the AI heard are marked. Times are close, not exact; who's talking shows where you tagged speakers.")
                                .font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                        } else {
                            if let h = src.heard { Text("Heard: \u{201C}\(h)\u{201D}").font(Theme.body).foregroundStyle(Theme.ink) }
                            Text("Those words aren't in the saved transcript (it may have been heard in a note or brief).")
                                .font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                            NavigationLink("Open the meeting") { MeetingDetailView(meetingID: m.id) }
                                .buttonStyle(SmallButtonStyle(primary: false))
                        }
                    } else {
                        Text("The meeting this came from isn't on this device anymore.").font(Theme.callout).foregroundStyle(Theme.inkSecondary)
                    }
                }
                .padding()
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
            }
            .screenBackground()
            .navigationTitle(item.kind == .risk ? "Risk" : "What was said")
            .inlineTitle()
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .alert("Change the wording", isPresented: $wording) {
                TextField("Wording", text: $typed)
                Button("Save") { store.editLine(item.id, text: typed, in: project) }
                Button("Cancel", role: .cancel) {}
            }
        }
    }
}

/// Everything the user can set on a risk, in one place (0.13): who has it, how it's handled, its area and scores; and handing it to
/// someone, as an action they can be sent.
struct RiskEditor: View {
    let it: ProjectStatus.Item
    let project: String
    let moved: () -> Void
    @EnvironmentObject private var store: MeetingStore
    @State private var handing = false
    @State private var notRisk = Demo.isOn && Demo.screen == "notrisk"

    private static let likely = ["Not set", "Unlikely", "Possible", "Likely"], impact = ["Not set", "Low", "Medium", "High"]

    var body: some View {
        let area = store.knowHow.area(for: it.text, tagged: it.area)
        VStack(alignment: .leading, spacing: 10) {
            let also = store.twins(it.id)
            if !also.isEmpty {
                DeskCard {
                    Text("Also on \(NextStep.list(also.map(\.project)))").font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.ink)
                    Text("Anything you change here changes there too.").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                    Button("They\u{2019}re separate") { store.separateRisk(it.id, in: project) }.buttonStyle(SmallButtonStyle(primary: false)).accessibilityHint("Each project keeps its own")
                }
            }
            DeskCard {
                HStack {
                    Text("Who has it").font(Theme.callout).foregroundStyle(Theme.ink)
                    Spacer(minLength: 8)
                    let has = it.roamOwner.map(GoesBy.shown) ?? "Nobody"
                    WhoButton(title: "Who has it?", likely: store.likelyOwners(it, in: project), now: it.roamOwner, me: { owner(store.myFullName) }, nobody: ("Nobody has it", { owner(nil) }), pick: { owner($0) }) {
                        HStack(spacing: 4) { Text(has).multilineTextAlignment(.trailing); Image(systemName: "chevron.right").font(Theme.caption2).accessibilityHidden(true) }
                            .font(Theme.callout.weight(.semibold)).foregroundStyle(it.roamOwner == nil ? Theme.warning : Theme.accentText).frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityLabel("Who has it: \(has)")
                }
                row("Where it stands", (it.closed ? RiskBoard.Column.resolved : it.column).plain) {
                    ForEach(RiskBoard.Column.allCases.filter { $0 != .owned || !(it.roamOwner ?? "").isEmpty }) { c in Button { store.moveRisk(it.id, to: c, in: project) } label: { Text(c.plain); Text(c.meaning) } }
                }
                if !store.knowHow.areas.isEmpty {
                    row("Team", area?.name ?? "Not set") {
                        ForEach(store.knowHow.areas) { a in Button(a.name) { store.setArea(it.id, to: a.name, in: project) } }
                    }
                }
                row("Likelihood", Self.word(Self.likely, it.likelihood)) {
                    ForEach([3, 2, 1], id: \.self) { v in Button(Self.likely[v]) { store.editRisk(it.id, in: project, label: "Likelihood: \(Self.likely[v])") { $0.likelihood = v } } }
                }
                row("Impact", Self.word(Self.impact, it.impact)) {
                    ForEach([3, 2, 1], id: \.self) { v in Button(Self.impact[v]) { store.editRisk(it.id, in: project, label: "Impact: \(Self.impact[v])") { $0.impact = v } } }
                }
            }
            FlowButtons {
                Button { handing = true } label: { Label("Hand it to someone", systemImage: "person.badge.plus") }.buttonStyle(SmallButtonStyle(primary: true))
                    .accessibilityHint("Makes an action you can email or send in Teams, and makes them the owner")
                if store.isOn(.riskcheck) { Button("Not a risk") { notRisk = true }.buttonStyle(SmallButtonStyle(primary: false)) }
                MergeRiskMenu(item: it, project: project)
                    .font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.accentText).padding(.horizontal, 8).frame(minHeight: 44)
                MoveRiskMenu(ids: [it.id], project: project, done: moved)
                    .font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.accentText).padding(.horizontal, 8).frame(minHeight: 44)
            }
        }
        .sheet(isPresented: $notRisk) { NotRiskSheet(item: it, project: project, done: moved).environmentObject(store).sheetStyle() }
        .sheet(isPresented: $handing) {
            NewActionView(project: project, start: "Take care of this risk: \(it.text)", person: it.roamOwner, handing: true) { who in
                store.editRisk(it.id, in: project, label: RiskTrail.hasIt(who)) { r in
                    r.roamOwner = who
                    if RiskBoard.Column(stored: r.roam) == .notRoamed { r.roam = RiskBoard.Column.owned.stored }
                }
                store.linkHanded(it, in: project)
            }
            .environmentObject(store).sheetStyle()
        }
    }

    private static func word(_ w: [String], _ v: Int?) -> String { v.flatMap { w.indices.contains($0) ? w[$0] : nil } ?? w[0] }

    private func owner(_ n: String?) { store.setRiskOwner(it.id, n, in: project) }

    private func row(_ label: String, _ value: String, warn: Bool = false, @ViewBuilder _ items: () -> some View) -> some View {
        HStack {
            Text(label).font(Theme.callout).foregroundStyle(Theme.ink)
            Spacer(minLength: 8)
            Menu { items() } label: {
                HStack(spacing: 4) { Text(value).multilineTextAlignment(.trailing); Image(systemName: "chevron.up.chevron.down").font(Theme.caption2).accessibilityHidden(true) }
                    .font(Theme.callout.weight(.semibold)).foregroundStyle(warn ? Theme.warning : Theme.accentText).frame(minHeight: 44)
            }
            .accessibilityLabel("\(label): \(value)")
        }
    }
}

/// Asks on the status page: tap one for what was said around it.
struct AskList: View {
    let items: [ProjectStatus.Item]
    let status: ProjectStatus
    @EnvironmentObject private var store: MeetingStore
    @State private var context: ProjectStatus.Item?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("ASKS · \(items.count)").sectionLabel().padding(.bottom, 4)
            ForEach(items) { it in
                Button { context = it } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(it.text).font(Theme.subheadline).foregroundStyle(Theme.ink).multilineTextAlignment(.leading)
                            if let src = it.sources.last {
                                Text("\(it.firmWords) · \(src.meetingTitle), \(ShelfView.day(src.date))")
                                    .font(Theme.caption2).foregroundStyle(Theme.inkSecondary).lineLimit(1)
                            }
                        }
                        Spacer(minLength: 0)
                        Text("Context").font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.accentText)
                        Image(systemName: "chevron.right").font(Theme.caption).foregroundStyle(Theme.accentText).accessibilityHidden(true)
                    }
                    .frame(minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Shows what was said around it")
            }
        }
        .glassCard()
        .sheet(item: $context) { it in HeardContextSheet(item: it, project: status.name).environmentObject(store).sheetStyle() }
    }
}

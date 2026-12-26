import SwiftUI

// Risks with ROAM and likelihood × impact, the user's position on a project, and what was said around a status
// line (0.9.2).

extension RiskBoard.Column {
    var color: Color {
        switch self {
        case .notRoamed: return Theme.riskRed
        case .owned: return Theme.riskYellow
        case .mitigated: return Theme.riskGreen
        case .accepted, .resolved: return Theme.riskGrey
        }
    }
}

/// The red, yellow, green, grey bar: a project's open risks by ROAM column. Counts are written beside it.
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
                HStack(spacing: 0) {
                    ForEach([(c.notRoamed, Theme.riskRed), (c.owned, Theme.riskYellow), (c.mitigated, Theme.riskGreen),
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
                Text(c.notRoamed > 0 ? "\(c.notRoamed) not ROAMed" : total == 0 ? "No open risks" : "All ROAMed")
                    .font(Theme.caption.weight(.semibold))
                    .foregroundStyle(c.notRoamed > 0 ? Theme.warning : Theme.inkSecondary)
                    .fixedSize()
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(total) open risks: \(c.notRoamed) not ROAMed, \(c.owned) owned, \(c.mitigated) mitigated, \(c.accepted) accepted")
    }
}

/// Risks on the status page: the bar, each open risk with its column, and the board.
struct RiskSection: View {
    static func openFor(_ it: ProjectStatus.Item) -> String {
        let d = RiskBoard.daysOpen(it)
        return d == 0 ? "open today" : d == 1 ? "open 1 day" : "open \(d) days"
    }

    static func metaLine(_ it: ProjectStatus.Item) -> String {
        let parts: [String?] = [RiskBoard.Column(stored: it.roam).words, it.roamOwner, openFor(it)]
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
                Button("ROAM board") { showBoard = true }.buttonStyle(SmallButtonStyle(primary: false))
            }
            RoamBar(status: status)
            ForEach(inPlan) { it in
                Button { context = it } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Circle().fill(RiskBoard.Column(stored: it.roam).color).frame(width: 8, height: 8).accessibilityHidden(true)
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
                .contextMenu { MoveRiskMenu(ids: [it.id], project: status.name) }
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
        let others = store.projects.filter { $0.id != here }.map(\.name).sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
        if !others.isEmpty {
            Menu {
                ForEach(others, id: \.self) { n in
                    Button(n) { store.moveRisks(ids, from: project, to: n); done() }
                }
            } label: { Label("Move to another project", systemImage: "folder") }
        }
    }
}

/// The ROAM board and the likelihood × impact grid for one project.
struct RiskBoardView: View {
    let name: String
    @EnvironmentObject private var store: MeetingStore
    @Environment(\.dismiss) private var dismiss
    @State private var view = 0
    @AppStorage(NewLayout.key) private var newLayout = NewLayout.byDefault
    @State private var showResolved = false
    @State private var context: ProjectStatus.Item?
    @State private var cell: (Int, Int)?

    private var status: ProjectStatus? { store.project(named: name) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    // The grid left with the new layout (0.12); the scores stay on the cards.
                    if !newLayout {
                        Picker("View", selection: $view) {
                            Text("ROAM board").tag(0)
                            Text("Likelihood × impact").tag(1)
                        }
                        .pickerStyle(.segmented)
                    }
                    if let s = status {
                        RoamBar(status: s)
                        if view == 0 || newLayout { board(s) } else { grid(s) }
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
        Text("Drag a card to another column, or use its menu. Claude suggests a column after each meeting; yours stick.")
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
                Text("\(col.words.uppercased()) · \(items.count)").sectionLabel()
            }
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
        .accessibilityLabel("\(col.words), \(items.count) risks")
    }

    private func card(_ it: ProjectStatus.Item, _ s: ProjectStatus) -> some View { RiskCard(it: it, s: s) { context = it } }

    // MARK: Grid

    @ViewBuilder private func grid(_ s: ProjectStatus) -> some View {
        let g = RiskBoard.grid(s)
        let rows = ["Likely", "Possible", "Unlikely"]
        let cols = ["Low impact", "Medium", "High impact"]
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text("").frame(width: 70)
                ForEach(cols, id: \.self) { c in Text(c).font(Theme.caption).foregroundStyle(Theme.inkSecondary).frame(maxWidth: .infinity) }
            }
            ForEach(0..<3, id: \.self) { r in
                HStack(spacing: 6) {
                    Text(rows[r]).font(Theme.caption).foregroundStyle(Theme.inkSecondary).frame(width: 70, alignment: .leading)
                    ForEach(0..<3, id: \.self) { c in
                        let items = g.cells[r][c]
                        let heat = RiskBoard.heat(likelihood: 3 - r, impact: c + 1)
                        let color = heat == 2 ? Theme.riskRed : heat == 1 ? Theme.riskYellow : Theme.riskGreen
                        Button { cell = (r, c) } label: {
                            Text("\(items.count)")
                                .font(Theme.heading())
                                .foregroundStyle(Theme.ink)
                                .frame(maxWidth: .infinity, minHeight: 64)
                                .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous)
                                    .fill(color.opacity(items.isEmpty ? 0.12 : heat == 2 ? 0.45 : 0.3)))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(rows[r]), \(cols[c]): \(items.count) risks")
                    }
                }
            }
            HStack(spacing: 8) {
                Text("\(g.unscored.count)").font(Theme.callout.weight(.bold)).foregroundStyle(Theme.ink)
                    .frame(width: 44, height: 36)
                    .background(RoundedRectangle(cornerRadius: Theme.Radius.small, style: .continuous).fill(Theme.riskGrey.opacity(0.25)))
                Text("Not scored yet. Claude suggests a score after each meeting; set one from a card's More menu.")
                    .font(Theme.caption).foregroundStyle(Theme.inkSecondary)
            }
            .padding(.top, 4)
            let shown: [ProjectStatus.Item] = cell.map { g.cells[$0.0][$0.1] } ?? g.unscored
            if !shown.isEmpty {
                Text(cell.map { "\(rows[$0.0]) · \(cols[$0.1])".uppercased() } ?? "NOT SCORED").sectionLabel().padding(.top, 8)
                ForEach(shown) { it in card(it, s) }
            }
        }
    }
}

/// One risk: what it is, who has it, and everything that can be done with it. On a project's board, and across projects (0.12).
struct RiskCard: View {
    let it: ProjectStatus.Item
    let s: ProjectStatus
    var showProject = false
    let said: () -> Void
    @EnvironmentObject private var store: MeetingStore

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if showProject { Text(s.name.uppercased()).sectionLabel() }
            Button(action: said) {
                Text(it.text).font(Theme.subheadline.weight(.semibold)).foregroundStyle(Theme.ink).multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens it to change or hand over")
            Text(cardLine(it))
                .font(Theme.caption).foregroundStyle(Theme.inkSecondary)
            if it.roamSuggested == true {
                Button("Claude suggested this · Looks right") {
                    store.editRisk(it.id, in: s.name, label: "Confirmed: \(it.text)") { _ in }
                }
                .buttonStyle(SmallButtonStyle(primary: false))
            }
            Menu {
                ForEach(RiskBoard.Column.allCases) { c in
                    if c != (it.closed ? .resolved : RiskBoard.Column(stored: it.roam)) {
                        Button("Move to \(c.words)") { store.moveRisk(it.id, to: c, in: s.name) }
                    }
                }
                Menu("Owner") {
                    let ask = store.knowHow.area(for: it.text, tagged: it.area).map { store.knowHow.whoToAsk($0, projects: [s.name]) } ?? []
                    ForEach(ask) { p in
                        Button("\(p.name), \(p.why.prefix(1).lowercased() + p.why.dropFirst())") { store.editRisk(it.id, in: s.name, label: "Owner: \(p.name)") { $0.roamOwner = p.name } }
                    }
                    if !ask.isEmpty { Divider() }
                    ForEach(store.people.map(\.name), id: \.self) { n in
                        Button(n) { store.editRisk(it.id, in: s.name, label: "Owner: \(n)") { $0.roamOwner = n } }
                    }
                    if it.roamOwner != nil { Button("No owner") { store.editRisk(it.id, in: s.name, label: "No owner") { $0.roamOwner = nil } } }
                }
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
                MoveRiskMenu(ids: [it.id], project: s.name)
                Button("Outside our plan") { store.editRisk(it.id, in: s.name, label: "Outside your plan: \(it.text)") { $0.outOfPlan = true } }
            } label: {
                Text("More").font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.accentText).frame(minWidth: 44, minHeight: 44, alignment: .leading).contentShape(Rectangle())
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(Theme.surface))
        .draggable(it.id.uuidString)
        .accessibilityElement(children: .combine)
        .accessibilityActions {
            ForEach(RiskBoard.Column.allCases) { c in
                Button("Move to \(c.words)") { store.moveRisk(it.id, to: c, in: s.name) }
            }
        }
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

/// Every project's open risks as one bar each, red first (desk Projects and Today).
struct RiskPortfolio: View {
    let projects: [ProjectStatus]
    var open: ((String) -> Void)? = nil

    var body: some View {
        let withRisks = projects.filter { !$0.open(.risk).isEmpty }
            .sorted { RiskBoard.counts($0).notRoamed > RiskBoard.counts($1).notRoamed }
        if !withRisks.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    Text("RISKS BY PROJECT").sectionLabel()
                    Spacer()
                    legend("Not ROAMed", Theme.riskRed); legend("Owned", Theme.riskYellow)
                    legend("Mitigated", Theme.riskGreen); legend("Accepted", Theme.riskGrey)
                }
                ForEach(withRisks) { p in
                    Button { open?(p.name) } label: {
                        HStack(spacing: 12) {
                            Text(p.name).font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.ink)
                                .frame(width: 160, alignment: .leading).lineLimit(2)
                            RoamBar(status: p, most: RiskBoard.mostOpen(projects))
                        }
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .glassCard()
        }
    }

    private func legend(_ t: String, _ c: Color) -> some View {
        HStack(spacing: 4) {
            Circle().fill(c).frame(width: 8, height: 8).accessibilityHidden(true)
            Text(t).font(Theme.caption2).foregroundStyle(Theme.inkSecondary)
        }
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
    @EnvironmentObject private var store: MeetingStore
    @Environment(\.dismiss) private var dismiss
    @State private var before = 4
    @State private var after = 4
    @State private var wording = false
    @State private var typed = ""

    private var source: ProjectStatus.Source? { item.sources.last(where: { $0.heard != nil }) ?? item.sources.last }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    let now = store.project(named: project)?.items.first { $0.id == item.id }
                    Text("\(item.kind.single) · \(project)".uppercased()).sectionLabel()
                    Text((now ?? item).text).font(Theme.title()).foregroundStyle(Theme.ink)
                    if let now {
                        Button { typed = now.text; wording = true } label: { Label("Change the wording", systemImage: "pencil") }
                            .font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.accentText).buttonStyle(.plain).frame(minHeight: 44)
                        if now.kind == .risk { RiskEditor(it: now, project: project, moved: { dismiss() }) }
                    }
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
                                    Text(l.text).font(Theme.body).foregroundStyle(l.isHeard ? Theme.ink : Theme.inkSecondary)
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

    private static let likely = ["Not set", "Unlikely", "Possible", "Likely"], impact = ["Not set", "Low", "Medium", "High"]

    var body: some View {
        let area = store.knowHow.area(for: it.text, tagged: it.area)
        VStack(alignment: .leading, spacing: 10) {
            DeskCard {
                row("Who has it", it.roamOwner ?? "Nobody", warn: it.roamOwner == nil) {
                    let ask = area.map { store.knowHow.whoToAsk($0, projects: [project]) } ?? []
                    ForEach(ask) { p in Button("\(p.name), \(p.why.prefix(1).lowercased() + p.why.dropFirst())") { owner(p.name) } }
                    if !ask.isEmpty { Divider() }
                    ForEach(store.everyone, id: \.self) { n in Button(n) { owner(n) } }
                    if it.roamOwner != nil { Divider(); Button("Nobody") { owner(nil) } }
                }
                row("How it's handled", (it.closed ? RiskBoard.Column.resolved : RiskBoard.Column(stored: it.roam)).words) {
                    ForEach(RiskBoard.Column.allCases) { c in Button(c.words) { store.moveRisk(it.id, to: c, in: project) } }
                }
                if !store.knowHow.areas.isEmpty {
                    row("Functional area", area?.name ?? "Not set") {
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
                MoveRiskMenu(ids: [it.id], project: project, done: moved)
                    .font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.accentText).padding(.horizontal, 8).frame(minHeight: 44)
            }
        }
        .sheet(isPresented: $handing) {
            NewActionView(project: project, start: "Take care of this risk: \(it.text)", person: it.roamOwner) { who in
                store.editRisk(it.id, in: project, label: "\(who) has it") { r in
                    r.roamOwner = who
                    if RiskBoard.Column(stored: r.roam) == .notRoamed { r.roam = RiskBoard.Column.owned.stored }
                }
            }
            .environmentObject(store).sheetStyle()
        }
    }

    private static func word(_ w: [String], _ v: Int?) -> String { v.flatMap { w.indices.contains($0) ? w[$0] : nil } ?? w[0] }

    private func owner(_ n: String?) { store.editRisk(it.id, in: project, label: n.map { "\($0) has it" } ?? "Nobody has it") { $0.roamOwner = n } }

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

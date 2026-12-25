import SwiftUI

/// Open actions, ranked (0.8.4). Every computed order is the app's until the user picks or drags; from then their
/// order wins and new items are placed among theirs. Nothing here is sent anywhere.
@MainActor
struct RankedActions {
    struct Row: Identifiable {
        var id: UUID { input.id }
        let input: RankInput
        let meeting: Meeting
        let item: ActionItem
    }

    /// Everyone's orders, kept whole so ranking only your items leaves the others' places alone.
    let fullList: [UUID]
    let fullPayoff: [UUID]
    let fullEffort: [UUID]
    /// The shown items (Mine or Everyone), in each order.
    let list: [UUID]
    let payoff: [UUID]
    let effort: [UUID]
    let places: PickPlaces
    let rows: [UUID: Row]

    /// `include`: one person's or one area's (0.12).
    init(store: MeetingStore, mineOnly: Bool, include: ((ActionItem) -> Bool)? = nil) {
        let all = ActionRank.inputs(store: store, mineOnly: false)
        var map: [UUID: Row] = [:]
        for r in all { map[r.input.id] = Row(input: r.input, meeting: r.meeting, item: r.item) }
        let inputs = all.map { $0.input }
        let p = ActionRank.merge(stored: store.ranking.payoff, auto: ActionRank.autoPayoff(inputs))
        let e = ActionRank.merge(stored: store.ranking.effort, auto: ActionRank.autoEffort(inputs))
        let l = ActionRank.merge(stored: store.ranking.list, auto: ActionRank.autoList(payoff: p, effort: e))
        fullPayoff = p; fullEffort = e; fullList = l
        let shown = Set(all.filter { (!mineOnly || $0.item.mine == true) && (include?($0.item) ?? true) }.map { $0.input.id })
        payoff = p.filter(shown.contains)
        effort = e.filter(shown.contains)
        places = PickPlaces(payoff: payoff, effort: effort)
        // While the order is the app's, the list starts with what the chart shows in Implement (0.9.9).
        list = store.ranking.list.isEmpty ? ActionRank.autoList(payoff: payoff, effort: effort) : l.filter(shown.contains)
        rows = map
    }

    func payoffRank(_ id: UUID) -> Int { (payoff.firstIndex(of: id) ?? 0) + 1 }
    /// "effort 1 of 2": its place among the half with the same payoff.
    func effortWords(_ id: UUID) -> String { places[id].map { "effort \($0.effort + 1) of \($0.half)" } ?? "" }
    func listRank(_ id: UUID) -> Int { (list.firstIndex(of: id) ?? 0) + 1 }
    func quadrant(_ id: UUID) -> PickQuadrant {
        places[id]?.quadrant ?? .possible
    }
}

enum RankAxis: String, Identifiable {
    case list, payoff, effort
    var id: String { rawValue }

    var question: String {
        switch self {
        case .list: return "Which should you do first?"
        case .payoff: return "Which pays off more?"
        case .effort: return "Which takes less effort?"
        }
    }
    /// Asked after "About the same": the app never keeps a tie.
    var sharperQuestion: String {
        switch self {
        case .list: return "If you could only do one today, which?"
        case .payoff: return "If only one got done, which would matter more?"
        case .effort: return "Which could you finish sooner?"
        }
    }
    var title: String {
        switch self {
        case .list: return "This or that"
        case .payoff: return "Rank payoff"
        case .effort: return "Rank effort"
        }
    }
}

// MARK: Action items screen

/// Every action item: ranked (default) or by date, with a PICK chart. On iPad and Mac the list and the chart sit
/// side by side, This or that runs beside the chart with arrow keys, and dots can be dragged. From 0.8.4.
struct ActionItemsView: View {
    enum Mode: String { case ranked, byDate, pick }

    @EnvironmentObject private var store: MeetingStore
    @AppStorage("actionsMineOnly") private var mineOnly = false
    @AppStorage("actionsMode") private var modeRaw = Mode.ranked.rawValue
    @State private var showDone = false
    @State private var showDismissed = false
    @State private var selection: UUID?
    @State private var ranking: RankAxis?
    /// The new layout (0.12): whose work, by person and area; on iPhone the PICK chart is gone, on iPad and Mac it can be put away.
    @AppStorage(NewLayout.key) private var newLayout = NewLayout.byDefault
    @AppStorage("showPick") private var showPick = true
    @State private var filter = WorkFilter.all
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    #endif

    private var isWide: Bool {
        #if os(iOS)
        return sizeClass == .regular
        #else
        return true
        #endif
    }
    private var mode: Mode {
        let m = Mode(rawValue: modeRaw) ?? .ranked
        return (isWide || newLayout) && m == .pick ? .ranked : m
    }

    /// Whether an item is this person's and this area's.
    private func included(_ item: ActionItem) -> Bool {
        guard newLayout, filter != .all else { return true }
        return filter.includes(item, area: filter.area == nil ? nil : store.knowHow.area(for: item.text, tagged: item.area)?.id)
    }

    var body: some View {
        let r = RankedActions(store: store, mineOnly: mineOnly, include: newLayout && filter != .all ? { included($0) } : nil)
        Group {
            if isWide && newLayout && !showPick && ranking == nil {
                listPane(r)
            } else if isWide {
                HStack(spacing: 0) {
                    listPane(r)
                        .frame(minWidth: 320, idealWidth: 420, maxWidth: 520)
                    Rectangle().fill(Theme.hairline).frame(width: 0.5)
                    widePane(r)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            } else if mode == .pick {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        pickers
                        PickPanel(ranked: r, selection: $selection, wide: false, rank: { ranking = $0 })
                    }
                    .padding(16)
                }
            } else {
                listPane(r)
            }
        }
        .screenBackground()
        .navigationTitle("Action items")
        .inlineTitle()
        .sheet(item: Binding(get: { isWide ? nil : ranking }, set: { ranking = $0 })) { axis in
            NavigationStack {
                ScrollView {
                    ThisOrThatView(axis: axis, ranked: r, wide: false, finish: { finish(axis, r, $0) }, cancel: { ranking = nil })
                        .padding(16)
                }
                .screenBackground()
                    .navigationTitle(axis.title)
                    .inlineTitle()
            }
            .sheetStyle()
        }
    }

    // MARK: Panes

    private var pickers: some View {
        VStack(spacing: 10) {
            Picker("Whose", selection: $mineOnly) {
                Text("Mine").tag(true)
                Text("Everyone").tag(false)
            }
            .pickerStyle(.segmented)
            if newLayout { whoAndArea }
            Picker("View", selection: Binding(get: { mode.rawValue }, set: { modeRaw = $0 })) {
                Text("Ranked").tag(Mode.ranked.rawValue)
                Text("By date").tag(Mode.byDate.rawValue)
                if !isWide && !newLayout { Text("PICK").tag(Mode.pick.rawValue) }
            }
            .pickerStyle(.segmented)
        }
    }

    @ViewBuilder private var whoAndArea: some View {
        HStack(spacing: 8) {
            if !mineOnly {
                Menu {
                    Button("Anyone") { filter.who = .everyone }
                    Button("Nobody yet") { filter.who = .noOne }
                    Divider()
                    let open = store.keptMeetings.flatMap { $0.actions ?? [] }.filter { !$0.done && !$0.isDismissed && !$0.isMaybe }
                    ForEach(WorkFilter.people(open.map { (name: $0.owner, mine: $0.mine == true) }).prefix(30), id: \.name) { p in
                        Button("\(p.name) (\(p.count))") { filter.who = .person(p.name) }
                    }
                } label: { filterLabel(whoWords, on: filter.who != .everyone) }
                .accessibilityLabel("Person: \(whoWords)")
            }
            if !store.knowHow.areas.isEmpty {
                Menu {
                    Button("Every area") { filter.area = nil }
                    Divider()
                    ForEach(store.knowHow.areas) { a in Button(a.name) { filter.area = a.id } }
                } label: { filterLabel(areaWords, on: filter.area != nil) }
                .accessibilityLabel("Area: \(areaWords)")
            }
            Spacer(minLength: 0)
            if isWide {
                Button(showPick ? "Hide PICK chart" : "PICK chart") { withAnimation { showPick.toggle() } }
                    .buttonStyle(SmallButtonStyle(primary: false))
            }
        }
        // "Mine" is already a person: a name left over from Everyone would show an empty list.
        .onChange(of: mineOnly) { _, mine in if mine { filter.who = .everyone } }
    }

    private var whoWords: String {
        switch filter.who {
        case .everyone, .me: return "Anyone"
        case .noOne: return "Nobody yet"
        case .person(let p): return p
        }
    }
    private var areaWords: String { filter.area.flatMap { id in store.knowHow.areas.first { $0.id == id }?.name } ?? "Every area" }

    private func filterLabel(_ words: String, on: Bool) -> some View {
        HStack(spacing: 4) {
            Text(words).lineLimit(1)
            Image(systemName: "chevron.down").font(Theme.caption2).accessibilityHidden(true)
        }
        .font(Theme.callout.weight(on ? .semibold : .regular))
        .foregroundStyle(on ? Theme.accentText : Theme.ink)
        .padding(.horizontal, 12)
        .frame(minHeight: 44)
        .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(Theme.surfaceRaised))
    }

    @ViewBuilder private func widePane(_ r: RankedActions) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let axis = ranking {
                    ThisOrThatView(axis: axis, ranked: r, wide: true, finish: { finish(axis, r, $0) }, cancel: { ranking = nil })
                        .id(axis)
                } else {
                    PickPanel(ranked: r, selection: $selection, wide: true, rank: { ranking = $0 })
                }
            }
            .padding(24)
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
        }
    }

    private func listPane(_ r: RankedActions) -> some View {
        let learned = ActionLearning.examples
        let all = store.keptMeetings.flatMap { m in (m.actions ?? []).map { (meeting: m, item: $0) } }
            .filter { (!mineOnly || $0.item.mine == true) && included($0.item) }
        let open = all.filter { !$0.item.done && !$0.item.isDismissed }
        let maybe = open.filter { ActionLearning.showsAsMaybe($0.item, examples: learned) }
        let done = all.filter { $0.item.done && !$0.item.isDismissed }
        let dismissed = all.filter { $0.item.isDismissed }
        return List(selection: isWide ? $selection : nil) {
            Section {
                pickers.listRowBackground(Color.clear)
            } header: {
                Text("\(r.list.count) open · \(done.count) done · \(dismissed.count) not actions").sectionLabel()
            }
            if r.list.isEmpty && maybe.isEmpty {
                Text(newLayout && filter != .all ? "Nothing open for this choice." : mineOnly ? "Nothing of yours yet." : "Claude lists action items when it writes a meeting's summary.")
                    .foregroundStyle(Theme.inkSecondary)
            }
            if mode == .byDate { byDate(r) } else { ranked(r) }
            if !maybe.isEmpty {
                Section { plainRows(maybe) } header: { Text("MAYBE · \(maybe.count)").sectionLabel() } footer: {
                    Text("Ideas nobody took on yet, and items like ones you said weren't actions. Maybe items aren't ranked. Tick one, or move it to Actions.")
                }
            }
            if !done.isEmpty {
                Section {
                    Button(showDone ? "Hide done" : "Show \(done.count) done") { withAnimation { showDone.toggle() } }
                        .foregroundStyle(Theme.inkSecondary)
                    if showDone { plainRows(done) }
                }
            }
            if !dismissed.isEmpty {
                Section {
                    Button(showDismissed ? "Hide not actions" : "Show \(dismissed.count) not actions") { withAnimation { showDismissed.toggle() } }
                        .foregroundStyle(Theme.inkSecondary)
                    if showDismissed { plainRows(dismissed) }
                }
            }
        }
        #if os(iOS)
        .listStyle(.insetGrouped)
        #else
        .listStyle(.inset)
        #endif
        .scrollContentBackground(.hidden)
    }

    // MARK: Ranked

    @ViewBuilder private func ranked(_ r: RankedActions) -> some View {
        if !r.list.isEmpty {
            Section {
                ForEach(Array(r.list.enumerated()), id: \.element) { index, id in
                    if let row = r.rows[id] {
                        VStack(alignment: .leading, spacing: 6) {
                            if index == 3 { Text("THEN, IN ORDER").sectionLabel().padding(.top, 6) }
                            HStack(alignment: .top, spacing: 6) {
                                Text("\(index + 1)")
                                    .font(index < 3 ? Theme.heading() : Theme.callout)
                                    .foregroundStyle(index < 3 ? Theme.accentText : Theme.inkSecondary)
                                    .frame(minWidth: 22, alignment: .leading)
                                    .padding(.top, 12)
                                    .accessibilityLabel("Number \(index + 1)")
                                ActionRow(item: row.item, meeting: row.meeting, showSource: true,
                                          reason: ActionRank.reason(row.input), size: row.input.size,
                                          moves: moves(for: id, in: r))
                            }
                        }
                        .tag(id)
                        .listRowBackground(selection == id && isWide ? Theme.surfaceRaised : Theme.surface)
                        .swipeActions(edge: .leading) { doneSwipe(row.meeting, row.item) }
                        .swipeActions(edge: .trailing) { notActionSwipe(row.meeting, row.item) }
                    }
                }
                .onMove { from, to in
                    var order = r.list
                    order.move(fromOffsets: from, toOffset: to)
                    saveList(order, r, label: "Moved an action")
                }
            } header: {
                HStack {
                    Text("TOP 3 TODAY").sectionLabel()
                    Spacer()
                    if r.list.count > 1 {
                        Button("This or that") { ranking = .list }
                            .font(Theme.caption)
                            .foregroundStyle(Theme.accentText)
                            .frame(minHeight: 44)
                            .disabled(ranking != nil)
                            .keyboardShortcut("t", modifiers: [.command, .option])
                            .accessibilityHint("Pick between two items at a time to set the order")
                    }
                }
            } footer: {
                if store.ranking.list.isEmpty {
                    Text("In the app's order: what's due, who's waiting, and how quick it is. Drag, or use This or that, and your order wins.")
                } else {
                    Text("In your order. New items are placed among yours.")
                }
            }
        }
    }

    private func moves(for id: UUID, in r: RankedActions) -> RankMoves {
        let i = r.list.firstIndex(of: id) ?? 0
        return RankMoves(
            top: { saveList(ActionRank.move(id, to: 0, in: r.list), r, label: "Moved to the top") },
            up: { saveList(ActionRank.move(id, to: i - 1, in: r.list), r, label: "Moved up") },
            down: { saveList(ActionRank.move(id, to: i + 1, in: r.list), r, label: "Moved down") })
    }

    private func saveList(_ shownOrder: [UUID], _ r: RankedActions, label: String) {
        guard shownOrder != r.list else { return } // nothing moved: keep the app's order and no Undo entry
        let full = ActionRank.reorderSubset(full: r.fullList, newOrder: shownOrder)
        store.changeRanking(label) { $0.list = full }
    }

    private func finish(_ axis: RankAxis, _ r: RankedActions, _ shownOrder: [UUID]) {
        ranking = nil
        let current: [UUID] = axis == .list ? r.list : axis == .payoff ? r.payoff : r.effort
        guard shownOrder != current else { return }
        switch axis {
        case .list:
            let full = ActionRank.reorderSubset(full: r.fullList, newOrder: shownOrder)
            store.changeRanking("Ranked by this or that") { $0.list = full }
        case .payoff:
            let full = ActionRank.reorderSubset(full: r.fullPayoff, newOrder: shownOrder)
            store.changeRanking("Ranked payoff") { $0.payoff = full }
        case .effort:
            let full = ActionRank.reorderSubset(full: r.fullEffort, newOrder: shownOrder)
            store.changeRanking("Ranked effort") { $0.effort = full }
        }
    }

    // MARK: By date

    @ViewBuilder private func byDate(_ r: RankedActions) -> some View {
        let rows = r.list.compactMap { r.rows[$0] }
        let groups = Dictionary(grouping: rows) { ActionDue.bucket($0.input.due) }
        ForEach(ActionDue.Bucket.allCases, id: \.self) { b in
            if let list = groups[b], !list.isEmpty {
                Section {
                    plainRows(list.map { (meeting: $0.meeting, item: $0.item) })
                } header: { Text(b.heading).sectionLabel() }
            }
        }
    }

    // MARK: Rows

    @ViewBuilder private func plainRows(_ list: [(meeting: Meeting, item: ActionItem)]) -> some View {
        ForEach(list, id: \.item.id) { p in
            ActionRow(item: p.item, meeting: p.meeting, showSource: true)
                .listRowBackground(Theme.surface)
                .swipeActions(edge: .leading) { doneSwipe(p.meeting, p.item) }
                .swipeActions(edge: .trailing) { notActionSwipe(p.meeting, p.item) }
        }
    }

    @ViewBuilder private func doneSwipe(_ m: Meeting, _ a: ActionItem) -> some View {
        Button { PendingDone.shared.toggle(a, meetingID: m.id, store: store) } label: {
            Label(a.done || PendingDone.shared.isPending(a.id) ? "Not done" : "Done", systemImage: "checkmark")
        }
        .tint(Theme.switchOn)
    }

    @ViewBuilder private func notActionSwipe(_ m: Meeting, _ a: ActionItem) -> some View {
        if !a.isDismissed {
            Button { store.dismissAction(meetingID: m.id, actionID: a.id, reason: "discussion") } label: {
                Label("Not an action", systemImage: "xmark")
            }
            .tint(Theme.inkSecondary)
        }
    }
}

// MARK: PICK

/// The PICK chart with the selected item, the ranking buttons and the order by payoff. Possible top-left,
/// Implement top-right, Kill/Keep bottom-left, Challenge bottom-right. From 0.8.4.
struct PickPanel: View {
    let ranked: RankedActions
    @Binding var selection: UUID?
    let wide: Bool
    let rank: (RankAxis) -> Void
    @EnvironmentObject private var store: MeetingStore

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text("PICK CHART · \(ranked.payoff.count) OPEN").sectionLabel()
                Text("Split in half by payoff, then each half split by effort. Finish one and the rest move up.")
                    .font(Theme.caption).foregroundStyle(Theme.inkSecondary)
            }
            if ranked.payoff.isEmpty {
                Text("No open actions to place.").foregroundStyle(Theme.inkSecondary)
            } else {
                PickChart(ranked: ranked, selection: $selection, labels: wide, place: place)
                    .frame(maxWidth: wide ? 640 : .infinity)
                    .aspectRatio(1, contentMode: .fit)
                HStack {
                    Text("↓ more effort")
                    Spacer()
                    Text("more payoff →")
                }
                .font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                .accessibilityHidden(true)
                if let id = selection, let row = ranked.rows[id], ranked.payoff.contains(id) { selected(row) }
                HStack(spacing: 10) {
                    Button { rank(.payoff) } label: { Text("Rank payoff").frame(maxWidth: .infinity) }
                        .buttonStyle(PrimaryButtonStyle())
                        .keyboardShortcut("p", modifiers: [.command, .option])
                    Button { rank(.effort) } label: { Text("Rank effort").frame(maxWidth: .infinity) }
                        .buttonStyle(SecondaryButtonStyle())
                        .keyboardShortcut("e", modifiers: [.command, .option])
                }
                .disabled(ranked.payoff.count < 2)
                legend
            }
        }
    }

    private func selected(_ row: RankedActions.Row) -> some View {
        let q = ranked.quadrant(row.id)
        return VStack(alignment: .leading, spacing: 8) {
            Text("\(q.words.uppercased()) · \(q.detail.uppercased())").sectionLabel()
            ActionRow(item: row.item, meeting: row.meeting, showSource: true,
                      reason: ActionRank.reason(row.input), size: row.input.size)
            Text("Payoff \(ranked.payoffRank(row.id)) of \(ranked.payoff.count) · \(ranked.effortWords(row.id)) in this half")
                .font(Theme.caption).foregroundStyle(Theme.inkSecondary)
            // Every dot move as a button too, for anyone who can't drag (Fable #27).
            HStack(spacing: 8) {
                nudge("More payoff", "arrow.right") { place(row.id, ranked.places.steppingPayoff(row.id, by: -1)) }
                nudge("Less payoff", "arrow.left") { place(row.id, ranked.places.steppingPayoff(row.id, by: 1)) }
                nudge("Less effort", "arrow.up") { place(row.id, ranked.places.steppingEffort(row.id, by: -1)) }
                nudge("More effort", "arrow.down") { place(row.id, ranked.places.steppingEffort(row.id, by: 1)) }
            }
            if q == .kill {
                // A suggestion only: nothing moves without the user.
                Text("Maybe it no longer needs doing. If it does, keep it: it moves up as you finish the others.")
                    .font(Theme.callout).foregroundStyle(Theme.inkSecondary).fixedSize(horizontal: false, vertical: true)
                Button {
                    store.updateAction(meetingID: row.meeting.id, actionID: row.item.id, label: "Moved to Maybe") { $0.kind = "maybe" }
                    selection = nil
                } label: {
                    Label("Move it to Maybe", systemImage: "arrow.down")
                        .font(Theme.callout)
                }
                .foregroundStyle(Theme.accentText)
                .frame(minHeight: 44)
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).fill(Theme.surface))
    }

    private func nudge(_ title: String, _ symbol: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 2) {
                Image(systemName: symbol).font(Theme.icon)
                Text(title).font(Theme.caption2).multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity, minHeight: 52)
            .foregroundStyle(Theme.ink)
            .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(Theme.surfaceRaised))
        }
        .buttonStyle(.plain)
    }

    private var legend: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("BY PAYOFF").sectionLabel().padding(.bottom, 6)
            ForEach(ranked.payoff, id: \.self) { id in
                if let row = ranked.rows[id] {
                    Button { selection = id } label: {
                        HStack(spacing: 10) {
                            Text("\(ranked.listRank(id))").font(Theme.callout.weight(.semibold))
                                .foregroundStyle(Theme.accentText).frame(minWidth: 22, alignment: .leading)
                            Text(row.item.text).font(Theme.subheadline).foregroundStyle(Theme.ink).lineLimit(2)
                                .multilineTextAlignment(.leading)
                            Spacer(minLength: 8)
                            Text(ranked.quadrant(id).words)
                                .font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                        }
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(ranked.listRank(id)), \(row.item.text), \(ranked.quadrant(id).words)")
                    Rectangle().fill(Theme.hairline).frame(height: 0.5)
                }
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).fill(Theme.surface))
    }

    /// A dot moved: keep the orders that changed.
    private func place(_ id: UUID, _ new: PickPlaces) {
        guard new != ranked.places else { return }
        let fullP = ActionRank.reorderSubset(full: ranked.fullPayoff, newOrder: new.payoff)
        let fullE = ActionRank.reorderSubset(full: ranked.fullEffort, newOrder: new.effort)
        let changedP = new.payoff != ranked.payoff, changedE = new.effort != ranked.effort
        store.changeRanking("Moved on the PICK chart") { f in
            if changedP { f.payoff = fullP }
            if changedE { f.effort = fullE }
        }
        selection = id
        if let q = new[id]?.quadrant { Platform.announce(q.words) }
    }
}

/// The chart itself. Each dot is at its payoff place (left to right) and its effort place among its half (top to bottom),
/// so no two share a spot (`PickPlaces`). Tap to select, drag to move, hover on Mac for the words, and VoiceOver actions for every move.
struct PickChart: View {
    let ranked: RankedActions
    @Binding var selection: UUID?
    let labels: Bool
    let place: (UUID, PickPlaces) -> Void
    @State private var dragging: UUID?
    @State private var dragOffset: CGSize = .zero

    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            let n = ranked.payoff.count
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).fill(Theme.surface)
                RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 0.5)
                Rectangle().fill(Theme.line.opacity(0.5)).frame(width: 0.5, height: side).offset(x: side / 2)
                Rectangle().fill(Theme.line.opacity(0.5)).frame(width: side, height: 0.5).offset(y: side / 2)
                quadrantLabel(.possible, x: 0, y: 0, side: side, bottom: false)
                quadrantLabel(.implement, x: side / 2, y: 0, side: side, bottom: false)
                quadrantLabel(.kill, x: 0, y: side / 2, side: side, bottom: true)
                quadrantLabel(.challenge, x: side / 2, y: side / 2, side: side, bottom: true)
                ForEach(ranked.payoff, id: \.self) { id in
                    dot(id, n: n, side: side)
                }
            }
            .frame(width: side, height: side)
            .coordinateSpace(name: "pick")
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("PICK chart")
    }

    private func quadrantLabel(_ q: PickQuadrant, x: CGFloat, y: CGFloat, side: CGFloat, bottom: Bool) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            if bottom { Spacer(minLength: 0) }
            Text(q.words.uppercased()).font(Theme.label()).foregroundStyle(Theme.inkSecondary)
            Text(q.detail).font(Theme.caption2).foregroundStyle(Theme.inkFaint)
            if !bottom { Spacer(minLength: 0) }
        }
        .padding(10)
        .frame(width: side / 2, height: side / 2, alignment: .leading)
        .offset(x: x, y: y)
        .accessibilityHidden(true)
    }

    private static let pad: CGFloat = 26

    private func center(_ id: UUID, side: CGFloat) -> CGPoint {
        let at = ranked.places[id], span = side - 2 * Self.pad
        return CGPoint(x: Self.pad + CGFloat(at?.x ?? 0.5) * span, y: Self.pad + CGFloat(at?.y ?? 0.5) * span)
    }

    @ViewBuilder private func dot(_ id: UUID, n: Int, side: CGFloat) -> some View {
        let c = center(id, side: side)
        let q = ranked.quadrant(id)
        let isSel = selection == id
        let size: CGFloat = labels ? 34 : 30
        let text = ranked.rows[id]?.item.text ?? ""
        let off = dragging == id ? dragOffset : .zero
        let traits: AccessibilityTraits = isSel ? [.isButton, .isSelected] : [.isButton]
        if labels {
            // On iPad and Mac the words run away from the nearer edge: left for the right half (Fable #6).
            let onLeft = q == .implement || q == .challenge
            // On the chart's ground, so an axis line never runs through the words and reads as a strike-through.
            Text(text).font(Theme.caption2).foregroundStyle(isSel ? Theme.ink : Theme.inkSecondary)
                .lineLimit(1)
                .padding(.horizontal, 4)
                .background(RoundedRectangle(cornerRadius: Theme.Radius.small).fill(Theme.surface))
                .frame(width: 150, alignment: onLeft ? .trailing : .leading)
                .position(x: onLeft ? c.x - 22 - 4 - 75 : c.x + 22 + 4 + 75, y: c.y)
                .offset(off)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        // Gestures and VoiceOver sit on the 44 pt dot itself, before it's placed (Fable #22).
        ZStack {
            Circle().fill(q == .implement ? Theme.accent : Theme.surfaceRaised)
            Circle().strokeBorder(isSel ? Theme.accentText : Theme.line, lineWidth: isSel ? 2 : 1)
            Text("\(ranked.listRank(id))")
                .font(Theme.caption.weight(.bold))
                .foregroundStyle(q == .implement ? Theme.onAccent : Theme.ink)
        }
        .frame(width: size, height: size)
        .frame(width: 44, height: 44)
        .contentShape(Rectangle())
        .onTapGesture { selection = id }
        .gesture(
            DragGesture(minimumDistance: 6, coordinateSpace: .named("pick"))
                .onChanged { v in dragging = id; dragOffset = v.translation }
                .onEnded { v in
                    let span = side - 2 * Self.pad
                    dragging = nil; dragOffset = .zero
                    place(id, ranked.places.dropping(id, x: Double((v.location.x - Self.pad) / span), y: Double((v.location.y - Self.pad) / span)))
                }
        )
        .help(text)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(ranked.listRank(id)), \(text), \(q.words)")
        .accessibilityValue("Payoff \(ranked.payoffRank(id)) of \(n), \(ranked.effortWords(id)) in its half")
        .accessibilityAddTraits(traits)
        .accessibilityAction { selection = id }
        .accessibilityAction(named: "More payoff") { place(id, ranked.places.steppingPayoff(id, by: -1)) }
        .accessibilityAction(named: "Less payoff") { place(id, ranked.places.steppingPayoff(id, by: 1)) }
        .accessibilityAction(named: "Less effort") { place(id, ranked.places.steppingEffort(id, by: -1)) }
        .accessibilityAction(named: "More effort") { place(id, ranked.places.steppingEffort(id, by: 1)) }
        .position(c)
        .offset(off)
        .zIndex(isSel || dragging == id ? 1 : 0)
    }
}

// MARK: This or that

/// Two items at a time. Arrow keys pick on iPad and Mac (left or up for the first, right or down for the second),
/// = for About the same, S to skip, Command-Z to take back a pick, Return to finish. From 0.8.4.
struct ThisOrThatView: View {
    let axis: RankAxis
    let ranked: RankedActions
    let wide: Bool
    let finish: ([UUID]) -> Void
    let cancel: () -> Void
    @State private var sort: PairwiseSort?

    private var start: [UUID] {
        switch axis {
        case .list: return ranked.list
        case .payoff: return ranked.payoff
        case .effort: return ranked.effort
        }
    }

    var body: some View {
        let s = sort ?? PairwiseSort(order: start)
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Button("Cancel", action: cancel)
                    .keyboardShortcut(.cancelAction)
                    .frame(minHeight: 44)
                Spacer()
                Button("Done") { finish(s.order) }
                    .fontWeight(.semibold)
                    .keyboardShortcut(.defaultAction)
                    .frame(minHeight: 44)
            }
            .font(Theme.callout)
            .foregroundStyle(Theme.accentText)
            VStack(alignment: .leading, spacing: 4) {
                Text(s.isDone ? "ALL PLACED" : "\(min(s.picks + 1, s.estimate)) OF ABOUT \(s.estimate)").sectionLabel()
                Text(s.isDone ? "Your order is set." : s.askingAgain ? axis.sharperQuestion : axis.question)
                    .font(Theme.title())
                    .foregroundStyle(Theme.ink)
                    .accessibilityAddTraits(.isHeader)
                Text(s.isDone ? "Tap Done to keep it. Every change can be undone." : "Tap one. Your picks win over the app's order.")
                    .font(Theme.caption).foregroundStyle(Theme.inkSecondary)
            }
            if let pair = s.pair {
                let layout = wide ? AnyLayout(HStackLayout(alignment: .top, spacing: 14)) : AnyLayout(VStackLayout(spacing: 10))
                layout {
                    card(pair.upper, s, key: .leftArrow, alt: .upArrow)
                    if !wide {
                        Text("or").font(Theme.caption).foregroundStyle(Theme.inkSecondary).frame(maxWidth: .infinity)
                            .accessibilityHidden(true)
                    }
                    card(pair.lower, s, key: .rightArrow, alt: .downArrow)
                }
                HStack(spacing: 10) {
                    Button { update { $0.aboutTheSame() } } label: { Text("About the same").frame(maxWidth: .infinity) }
                        .buttonStyle(SecondaryButtonStyle())
                        .keyboardShortcut("=", modifiers: [])
                    Button { update { $0.skip() } } label: { Text("Skip").frame(maxWidth: .infinity) }
                        .buttonStyle(SecondaryButtonStyle())
                        .keyboardShortcut("s", modifiers: [])
                }
            } else {
                Button { finish(s.order) } label: { Text("Done").frame(maxWidth: .infinity) }
                    .buttonStyle(PrimaryButtonStyle())
            }
            if s.canUndo {
                Button { update { $0.undoLast() } } label: { Label("Take back the last pick", systemImage: "arrow.uturn.backward") }
                    .font(Theme.callout)
                    .foregroundStyle(Theme.accentText)
                    .frame(minHeight: 44)
                    .keyboardShortcut("z", modifiers: .command)
            }
            if wide {
                Text("Keys: ← or ↑ first · → or ↓ second · = about the same · S skip · ⌘Z take back · Return done")
                    .font(Theme.caption2).foregroundStyle(Theme.inkFaint)
                    .accessibilityHidden(true)
            }
            Spacer(minLength: 0)
        }
        .onAppear { if sort == nil { sort = PairwiseSort(order: start) } }
        .onChange(of: start) { _, now in
            // An item was ticked done or added while sorting: start again from the current order (Fable #20).
            if Set(now) != Set(sort?.order ?? []) { sort = PairwiseSort(order: now) }
        }
    }

    private func update(_ change: (inout PairwiseSort) -> Void) {
        var s = sort ?? PairwiseSort(order: start)
        change(&s)
        sort = s
    }

    private func card(_ id: UUID, _ s: PairwiseSort, key: KeyEquivalent, alt: KeyEquivalent) -> some View {
        let row = ranked.rows[id]
        return Button { update { $0.pick(id) } } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    DueBadge(due: row?.input.due)
                    if let size = row?.input.size { Text(size.words).font(Theme.caption).foregroundStyle(Theme.inkSecondary) }
                }
                Text(row?.item.text ?? "").font(Theme.heading()).foregroundStyle(Theme.ink)
                    .multilineTextAlignment(.leading)
                if let r = row { Text(ActionRank.reason(r.input)).font(Theme.caption).foregroundStyle(Theme.inkSecondary) }
                if let m = row?.meeting { Text(m.title.uppercased()).sectionLabel() }
                Spacer(minLength: 0)
            }
            .padding(16)
            .frame(maxWidth: .infinity, minHeight: wide ? 200 : 140, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).fill(Theme.surface))
            .overlay(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .keyboardShortcut(key, modifiers: [])
        .background(
            // A second key for the same card (up/down as well as left/right).
            Button("") { update { $0.pick(id) } }.keyboardShortcut(alt, modifiers: []).opacity(0).accessibilityHidden(true)
        )
        .accessibilityLabel([row?.item.text, ActionDue.badge(row?.input.due), row?.input.size.words,
                             row.map { ActionRank.reason($0.input) }].compactMap { $0 }.joined(separator: ", "))
        .accessibilityHint("Picks this one")
    }
}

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

    private struct Base {
        let all: [(input: RankInput, meeting: Meeting, item: ActionItem)]
        let rows: [UUID: Row]
        let payoff: [UUID], effort: [UUID], list: [UUID]
        @MainActor init(_ store: MeetingStore) {
            all = ActionRank.inputs(store: store, mineOnly: false)
            var map: [UUID: Row] = [:]
            for r in all { map[r.input.id] = Row(input: r.input, meeting: r.meeting, item: r.item) }
            rows = map
            let inputs = all.map { $0.input }
            payoff = ActionRank.merge(stored: store.ranking.payoff, auto: ActionRank.autoPayoff(inputs))
            effort = ActionRank.merge(stored: store.ranking.effort, auto: ActionRank.autoEffort(inputs))
            list = ActionRank.merge(stored: store.ranking.list, auto: ActionRank.autoList(payoff: payoff, effort: effort))
        }
    }

    /// `include`: one person's or one area's (0.12).
    init(store: MeetingStore, mineOnly: Bool, include: ((ActionItem) -> Bool)? = nil) {
        // The order of everything open is the same whoever asks, so it's worked out once per change (0.32).
        let base = store.once("ranked") { Base(store) }
        let all = base.all, map = base.rows, p = base.payoff, e = base.effort, l = base.list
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
    enum Mode: String { case ranked, byDate }

    /// The page's name and choices, with the filter beside them.
    var top: ((AnyView) -> AnyView)? = nil
    var add: (() -> Void)? = nil
    /// What nobody has mentioned for a while: how many, and where it opens.
    var quiet: (count: Int, open: () -> Void)? = nil
    @EnvironmentObject private var store: MeetingStore
    @AppStorage("actionsMineOnly") private var mineOnly = false
    @AppStorage("actionsMode") private var modeRaw = Mode.ranked.rawValue
    @State private var showDone = false
    @State private var showDismissed = false
    @State private var selection: UUID?
    @State private var ranking: RankAxis?
    /// On iPad and Mac the PICK chart is beside the list and can be put away; iPhone has the list (0.12).
    @AppStorage("showPick") private var showPick = true
    @State private var filter = WorkFilter.all
    /// Showing what the user doesn't follow too (0.37).
    @State private var unfollowed = false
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
    private var mode: Mode { Mode(rawValue: modeRaw) ?? .ranked }

    private func notFollowed(_ r: RankedActions) -> Int {
        RankedActions(store: store, mineOnly: mineOnly, include: filter != .all ? { included($0) } : nil).list.count - r.list.count
    }

    /// The list as the reader sees it, with its numbers, for a question asked here (0.37).
    private func onScreen(_ r: RankedActions) -> String {
        let shown = r.list.compactMap { r.rows[$0] }
        let lines = shown.prefix(60).enumerated().map { n, row -> String in
            let a = row.item, who = a.mine == true ? "the reader" : a.owner.map { TeamName.owner($0) } ?? "nobody"
            return "\(n + 1). \(a.text) | \(who)\(a.due.map { " | due \($0)" } ?? "")\(a.projects(in: row.meeting).first.map { " | \($0)" } ?? "") [id \(a.id.uuidString)]"
        }
        return "On screen, in the reader's order\(mineOnly ? ", only their own" : "")\(filter != .all ? ", filtered" : ""). The numbers are the ones on the chart. \(shown.count) open\(shown.count > 60 ? ", the first 60 here" : ""):\n" + lines.joined(separator: "\n")
    }

    /// Whether an item is this person's and this area's.
    private func included(_ item: ActionItem) -> Bool {
        guard filter != .all else { return true }
        return filter.includes(item, area: filter.area == nil ? nil : store.knowHow.area(for: item.text, tagged: item.area)?.id)
    }

    var body: some View {
        let whole = RankedActions(store: store, mineOnly: mineOnly, include: filter != .all ? { included($0) } : nil)
        let kept = unfollowed || !store.follow.isOn ? nil : Set(whole.list.compactMap { whole.rows[$0] }.filter { store.follows($0.item, in: $0.meeting, waitingOn: $0.input.waitingOn) }.map(\.id))
        let r = kept == nil ? whole : RankedActions(store: store, mineOnly: mineOnly, include: { included($0) && kept!.contains($0.id) })
        Group {
            if isWide && !showPick && ranking == nil {
                listPane(r)
            } else if isWide {
                HStack(spacing: 0) {
                    listPane(r)
                        .frame(minWidth: 320, idealWidth: 420, maxWidth: 520)
                    Rectangle().fill(Theme.hairline).frame(width: 0.5)
                    widePane(r)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            } else {
                listPane(r)
            }
        }
        .onChange(of: onScreen(r), initial: true) { _, now in AskAnywhere.shared.shows("actions", now) }
        .onDisappear { AskAnywhere.shared.left("actions") }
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

    /// Whose, which team, and in what order: one button beside the page's name (`WorkPlace`).
    private func openPeople() -> [(name: String, count: Int)] {
        let open = store.keptMeetings.flatMap { $0.actions ?? [] }.filter { !$0.done && !$0.isDismissed && !$0.isMaybe }
        return Array(WorkFilter.people(open.map { (name: $0.owner, mine: $0.mine == true) }).prefix(30))
    }

    private var filterMenu: some View {
        Menu {
            Section("Whose") {
                Toggle("Mine", isOn: Binding(get: { mineOnly }, set: { mineOnly = $0; if $0 { filter.who = .everyone } }))
                Toggle("Everyone's", isOn: Binding(get: { !mineOnly && filter.who == .everyone }, set: { _ in mineOnly = false; filter.who = .everyone }))
                Toggle("Nobody's", isOn: Binding(get: { filter.who == .noOne }, set: { mineOnly = false; filter.who = $0 ? .noOne : .everyone }))
                Menu("One person's") {
                    ForEach(openPeople(), id: \.name) { p in Button("\(p.name) (\(p.count))") { mineOnly = false; filter.who = .person(p.name) } }
                }
            }
            if !store.knowHow.areas.isEmpty {
                Menu("Team: \(areaWords)") {
                    Button("Every team") { filter.area = nil }
                    ForEach(store.knowHow.areas) { a in Button(a.name) { filter.area = a.id } }
                }
            }
            Section("Order") {
                Toggle("What matters most", isOn: Binding(get: { mode == .ranked }, set: { _ in modeRaw = Mode.ranked.rawValue }))
                Toggle("By date", isOn: Binding(get: { mode == .byDate }, set: { _ in modeRaw = Mode.byDate.rawValue }))
            }
            if isWide { Toggle("PICK chart beside the list", isOn: $showPick) }
        } label: { Text(filterWords) }
        .menuStyle(.button).buttonStyle(SmallButtonStyle(primary: false, compact: true)).fixedSize()
        .accessibilityLabel("Filter: \(filterWords)")
    }

    private var filterWords: String {
        let who: String? = mineOnly ? "Mine" : { switch filter.who { case .person(let p): return MeetingBrief.first(p); case .noOne: return "Nobody\u{2019}s"; default: return nil } }()
        let all = [who, filter.area == nil ? nil : areaWords].compactMap { $0 }
        return all.isEmpty ? "Filter" : all.joined(separator: ", ")
    }

    private var areaWords: String { filter.area.flatMap { id in store.knowHow.areas.first { $0.id == id }?.name } ?? "every team" }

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
        let dismissed = all.filter { $0.item.isDismissed && $0.item.dismissed != GoneQuiet.mark }
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                if let top { top(AnyView(filterMenu)) }
                if r.list.isEmpty && maybe.isEmpty {
                    Text(filter != .all ? "Nothing open for this choice." : mineOnly ? "Nothing of yours yet." : "Actions show here after a meeting's summary.").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
                }
                if mode == .byDate {
                    let groups = Dictionary(grouping: r.list.compactMap { r.rows[$0] }) { ActionDue.bucket($0.input.due) }
                    ForEach(ActionDue.Bucket.allCases, id: \.self) { b in
                        if let list = groups[b], !list.isEmpty { card(b.heading.uppercased(), list.map { (meeting: $0.meeting, item: $0.item) }) }
                    }
                } else if !r.list.isEmpty { rankedCard(r) }
                if store.follow.isOn { NotFollowed(count: unfollowed ? 0 : notFollowed(r), open: $unfollowed) }
                VStack(spacing: 0) {
                    if r.list.count > 1 {
                        Button { ranking = .list } label: { link("Sort with me") }.buttonStyle(.plain).disabled(ranking != nil)
                            .keyboardShortcut("t", modifiers: [.command, .option]).accessibilityHint("Pick between two at a time to set the order")
                    }
                    if let add { Button(action: add) { link("New action") }.buttonStyle(.plain) }
                    if let quiet, quiet.count > 0 { Button(action: quiet.open) { link("\(quiet.count) gone quiet") }.buttonStyle(.plain) }
                }
                .frame(maxWidth: .infinity)
                if !maybe.isEmpty { card("MAYBE", maybe) }
                fold(done.count, "done", $showDone, done)
                fold(dismissed.count, "not actions", $showDismissed, dismissed)
            }
            .padding(.horizontal, isWide ? 28 : 18).padding(.top, isWide ? 16 : 12).padding(.bottom, 14)
        }
    }

    private func link(_ t: String) -> some View { Text(t).font(Theme.Pic.button).foregroundStyle(Theme.link).frame(minHeight: 44).padding(.horizontal, 20).contentShape(Rectangle()) }

    private func rankedCard(_ r: RankedActions) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(r.list.enumerated()), id: \.element) { index, id in
                if let row = r.rows[id] {
                    if index > 0 { rule }
                    ActionRow(item: row.item, meeting: row.meeting, reason: ActionRank.reason(row.input), size: row.input.size, moves: moves(for: id, in: r))
                        .background { if isWide, showPick, selection == id { RoundedRectangle(cornerRadius: Theme.Radius.small, style: .continuous).fill(Theme.selected).padding(.horizontal, -8).padding(.vertical, -3) } }
                        .simultaneousGesture(TapGesture().onEnded { if isWide { selection = id } })
                        .draggable(id.uuidString)
                        .dropDestination(for: String.self) { ids, _ in
                            guard let from = ids.first.flatMap(UUID.init(uuidString:)), from != id, r.list.contains(from), let to = r.list.firstIndex(of: id) else { return false }
                            saveList(ActionRank.move(from, to: to, in: r.list), r, label: "Moved an action")
                            return true
                        }
                }
            }
        }
        .glassCard()
    }

    private var rule: some View { Rectangle().fill(Theme.hairline).frame(height: 1) }

    private func card(_ title: String, _ list: [(meeting: Meeting, item: ActionItem)]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            PicLabel(title)
            ForEach(Array(list.enumerated()), id: \.element.item.id) { i, p in
                if i > 0 { rule }
                ActionRow(item: p.item, meeting: p.meeting)
            }
        }
        .glassCard()
    }

    @ViewBuilder private func fold(_ n: Int, _ words: String, _ open: Binding<Bool>, _ list: [(meeting: Meeting, item: ActionItem)]) -> some View {
        if n > 0 {
            Button { withAnimation { open.wrappedValue.toggle() } } label: { Text(open.wrappedValue ? "Hide \(words)" : "\(n) \(words)").font(Theme.Pic.subStrong).foregroundStyle(Theme.inkSecondary).frame(minHeight: 44).contentShape(Rectangle()) }.buttonStyle(.plain)
            if open.wrappedValue { card(words.uppercased(), list) }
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
                // The names sit outside the square, so no number covers them.
                VStack(spacing: 8) {
                    corners(.possible, .implement)
                    PickChart(ranked: ranked, selection: $selection, place: place).aspectRatio(1, contentMode: .fit)
                    corners(.kill, .challenge)
                }
                .frame(maxWidth: wide ? 640 : .infinity)
                if selection.map({ ranked.payoff.contains($0) }) != true {
                    Text("Tap a number to read it. Drag one to move it.").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                }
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

    private func corners(_ left: PickQuadrant, _ right: PickQuadrant) -> some View {
        HStack(alignment: .top) {
            ForEach([left, right], id: \.self) { q in
                VStack(alignment: q == left ? .leading : .trailing, spacing: 1) {
                    Text(q.words.uppercased()).font(Theme.label()).foregroundStyle(Theme.ink)
                    Text(q.detail).font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                }
                .multilineTextAlignment(q == left ? .leading : .trailing)
                .frame(maxWidth: .infinity, alignment: q == left ? .leading : .trailing)
            }
        }
        .accessibilityHidden(true)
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
/// so no two share a spot (`PickPlaces`). Numbers only (2026-12-25): the words covered each other. Tap to select, drag to move, hover on Mac for the words, and VoiceOver actions for every move.
struct PickChart: View {
    let ranked: RankedActions
    @Binding var selection: UUID?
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

    private static let pad: CGFloat = 26

    private func center(_ id: UUID, side: CGFloat) -> CGPoint {
        let at = ranked.places[id], span = side - 2 * Self.pad
        return CGPoint(x: Self.pad + CGFloat(at?.x ?? 0.5) * span, y: Self.pad + CGFloat(at?.y ?? 0.5) * span)
    }

    @ViewBuilder private func dot(_ id: UUID, n: Int, side: CGFloat) -> some View {
        let c = center(id, side: side)
        let q = ranked.quadrant(id)
        let isSel = selection == id
        // Smaller when there are many, so fewer touch.
        let size: CGFloat = isSel ? 36 : n > 24 ? 26 : 32
        let text = ranked.rows[id]?.item.text ?? ""
        let off = dragging == id ? dragOffset : .zero
        let traits: AccessibilityTraits = isSel ? [.isButton, .isSelected] : [.isButton]
        // Gestures and VoiceOver sit on the 44 pt dot itself, before it's placed (Fable #22).
        ZStack {
            Circle().fill(q == .implement ? Theme.accent : Theme.surfaceRaised)
            Circle().strokeBorder(isSel ? Theme.accentText : Theme.line, lineWidth: isSel ? 3 : 1)
            Text("\(ranked.listRank(id))")
                .font((n > 24 && !isSel ? Theme.caption2 : Theme.caption).weight(.bold)).lineLimit(1).minimumScaleFactor(0.7)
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

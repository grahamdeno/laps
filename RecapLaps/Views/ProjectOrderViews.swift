import SwiftUI

// The user's order of their projects (0.35, drawings approved 2026-12-28).

/// "1", before a project's name. Nothing with no order.
struct PlaceNumber: View {
    let place: Int?
    var body: some View {
        if let place { Text("\(place)").font(Theme.Pic.text).monospacedDigit().foregroundStyle(Theme.link).accessibilityLabel("Number \(place)") }
    }
}

/// Why something is here: "Orion is your #1".
struct WhyPill: View {
    let text: String
    var body: some View {
        Text(text).font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.link).padding(.horizontal, 11).padding(.vertical, 5)
            .background(Capsule().fill(Theme.link.opacity(0.1)))
    }
}

/// In place of the list of projects while the user puts them in order. Nothing is saved until Done, or until the page is left with something moved: one change, one Undo.
struct SetOrderPage: View {
    var wide = false
    /// Opens a project from the two orders side by side.
    var open: (String) -> Void = { _ in }
    var push: (DeskRoute) -> Void = { _ in }
    let done: () -> Void
    @EnvironmentObject private var store: MeetingStore
    @State private var names: [String] = []
    @State private var moved = false
    /// The portfolio's order, not the user's (0.41).
    @State private var portfolio = false
    @State private var by = ""

    var body: some View {
        List {
            Group {
                HStack(alignment: .top, spacing: 12) {
                    BigTitle("Set the order", wide: wide)
                    Button("Done") { save(); done() }.buttonStyle(SmallButtonStyle(primary: true, compact: true)).fixedSize()
                }
                .padding(.top, wide ? 22 : 0)   // clear of Ask or find
                Picker("Whose order", selection: Binding(get: { portfolio }, set: { swap($0) })) { Text("Mine").tag(false); Text("The portfolio\u{2019}s").tag(true) }.pickerStyle(.segmented).labelsHidden()
                if portfolio {
                    Text("What leadership put first. Yours stays as it is, and still runs your day.").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 10) {
                        Text("Set by").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
                        TextField("Who", text: Binding(get: { by }, set: { by = $0; moved = true })).textFieldStyle(.plain).font(Theme.Pic.plain).frame(minHeight: 44)
                        if let at = store.ranking.portfolioAt, !store.ranking.portfolio.isEmpty { Text(at.formatted(.dateTime.month(.abbreviated).day())).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary) }
                        if !store.ranking.portfolio.isEmpty { Button("Remove") { moved = false; store.clearPortfolio(); swap(false) }.buttonStyle(SmallButtonStyle(primary: false, compact: true)) }
                    }
                } else { Text("What matters most to you goes first.").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary) }
            }
            .listRowInsets(EdgeInsets(top: 4, leading: side, bottom: 6, trailing: edge)).plainRow()
            // Projects that want the user at the same time (0.74: here, not on Projects): the answer is an order.
            ForEach(AcrossProjects.pulls(store.wanted()).filter { !store.learned.isSettled(MeetingStore.pullKey($0)) }.prefix(2)) { PulledCard(pull: $0, push: push) }
                .moveDisabled(true).listRowInsets(EdgeInsets(top: 4, leading: side, bottom: 10, trailing: side)).plainRow()
            ForEach(Array(names.enumerated()), id: \.element) { i, n in row(n, i + 1) }
                .onMove { from, to in names.move(fromOffsets: from, toOffset: to); moved = true }
            Text("Drag, or tap a number to move it up or down. You can also say it to Jonas: \u{201C}Put \(names.last ?? "Orion") first.\u{201D}")
                .font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).fixedSize(horizontal: false, vertical: true)
                .listRowInsets(EdgeInsets(top: 8, leading: side, bottom: 14, trailing: side)).plainRow()
            TwoOrders(open: open).listRowInsets(EdgeInsets(top: 4, leading: side, bottom: 14, trailing: side)).plainRow()
        }
        .listStyle(.plain).scrollContentBackground(.hidden)
        .environment(\.defaultMinListRowHeight, 10)
        #if os(iOS)
        .environment(\.editMode, .constant(.active))
        #endif
        .frame(maxWidth: wide ? 720 : .infinity).frame(maxWidth: .infinity, alignment: .leading)
        .screenBackground()
        .onAppear { if names.isEmpty { names = store.productsInOrder.map(\.name) } }
        .onDisappear { if moved { save() } }
    }

    private var side: CGFloat { wide ? 28 : 18 }
    /// The system puts the drag handle near the row's end, so the card reaches past it.
    private let edge: CGFloat = 8

    private func row(_ name: String, _ n: Int) -> some View {
        let p = store.project(named: name)
        let why = portfolio ? store.place(of: name).map { "\($0) on yours" } ?? "" : p.map { store.stand($0).text } ?? ""
        return HStack(spacing: 12) {
            Menu { moves(name, n) } label: { Text("\(n)").font(Theme.Pic.text).monospacedDigit().foregroundStyle(Theme.link).frame(minWidth: 30, minHeight: 44).contentShape(Rectangle()) }
                .menuOrder(.fixed)
            if let p { StandMark(mark: store.stand(p).mark, size: 20) } else { LevelMark(level: .unknown) }
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(Theme.Pic.text).foregroundStyle(Theme.ink)
                if !why.isEmpty { Text(why).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).lineLimit(2) }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 10).frame(minHeight: 56).contentShape(Rectangle())
        .contextMenu { moves(name, n) }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(n), \(name), \(p?.level.words ?? "")")
        .accessibilityAction(named: "Move up") { if n > 1 { shift(name, -1) } }
        .accessibilityAction(named: "Move down") { if n < names.count { shift(name, 1) } }
        .listRowInsets(EdgeInsets(top: 6, leading: side + 10, bottom: 6, trailing: side + 6))
        .listRowSeparator(.hidden)
        .listRowBackground(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous).fill(Theme.surface)
            .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 1))
            .padding(.leading, side).padding(.trailing, edge).padding(.vertical, 5))
    }

    @ViewBuilder private func moves(_ name: String, _ n: Int) -> some View {
        if n > 1 {
            Button { shift(name, 1 - n) } label: { Label("Make it first", systemImage: "arrow.up.to.line") }
            Button { shift(name, -1) } label: { Label("Move up", systemImage: "arrow.up") }
        }
        if n < names.count { Button { shift(name, 1) } label: { Label("Move down", systemImage: "arrow.down") } }
    }

    private func shift(_ name: String, _ by: Int) {
        guard let i = names.firstIndex(of: name), names.indices.contains(i + by) else { return }
        withAnimation(.snappy(duration: 0.2)) { names.insert(names.remove(at: i), at: i + by) }
        moved = true
        Platform.announce("\(name) is now number \(i + by + 1)")
    }

    private func save() {
        // The portfolio's list looked at and left alone isn't an order they set.
        if portfolio { if moved { store.orderPortfolio(names, by: by) } } else { store.orderProjects(names) }
        moved = false
    }

    private func swap(_ to: Bool) {
        guard to != portfolio else { return }
        if moved { save() }
        portfolio = to
        by = store.ranking.portfolioBy ?? ""
        names = to && !store.ranking.portfolio.isEmpty ? ProjectOrder.sorted(store.products, order: store.ranking.portfolio).map(\.name) : store.productsInOrder.map(\.name)
        moved = false
    }
}

/// A project that's first for the portfolio and far down the user's list, with something waiting on them (0.41).
struct PortfolioGapCard: View {
    let gap: ProjectOrder.Gap
    let open: () -> Void
    @EnvironmentObject private var store: MeetingStore

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                Pic(.warn, 20, color: Theme.warning)
                VStack(alignment: .leading, spacing: 2) {
                    Text(gap.title(of: store.placedProjects.count)).font(Theme.Pic.text).foregroundStyle(Theme.ink)
                    Text(gap.detail).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
            FlowButtons {
                Button("Show me", action: open).buttonStyle(SmallButtonStyle(primary: true))
                Button("Move \(gap.project) up") { store.placeProject(gap.project, at: gap.portfolio) }.buttonStyle(SmallButtonStyle(primary: false)).accessibilityHint("Number \(gap.portfolio) on your own list")
                Button("That\u{2019}s right") { store.gapIsFine(gap) }.buttonStyle(SmallButtonStyle(primary: false)).accessibilityHint("Keeps your order, and isn\u{2019}t asked again")
            }
        }
        .frame(maxWidth: 620, alignment: .leading).glassCard()
    }
}

/// The user's order and the portfolio's, side by side. Nothing until there are both.
struct TwoOrders: View {
    let open: (String) -> Void
    @EnvironmentObject private var store: MeetingStore

    var body: some View {
        let mine = store.placedProjects, theirs = store.portfolioPlaced
        if mine.count > 1, theirs.count > 1 {
            VStack(alignment: .leading, spacing: 8) {
                Text("SIDE BY SIDE").sectionLabel()
                VStack(spacing: 0) {
                    HStack { Spacer(); head("Mine"); head("Portfolio") }.accessibilityHidden(true)
                    ForEach(Array(mine.enumerated()), id: \.element.id) { i, p in
                        let other = theirs.firstIndex { $0.id == p.id }.map { $0 + 1 }, far = other.map { abs($0 - i - 1) >= 2 } ?? false
                        if i > 0 { Rectangle().fill(Theme.hairline).frame(height: 1) }
                        Button { open(p.name) } label: {
                            HStack {
                                Text(p.name).font(Theme.Pic.text).foregroundStyle(Theme.ink).frame(maxWidth: .infinity, alignment: .leading)
                                number("\(i + 1)", far); number(other.map { "\($0)" } ?? "None", far)
                            }
                            .frame(minHeight: 44).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).accessibilityElement(children: .ignore).accessibilityAddTraits(.isButton)
                        .accessibilityLabel("\(p.name): \(i + 1) for you, \(other.map { "\($0)" } ?? "not placed") for the portfolio")
                    }
                }
                .glassCard()
            }
        }
    }

    private func head(_ t: String) -> some View { Text(t).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).frame(width: 74) }
    private func number(_ t: String, _ far: Bool) -> some View { Text(t).font(Theme.Pic.text).monospacedDigit().foregroundStyle(far ? Theme.warning : Theme.link).frame(width: 74) }
}

private extension View {
    func plainRow() -> some View { listRowSeparator(.hidden).listRowBackground(Color.clear) }
}

/// Someone two projects want at the same time, when the user's order can say who comes first. Choosing writes a message to send; nothing else changes.
struct PulledCard: View {
    let pull: AcrossProjects.Pull
    let push: (DeskRoute) -> Void
    @EnvironmentObject private var store: MeetingStore

    /// Plain on the page (0.56): it comes right after the one thing to push.
    var body: some View {
        let items = pull.items.sorted { (store.place(of: $0.project) ?? 999) < (store.place(of: $1.project) ?? 999) }
        let me = store.isMe(pull.name), who = me ? "You" : MeetingBrief.first(pull.name), near = TodayTalk.near(pull.from, Date()), same = Calendar.current.isDate(pull.from, inSameDayAs: pull.to)
        VStack(alignment: .leading, spacing: 8) {
            Button { push(.person(pull.name)) } label: {
                VStack(alignment: .leading, spacing: 3) {
                    PicLabel("\(items.count == 2 ? "TWO" : "\(items.count)") PROJECTS WANT \(who.uppercased())")
                    Text("\(NextStep.list(items.map(\.project))), \(same ? (items.count == 2 ? "both " : "all ") : "from ")\(near)").font(Theme.Pic.text).foregroundStyle(Theme.ink)
                }
                .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityHint(me ? "Opens your page" : "Opens \(who)")
            ForEach(items, id: \.project) { w in Text("\(w.project): \(w.what)").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).fixedSize(horizontal: false, vertical: true) }
            if let top = items.first, store.place(of: top.project) != nil { Text("\(top.project) comes first in your order.").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary) }
            FlowButtons {
                ForEach(items.prefix(3), id: \.project) { w in
                    Button("\(w.project) first") { if me { withAnimation(.easeOut(duration: 0.2)) { store.putFirst(w, settling: MeetingStore.pullKey(pull)) } } else { tell(who, w, items.filter { $0.project != w.project }) } }
                        .buttonStyle(SmallButtonStyle(primary: false)).accessibilityHint(me ? "Puts it at the top of your list" : "Writes \(who) a message you can change and send")
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func tell(_ who: String, _ first: AcrossProjects.Wanted, _ rest: [AcrossProjects.Wanted]) {
        let words = "\(who), \(first.project) comes first: \(Tell.lower(first.what)). " + rest.map { "\(Tell.lower(Self.trim($0.what))) for \($0.project)" }.enumerated().map { ($0 == 0 ? "After that, " : "then ") + $1 }.joined(separator: ", ") + "."
        let key = MeetingStore.pullKey(pull), store = store
        UndoCenter.shared.telling = Tell(who: pull.name, project: first.project, words: words, subject: "\(first.project) first", done: { store.settleOrder(key, label: "Told \(who): \(first.project) first") })
    }
    private static func trim(_ s: String) -> String { s.trimmingCharacters(in: CharacterSet(charactersIn: ". \n")) }
}

/// A meeting said the order changed. Only the user moves anything.
struct OrderHeardCard: View {
    let heard: RankFile.Heard
    @EnvironmentObject private var store: MeetingStore
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Did the order change?").font(Theme.Pic.item).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
            Text("\u{201C}\(heard.said)\u{201D} \(store.meeting(heard.meetingID).map { "\($0.title), \(ShelfView.day($0.startedAt))" } ?? "")").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).fixedSize(horizontal: false, vertical: true)
            FlowButtons {
                Button("Move \(heard.project) to \(heard.place)") { store.answerOrderHeard(heard, move: true) }.buttonStyle(SmallButtonStyle(primary: true, compact: true))
                Button("Keep my order") { store.answerOrderHeard(heard, move: false) }.buttonStyle(SmallButtonStyle(primary: false, compact: true))
            }
            .padding(.top, 4)
        }
        .glassCard()
    }
}

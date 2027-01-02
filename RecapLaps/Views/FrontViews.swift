import SwiftUI

// The front pages of Work and People, and the pieces Meetings shares with them (0.63, drawing 69 approved 2026-12-30). Every list that was there before is one tap behind "All".

/// One part of a page: a heading with room above it, and where the rest is.
struct FrontSection<Rows: View>: View {
    let title: String
    var link: String? = nil
    var go: (() -> Void)? = nil
    @ViewBuilder let rows: Rows
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(title).font(Theme.Pic.question).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading).accessibilityAddTraits(.isHeader)
                if let link, let go {
                    Button(action: go) { Text(link + " \u{203A}").font(Theme.Pic.subStrong).foregroundStyle(Theme.link).frame(minHeight: 44).contentShape(Rectangle().inset(by: -8)) }
                        .buttonStyle(.plain).accessibilityLabel("\(link), \(title)")
                }
            }
            rows
        }
        .padding(.top, 34)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A line that opens, with its one quick step beside it.
struct FrontRow: View {
    let title: String
    var under = ""
    var warn = false
    /// The quick step. Nil: a chevron.
    var step: String? = nil
    var on = false
    /// A title that names someone without being about opening them, such as a report's (0.77.1): a tap anywhere opens the line.
    var plain = false
    let open: () -> Void
    var act: (() -> Void)? = nil
    @EnvironmentObject private var store: MeetingStore

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Button(action: open) {
                HStack(alignment: .top, spacing: 10) {
                    VStack(alignment: .leading, spacing: 3) {
                        (plain ? Text(title) : Text(store.named(title))).font(Theme.Pic.text).foregroundStyle(Theme.ink)
                        if !under.isEmpty { Text(store.named(under)).font(Theme.Pic.sub).foregroundStyle(warn ? Theme.warning : Theme.inkSecondary).lineLimit(3) }
                    }
                    .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                    if step == nil { Image(systemName: "chevron.right").font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.link).padding(.top, 4).accessibilityHidden(true) }
                }
                .padding(.vertical, 9).frame(minHeight: 48).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
            if let step {
                Button { (act ?? open)() } label: { Text(step).font(Theme.Pic.button).foregroundStyle(Theme.link).padding(.vertical, 9).frame(minWidth: 44, minHeight: 48, alignment: .topTrailing).contentShape(Rectangle()) }
                    .buttonStyle(.plain).accessibilityLabel("\(step): \(title)")
            }
        }
        .padding(.horizontal, on ? 10 : 0)
        .background { if on { RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(Theme.selected) } }
        .padding(.horizontal, on ? -10 : 0)
    }
}

/// The "…" beside a page's name.
struct MoreButton<Items: View>: View {
    var spoken = "More"
    @ViewBuilder let items: Items
    var body: some View {
        Menu { items } label: {
            Image(systemName: "ellipsis").font(Theme.icon).foregroundStyle(Theme.link).frame(width: 48, height: 44)
                .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(Theme.surface))
                .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).strokeBorder(Theme.outline, lineWidth: 1)).contentShape(Rectangle())
        }
        .menuOrder(.fixed).buttonStyle(.plain).fixedSize().accessibilityLabel(spoken)
    }
}

/// The list, and on iPad and Mac what was picked beside it.
struct FrontPage<List: View, Side: View>: View {
    let wide: Bool
    @ViewBuilder let list: (Bool) -> List
    @ViewBuilder let side: Side
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var width: CGFloat = 0
    var body: some View {
        let two = wide && width >= 820 && !typeSize.isAccessibilitySize
        HStack(alignment: .top, spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) { list(two) }
                    .padding(.horizontal, wide ? 28 : 18).padding(.top, wide ? 16 : 8).padding(.bottom, 30).frame(maxWidth: 760, alignment: .leading).frame(maxWidth: .infinity)
            }
            .frame(maxWidth: two ? 520 : .infinity)
            if two {
                Rectangle().fill(Theme.hairline).frame(width: 1).ignoresSafeArea(edges: .bottom)
                side.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .screenBackground()
    }
}

extension MeetingStore {
    /// Every open action the user follows, in their own order.
    var followedRows: [RankedActions.Row] {
        once("followedRows") {
            let r = RankedActions(store: self, mineOnly: false)
            return r.list.compactMap { r.rows[$0] }.filter { follows($0.item, in: $0.meeting, waitingOn: $0.input.waitingOn) }
        }
    }
    static func isNobodys(_ a: ActionItem) -> Bool { a.mine != true && !TellAfter.isSomeone(KnowHow.plain(a.owner ?? "")) }

    /// The one person Jonas would give it to: who covers that area on that project. Never the user.
    func wouldTake(_ a: ActionItem, in m: Meeting) -> String? {
        guard let area = knowHow.area(for: a.text, tagged: a.area) else { return nil }
        return knowHow.whoToAsk(area, projects: a.projects(in: m)).map(\.name).first { !isMe($0) }
    }

    /// Someone the app knows, so words can be written to them.
    func isKnown(_ who: String) -> Bool { !isMe(who) && !Tell.several(who) && everyone.contains { KnowHow.plain($0) == KnowHow.plain(who) } }

    func statusTell(_ r: RankedActions.Row) -> Tell {
        .status(r.item.text, who: r.item.owner ?? "", project: r.item.projects(in: r.meeting).first ?? r.meeting.title, due: r.input.due)
    }

    /// A draft already written for it, in its own chat.
    func hasDraft(_ id: UUID) -> Bool { discussions.contains { d in d.actionID == id && d.turns.contains { $0.draft != nil } } }

    func betweenNow(_ now: Date) -> [FrontLines.Between] {
        FrontLines.between(followedRows.compactMap { r in
            if r.item.mine == true { return r.input.waitingOn.map { .init(action: r.id, meeting: r.meeting.id, text: r.item.text, due: r.input.due, who: $0, mine: true) } }
            guard let o = r.item.owner, !isMe(o), isKnown(o) else { return nil }
            return .init(action: r.id, meeting: r.meeting.id, text: r.item.text, due: r.input.due, who: o, mine: false)
        }, now: now)
    }
}

/// Work (0.63): the user's next, what others owe, what nobody has, and the other lists below.
struct WorkFront: View {
    var wide = false
    let push: (DeskRoute) -> Void
    /// Opens one of the lists: its part, and whether only the user's.
    let part: (WorkPlace.Part, Bool?) -> Void
    @EnvironmentObject private var store: MeetingStore
    @ObservedObject private var follow = FollowUps.shared
    @State private var picked: UUID?
    @State private var shown: Picked?
    @State private var adding = false

    @Environment(\.dynamicTypeSize) private var typeSize
    private struct Picked: Identifiable { let id: UUID; let meeting: UUID }

    var body: some View {
        let now = Date(), all = store.followedRows
        // The same order as Today, so the two never say different things (0.75); then late, then what's due.
        let today = store.todayList(now).live.flatMap(\.refs).filter { $0.kind == "action" }.map(\.id)
        let yours = DayOrder.sorted(FrontLines.latestFirst(all.filter { $0.item.mine == true }) { r in r.input.due.flatMap { $0 <= now ? $0 : nil } }, by: today) { $0.id.uuidString }
        let theirs = FrontLines.latestFirst(all.filter { $0.item.mine != true && !MeetingStore.isNobodys($0.item) }) { $0.input.due }
        let nobody = all.filter { MeetingStore.isNobodys($0.item) }
        let first = picked.flatMap { id in all.first { $0.id == id } } ?? yours.first ?? theirs.first ?? nobody.first
        FrontPage(wide: wide) { two in
            HStack(alignment: .top, spacing: 10) {
                BigTitle("All your work", wide: wide)
                MoreButton(spoken: "More: new action, what can we close") {
                    Button { adding = true } label: { Label("New action", systemImage: "plus") }
                    Button { part(.actions, false) } label: { Label("Every action", systemImage: "list.bullet") }
                    if follow.items.count > 0 { Button { push(.quiet) } label: { Label("\(follow.items.count) gone quiet", systemImage: "clock") } }
                }
            }
            WorkCards(push: push, part: { part($0, nil) }).padding(.top, 14)
            FrontSection(title: "Yours next", link: yours.isEmpty ? nil : "All \(yours.count)", go: { part(.actions, true) }) {
                let count = store.onToday(yours.map(\.id), now: now)
                if yours.isEmpty { none("Nothing of yours is open.") } else { none(count == 0 ? "None of them is on Today" : count == 1 ? "The first is on Today" : "\(count) are on Today, in the same order") }
                ForEach(yours.prefix(3)) { r in
                    let ready = store.hasDraft(r.id), started = store.sheet(r.id) != nil, sent = store.handoffs.contains { $0.id == r.id }
                    FrontRow(title: r.item.text, under: part(r) + "\(FrontLines.due(r.input.due, now: now)). " + (sent ? "Under way" : ready ? "A first draft is ready" : started ? "Talked through" : "Not started"),
                             step: sent || ready || started ? "Open" : "Start", on: two && first?.id == r.id, open: { open(r, two) }, act: { if ready { open(r, two) } else { push(.sheet(r.id)) } })
                }
            }
            FrontSection(title: "Waiting on others", link: theirs.isEmpty ? nil : "All \(theirs.count)", go: { part(.actions, false) }) {
                if theirs.isEmpty { none("Nobody owes you anything I\u{2019}ve heard of.") }
                ForEach(theirs.prefix(3)) { r in
                    let late = FrontLines.daysLate(r.input.due, now: now) > 0, write = late && store.isKnown(r.item.owner ?? "")
                    FrontRow(title: "\(FrontLines.short(r.item.owner ?? "")): \(r.item.text)", under: part(r) + FrontLines.due(r.input.due, now: now) + (write ? ". The nudge is written" : late || r.input.due == nil ? "" : ". Nothing to do"),
                             step: write ? "Write nudge" : nil, on: two && first?.id == r.id, open: { open(r, two) }, act: { UndoCenter.shared.telling = store.statusTell(r) })
                }
            }
            if !nobody.isEmpty {
                FrontSection(title: "No owner heard yet", link: "All \(nobody.count)", go: { part(.actions, false) }) {
                    ForEach(nobody.prefix(2)) { r in
                        let who = store.wouldTake(r.item, in: r.meeting)
                        FrontRow(title: r.item.text, under: who.map { "I\u{2019}d give it to \(MeetingBrief.first($0))" } ?? "I don\u{2019}t know who to give it to yet", step: who == nil ? nil : "Give it", on: two && first?.id == r.id,
                                 open: { open(r, two) }, act: { if let who { withAnimation { store.give(r.item, meetingID: r.meeting.id, to: who) } } })
                    }
                }
            }
        } side: {
            if let r = first { ActionPage(actionID: r.id, meetingID: r.meeting.id, reason: ActionRank.reason(r.input), menu: AnyView(EmptyView()), hasMenu: false, bare: true).id(r.id) } else { Color.clear }
        }
        .detail(item: $shown) { p in ActionPage(actionID: p.id, meetingID: p.meeting, menu: AnyView(EmptyView()), hasMenu: false).environmentObject(store) }
        .sheet(isPresented: $adding) { NewActionView().environmentObject(store).sheetStyle() }
        .background { Button("") { adding = true }.keyboardShortcut("n", modifiers: .command).opacity(0).frame(width: 0, height: 0).accessibilityHidden(true) }
        .task(id: store.quietStamp) { await follow.find(store) }
    }

    private func open(_ r: RankedActions.Row, _ two: Bool) { if two { picked = r.id } else if Platform.isPhone { push(.thing("action", r.id.uuidString)) } else { shown = Picked(id: r.id, meeting: r.meeting.id) } }
    /// Which part of its project it belongs to: "VEGA, The first test. ".
    private func part(_ r: RankedActions.Row) -> String {
        guard let p = r.item.projects(in: r.meeting).first else { return "" }
        return p + (store.group(ofRef: "action:" + r.id.uuidString, on: p).map { ", \($0.name)" } ?? "") + ". "
    }
    private func none(_ t: String) -> some View { Text(t).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).padding(.vertical, 8) }
}

/// The lists across every project, each saying what needs the user.
struct WorkCards: View {
    let push: (DeskRoute) -> Void
    let part: (WorkPlace.Part) -> Void
    @EnvironmentObject private var store: MeetingStore
    @Environment(\.dynamicTypeSize) private var typeSize

    /// The other lists, always in the same place (0.76, drawing 89, approved 2026-12-31): each says what needs the user, orange only when something does.
    var body: some View {
        let now = Date()
        // Each number is the one its page opens with (0.85).
        let risks = store.risksToMove, asks = store.openQuestions.count, quiet = store.quietCount
        let list: [(title: String, under: String, symbol: String, warn: Bool, go: () -> Void)] = [
            ("Risks", risks.need > 0 ? risks.need == 1 ? "1 needs a step" : "\(risks.need) need a step" : risks.all == 0 ? "None open" : "\(risks.all) open", "exclamationmark.triangle", risks.need > 0, { part(.risks) }),
            ("Questions", asks == 0 ? "None open" : "\(asks) to ask", "questionmark.circle", false, { part(.questions) }),
            ("Jira", store.jira.isEmpty ? "Bring it in" : store.jira.importedAt.map { "From \(TodayTalk.near($0, now))" } ?? "Your items", "rectangle.split.2x1", false, { part(.jira) }),
            ("To close", quiet == 0 ? "Go through it" : "\(quiet) quiet", "checkmark.circle", false, { push(.closeOut) }),
        ]
        // Two and two at the largest text sizes, so the words keep their room.
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 9, alignment: .top), count: typeSize.isAccessibilitySize ? 2 : 4), spacing: 9) {
            ForEach(list, id: \.title) { c in
                Button(action: c.go) {
                    VStack(spacing: 5) {
                        Image(systemName: c.symbol).font(Theme.iconLarge).foregroundStyle(Theme.link).accessibilityHidden(true)
                        Text(c.title).font(Theme.Pic.subStrong).foregroundStyle(Theme.ink).lineLimit(1).minimumScaleFactor(0.75)
                        Text(c.under).font(Theme.caption).foregroundStyle(c.warn ? Theme.warning : Theme.inkSecondary).lineLimit(2).minimumScaleFactor(0.8)
                    }
                    .multilineTextAlignment(.center).padding(.horizontal, 5).padding(.vertical, 12).frame(maxWidth: .infinity, minHeight: 92, alignment: .top)
                    .background(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).fill(Theme.surface))
                    .overlay(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 1))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityLabel("\(c.title), \(c.under)")
            }
        }
    }
}

extension MeetingStore {
    /// Open risks on what the user follows, one shared by two projects once, and how many of them nobody is moving: as the Risks page groups them.
    var risksToMove: (need: Int, all: Int) {
        once("risksToMove") {
            let again = repeatedRisks(among: projects.map(\.name))
            let list = projects.flatMap { p in p.open(.risk).filter { $0.outOfPlan != true && $0.asideAt == nil && $0.column != .resolved && !again.contains($0.id) && follows($0, on: p) }.map { (item: $0, page: p) } }
            return (list.filter { !trail($0.item, on: $0.page).moving }.count, list.count)
        }
    }
    /// What "What can we close?" opens with.
    var quietCount: Int { once("quietCount|\(GoneQuiet.days)") { goneQuiet().count } }
}

/// On Projects (0.77): what runs across all of them, one tap down.
struct AcrossWork: View {
    let push: (DeskRoute) -> Void
    @EnvironmentObject private var store: MeetingStore
    @AppStorage("workPart") private var partRaw = WorkPlace.Part.actions.rawValue
    @AppStorage("workFront") private var front = true

    var body: some View {
        let rows = store.followedRows, all = rows.count, mine = rows.filter { $0.item.mine == true }.count, nobody = rows.filter { MeetingStore.isNobodys($0.item) }.count
        FrontSection(title: "Across all of them") {
            WorkCards(push: push) { p in partRaw = p.rawValue; front = false; push(.work) }.padding(.top, 8)
            FrontRow(title: "All your work", under: all == 0 ? "Nothing is open" : "\(mine) on you, \(all - mine - nobody) with other people" + (nobody > 0 ? ", \(nobody) with nobody" : ""), open: { front = true; push(.work) })
            FrontRow(title: "People", under: "Who has what, and what\u{2019}s between you", open: { push(.people) })
        }
    }
}

/// People (0.63): what's between the user and them, who they'll see today, then everyone.
struct PeopleFront: View {
    var wide = false
    let push: (DeskRoute) -> Void
    @EnvironmentObject private var store: MeetingStore
    @ObservedObject private var later = TellLater.shared
    @State private var today: [UpcomingMeeting] = []
    @State private var picked: String?
    @State private var all = false
    @State private var setup = false
    @State private var names = false
    @State private var calls = false

    private struct Seen: Identifiable { var who: String; var times: [String]; var asks: Int; var id: String { KnowHow.plain(who) } }

    private func seen(_ now: Date) -> [Seen] {
        var out: [Seen] = []
        for m in today where (m.end ?? m.start.addingTimeInterval(1800)) > now {
            for a in m.attendees where !store.isMe(a) && TellAfter.isSomeone(KnowHow.plain(a)) {
                if let i = out.firstIndex(where: { $0.id == KnowHow.plain(a) }) { out[i].times.append(m.start.clock) }
                else { out.append(Seen(who: a, times: [m.start.clock], asks: store.toAsk(a).reduce(0) { $0 + $1.open.count })) }
            }
        }
        return out.enumerated().sorted { $0.element.asks != $1.element.asks ? $0.element.asks > $1.element.asks : $0.offset < $1.offset }.map(\.element)
    }

    var body: some View {
        let now = Date(), between = store.betweenNow(now), everyoneToday = seen(now), see = everyoneToday.filter { s in !between.contains { $0.id == s.id } }, tell = later.people.filter { t in !between.contains { $0.id == t.id } }
        let first = picked ?? between.first?.who ?? see.first?.who ?? store.everyone.first
        FrontPage(wide: wide) { two in
            HStack(alignment: .top, spacing: 10) {
                BigTitle("People", wide: wide)
                Button("Find") { push(.find) }.buttonStyle(SmallButtonStyle(primary: false, compact: true)).fixedSize().accessibilityLabel("Find someone")
                MoreButton(spoken: "More: add people, names and addresses, explain my work") {
                    Button { setup = true } label: { Label("Add or update people", systemImage: "person.badge.plus") }
                    Button { names = true } label: { Label("Names, roles and addresses", systemImage: "person.text.rectangle") }
                    Button { calls = true } label: { Label("What people go by", systemImage: "quote.bubble") }
                    Button { push(.explain) } label: { Label("Explain my work", systemImage: "point.3.connected.trianglepath.dotted") }
                }
            }
            FrontSection(title: "Between you now", link: between.count > 3 ? (all ? "Fewer" : "All \(between.count)") : nil, go: { withAnimation(.easeOut(duration: 0.2)) { all.toggle() } }) {
                if between.isEmpty, tell.isEmpty { Text("Nobody is waiting on you, and nobody is late.").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).padding(.vertical, 8) }
                ForEach(between.prefix(all ? 40 : 3)) { b in
                    let write = !b.mine && b.late > 0
                    FrontRow(title: b.who, under: b.under + (everyoneToday.first { $0.id == b.id }.map { ". You\u{2019}ll see them at \($0.times[0])" } ?? ""), step: b.mine ? "Open" : write ? "Write nudge" : nil, on: two && first.map(KnowHow.plain) == b.id, open: { open(b.who, two) },
                             act: { if b.mine { push(.sheet(b.action)) } else if let r = store.followedRows.first(where: { $0.id == b.action }) { UndoCenter.shared.telling = store.statusTell(r) } })
                }
                ForEach(tell.prefix(2)) { t in FrontRow(title: t.who, under: "Hasn\u{2019}t heard: \(Tell.lower(t.why))", step: "Tell", open: { open(t.who, two) }, act: { push(.tellLater) }) }
            }
            if !see.isEmpty {
                FrontSection(title: "You\u{2019}ll see today") {
                    ForEach(see.prefix(4)) { s in FrontRow(title: s.who, under: FrontLines.seen(at: s.times, toAsk: s.asks), on: two && first.map(KnowHow.plain) == s.id, open: { open(s.who, two) }) }
                    if see.count > 4 { Text("And \(see.count - 4) more").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).padding(.vertical, 6) }
                }
            }
            FrontSection(title: "Everyone") {
                let teams = store.knowHow.areas.count, n = store.everyone.count
                if teams > 0 { FrontRow(title: "Teams", under: (teams == 1 ? "1 team" : "\(teams) teams") + ", who is on what", open: { push(.whoOnWhat) }) }
                FrontRow(title: "All people", under: n == 0 ? "Tell me who does what" : "\(n), team by team", open: { push(.everyone) })
                FrontRow(title: "How we\u{2019}re organized", under: "The chart, and what each area covers", open: { push(.explain) })
            }
        } side: {
            if let first { PersonView(name: first, beside: true, sort: { push(.across) }).id(first).environment(\.openPerson) { picked = $0 } } else { Color.clear }
        }
        .task { today = CalendarReminders.shared.todaysMeetings(); await store.refreshAddresses() }
        .sheet(isPresented: $setup) { OrgSetupView().environmentObject(store).sheetStyle() }
        .navigationDestination(isPresented: $calls) { GoesByPage(wide: wide).environmentObject(store).roomForBar() }
        .navigationDestination(isPresented: $names) { PeopleView().environmentObject(store).roomForBar() }
        .navigationTitle("").inlineTitle()
    }

    private func open(_ who: String, _ two: Bool) { if two { picked = who } else { push(.person(who)) } }
}

/// The one thing between the user and an action (0.63): what I found, the words I wrote, and the step.
struct ActionLead: View {
    let item: ActionItem
    let meeting: Meeting
    let due: Date?
    let talk: () -> Void
    let done: () -> Void
    @EnvironmentObject private var store: MeetingStore

    var body: some View {
        let now = Date(), late = FrontLines.daysLate(due, now: now) > 0, when = FrontLines.due(due, now: now)
        VStack(alignment: .leading, spacing: 11) {
            if item.mine == true {
                NewsLabel(late ? .datePassed : .promise)
                say("You have this. " + (due == nil ? "It has no date." : when + "."))
                WideButton("Talk it through", talk)
                WordButton("It\u{2019}s done", done)
            } else if MeetingStore.isNobodys(item) {
                NewsLabel(.nobodyHas)
                if let who = store.wouldTake(item, in: meeting) {
                    say("I\u{2019}d give it to \(who).")
                    WideButton("Give it to \(MeetingBrief.first(who))") { store.give(item, meetingID: meeting.id, to: who) }
                } else { say("Nobody I\u{2019}ve heard covers this, so I haven\u{2019}t picked anyone.") }
                WordButton("It\u{2019}s done", done)
            } else {
                let who = item.owner ?? "", first = FrontLines.short(who)
                NewsLabel(late ? .quiet : due == nil ? .look : .comingUp)
                say("\(who) \(Tell.several(who) ? "have" : "has") it. " + (due == nil ? "It has no date." : when + "."))
                if store.isKnown(who) {
                    let t = Tell.status(item.text, who: who, project: item.projects(in: meeting).first ?? meeting.title, due: due)
                    DraftWords(words: t.words)
                    WideButton("Open message to \(first)") { UndoCenter.shared.telling = t }
                }
                WrapRow(gap: 6, between: 0) {
                    WordButton("It\u{2019}s done", done)
                    WordButton("\(first) answered") { AskAnywhere.shared.start(store, about: AskAbout(scope: .meeting(meeting.id), title: meeting.title, viewing: "the action \u{201C}\(item.text)\u{201D}, which \(TeamName.owner(who)) has. The reader is telling what they answered: propose the changes [id \(item.id.uuidString)]")) }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func say(_ t: String) -> some View { Text(store.named(t)).font(Theme.Pic.say).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true) }
}

/// What a meeting changed, first on its page (0.63): still waiting for a yes, or what it came to.
struct MeetingChanged: View {
    let meeting: Meeting
    let look: () -> Void
    @EnvironmentObject private var store: MeetingStore

    /// As it's counted on Meetings: each project's changes, and the user's own actions.
    private var steps: [Settle.Step] {
        store.settleSteps(.meeting(meeting.id)).compactMap { s in
            var t = s
            t.actions = s.actions.filter { $0.item.mine == true }
            return t.changes.isEmpty && t.actions.isEmpty ? nil : t
        }
    }

    var body: some View {
        let s = steps
        if !s.isEmpty { EndedChanges(meeting: meeting, label: "Waiting for your yes", own: true, steps: s, look: look, later: {}, summary: {}) } else {
            let decided = (meeting.record?.decisions ?? []).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }, mine = (meeting.actions ?? []).filter { $0.mine == true && !$0.done && !$0.isDismissed && !$0.isMaybe }
            VStack(alignment: .leading, spacing: 10) {
                NewsLabel(decided.isEmpty && mine.isEmpty ? "Nothing here needs you" : "What it changed", .ready)
                if decided.isEmpty, mine.isEmpty { say(MeetingLine.line(meeting.summary)) }
                ForEach(decided.prefix(2), id: \.self) { say(MeetingBrief.ended($0)) }
                if let a = mine.first {
                    say("You have \(mine.count == 1 ? "one thing" : "\(mine.count) things") from it: \(MeetingBrief.ended(Tell.lower(a.text)))")
                    WideButton("Talk it through") { AskAnywhere.shared.go = .sheet(a.id) }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
    private func say(_ t: String) -> some View { Text(store.named(t)).font(Theme.Pic.say).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true).textSelection(.enabled) }
}

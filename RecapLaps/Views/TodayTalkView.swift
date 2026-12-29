import SwiftUI

extension MeetingStore {
    /// Meetings still ahead today whose project has questions open.
    func todayAhead(now: Date) -> [TodayTalk.Ahead] {
        CalendarReminders.shared.todaysMeetings(now: now).filter { $0.start > now }.compactMap { u in
            var m = Meeting.new(startedAt: u.start)
            m.title = u.title
            m.attendees = u.attendees
            guard let name = MeetingFocus.project(m, projects: projects, past: keptMeetings), let page = project(named: name),
                  !page.openGaps.isEmpty else { return nil }
            let gaps = page.openGaps.filter { follows(OpenQuestion(text: $0, projects: [page.name], meetingID: page.lastMeetingID, area: page.gapAreas[MeetingLibrary.key($0)])) }
            return gaps.isEmpty ? nil : TodayTalk.Ahead(title: u.title, start: u.start, project: page.name, questions: gaps)
        }
    }

    func todayTopics(now: Date, left: Set<String>) -> [TodayTalk.Topic] {
        let r = RankedActions(store: self, mineOnly: false)
        // Already handed off by email: Under way in the Inbox follows it.
        // One Jonas already wrote something for is on that card, not asked about (0.38).
        let handed = Set(handoffs.map(\.id)).union(waitingStarted.compactMap(\.actionID))
        let actions = r.list.compactMap { r.rows[$0] }.filter { !handed.contains($0.id) && follows($0.item, in: $0.meeting, waitingOn: $0.input.waitingOn) }.map {
            TodayTalk.Action(item: $0.item, meetingID: $0.meeting.id, meetingTitle: $0.meeting.title, meetingDate: $0.meeting.startedAt,
                             due: $0.input.due, reason: ActionRank.reason($0.input, now: now))
        }
        return TodayTalk.topics(actions: actions, ahead: todayAhead(now: now), left: left, now: now).map { t in
            // Why it's here, when the user's order is part of it (0.35).
            let on: String?
            switch t.kind {
            case .mine(_, let id), .theirs(_, let id, _): on = r.rows[id]?.input.project
            case .question(_, let p, _): on = p
            }
            guard let on, let n = place(of: on), ProjectOrder.isTop(n) else { return t }
            var t = t
            t.pill = "\(on) is your #\(n)"
            return t
        }
    }

    func todayOpening(now: Date) -> String {
        TodayTalk.opening(projects: projects, just: TodayTalk.justEnded(keptMeetings, now: now), why: { p in
            StatusReport.reason(p, signals: self.statusSignals(p))
        }, now: now)
    }
}

/// What waits on Today, each once, with one count and a true end (0.31).
enum TodayCard: Identifiable, Equatable {
    case key, tell([String]), name, remind, terms, followUp, topic(TodayTalk.Topic), names, mismatch(ProjectOrder.Mismatch), prompts, jiraFixes([String], String), sprintStart(String, Int, Int), sprintEnd(String, Int), settle([String]), checks(Int), triage(Int), quiet(Int), rest(Int), started(Int), report(UUID, String)
    var id: String {
        switch self {
        case .key: return "c-key"
        case .tell: return "c-tell"
        case .name: return "c-name"
        case .remind: return "c-remind"
        case .terms: return "c-terms"
        case .followUp: return "c-followup"
        case .topic(let t): return t.id
        case .names: return "c-names"
        case .prompts: return "c-prompts"
        case .mismatch(let m): return "c-" + m.id
        case .settle: return "c-settle"
        case .checks: return "c-checks"
        case .triage: return "c-triage"
        case .quiet: return "c-quiet"
        case .rest: return "c-rest"
        case .started: return "c-started"
        case .report(let id, _): return "c-report-\(id.uuidString)"
        case .jiraFixes: return "c-jirafixes"
        case .sprintStart: return "c-sprintstart"
        case .sprintEnd: return "c-sprintend"
        }
    }
}

extension MeetingStore {
    /// Everything waiting on the user, what matters most first. `triage`: new Jira items to sort, worked out by the page.
    func todayStack(now: Date, hasKey: Bool, triage: Int) -> [TodayCard] {
        let left = TodayLog.shared.left(now)
        // Everything it rests on that isn't the store's own (0.32): the tab bar asks for this on every page.
        let rest: [String] = [(UserDefaults.standard.stringArray(forKey: "sprintSkipped") ?? []).joined(separator: ","), "stack\(Self.tellsHoldups)", "\(hasKey)", "\(triage)", "\(dueReports(now).count)", left.sorted().joined(separator: ","), FollowUps.shared.items.map { $0.id }.joined(separator: ","), TellLater.shared.people.map { $0.who }.joined(separator: ","),
                              UserDefaults.standard.string(forKey: "inviteChecksDone") ?? "", MeetingStore.mismatchToday, (UserDefaults.standard.stringArray(forKey: "starters") ?? []).joined(separator: ","), "\(UserDefaults.standard.bool(forKey: "nameAside"))", "\(CalendarReminders.shared.dayVersion)"]
        return once(rest.joined(separator: "|")) { workOutStack(now: now, hasKey: hasKey, triage: triage, left: left) }
    }

    private func workOutStack(now: Date, hasKey: Bool, triage: Int, left: Set<String>) -> [TodayCard] {
        let quietAll = FollowUps.shared.items
        // One with a follow-up already written is on that card.
        let written = quietAll.filter { FollowUps.ready($0, self) != nil }
        var out = todayTopics(now: now, left: left.union(written.map { "a-" + $0.id })).map(TodayCard.topic)
        // One that's already a card of its own isn't counted again.
        let cards = Set(out.map(\.id)), quiet = quietAll.filter { !cards.contains("a-" + $0.id) && !left.contains("a-" + $0.id) }
        for r in dueReports(now).reversed() { out.insert(.report(r.id, r.title), at: 0) }
        if !newJiraFixes.isEmpty { out.insert(.jiraFixes(newJiraFixes.map(\.title), newJiraFixes[0].meeting), at: 0) }
        out.insert(contentsOf: sprintCards(now), at: 0)
        let made = waitingStarted.count
        if made > 0 { out.insert(.started(made), at: 0) }
        let untold = TellLater.shared.people.map(\.who)
        if !untold.isEmpty { out.insert(.tell(untold), at: 0) }
        if !hasKey, !Demo.isOn { out.insert(.key, at: 0) }
        out += Starters.cards(self)
        if written.contains(where: { !left.contains("f-" + $0.id) }) { out.append(.followUp) }
        let mismatch = self.mismatch(now)
        if let mismatch { out.append(.mismatch(mismatch)) }
        if !newProjectNames.isEmpty { out.append(.names) }
        let answered = UserDefaults.standard.string(forKey: "inviteChecksDone") ?? ""
        if !notesThatDiffer.isEmpty || InviteCheck.today(self).contains(where: { !answered.contains($0.id) }) || risksToOwn.contains(where: { !answered.contains($0.item.id.uuidString) && $0.item.id != mismatch?.risk?.id }) { out.append(.prompts) }
        let steps = settleSteps(.all)
        if !steps.isEmpty { out.append(.settle(steps.map { $0.project ?? "Your actions" })) }
        let checks = checksToday.count
        if checks > 0 { out.append(.checks(checks)) }
        if triage > 0 { out.append(.triage(triage)) }
        if !quiet.isEmpty { out.append(.quiet(quiet.count)) }
        let rest = inbox.filter { $0.kind != .yours && $0.kind != .projects }.reduce(0) { $0 + $1.entries.count }
        if rest > 0 { out.append(.rest(rest)) }
        return out.filter { !left.contains($0.id) }
    }

    /// Open risks nobody has, over every project.
    var risksWithNobody: Int { products.reduce(0) { n, p in n + p.open(.risk).filter { $0.outOfPlan != true && self.follows($0, on: p) && ($0.roamOwner ?? "").isEmpty }.count } }
}

/// What a new person was once asked before their first meeting, asked after it instead (0.31): reminders, then the team's words. Each once.
@MainActor
enum Starters {
    static func begin() { UserDefaults.standard.set(["remind", "terms"], forKey: "starters") }
    static func done(_ k: String) { UserDefaults.standard.set((UserDefaults.standard.stringArray(forKey: "starters") ?? []).filter { $0 != k }, forKey: "starters") }
    static func cards(_ store: MeetingStore) -> [TodayCard] {
        if Demo.isOn { return Demo.screen == "p-first" ? [.name, .remind, .terms] : [] }
        let left = UserDefaults.standard.stringArray(forKey: "starters") ?? []
        guard store.keptMeetings.contains(where: { !$0.isOwn }) else { return [] }
        var out: [TodayCard] = []
        // Asked of anyone who hasn't said, once (0.33): it decides which actions are theirs, and when their name is heard.
        if AppSettings.userName.isEmpty, !UserDefaults.standard.bool(forKey: "nameAside") { out.append(.name) }
        if left.contains("remind"), !(CalendarReminders.isOn && CalendarReminders.shared.hasCalendarAccess) { out.append(.remind) }
        if left.contains("terms"), store.glossary.isEmpty { out.append(.terms) }
        return out
    }
}

/// Today, talking with the user (0.11): the point of the day, one thing at a time, and answers that do the work.
struct TodayTalkView: View {
    /// iPad and Mac: what it rests on and what's ahead sit beside the conversation.
    var wide = false
    /// Something typed or said, answered in Ask.
    let ask: (String) -> Void
    var push: (DeskRoute) -> Void = { _ in }
    var hasKey = true
    var settings: () -> Void = {}
    @State private var triage = 0
    @State private var saying: String?
    /// The one item that's open. Nil: the first that can be; "-": the user folded it.
    @State private var openID: String?
    @State private var showAny = false
    /// Each coming meeting's brief, worked out when something changed rather than at every redraw.
    @State private var briefs: [String: MeetingBrief] = [:]
    private static let folded = "-"
    @State private var addTerms = false
    @State private var typedName = ""
    /// Changes when a first-days card is answered, so the page looks again.
    @State private var starters = 0
    @ObservedObject private var later = TellLater.shared
    @State private var showHandled = Demo.isOn && Demo.screen == "p-day-open"
    @State private var showMeetings = Demo.isOn && Demo.screen == "p-day-open"
    @Environment(\.dynamicTypeSize) private var typeSize
    private var large: Bool { typeSize.isAccessibilitySize }
    @EnvironmentObject private var store: MeetingStore
    @ObservedObject private var log = TodayLog.shared
    @ObservedObject private var follow = FollowUps.shared
    @ObservedObject private var askedHere = AskedHere.shared
    @StateObject private var voice = VoiceTalk()
    @State private var answering: String?
    /// Words being typed, kept for each item, so opening another doesn't lose them.
    @State private var texts: [String: String] = [:]
    private var draft: String { get { texts["s" + (saying ?? "")] ?? "" } nonmutating set { texts["s" + (saying ?? "")] = newValue } }
    private var answer: String { get { texts["a" + (answering ?? "")] ?? "" } nonmutating set { texts["a" + (answering ?? "")] = newValue } }
    @State private var scheduling: Target?
    @State private var chatting: Target?
    /// A risk nobody has, on its way to someone (0.35).
    private struct Giving: Identifiable { let item: ProjectStatus.Item; let project: String; var id: UUID { item.id } }
    @State private var giving: Giving?
    @FocusState private var typing: Bool

    struct Target: Identifiable {
        var id: UUID { item.id }
        let item: ActionItem
        let meetingID: UUID
        var start: String?
    }

    var body: some View {
        // Each minute, so the greeting and the meetings ahead stay true.
        TimelineView(.periodic(from: .now, by: 60)) { ctx in day(now: ctx.date) }
            .screenBackground()
            .onDisappear { voice.cancel() }
            .sheet(item: $scheduling) { ScheduleSheet(item: $0.item, meetingID: $0.meetingID).environmentObject(store).sheetStyle() }
            .detail(item: $giving) { HeardContextSheet(item: $0.item, project: $0.project).environmentObject(store) }
            .sheet(item: $chatting) { t in
                ActionChatView(actionID: t.item.id, meetingID: t.meetingID, existing: store.discussions.first { $0.actionID == t.item.id }, start: t.start)
                    .environmentObject(store).sheetStyle()
            }
    }

    private func day(now: Date) -> some View {
        let todays = CalendarReminders.shared.todaysMeetings(now: now)
        // Still to come, and one that started in the last ten minutes.
        let coming = TodayTalk.coming(todays, now: now)
        let cards = store.todayStack(now: now, hasKey: hasKey, triage: triage)
        let left = log.left(now)
        let plan = TodayPlan.build(cards: cards, coming: coming, briefs: briefs) { l, b in hidden(l, b, left) }
        let lines = store.productsInOrder.filter { $0.level != .unknown || !store.projectMeetings($0.name).isEmpty }
        let headline = store.keptMeetings.filter { !$0.isOwn }.count == 1 && store.products.isEmpty ? "Your first meeting is in." : TodayTalk.headline(store.products, just: TodayTalk.justEnded(store.keptMeetings, now: now), now: now, place: { store.place(of: $0.name) })
        return page(plan, coming, todays, lines, headline, cards.first, now)
        .sheet(isPresented: $addTerms, onDismiss: { if !store.glossary.isEmpty { Starters.done("terms") }; starters += 1 }) { GlossaryPasteView().environmentObject(store).sheetStyle() }
        .asksWhoCovers(store)
        .task { store.finishScheduled() }
        // Written here, whether or not one is on top.
        .onChange(of: store.quietStamp, initial: true) { _, _ in follow.refresh(store) }
        .task(id: store.triageStamp) {
            guard !store.jira.isEmpty else { triage = 0; return }
            let n = await store.buildTriage().fresh.count
            if !Task.isCancelled { triage = n }
        }
        .onChange(of: coming.map { MeetingBrief.id($0.title, $0.start) }.joined() + store.quietStamp, initial: true) { _, _ in
            briefs = Dictionary(coming.map { (MeetingBrief.id($0.title, $0.start), store.meetingBrief($0, now: now)) }, uniquingKeysWith: { a, _ in a })
        }
    }

    private func page(_ plan: TodayPlan.Day, _ coming: [UpcomingMeeting], _ todays: [UpcomingMeeting], _ lines: [ProjectStatus], _ headline: String, _ first: TodayCard?, _ now: Date) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: wide ? 16 : 14) {
                if plan.isEmpty, !wide { ended(now, more: !coming.isEmpty) } else {
                    HStack(alignment: .top, spacing: 12) {
                        if let to = opens(headline, now) {
                            Button { push(to) } label: { BigTitle(headline, wide: wide).contentShape(Rectangle()) }.buttonStyle(.plain).accessibilityHint("Opens what this is about")
                        } else { BigTitle(headline, wide: wide) }
                        listen(headline, first, now)
                    }
                    let said = under(coming, now)
                    if !said.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(Array(said.enumerated()), id: \.offset) { _, t in Text(t).font(Theme.Pic.plain).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true) }
                        }
                        .frame(maxWidth: 760, alignment: .leading).textSelection(.enabled)
                    }
                    if coming.isEmpty, Demo.isOn || CalendarReminders.shared.hasCalendarAccess {
                        Text(todays.isEmpty ? "No meetings today." : "No more meetings today.").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
                    }
                }
                if wide { columns(plan, coming, lines, now) } else {
                    if !coming.isEmpty { dayCard(plan, now) }
                    if !plan.anyTime.isEmpty { anyTime(plan, now) }
                    others
                    if !lines.isEmpty, plan.isEmpty || coming.isEmpty { projectLines(lines) }
                    explain
                    handled(now)
                }
            }
            .padding(.horizontal, wide ? 28 : 18).padding(.top, wide ? 16 : 12).padding(.bottom, wide ? 24 : 14)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// iPad and Mac: the day on the left, everything else beside it.
    private func columns(_ plan: TodayPlan.Day, _ coming: [UpcomingMeeting], _ lines: [ProjectStatus], _ now: Date) -> some View {
        HStack(alignment: .top, spacing: 18) {
            VStack(spacing: 16) {
                if plan.isEmpty { ended(now, more: !coming.isEmpty).glassCard() }
                if !coming.isEmpty { dayCard(plan, now) } else if !plan.anyTime.isEmpty { anyTime(plan, now) }
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
            VStack(spacing: 16) {
                if !coming.isEmpty, !plan.anyTime.isEmpty { anyTime(plan, now) }
                others
                if !lines.isEmpty { projectLines(lines) }
                explain
                handled(now)
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
    }

    /// Ticked, done or put off since the brief was worked out.
    private func hidden(_ l: MeetingBrief.Line, _ b: MeetingBrief, _ left: Set<String>) -> Bool {
        if left.contains(Self.lineID(l, b)) { return true }
        guard l.id.hasPrefix("own-") else {
            if store.wasAsked(l, b) || store.askedEarlier(l, b) != nil { return true }
            return store.gap(for: l.text, b).map { left.contains(TodayTalk.questionID($0.text, $0.page.name)) } ?? false
        }
        let id = String(l.id.dropFirst(4))
        if left.contains("a-" + id) { return true }
        guard let a = UUID(uuidString: id) else { return false }
        return !store.keptMeetings.contains { $0.actions?.contains { $0.id == a && !$0.done && !$0.isDismissed } == true }
    }
    private static func lineID(_ l: MeetingBrief.Line, _ b: MeetingBrief) -> String { "l-" + b.id + l.id }

    // MARK: The day: meetings down a line, and what each one needs under it (0.31)

    /// The open item: the one the user opened while it's still there, else the first with buttons.
    private func opened(_ plan: TodayPlan.Day) -> String? {
        let rows = plan.stops.flatMap(\.rows)
        if openID == Self.folded { return nil }
        if let o = openID, rows.contains(where: { $0.id == o }) || plan.anyTime.contains(where: { $0.id == o }) { return o }
        for r in rows { if case .card(let c, _) = r { return c.id } }
        return plan.anyTime.first?.id
    }

    private func toggle(_ id: String, _ isOpen: Bool) {
        voice.stopSpeaking()
        withAnimation(.easeOut(duration: 0.2)) { openID = isOpen ? Self.folded : id; answering = nil; saying = nil }
    }

    private func dayCard(_ plan: TodayPlan.Day, _ now: Date) -> some View {
        let first = large ? 1 : wide ? 4 : 3
        let few = showMeetings ? plan.stops : Array(plan.stops.prefix(first))
        let rest = plan.stops.dropFirst(first), things = rest.reduce(0) { $0 + $1.rows.count }
        let open = opened(plan)
        return VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(few.enumerated()), id: \.element.id) { i, s in
                    if i > 0 { hair }
                    stopRow(s.meeting, next: i == 0, now)
                    stopThings(s, i, open, now)
                }
            }
            .padding(.leading, 27)
            .background(alignment: .leading) { DayRail().frame(width: 14) }
            if plan.stops.count > first {
                hair
                fold(showMeetings ? "Show fewer" : "\(rest.count) more today" + (things == 0 ? "" : things == 1 ? ", 1 thing to bring" : ", \(things) things to bring"), open: showMeetings) { showMeetings.toggle() }
            }
        }
        .padding(.vertical, -6)
        .glassCard()
    }

    private var hair: some View { Rectangle().fill(Theme.hairline).frame(height: 1) }

    private func stopRow(_ m: UpcomingMeeting, next: Bool, _ now: Date) -> some View {
        let on = m.start <= now
        let layout = large ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: 10))
        let words = layout {
            Text(on ? "Now" : m.start.clock).font(Theme.Pic.time).foregroundStyle(Theme.link).lineLimit(1).fixedSize().frame(minWidth: 50, alignment: .leading)
            Text(m.title).font(Theme.Pic.meet).foregroundStyle(Theme.ink).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
        }
        let row = large ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 10))
        return Group {
            if next {
                row {
                    words.accessibilityElement(children: .combine).accessibilityLabel(on ? "\(m.title), started at \(m.start.clock)" : "\(m.start.clock), \(m.title)").accessibilityAddTraits(.isHeader)
                    Button(on ? "Open brief" : "Get ready") { self.open(m) }.buttonStyle(SmallButtonStyle(primary: false, compact: true)).fixedSize().accessibilityHint("Opens the brief for \(m.title)")
                }
            } else {
                Button { self.open(m) } label: {
                    HStack(spacing: 10) {
                        words
                        Image(systemName: "chevron.right").font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.inkSecondary).accessibilityHidden(true)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityHint("Opens the brief for this meeting")
            }
        }
        .padding(.vertical, large ? 8 : 2).frame(minHeight: 50)
        .overlay(alignment: .leading) { DayMark(on: on).offset(x: -31) }
    }

    private func open(_ m: UpcomingMeeting) { push(.ready(MeetingBrief.id(m.title, m.start))) }

    @ViewBuilder private func stopThings(_ s: TodayPlan.Stop, _ i: Int, _ open: String?, _ now: Date) -> some View {
        let most = TodayPlan.most(i), more = s.rows.count - most
        ForEach(s.rows.prefix(most)) { r in
            hair
            switch r {
            case .card(let c, let who): item(c, who, open == c.id, now)
            case .ask(let l): askRow(l, s, open == l.id)
            case .owed(let l): owedRow(l)
            }
        }
        if more > 0 {
            hair
            Button { self.open(s.meeting) } label: {
                Text(more == 1 ? "1 more in the brief" : "\(more) more in the brief").font(Theme.Pic.button).foregroundStyle(Theme.link).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    /// What the user chose not to follow, in one line (0.37).
    @ViewBuilder private var others: some View {
        let list = store.notFollowed
        if !list.isEmpty {
            let on = Dictionary(grouping: list.compactMap { $0.item.projects(in: $0.meeting).first }) { $0 }.sorted { $0.value.count != $1.value.count ? $0.value.count > $1.value.count : $0.key < $1.key }.prefix(2).map(\.key)
            Button { push(.notFollowed) } label: {
                PicRow(title: "\(list.count) more you don\u{2019}t follow", detail: on.isEmpty ? "" : "Mostly \(NextStep.list(on))") { EmptyView() } end: {
                    Image(systemName: "chevron.right").font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.inkSecondary).accessibilityHidden(true)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain).glassCard()
        }
    }

    private func anyTime(_ plan: TodayPlan.Day, _ now: Date) -> some View {
        let list = plan.anyTime, few = showAny || list.count <= 4 ? list : Array(list.prefix(4))
        let open = opened(plan)
        return VStack(alignment: .leading, spacing: 0) {
            PicLabel(plan.stops.isEmpty ? "\(list.count) WAITING ON YOU" : "ANY TIME").padding(.bottom, 7)
            ForEach(few) { c in
                hair
                item(c, nil, open == c.id, now)
            }
            if list.count > 4 {
                hair
                fold(showAny ? "Show fewer" : "\(list.count - 4) more", open: showAny) { showAny.toggle() }.padding(.bottom, -8)
            }
        }
        .glassCard()
    }

    /// One thing: a line, or open with its answers.
    @ViewBuilder private func item(_ c: TodayCard, _ who: String?, _ isOpen: Bool, _ now: Date) -> some View {
        let t = said(c, who, open: isOpen)
        if isOpen {
            VStack(alignment: .leading, spacing: 5) { cardBody(c, t, now) }.padding(.top, 11).padding(.bottom, 14)
        } else {
            Button { toggle(c.id, false) } label: { line(t.0, t.1, warn: isLate(c), arrow: true) }.buttonStyle(.plain).accessibilityHint("Shows the answers").accessibilityValue("Folded")
        }
    }

    private func isLate(_ c: TodayCard) -> Bool { if case .topic(let t) = c, case .theirs = t.kind { return true } else { return false } }

    private func line(_ title: String, _ under: String, warn: Bool = false, arrow: Bool = false) -> some View {
        HStack(spacing: 11) {
            VStack(alignment: .leading, spacing: 0) {
                Text(title).font(Theme.Pic.text).foregroundStyle(Theme.ink)
                if !under.isEmpty { Text(under).font(warn ? Theme.Pic.subStrong : Theme.Pic.sub).foregroundStyle(warn ? Theme.warning : Theme.inkSecondary) }
            }
            .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
            if arrow { Image(systemName: "chevron.down").font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.inkSecondary).accessibilityHidden(true) }
        }
        .padding(.vertical, 5).frame(minHeight: 52).contentShape(Rectangle())
    }

    /// A question for this meeting: the box ticks it, the words open its other answers.
    @ViewBuilder private func askRow(_ l: MeetingBrief.Line, _ s: TodayPlan.Stop, _ isOpen: Bool) -> some View {
        if let b = briefs[s.id] {
            let g = store.gap(for: l.text, b)
            let t = TodayTalk.Topic(id: l.id, kind: .question(text: g?.text ?? l.text, project: g?.page.name ?? "", meeting: s.meeting.title), subject: l.text, say: l.text, why: "", source: "For \(s.meeting.title)")
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 11) {
                    tickBox("Asked: \(l.text)") { tickAsk(l, b, g) }
                    Button { toggle(l.id, isOpen) } label: { line("Ask: \(Tell.lower(l.text))", l.who.map { "\($0) can answer" } ?? l.detail) }.buttonStyle(.plain)
                        .accessibilityHint(isOpen ? "Folds its answers" : "Shows the answers")
                }
                if isOpen {
                    VStack(alignment: .leading, spacing: 5) {
                        if answering == l.id { answerBox(t) } else if saying == l.id { sayRow { send($0, t) } } else {
                            FlowButtons {
                                reply("Asked", first: true) { tickAsk(l, b, g) }
                                if g != nil { reply("I know it") { answering = l.id } }
                                reply("Tomorrow") { log.leave(Self.lineID(l, b), "For tomorrow: \(l.text)") }
                                reply("Say it your way") { saying = l.id; typing = true }
                            }
                        }
                    }
                    .padding(.bottom, 14)
                }
            }
        }
    }

    private func tickAsk(_ l: MeetingBrief.Line, _ b: MeetingBrief, _ g: (page: ProjectStatus, text: String)?) {
        if let g { asked(l, b, g.text, g.page.name) } else { log.did("Asked: \(l.text)") { store.setAsked(l, b, true) } }
    }

    private func owedRow(_ l: MeetingBrief.Line) -> some View {
        HStack(spacing: 11) {
            tickBox("Done: \(l.text)") { finish(l) }
            line(l.mine ? MeetingBrief.owe(l) : l.who.map { "\($0) owes you \(Tell.lower(Tell.thing(l.text)))" } ?? l.text, l.when, warn: l.late).accessibilityElement(children: .combine)
        }
    }

    /// What the headline is about: the project in doubt, or the meeting that just ended (0.33).
    private func opens(_ headline: String, _ now: Date) -> DeskRoute? {
        if let p = store.products.first(where: { ($0.level == .atRisk || $0.level == .offTrack) && headline.contains($0.name) }) { return .project(p.name) }
        guard headline == TodayTalk.justEnded(store.keptMeetings, now: now) else { return nil }
        return store.keptMeetings.filter { $0.summary != nil && $0.endedAt != nil && headline.hasPrefix($0.title) }.max { $0.startedAt < $1.startedAt }.map { .meeting($0.id) }
    }

    /// The few sentences under the headline (0.48).
    private func under(_ coming: [UpcomingMeeting], _ now: Date) -> [String] {
        let about = TodayTalk.inDoubt(store.products, place: { store.place(of: $0.name) })?.id
        let followed = store.productsInOrder.filter { $0.id == about || store.follow.level($0.name) != .nothing }
        return TodayTalk.brief(followed, why: { StatusReport.say($0, signals: store.statusSignals($0)) }, meetings: coming.filter { $0.start > now }.map { (title: $0.title, start: $0.start) }, now: now, place: { store.place(of: $0.name) })
    }

    /// The round play button: the morning out loud while it's morning, else this page read aloud.
    private func listen(_ headline: String, _ card: TodayCard?, _ now: Date) -> some View {
        let morning = !store.projects.isEmpty && (Calendar.current.component(.hour, from: now) < 13 || store.morningShow() != nil)
        return Button {
            if voice.phase == .speaking { voice.stopSpeaking() }
            else if morning { push(.morning) }
            else {
                var said = headline
                for t in under(CalendarReminders.shared.todaysMeetings(now: now).filter { $0.start > now }, now) { said += " " + t }
                if case .topic(let t)? = card { said += " " + t.say }
                voice.say(said)
            }
        } label: {
            Group {
                if voice.phase == .speaking { Image(systemName: "stop.fill").font(Theme.icon).foregroundStyle(Theme.link) } else { Pic(.play, 20, color: Theme.link) }
            }
            .frame(width: 50, height: 50).overlay(Circle().strokeBorder(Theme.outline, lineWidth: 1.5)).contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(voice.phase == .speaking ? "Stop" : morning ? "Your morning, out loud" : "Listen")
    }

    @ViewBuilder private func cardBody(_ c: TodayCard, _ w: (String, String), _ now: Date) -> some View {
        switch c {
        case .mismatch(let m):
            WhyPill(text: "\(m.project) is your #\(m.place)")
            words(c, w).onAppear { store.shown(m) }
            FlowButtons {
                if let r = m.risk { Button("Give it to someone") { giving = Giving(item: r, project: m.project) }.buttonStyle(SmallButtonStyle(primary: true, compact: true)) }
                else { Button("Look") { push(.project(m.project)) }.buttonStyle(SmallButtonStyle(primary: true, compact: true)) }
                reply("It\u{2019}s fine") { store.settleOrder(m.id, label: "It\u{2019}s fine: \(m.project)") }
            }
            .padding(.top, 4)
        case .topic(let t):
            if !t.pill.isEmpty { WhyPill(text: t.pill) }
            HStack(alignment: .top, spacing: 10) {
                words(c, w, warn: isLate(c))
                // What a press and hold did, in sight.
                Menu { more(t) } label: {
                    Image(systemName: "ellipsis").font(Theme.icon).foregroundStyle(Theme.inkSecondary).frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain).padding(.top, -12).padding(.trailing, -10).accessibilityLabel("More about \(t.subject)")
            }
            if answering == t.id { answerBox(t) } else if saying == t.id { sayRow { send($0, t) } } else { FlowButtons { options(t, now) }.padding(.top, 4) }
        case .followUp: FollowUpToday(wide: wide, push: push)
        case .names: NewProjectNames()
        case .prompts: InboxPrompts()
        case .key: opener(c, w, "Add it") { settings() }
        case .tell: opener(c, w, "Tell them") { push(.tellLater) }
        case .name:
            words(c, w)
            TextField("First and last name", text: $typedName).textFieldStyle(.plain).font(Theme.Pic.plain).nameContent().submitLabel(.done).onSubmit(saveName)
                .padding(.horizontal, 15).frame(minHeight: 52)
                .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).strokeBorder(Theme.outline, lineWidth: 1.5)).padding(.top, 4)
            FlowButtons {
                Button("Save", action: saveName).buttonStyle(SmallButtonStyle(primary: true, compact: true)).disabled(typedName.trimmingCharacters(in: .whitespaces).isEmpty)
                reply("Not now") { UserDefaults.standard.set(true, forKey: "nameAside"); starters += 1 }
            }
            .padding(.top, 4)
        case .remind:
            words(c, w)
            FlowButtons {
                Button("Turn on") { turnOnReminders() }.buttonStyle(SmallButtonStyle(primary: true, compact: true))
                reply("Not now") { Starters.done("remind"); starters += 1 }
            }
            .padding(.top, 4)
        case .terms:
            words(c, w)
            FlowButtons {
                Button("Add them") { addTerms = true }.buttonStyle(SmallButtonStyle(primary: true, compact: true))
                reply("Not now") { Starters.done("terms"); starters += 1 }
            }
            .padding(.top, 4)
        case .settle: opener(c, w, "Look") { push(.settle) }
        case .checks: opener(c, w, "Start") { push(.checks) }
        case .triage: opener(c, w, "Start") { push(.triage) }
        case .quiet: opener(c, w, "Look") { push(.quiet) }
        case .rest: opener(c, w, "Look") { push(.inbox) }
        case .started: opener(c, w, "Look") { push(.started) }
        case .report(let id, _): opener(c, w, "Write it") { push(.report(id)) }
        case .jiraFixes: opener(c, w, "Look") { push(.jiraReview) }
        case .sprintStart:
            words(c, w)
            FlowButtons {
                Button("Keep it") { store.keepSprint(); starters += 1 }.buttonStyle(SmallButtonStyle(primary: true, compact: true))
                Button("Bring in a newer export") { push(.sprintReports) }.buttonStyle(SmallButtonStyle(primary: false, compact: true))
                reply("Not this time") { store.skipSprint(start: true); starters += 1 }
            }
            .padding(.top, 4)
        case .sprintEnd:
            words(c, w)
            FlowButtons {
                Button("Open the reports") { push(.sprintReports) }.buttonStyle(SmallButtonStyle(primary: true, compact: true))
                reply("Not this time") { store.skipSprint(start: false); starters += 1 }
            }
            .padding(.top, 4)
        }
    }

    private func saveName() {
        let n = typedName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !n.isEmpty else { return }
        store.nameYou(n)
        starters += 1
    }

    private func turnOnReminders() {
        Task {
            if await CalendarReminders.shared.requestAccess() { CalendarReminders.isOn = true; await CalendarReminders.shared.reschedule() }
            Starters.done("remind")
            starters += 1
        }
    }

    private func words(_ c: TodayCard, _ w: (String, String), warn: Bool = false) -> some View {
        Button { toggle(c.id, true) } label: {
            VStack(alignment: .leading, spacing: 5) {
                Text(w.0).font(Theme.Pic.item).tight(1.2).foregroundStyle(Theme.ink)
                if !w.1.isEmpty { Text(w.1).font(warn ? Theme.Pic.subStrong : Theme.Pic.sub).foregroundStyle(warn ? Theme.warning : Theme.inkSecondary) }
            }
            .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityAddTraits(.isHeader).accessibilityHint("Folds it")
    }

    @ViewBuilder private func opener(_ c: TodayCard, _ w: (String, String), _ go: String, _ action: @escaping () -> Void) -> some View {
        words(c, w)
        FlowButtons {
            Button(go, action: action).buttonStyle(SmallButtonStyle(primary: true, compact: true))
            if c != .key { reply("Tomorrow") { log.leave(c.id, "For tomorrow: \(w.0)") } }
        }
        .padding(.top, 4)
    }

    /// The words of a thing under its meeting: who's coming, first.
    private func said(_ c: TodayCard, _ who: String?, open: Bool) -> (String, String) {
        let w = said(c)
        guard case .topic(let t) = c, let who else { return w }
        if case .theirs(let mid, let aid, _) = t.kind, let m = store.meeting(mid), let a = m.actions?.first(where: { $0.id == aid }) {
            let due = ActionDue.date(from: a.due, meetingDate: m.startedAt).map { "It was due \(TodayTalk.near($0, Date()))" } ?? "Late"
            return (open ? w.0 : "\(who) owes you \(Tell.lower(Tell.thing(a.text)))", "\(due). \(who)\u{2019}s coming")
        }
        return (w.0, "\(who)\u{2019}s coming. \(w.1)")
    }

    /// A card's question and the line under it, on the card and in the list of all of them.
    private func said(_ c: TodayCard) -> (String, String) {
        switch c {
        case .topic(let t): return (t.ask.isEmpty ? t.say : t.ask, t.under)
        case .key: return ("Add your AI key?", "For briefs, summaries and answers")
        case .tell(let who):
            let one = who.count == 1
            return (one ? "Tell \(Tell.first(who[0]))?" : "Tell \(who.count) people?", one ? "Something of theirs changed" : NextStep.list(who.prefix(4).map(Tell.first)))
        case .name: return ("What\u{2019}s your name?", "So Jonas knows which actions are yours, and when someone says your name.")
        case .remind: return ("Remind you before meetings?", "A tap starts it with the meeting\u{2019}s name")
        case .terms: return ("Add your team\u{2019}s words?", "So briefs get your acronyms right")
        case .followUp: return ("A follow-up is ready to send", "Something went quiet")
        case .names: return ("Is this a new project?", "A name came up in a meeting")
        case .mismatch(let m): return (m.title, m.detail)
        case .prompts: return ("A question about your projects", "Something doesn\u{2019}t match, or nobody has it")
        case .settle(let names): return ("Is this right?", "Changes on " + NextStep.list(Array(names.prefix(3))))
        case .checks(let n): return (n == 1 ? "One quick check?" : "\(n) quick checks?", "So what Jonas knows stays true")
        case .triage(let n): return ("Sort \(n == 1 ? "1 new Jira item" : "\(n) new Jira items")?", "Each comes with a suggested priority")
        case .quiet(let n): return ("\(n == 1 ? "1 thing" : "\(n) things") went quiet", "Nobody has mentioned \(n == 1 ? "it" : "them") for a while")
        case .rest(let n): return ("\(n) to look over", "Ideas, other people's actions and dates")
        case .started(let n): return (StartedPage.title(n), "Written and waiting for you. Nothing has been sent")
        case .jiraFixes(let t, let m): return (t.count == 1 ? t[0] : "\(t.count) things in Jira are out of step", "\(m) changed \(t.count == 1 ? "it" : "them"). The fix is written")
        case .sprintStart(let n, let count, let projects): return ("Keep the starting list for \(n)?", "\(count) tickets in Jira, across \(projects) \(projects == 1 ? "project" : "projects"). I need it to say later what was planned")
        case .sprintEnd(let n, let old): return ("\(n) is ending. Draft its reports?", old > 1 ? "Bring in a fresh export first. Mine is \(old) days old" : "One for each project")
        case .report(_, let t): return (t, "Your report is due. It\u{2019}s written when you open it")
        }
    }

    /// Everything else a card could do before, held under the card and in VoiceOver's actions.
    @ViewBuilder private func more(_ t: TodayTalk.Topic) -> some View {
        if case .mine = t.kind { Button("Not today") { log.leave(t.id, "For tomorrow: \(t.subject)") } }
        if case .theirs(let mid, let aid, let owner) = t.kind, let item = store.meeting(mid)?.actions?.first(where: { $0.id == aid }) {
            Button("Have Jonas write to \(MeetingBrief.first(owner))") { chatting = Target(item: item, meetingID: mid, start: "Draft a short, friendly email to \(owner) asking how this is going and whether anything is in the way.") }
        }
        Button("Say it your way") { saying = t.id; typing = true }
        Section("\(t.why) \(t.source)") { Button("Read it to me") { voice.say(t.say) } }
    }

    /// "Next meeting Tuesday, 9:00.", when today has none left.
    private func nextMeeting(_ now: Date) -> String? {
        CalendarReminders.shared.meetings(from: now, to: now.addingTimeInterval(7 * 86_400)).first { $0.start > now }.map { "Next meeting \($0.start.formatted(.dateTime.weekday(.wide))), \($0.start.clock)." }
    }

    /// Nothing left: said once, with what's still true.
    private func ended(_ now: Date, more: Bool) -> some View {
        let open = store.risksWithNobody
        let back = log.shown(now).contains(where: \.aside) || Calendar.current.isDateInWeekend(now)
        let under = [open == 0 ? nil : open == 1 ? "1 risk has nobody." : "\(open) risks have nobody.", back && !more ? "Back \(TodayTalk.nextWorkday(after: now).name)." : nil, more ? nil : nextMeeting(now)].compactMap { $0 }.joined(separator: " ")
        return VStack(spacing: 16) {
            PicTick()
            Text("Nothing waiting on you").font(Theme.Pic.big).tracking(-0.47).tight(1.12).foregroundStyle(Theme.ink).multilineTextAlignment(.center)
            if !under.isEmpty { Text(under).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).multilineTextAlignment(.center) }
        }
        .frame(maxWidth: .infinity).padding(.top, 22)
        .accessibilityElement(children: .combine)
    }

    /// What was settled or put aside today: one quiet line, opened to undo any of it all day (0.31).
    @ViewBuilder private func handled(_ now: Date) -> some View {
        let list = log.shown(now)
        if !list.isEmpty {
            VStack(spacing: 0) {
                fold(log.words, open: showHandled) { showHandled.toggle() }
                if showHandled { ForEach(list) { handledRow($0) } }
            }
        }
    }

    private func handledRow(_ line: TodayLog.Line) -> some View {
        let layout = large ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0)) : AnyLayout(HStackLayout(spacing: 10))
        return VStack(spacing: 0) {
            Rectangle().fill(Theme.hairline).frame(height: 1)
            layout {
                Text(line.text).font(Theme.Pic.soft).foregroundStyle(Theme.inkSecondary).frame(maxWidth: .infinity, alignment: .leading)
                if log.canUndo(line, in: store) {
                    Button("Undo") { log.undo(line, in: store) }
                        .font(Theme.Pic.button).foregroundStyle(Theme.link).buttonStyle(.plain).frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                        .accessibilityLabel("Undo: \(line.text)")
                }
            }
            .frame(minHeight: 45)
        }
    }

    /// Words with a small arrow that open what's under them.
    private func fold(_ words: String, open: Bool, _ toggle: @escaping () -> Void) -> some View {
        Button { withAnimation(.easeOut(duration: 0.2)) { toggle() } } label: {
            HStack(spacing: 6) {
                Text(words).font(Theme.Pic.button).multilineTextAlignment(.center)
                Image(systemName: open ? "chevron.up" : "chevron.down").font(Theme.caption.weight(.semibold)).accessibilityHidden(true)
            }
            .foregroundStyle(Theme.inkSecondary).frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(open ? "Open" : "Folded")
    }

    // MARK: The next meeting and the projects

    private func asked(_ l: MeetingBrief.Line, _ b: MeetingBrief, _ q: String, _ project: String) {
        let was = store.project(named: project)?.gapState(q)
        log.did("Asked: \(q)", back: .question(text: q, project: project, was: was, now: .asked)) { store.setAsked(l, b, true) }
    }

    private func tickBox(_ label: String, _ act: @escaping () -> Void) -> some View {
        Button(action: act) { PicBox().padding(10).contentShape(Rectangle()) }.buttonStyle(.plain).padding(-10).accessibilityLabel(label)
    }
    private func finish(_ l: MeetingBrief.Line) {
        guard let id = UUID(uuidString: String(l.id.dropFirst(4))), let m = store.keptMeetings.first(where: { $0.actions?.contains { $0.id == id } == true }) else { return }
        TubeDrums.play(.done)
        log.did("Done: \(l.text)", back: .done(meeting: m.id, action: id)) { store.setAction(meetingID: m.id, actionID: id, done: true) }
    }

    /// Explain my work until it's been done once (0.32); then one question when a new name keeps coming up.
    @ViewBuilder private var explain: some View {
        if !UserDefaults.standard.bool(forKey: MeetingStore.workDoneKey), !store.keptMeetings.isEmpty {
            Button { push(.explain) } label: {
                PicRow(title: "Explain my work", detail: "So Jonas knows who does what") { EmptyView() } end: { Image(systemName: "chevron.right").font(Theme.caption).foregroundStyle(Theme.inkSecondary).accessibilityHidden(true) }
                    .glassCard().contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        } else if let n = store.newWorkName {
            VStack(alignment: .leading, spacing: 10) {
                PicRow("Which team is \(n.name) on?", "In \(n.meetings) meetings this month")
                FlowButtons {
                    ForEach(store.knowHow.areas.prefix(3)) { a in
                        Button(a.name) { store.apply([.team(n.name, a.name, leads: false)], to: store.myWork()) }.buttonStyle(SmallButtonStyle(primary: false, compact: true))
                    }
                    Button("None of them") { store.workAside = store.workAside.union(["team:" + KnowHow.plain(n.name)]) }.buttonStyle(SmallButtonStyle(primary: false, compact: true))
                }
            }
            .glassCard()
        }
    }

    private func projectLines(_ list: [ProjectStatus]) -> some View {
        VStack(alignment: .leading, spacing: wide ? 14 : 10) {
            ForEach(list) { p in
                Button { push(.project(p.name)) } label: { MiniLine(name: p.name, level: p.level, line: store.line(for: p.name), place: store.place(of: p.name)).frame(maxWidth: wide ? 520 : 300, alignment: .leading) }.buttonStyle(.plain)
            }
        }
        .padding(.horizontal, wide ? 6 : 0).padding(.vertical, wide ? 4 : 0)
        .glassCard()
    }

    // MARK: Answers

    @ViewBuilder private func options(_ t: TodayTalk.Topic, _ now: Date) -> some View {
        switch t.kind {
        case .mine(let mid, let aid):
            if let m = store.meeting(mid), let item = m.actions?.first(where: { $0.id == aid }) {
                let next = TodayTalk.nextMove(due: ActionDue.date(from: item.due, meetingDate: m.startedAt), now: now)
                reply(t.yes, first: true) { done(t, mid, aid) }
                if NextStep.needsMeeting(item.text) { reply("Schedule it") { scheduling = Target(item: item, meetingID: mid) } }
                else if t.yes == "Yes, it went" { reply("Write it") { chatting = Target(item: item, meetingID: mid, start: "Draft the email for this.") } }
                else { reply("Help me") { chatting = Target(item: item, meetingID: mid, start: "Help me get this done. If it needs an email, draft it.") } }
                let day = TodayTalk.near(next.until.addingTimeInterval(86_400), now)
                reply(day.prefix(1).uppercased() + day.dropFirst()) {
                    log.did("For \(next.name): \(t.subject)", leaving: (t.id, next.until), back: .due(meeting: mid, action: aid, was: item.due, now: next.due)) {
                        store.updateAction(meetingID: mid, actionID: aid, label: "Moved to \(next.name)") { $0.due = next.due }
                    }
                }
            }
        case .theirs(let mid, let aid, let owner):
            if let item = store.meeting(mid)?.actions?.first(where: { $0.id == aid }) {
                reply(t.yes, first: true) { done(t, mid, aid) }
                reply("Ask \(MeetingBrief.first(owner))") {
                    let m = store.meeting(mid)
                    UndoCenter.shared.telling = .status(item.text, who: owner, project: item.project ?? m?.title ?? "", due: m.flatMap { ActionDue.date(from: item.due, meetingDate: $0.startedAt) })
                }
                reply("Tomorrow") { log.leave(t.id, "For tomorrow: \(t.subject)") }
            }
        case .question(_, _, let meeting):
            reply(t.yes, first: true) { log.leave(t.id, "To ask in \(meeting): \(t.subject)") }
            reply("I know it") { answering = t.id }
            reply("Tomorrow") { log.leave(t.id, "For tomorrow: \(t.subject)") }
        }
    }

    private func reply(_ title: some StringProtocol, first: Bool = false, _ action: @escaping () -> Void) -> some View {
        Button(String(title)) { voice.stopSpeaking(); withAnimation(.easeOut(duration: 0.2)) { action() } }
            .buttonStyle(SmallButtonStyle(primary: first, compact: true, tight: true))
    }

    private func done(_ t: TodayTalk.Topic, _ mid: UUID, _ aid: UUID) {
        TubeDrums.play(.done)
        log.did("Done: \(t.subject)", back: .done(meeting: mid, action: aid)) { store.setAction(meetingID: mid, actionID: aid, done: true) }
    }

    @ViewBuilder private func answerBox(_ t: TodayTalk.Topic) -> some View {
        TextField("The answer", text: Binding(get: { answer }, set: { answer = $0 }), axis: .vertical)
            .lineLimit(1...4).padding(12)
            .background(RoundedRectangle(cornerRadius: Theme.Radius.control).fill(Theme.surface))
            .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control).stroke(Theme.hairline, lineWidth: 0.5))
        FlowButtons {
            Button("Save the answer") {
                guard case .question(let text, let project, _) = t.kind else { return }
                let said = answer.trimmingCharacters(in: .whitespacesAndNewlines)
                log.did("Answered: \(text)", back: .question(text: text, project: project, was: store.project(named: project)?.gapState(text), now: .answered)) { store.setGap(text, .answered, answer: said, in: project) }
                answer = ""
                answering = nil
            }
            .buttonStyle(SmallButtonStyle(primary: true))
            .disabled(answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            Button("Cancel") { answer = ""; answering = nil }.buttonStyle(SmallButtonStyle(primary: false))
        }
    }

    // MARK: Say it your way

    private func sayRow(_ send: @escaping (String) -> Void) -> some View {
        VStack(spacing: 0) {
            VoiceStatus(voice: voice)
            HStack(spacing: 8) {
                TextField("Or say it your way", text: Binding(get: { draft }, set: { draft = $0 }), axis: .vertical)
                    .lineLimit(1...4).focused($typing).submitLabel(.send)
                    .returnSends(Binding(get: { draft }, set: { draft = $0 })) { send(draft) }
                    .padding(.horizontal, 14).padding(.vertical, 12)
                    .background(RoundedRectangle(cornerRadius: Theme.Radius.control).fill(Theme.surfaceRaised))
                    .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control).stroke(Theme.hairline, lineWidth: 0.5))
                if draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    TalkButton(voice: voice, terms: { store.projects.map(\.name) + store.people.map(\.name) + store.glossary.map(\.term) },
                               send: { send($0) })
                } else {
                    Button { send(draft) } label: {
                        Image(systemName: "arrow.up").font(Theme.iconLarge).foregroundStyle(Theme.onAccent)
                            .frame(width: 48, height: 48).background(Circle().fill(Theme.accent)).platinumRailCircle()
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Send")
                }
            }
        }
    }

    private func send(_ text: String, _ topic: TodayTalk.Topic?) {
        let said = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !said.isEmpty else { return }
        draft = ""
        typing = false
        saying = nil
        voice.cancel()
        ask(TodayTalk.question(said, about: topic))
    }
}

/// The dotted line the day's meetings sit on.
private struct DayRail: View {
    var body: some View {
        Canvas { c, size in
            var p = Path(); p.move(to: CGPoint(x: 7, y: 25)); p.addLine(to: CGPoint(x: 7, y: max(size.height - 12, 26)))
            c.stroke(p, with: .color(Theme.inkFaint), style: StrokeStyle(lineWidth: 3, lineCap: .round, dash: [0.5, 7]))
        }
        .accessibilityHidden(true)
    }
}

/// A meeting on that line: a diamond ahead, a dot for the one that's on, as on a project's line.
private struct DayMark: View {
    let on: Bool
    var body: some View {
        Canvas { c, size in
            let m = CGPoint(x: size.width / 2, y: size.height / 2)
            func dot(_ r: CGFloat, _ color: Color) { c.fill(Path(ellipseIn: CGRect(x: m.x - r, y: m.y - r, width: r * 2, height: r * 2)), with: .color(color)) }
            if on { dot(11, Theme.line.opacity(0.2)); dot(7, Theme.line); return }
            var d = Path(); d.move(to: CGPoint(x: m.x, y: m.y - 9)); d.addLine(to: CGPoint(x: m.x + 9, y: m.y)); d.addLine(to: CGPoint(x: m.x, y: m.y + 9)); d.addLine(to: CGPoint(x: m.x - 9, y: m.y)); d.closeSubpath()
            c.fill(d, with: .color(Theme.surface))
            c.stroke(d, with: .color(Theme.line), lineWidth: 3)
        }
        .frame(width: 22, height: 24)
        .accessibilityHidden(true)
    }
}

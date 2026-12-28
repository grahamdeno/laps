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
            return TodayTalk.Ahead(title: u.title, start: u.start, project: page.name, questions: page.openGaps)
        }
    }

    func todayTopics(now: Date, left: Set<String>) -> [TodayTalk.Topic] {
        let r = RankedActions(store: self, mineOnly: false)
        // Already handed off by email: Under way in the Inbox follows it.
        let handed = Set(handoffs.map(\.id))
        let actions = r.list.compactMap { r.rows[$0] }.filter { !handed.contains($0.id) }.map {
            TodayTalk.Action(item: $0.item, meetingID: $0.meeting.id, meetingTitle: $0.meeting.title, meetingDate: $0.meeting.startedAt,
                             due: $0.input.due, reason: ActionRank.reason($0.input, now: now))
        }
        return TodayTalk.topics(actions: actions, ahead: todayAhead(now: now), left: left, now: now)
    }

    func todayOpening(now: Date) -> String {
        TodayTalk.opening(projects: projects, just: TodayTalk.justEnded(keptMeetings, now: now), why: { p in
            StatusReport.reason(p, signals: self.statusSignals(p))
        }, now: now)
    }
}

/// What waits on Today, one card at a time, with one count and a true end (0.31).
enum TodayCard: Identifiable, Equatable {
    case key, tell([String]), remind, terms, followUp, topic(TodayTalk.Topic), names, prompts, settle([String]), checks(Int), triage(Int), quiet(Int), rest(Int)
    var id: String {
        switch self {
        case .key: return "c-key"
        case .tell: return "c-tell"
        case .remind: return "c-remind"
        case .terms: return "c-terms"
        case .followUp: return "c-followup"
        case .topic(let t): return t.id
        case .names: return "c-names"
        case .prompts: return "c-prompts"
        case .settle: return "c-settle"
        case .checks: return "c-checks"
        case .triage: return "c-triage"
        case .quiet: return "c-quiet"
        case .rest: return "c-rest"
        }
    }
}

extension MeetingStore {
    /// Everything waiting on the user, what matters most first. `triage`: new Jira items to sort, worked out by the page.
    func todayStack(now: Date, hasKey: Bool, triage: Int) -> [TodayCard] {
        let left = TodayLog.shared.left(now)
        let quietAll = FollowUps.shared.items
        // One with a follow-up already written is on that card.
        let written = quietAll.filter { FollowUps.ready($0, self) != nil }
        var out = todayTopics(now: now, left: left.union(written.map { "a-" + $0.id })).map(TodayCard.topic)
        // One that's already a card of its own isn't counted again.
        let cards = Set(out.map(\.id)), quiet = quietAll.filter { !cards.contains("a-" + $0.id) && !left.contains("a-" + $0.id) }
        let untold = TellLater.shared.people.map(\.who)
        if !untold.isEmpty { out.insert(.tell(untold), at: 0) }
        if !hasKey, !Demo.isOn { out.insert(.key, at: 0) }
        out += Starters.cards(self)
        if written.contains(where: { !left.contains("f-" + $0.id) }) { out.append(.followUp) }
        if !newProjectNames.isEmpty { out.append(.names) }
        let answered = UserDefaults.standard.string(forKey: "inviteChecksDone") ?? ""
        if !notesThatDiffer.isEmpty || InviteCheck.today(self).contains(where: { !answered.contains($0.id) }) || risksToOwn.contains(where: { !answered.contains($0.item.id.uuidString) }) { out.append(.prompts) }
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
    var risksWithNobody: Int { products.reduce(0) { n, p in n + p.open(.risk).filter { $0.outOfPlan != true && ($0.roamOwner ?? "").isEmpty }.count } }
}

/// What a new person was once asked before their first meeting, asked after it instead (0.31): reminders, then the team's words. Each once.
@MainActor
enum Starters {
    static func begin() { UserDefaults.standard.set(["remind", "terms"], forKey: "starters") }
    static func done(_ k: String) { UserDefaults.standard.set((UserDefaults.standard.stringArray(forKey: "starters") ?? []).filter { $0 != k }, forKey: "starters") }
    static func cards(_ store: MeetingStore) -> [TodayCard] {
        if Demo.isOn { return Demo.screen == "p-first" ? [.remind, .terms] : [] }
        let left = UserDefaults.standard.stringArray(forKey: "starters") ?? []
        guard !left.isEmpty, !store.keptMeetings.isEmpty else { return [] }
        var out: [TodayCard] = []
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
    /// "See all": the list beside the page or over it, and the card the user picked from it, shown first (0.31).
    @State private var showAll = Demo.isOn && Demo.screen == "p-all"
    @State private var picked: String?
    @State private var addTerms = false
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
    @State private var draft = ""
    @State private var answering: String?
    @State private var answer = ""
    @State private var scheduling: Target?
    @State private var chatting: Target?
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
            .sheet(item: $chatting) { t in
                ActionChatView(actionID: t.item.id, meetingID: t.meetingID, existing: store.discussions.first { $0.actionID == t.item.id }, start: t.start)
                    .environmentObject(store).sheetStyle()
            }
    }

    private func day(now: Date) -> some View {
        let all = store.todayStack(now: now, hasKey: hasKey, triage: triage)
        let cards = all.filter { $0.id == picked } + all.filter { $0.id != picked }
        // Still to come, and one that started in the last ten minutes.
        let coming = TodayTalk.coming(CalendarReminders.shared.todaysMeetings(now: now), now: now)
        let lines = store.products.filter { $0.level != .unknown || !store.projectMeetings($0.name).isEmpty }
            .sorted { a, b in let x = ProjectsPlace.order(a.level), y = ProjectsPlace.order(b.level); return x != y ? x < y : a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending }
        let headline = store.keptMeetings.count == 1 && store.products.isEmpty ? "Your first meeting is in." : TodayTalk.headline(store.products, just: TodayTalk.justEnded(store.keptMeetings, now: now), now: now)
        let beside = wide && showAll && cards.count > 1
        return HStack(spacing: 0) {
            page(cards, coming, lines, headline, beside, now)
            if beside {
                Rectangle().fill(Theme.hairline).frame(width: 1).ignoresSafeArea()
                ScrollView { allList(cards).padding(.horizontal, 20).padding(.top, 28).padding(.bottom, 22) }.frame(width: 356).background(Theme.surface.ignoresSafeArea())
            }
        }
        .sheet(isPresented: Binding(get: { showAll && !wide }, set: { showAll = $0 })) {
            ScrollView { allList(cards).padding(.horizontal, 20).padding(.top, 26).padding(.bottom, 22) }
                .presentationDetents([.medium, .large]).presentationDragIndicator(.visible).sheetStyle()
        }
        .sheet(isPresented: $addTerms, onDismiss: { if !store.glossary.isEmpty { Starters.done("terms") }; starters += 1 }) { GlossaryPasteView().environmentObject(store).sheetStyle() }
        .asksWhoCovers(store)
        .task { store.finishScheduled() }
        // Written here, whether or not one is on top of the stack.
        .onChange(of: store.quietStamp, initial: true) { _, _ in follow.refresh(store) }
        .task(id: store.triageStamp) {
            guard !store.jira.isEmpty else { triage = 0; return }
            let n = await store.buildTriage().fresh.count
            if !Task.isCancelled { triage = n }
        }
    }

    private func page(_ cards: [TodayCard], _ coming: [UpcomingMeeting], _ lines: [ProjectStatus], _ headline: String, _ beside: Bool, _ now: Date) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: wide ? 16 : 14) {
                if cards.isEmpty, !wide {
                    ended(now, more: !coming.isEmpty)
                    if !coming.isEmpty { meetingRow(coming, now) }
                    if !lines.isEmpty { projectLines(lines) }
                } else {
                    HStack(alignment: .top, spacing: 12) {
                        BigTitle(headline, wide: wide)
                        listen(headline, cards.first, now)
                    }
                    if beside {
                        if let c = cards.first { stack(c, cards.count, now) }
                        handled(now)
                        if !coming.isEmpty { meetingRow(coming, now) }
                        if !lines.isEmpty { projectLines(lines) }
                    } else if wide {
                        HStack(alignment: .top, spacing: 18) {
                            VStack(spacing: 6) {
                                if let c = cards.first { stack(c, cards.count, now) } else { ended(now, more: !coming.isEmpty).glassCard() }
                                handled(now)
                            }
                            .frame(maxWidth: .infinity, alignment: .topLeading)
                            Group { if !coming.isEmpty { meetingCard(coming, now) } }.frame(maxWidth: .infinity, alignment: .topLeading)
                        }
                        if !lines.isEmpty { projectLines(lines) }
                    } else {
                        if let c = cards.first { stack(c, cards.count, now) }
                        if !coming.isEmpty { meetingRow(coming, now) }
                    }
                }
                if !wide { handled(now) }
            }
            .padding(.horizontal, wide ? 28 : 18).padding(.top, wide ? 16 : 12).padding(.bottom, wide ? 24 : 14)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// The round play button: the morning out loud while it's morning, else this page read aloud.
    private func listen(_ headline: String, _ card: TodayCard?, _ now: Date) -> some View {
        let morning = !store.projects.isEmpty && (Calendar.current.component(.hour, from: now) < 13 || store.morningShow() != nil)
        return Button {
            if voice.phase == .speaking { voice.stopSpeaking() }
            else if morning { push(.morning) }
            else {
                var said = headline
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

    // MARK: The stack

    private func stack(_ c: TodayCard, _ count: Int, _ now: Date) -> some View {
        let at = log.shown(now).count + 1, of = log.shown(now).count + count
        return PicStack(more: count - 1) {
            HStack {
                Text("\(at) of \(of)").font(Theme.Pic.subStrong).foregroundStyle(Theme.inkSecondary)
                Spacer()
                if count > 1 {
                    Button("See all \(count)") { showAll.toggle() }.buttonStyle(.plain).font(Theme.Pic.subStrong).foregroundStyle(Theme.link)
                        .contentShape(Rectangle().inset(by: -14)).accessibilityLabel("See all \(count) waiting")
                }
            }
            cardBody(c, now)
        }
        .id(c.id)
        .transition(.opacity)
    }

    @ViewBuilder private func cardBody(_ c: TodayCard, _ now: Date) -> some View {
        switch c {
        case .topic(let t):
            words(t.ask.isEmpty ? t.say : t.ask, t.under)
                .contentShape(Rectangle())
                .contextMenu { more(t) }
            if answering == t.id { answerBox(t) } else if saying == t.id { sayRow { send($0, t) } } else { FlowButtons { options(t, now) }.padding(.top, 4) }
        case .followUp: FollowUpToday(wide: wide, push: push)
        case .names: NewProjectNames()
        case .prompts: InboxPrompts()
        case .key: opener(c, "Add it") { settings() }
        case .tell: opener(c, "Tell them") { push(.tellLater) }
        case .remind:
            words(said(c).0, said(c).1)
            FlowButtons {
                Button("Turn on") { turnOnReminders() }.buttonStyle(SmallButtonStyle(primary: true))
                reply("Not now") { Starters.done("remind"); starters += 1 }
            }
            .padding(.top, 4)
        case .terms:
            words(said(c).0, said(c).1)
            FlowButtons {
                Button("Add them") { addTerms = true }.buttonStyle(SmallButtonStyle(primary: true))
                reply("Not now") { Starters.done("terms"); starters += 1 }
            }
            .padding(.top, 4)
        case .settle: opener(c, "Look") { push(.settle) }
        case .checks: opener(c, "Start") { push(.checks) }
        case .triage: opener(c, "Start") { push(.triage) }
        case .quiet: opener(c, "Look") { push(.quiet) }
        case .rest: opener(c, "Look") { push(.inbox) }
        }
    }

    private func turnOnReminders() {
        Task {
            if await CalendarReminders.shared.requestAccess() { CalendarReminders.isOn = true; await CalendarReminders.shared.reschedule() }
            Starters.done("remind")
            starters += 1
        }
    }

    /// A card's question and the line under it, on the card and in the list of all of them.
    private func said(_ c: TodayCard) -> (String, String) {
        switch c {
        case .topic(let t): return (t.ask.isEmpty ? t.say : t.ask, t.under)
        case .key: return ("Add your AI key?", "For briefs, summaries and answers")
        case .tell(let who):
            let one = who.count == 1
            return (one ? "Tell \(Tell.first(who[0]))?" : "Tell \(who.count) people?", one ? "Something of theirs changed" : NextStep.list(who.prefix(4).map(Tell.first)))
        case .remind: return ("Remind you before meetings?", "A tap starts it with the meeting\u{2019}s name")
        case .terms: return ("Add your team\u{2019}s words?", "So briefs get your acronyms right")
        case .followUp: return ("A follow-up is ready to send", "Something went quiet")
        case .names: return ("Is this a new project?", "A name came up in a meeting")
        case .prompts: return ("A question about your projects", "Something doesn\u{2019}t match, or nobody has it")
        case .settle(let names): return ("Is this right?", "Changes on " + NextStep.list(Array(names.prefix(3))))
        case .checks(let n): return (n == 1 ? "One quick check?" : "\(n) quick checks?", "So what Jonas knows stays true")
        case .triage(let n): return ("Sort \(n == 1 ? "1 new Jira item" : "\(n) new Jira items")?", "Each comes with a suggested priority")
        case .quiet(let n): return ("\(n == 1 ? "1 thing" : "\(n) things") went quiet", "Nobody has mentioned \(n == 1 ? "it" : "them") for a while")
        case .rest(let n): return ("\(n) to look over", "Ideas, other people's actions and dates")
        }
    }

    /// Everything waiting, to pick from in any order.
    private func allList(_ cards: [TodayCard]) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            if wide {
                HStack {
                    PicLabel("\(cards.count) WAITING")
                    Spacer()
                    Button("Close") { showAll = false }.buttonStyle(.plain).font(Theme.Pic.subStrong).foregroundStyle(Theme.link).frame(minHeight: 44)
                }
                .padding(.vertical, -14)
                allRows(cards)
            } else {
                BigTitle("\(cards.count) waiting")
                allRows(cards).glassCard()
            }
            Text("Tap one to do it now").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).frame(maxWidth: .infinity, alignment: wide ? .leading : .center)
        }
    }

    private func allRows(_ cards: [TodayCard]) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(cards.enumerated()), id: \.element.id) { n, c in
                if n > 0 { Rectangle().fill(Theme.hairline).frame(height: 1) }
                Button { pick(c) } label: { allRow(said(c)) }.buttonStyle(.plain).accessibilityHint("Shows this one now")
            }
        }
    }

    private func allRow(_ t: (String, String)) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 0) {
                Text(t.0).font(Theme.Pic.text).foregroundStyle(Theme.ink)
                if !t.1.isEmpty { Text(t.1).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary) }
            }
            .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: "chevron.right").font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.inkSecondary).accessibilityHidden(true)
        }
        .padding(.vertical, 8).frame(minHeight: 62).contentShape(Rectangle())
    }

    private func pick(_ c: TodayCard) {
        picked = c.id
        saying = nil
        answering = nil
        if !wide { showAll = false }
    }

    private func words(_ ask: String, _ under: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(ask).font(Theme.Pic.question).tight(1.2).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true).padding(.vertical, 4)
            if !under.isEmpty { Text(under).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).fixedSize(horizontal: false, vertical: true) }
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func opener(_ c: TodayCard, _ go: String, _ action: @escaping () -> Void) -> some View {
        let title = said(c).0
        words(title, said(c).1)
        FlowButtons {
            Button(go, action: action).buttonStyle(SmallButtonStyle(primary: true))
            if c != .key { reply("Tomorrow") { log.leave(c.id, "For tomorrow: \(title)") } }
        }
        .padding(.top, 4)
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

    /// Nothing left: said once, with what's still true.
    private func ended(_ now: Date, more: Bool) -> some View {
        let open = store.risksWithNobody
        let back = log.shown(now).contains(where: \.aside) || Calendar.current.isDateInWeekend(now)
        let under = [open == 0 ? nil : open == 1 ? "1 risk has nobody." : "\(open) risks have nobody.", back && !more ? "Back \(TodayTalk.nextWorkday(after: now).name)." : nil].compactMap { $0 }.joined(separator: " ")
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

    /// The rest of the day under the next meeting: two plain lines, then the others folded (0.31). Never counted as cards: a meeting at three needs
    /// nothing at nine, but the gap before it decides what to do now.
    @ViewBuilder private func later(_ rest: [UpcomingMeeting]) -> some View {
        let first = large ? 0 : 2
        let list = showMeetings ? rest : Array(rest.prefix(first))
        if !rest.isEmpty {
            VStack(spacing: 0) {
                ForEach(list, id: \.self) { m in
                    Rectangle().fill(Theme.hairline).frame(height: 1)
                    Button { open(m) } label: {
                        HStack(spacing: 12) {
                            Text(m.start.clock).font(Theme.Pic.soft).foregroundStyle(Theme.inkSecondary).lineLimit(1).fixedSize().frame(minWidth: 48, alignment: .leading)
                            Text(m.title).font(Theme.Pic.text).foregroundStyle(Theme.ink).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
                            Image(systemName: "chevron.right").font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.inkSecondary).accessibilityHidden(true)
                        }
                        .frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Opens the brief for this meeting")
                }
                if rest.count > first {
                    Rectangle().fill(Theme.hairline).frame(height: 1)
                    fold(showMeetings ? "Show fewer" : "\(rest.count - first) more today", open: showMeetings) { showMeetings.toggle() }
                }
            }
            .padding(.bottom, rest.count > first ? -8 : 0)
        }
    }

    private func open(_ m: UpcomingMeeting) { push(.ready(MeetingBrief.id(m.title, m.start))) }

    /// "9:00", or "Now since 9:00" for its first ten minutes, when the user may be joining late.
    @ViewBuilder private func when(_ m: UpcomingMeeting, _ now: Date) -> some View {
        if m.start > now { PicLabel(m.start.clock) } else {
            HStack(spacing: 5) {
                Text("Now").font(Theme.Pic.label).foregroundStyle(Theme.onAccent).padding(.horizontal, 8).padding(.vertical, 2)
                    .background(RoundedRectangle(cornerRadius: Theme.Radius.small, style: .continuous).fill(Theme.accent))
                PicLabel("since \(m.start.clock)")
            }
            .padding(.bottom, 5)
        }
    }

    private func meetingRow(_ list: [UpcomingMeeting], _ now: Date) -> some View {
        let m = list[0]
        let layout = large ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10)) : AnyLayout(HStackLayout(spacing: 12))
        return VStack(alignment: .leading, spacing: 10) {
            layout {
                VStack(alignment: .leading, spacing: 0) {
                    when(m, now)
                    Text(m.title).font(Theme.Pic.text).foregroundStyle(Theme.ink)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Button(m.start > now ? "Get ready" : "Open brief") { open(m) }.buttonStyle(SmallButtonStyle(primary: false, compact: true)).accessibilityHint("Opens the brief for \(m.title)")
            }
            .frame(minHeight: 46)
            later(Array(list.dropFirst()))
        }
        .glassCard()
    }

    private func meetingCard(_ list: [UpcomingMeeting], _ now: Date) -> some View {
        let m = list[0]
        let b = store.meetingBrief(m, now: now)
        let ask = b.asks.first { !store.wasAsked($0, b) }, owed = b.between.first(where: \.mine) ?? b.between.first
        return VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 0) {
                when(m, now)
                Text(m.title).font(Theme.Pic.question).foregroundStyle(Theme.ink)
            }
            .frame(minHeight: 46)
            if let ask {
                PicRow(title: ask.text, detail: ask.who.map { "\($0) can answer" } ?? ask.detail, first: false) {
                    tickBox("Asked: \(ask.text)") { if let g = store.gap(for: ask.text, b) { asked(ask, b, g.text, g.page.name) } else { store.setAsked(ask, b, true) } }
                } end: { EmptyView() }
            }
            if let owed {
                PicRow(title: owed.mine ? MeetingBrief.owe(owed) : owed.text, detail: owed.when.isEmpty ? owed.detail : owed.when, warn: owed.late, first: false) {
                    tickBox("Done: \(owed.text)") { finish(owed) }
                } end: { EmptyView() }
            }
            Button(m.start > now ? "Get ready" : "Open brief") { open(m) }.buttonStyle(SmallButtonStyle(primary: true)).padding(.top, 4).accessibilityHint("Opens the brief for \(m.title)")
            later(Array(list.dropFirst()))
        }
        .glassCard()
    }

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

    private func projectLines(_ list: [ProjectStatus]) -> some View {
        VStack(alignment: .leading, spacing: wide ? 14 : 10) {
            ForEach(list) { p in
                Button { push(.project(p.name)) } label: { MiniLine(name: p.name, level: p.level, line: store.line(for: p.name)).frame(maxWidth: wide ? 800 : 300, alignment: .leading) }.buttonStyle(.plain)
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
            reply("I know it") { answer = ""; answering = t.id }
            reply("Tomorrow") { log.leave(t.id, "For tomorrow: \(t.subject)") }
        }
    }

    private func reply(_ title: some StringProtocol, first: Bool = false, _ action: @escaping () -> Void) -> some View {
        Button(String(title)) { voice.stopSpeaking(); withAnimation(.easeOut(duration: 0.2)) { action() } }
            .buttonStyle(SmallButtonStyle(primary: first))
    }

    private func done(_ t: TodayTalk.Topic, _ mid: UUID, _ aid: UUID) {
        TubeDrums.play(.done)
        log.did("Done: \(t.subject)", back: .done(meeting: mid, action: aid)) { store.setAction(meetingID: mid, actionID: aid, done: true) }
    }

    @ViewBuilder private func answerBox(_ t: TodayTalk.Topic) -> some View {
        TextField("The answer", text: $answer, axis: .vertical)
            .lineLimit(1...4).padding(12)
            .background(RoundedRectangle(cornerRadius: Theme.Radius.control).fill(Theme.surface))
            .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control).stroke(Theme.hairline, lineWidth: 0.5))
        FlowButtons {
            Button("Save the answer") {
                guard case .question(let text, let project, _) = t.kind else { return }
                let said = answer.trimmingCharacters(in: .whitespacesAndNewlines)
                log.did("Answered: \(text)", back: .question(text: text, project: project, was: store.project(named: project)?.gapState(text), now: .answered)) { store.setGap(text, .answered, answer: said, in: project) }
                answering = nil
            }
            .buttonStyle(SmallButtonStyle(primary: true))
            .disabled(answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            Button("Cancel") { answering = nil }.buttonStyle(SmallButtonStyle(primary: false))
        }
    }

    // MARK: Say it your way

    private func sayRow(_ send: @escaping (String) -> Void) -> some View {
        VStack(spacing: 0) {
            VoiceStatus(voice: voice)
            HStack(spacing: 8) {
                TextField("Or say it your way", text: $draft, axis: .vertical)
                    .lineLimit(1...4).focused($typing).submitLabel(.send)
                    .onSubmit { send(draft) }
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

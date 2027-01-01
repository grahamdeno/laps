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
    /// One folded part of the page, as its own (0.54).
    var part: DayPart? = nil
    @State var triage = 0
    @State var saying: String?
    /// The one item that's open. Nil: the first that can be; "-": the user folded it.
    @State var openID: String?
    /// Each coming meeting's brief, worked out when something changed rather than at every redraw.
    @State var briefs: [String: MeetingBrief] = [:]
    static let folded = "-"
    @State var addTerms = false
    @State var typedName = ""
    /// Changes when a first-days card is answered, so the page looks again.
    @State var starters = 0
    @ObservedObject var later = TellLater.shared
    @State var showHandled = Demo.isOn && Demo.screen == "p-day-open"
    /// The meeting the user looked past, to see the day.
    @State var seeDay = ""
    /// The evening check that isn't done yet, while a day is chosen.
    @State var laterFor: String?
    @Environment(\.dynamicTypeSize) private var typeSize
    var large: Bool { typeSize.isAccessibilitySize }
    @EnvironmentObject var store: MeetingStore
    @ObservedObject var log = TodayLog.shared
    @ObservedObject var storyOpen = StoryOpen.shared
    @ObservedObject var usage = UsageLog.shared
    @ObservedObject var follow = FollowUps.shared
    @ObservedObject var askedHere = AskedHere.shared
    @StateObject var voice = VoiceTalk()
    @ObservedObject var worker = DayWorker.shared
    @ObservedObject var hand = HandNow.shared
    @ObservedObject var refreshing = TodayRefresh.shared
    /// iPad and Mac: the matter or part open beside the page. Nil: the next meeting.
    @State var picked: String?
    @State var noting: String?
    @State var copiedSay = false
    /// The day the user said they were done.
    @AppStorage("dayDone") var dayDone = ""
    /// The day the user said they were ready to start (0.75), and the order while it's being changed.
    @AppStorage("dayStarted") var dayStarted = ""
    @State var ordering: [String]?
    @State var notYet = false
    /// The one being explained on the page.
    @State var explaining: String?
    /// Counts changes of the order, so the page is drawn again.
    @State var orders = 0
    @State var answering: String?
    /// Words being typed, kept for each item, so opening another doesn't lose them.
    @State var texts: [String: String] = [:]
    var draft: String { get { texts["s" + (saying ?? "")] ?? "" } nonmutating set { texts["s" + (saying ?? "")] = newValue } }
    var answer: String { get { texts["a" + (answering ?? "")] ?? "" } nonmutating set { texts["a" + (answering ?? "")] = newValue } }
    @State var scheduling: Target?
    @State var chatting: Target?
    /// A risk nobody has, on its way to someone (0.35).
    struct Giving: Identifiable { let item: ProjectStatus.Item; let project: String; var id: UUID { item.id } }
    @State var giving: Giving?
    @FocusState var typing: Bool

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

    func day(now: Date) -> some View {
        let todays = CalendarReminders.shared.todaysMeetings(now: now)
        // Still to come, and one that started in the last ten minutes.
        let coming = TodayTalk.coming(todays, now: now)
        let cards = store.todayStack(now: now, hasKey: hasKey, triage: triage)
        let lines = store.productsInOrder.filter { $0.level != .unknown || !store.projectMeetings($0.name).isEmpty }
        let headline = store.keptMeetings.filter { !$0.isOwn }.count == 1 && store.products.isEmpty ? "Your first meeting is in." : TodayTalk.headline(store.products.filter { store.follow.level($0.name) != .nothing }, just: TodayTalk.justEnded(store.keptMeetings, now: now), now: now, place: { store.place(of: $0.name) })
        return dayPage(cards, coming, todays, lines, headline, now)
        .sheet(isPresented: $addTerms, onDismiss: { if !store.glossary.isEmpty { Starters.done("terms") }; starters += 1 }) { GlossaryPasteView().environmentObject(store).sheetStyle() }
        .asksWhoCovers(store)
        .task { store.finishScheduled() }
        // Worked through when it's due, and on coming back to the app (0.49).
        // Not the view's own task: that one stops when the page does.
        .onChange(of: "\(store.quietStamp)\(Calendar.current.component(.hour, from: now))", initial: true) { _, _ in Task { await worker.refreshIfDue(store) } }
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

    func toggle(_ id: String, _ isOpen: Bool) {
        voice.stopSpeaking()
        withAnimation(.easeOut(duration: 0.2)) { openID = isOpen ? Self.folded : id; answering = nil; saying = nil }
    }

    var hair: some View { Rectangle().fill(Theme.hairline).frame(height: 1) }

    func open(_ m: UpcomingMeeting) { push(.ready(MeetingBrief.id(m.title, m.start))) }

    /// What the user chose not to follow, in one line (0.37).
    @ViewBuilder var others: some View {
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

    /// One thing: a line, or open with its answers.
    @ViewBuilder func item(_ c: TodayCard, _ who: String?, _ isOpen: Bool, _ now: Date) -> some View {
        let t = said(c, who, open: isOpen)
        if isOpen {
            VStack(alignment: .leading, spacing: 5) { cardBody(c, t, now) }.padding(.top, 11).padding(.bottom, 14)
        } else {
            Button { toggle(c.id, false) } label: { line(t.0, t.1, warn: isLate(c), arrow: true) }.buttonStyle(.plain).accessibilityHint("Shows the answers").accessibilityValue("Folded")
        }
    }

    func isLate(_ c: TodayCard) -> Bool { if case .topic(let t) = c, case .theirs = t.kind { return true } else { return false } }

    func line(_ title: String, _ under: String, warn: Bool = false, arrow: Bool = false) -> some View {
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

    /// What the headline is about: the project in doubt, or the meeting that just ended (0.33).
    func opens(_ headline: String, _ now: Date) -> DeskRoute? {
        if let p = store.products.first(where: { ($0.level == .atRisk || $0.level == .offTrack) && headline.contains($0.name) }) { return .project(p.name) }
        guard headline == TodayTalk.justEnded(store.keptMeetings, now: now) else { return nil }
        return store.keptMeetings.filter { $0.summary != nil && $0.endedAt != nil && headline.hasPrefix($0.title) }.max { $0.startedAt < $1.startedAt }.map { .meeting($0.id) }
    }

    /// The few sentences under the headline (0.48).
    func under(_ coming: [UpcomingMeeting], _ now: Date) -> [String] {
        return TodayTalk.brief(store.followedPages, why: { StatusReport.say($0, signals: store.statusSignals($0)) }, meetings: coming.filter { $0.start > now }.map { (title: $0.title, start: $0.start) }, now: now, place: { store.place(of: $0.name) })
    }

    @ViewBuilder func cardBody(_ c: TodayCard, _ w: (String, String), _ now: Date) -> some View {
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

    func saveName() {
        let n = typedName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !n.isEmpty else { return }
        store.nameYou(n)
        starters += 1
    }

    func turnOnReminders() {
        Task {
            if await CalendarReminders.shared.requestAccess() { CalendarReminders.isOn = true; await CalendarReminders.shared.reschedule() }
            Starters.done("remind")
            starters += 1
        }
    }

    func words(_ c: TodayCard, _ w: (String, String), warn: Bool = false) -> some View {
        Button { toggle(c.id, true) } label: {
            VStack(alignment: .leading, spacing: 5) {
                Text(w.0).font(Theme.Pic.item).tight(1.2).foregroundStyle(Theme.ink)
                if !w.1.isEmpty { Text(w.1).font(warn ? Theme.Pic.subStrong : Theme.Pic.sub).foregroundStyle(warn ? Theme.warning : Theme.inkSecondary) }
            }
            .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityAddTraits(.isHeader).accessibilityHint("Folds it")
    }

    @ViewBuilder func opener(_ c: TodayCard, _ w: (String, String), _ go: String, _ action: @escaping () -> Void) -> some View {
        words(c, w)
        FlowButtons {
            Button(go, action: action).buttonStyle(SmallButtonStyle(primary: true, compact: true))
            if c != .key { reply("Tomorrow") { log.leave(c.id, "For tomorrow: \(w.0)") } }
        }
        .padding(.top, 4)
    }

    /// The words of a thing under its meeting: who's coming, first.
    func said(_ c: TodayCard, _ who: String?, open: Bool) -> (String, String) {
        let w = said(c)
        guard case .topic(let t) = c, let who else { return w }
        if case .theirs(let mid, let aid, _) = t.kind, let m = store.meeting(mid), let a = m.actions?.first(where: { $0.id == aid }) {
            let due = ActionDue.date(from: a.due, meetingDate: m.startedAt).map { "It was due \(TodayTalk.near($0, Date()))" } ?? "Late"
            return (open ? w.0 : "\(who) owes you \(Tell.lower(Tell.thing(a.text)))", "\(due). \(who)\u{2019}s coming")
        }
        return (w.0, "\(who)\u{2019}s coming. \(w.1)")
    }

    /// A card's question and the line under it, on the card and in the list of all of them.
    func said(_ c: TodayCard) -> (String, String) {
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
        case .jiraFixes(let t, let m): return (t.count == 1 ? t[0] : "\(t.count) things in Jira are out of step", "\(m) changed \(t.count == 1 ? "it" : "them"). The fix is written" + (store.jira.importedAt.map { ". Jira is from \(TodayTalk.near($0, Date()))" } ?? ""))
        case .sprintStart(let n, let count, let projects): return ("Keep the starting list for \(n)?", "\(count) tickets in Jira, across \(projects) \(projects == 1 ? "project" : "projects"). I need it to say later what was planned")
        case .sprintEnd(let n, let old): return ("\(n) is ending. Draft its reports?", old > 1 ? "Bring in a fresh export first. Mine is \(old) days old" : "One for each project")
        case .report(_, let t): return (t, "Your report is due. It\u{2019}s written by itself in a few minutes, or now if you open it")
        }
    }

    /// Everything else a card could do before, held under the card and in VoiceOver's actions.
    @ViewBuilder func more(_ t: TodayTalk.Topic) -> some View {
        if case .mine = t.kind { Button("Not today") { log.leave(t.id, "For tomorrow: \(t.subject)") } }
        if case .theirs(let mid, let aid, let owner) = t.kind, let item = store.meeting(mid)?.actions?.first(where: { $0.id == aid }) {
            Button("Have Jonas write to \(MeetingBrief.first(owner))") { chatting = Target(item: item, meetingID: mid, start: "Draft a short, friendly email to \(owner) asking how this is going and whether anything is in the way.") }
        }
        Button("Say it your way") { saying = t.id; typing = true }
        Section("\(t.why) \(t.source)") { Button("Read it to me") { voice.say(t.say) } }
    }

    /// "Next meeting Tuesday, 9:00.", when today has none left.
    func nextMeeting(_ now: Date) -> String? {
        CalendarReminders.shared.meetings(from: now, to: now.addingTimeInterval(7 * 86_400)).first { $0.start > now }.map { "Next meeting \($0.start.formatted(.dateTime.weekday(.wide))), \($0.start.clock)." }
    }

    /// Nothing left: said once, with what's still true.
    func ended(_ now: Date, more: Bool) -> some View {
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
    @ViewBuilder func handled(_ now: Date) -> some View {
        let list = log.shown(now)
        if !list.isEmpty {
            VStack(spacing: 0) {
                fold(log.words, open: showHandled) { showHandled.toggle() }
                if showHandled { ForEach(list) { handledRow($0) } }
            }
        }
    }

    func handledRow(_ line: TodayLog.Line) -> some View {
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
    func fold(_ words: String, open: Bool, _ toggle: @escaping () -> Void) -> some View {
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

    /// Explain my work until it's been done once (0.32); then one question when a new name keeps coming up.
    @ViewBuilder var explain: some View {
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

    func projectLines(_ list: [ProjectStatus]) -> some View {
        VStack(alignment: .leading, spacing: wide ? 14 : 10) {
            ForEach(list) { p in
                Button { push(.project(p.name)) } label: { MiniLine(name: p.name, level: p.level, line: store.line(for: p.name), place: store.place(of: p.name)).frame(maxWidth: wide ? 520 : 300, alignment: .leading) }.buttonStyle(.plain)
            }
        }
        .padding(.horizontal, wide ? 6 : 0).padding(.vertical, wide ? 4 : 0)
        .glassCard()
    }

    // MARK: Answers

    @ViewBuilder func options(_ t: TodayTalk.Topic, _ now: Date) -> some View {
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
                if !store.isMe(owner) { reply("Ask \(MeetingBrief.first(owner))") {
                    let m = store.meeting(mid)
                    UndoCenter.shared.telling = .status(item.text, who: owner, project: item.project ?? m?.title ?? "", due: m.flatMap { ActionDue.date(from: item.due, meetingDate: $0.startedAt) })
                } }
                reply("Tomorrow") { log.leave(t.id, "For tomorrow: \(t.subject)") }
            }
        case .question(_, _, let meeting):
            reply(t.yes, first: true) { log.leave(t.id, "To ask in \(meeting): \(t.subject)") }
            reply("I know it") { answering = t.id }
            reply("Tomorrow") { log.leave(t.id, "For tomorrow: \(t.subject)") }
        }
    }

    func reply(_ title: some StringProtocol, first: Bool = false, _ action: @escaping () -> Void) -> some View {
        Button(String(title)) { voice.stopSpeaking(); withAnimation(.easeOut(duration: 0.2)) { action() } }
            .buttonStyle(SmallButtonStyle(primary: first, compact: true, tight: true))
    }

    func done(_ t: TodayTalk.Topic, _ mid: UUID, _ aid: UUID) {
        TubeDrums.play(.done)
        log.did("Done: \(t.subject)", back: .done(meeting: mid, action: aid)) { store.setAction(meetingID: mid, actionID: aid, done: true) }
    }

    @ViewBuilder func answerBox(_ t: TodayTalk.Topic) -> some View {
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

    func sayRow(_ send: @escaping (String) -> Void) -> some View {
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

    func send(_ text: String, _ topic: TodayTalk.Topic?) {
        let said = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !said.isEmpty else { return }
        draft = ""
        typing = false
        saying = nil
        voice.cancel()
        ask(TodayTalk.question(said, about: topic))
    }
}

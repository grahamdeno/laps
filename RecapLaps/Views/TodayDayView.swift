import SwiftUI

// Today after the argument (0.54, drawing 45, approved 2026-12-29): one matter with its real next step, the next meeting, one line for whoever asks, and one row that holds everything else.
// Ten minutes before a meeting the meeting takes the top; in the evening it says when you can stop, then asks at most three quick checks. Nothing Today could do before was taken out: docs/feature-map.md says where each part went.

/// Everything on Today, worked out once for the page and for the number beside its name.
struct DayList {
    var moment: DayMoment
    var live: [Matter] = []
    /// Tonight's checks still to answer.
    var checks: [Matter] = []
    /// Cards standing in for matters, when nothing has been worked through yet.
    var first: [TodayCard] = []
    /// Due today and not in a matter: counted, never folded away without a word.
    var due: [TodayCard] = []
    var ready: [TodayCard] = []
    var rest: [TodayCard] = []
    var answers: [HeardAnswer] = []
    var unrecorded: [UpcomingMeeting] = []
    /// The user's own due today, by id.
    var dueIDs: Set<String> = []
    var dueMatters: Set<String> = []

    var isEvening: Bool { moment == .evening }
    /// Matters beside the one on top. In the evening only those due today count; the others wait until morning.
    var otherMatters: [Matter] { isEvening ? live.filter { m in !checks.contains { $0.id == m.id } } : Array(live.dropFirst()) }
    var otherFirst: [TodayCard] { Array(first.dropFirst()) }
    private var top: Int { isEvening && !live.isEmpty ? checks.count : live.isEmpty && first.isEmpty ? 0 : 1 }
    var more: Int { (isEvening ? otherMatters.filter { dueMatters.contains($0.id) }.count : otherMatters.count) + otherFirst.count + due.count + ready.count + answers.count + unrecorded.count }
    var count: Int { top + more }
    var dueInMore: Int { otherMatters.filter { dueMatters.contains($0.id) }.count + otherFirst.filter { dueIDs.contains($0.id) }.count + due.count }
    var topID: String? { isEvening ? checks.first?.id : live.first?.id ?? first.first?.id }
}

extension MeetingStore {
    func dayList(_ cards: [TodayCard], now: Date) -> DayList {
        let live = Array(liveMatters(now).prefix(DayPrompt.most)), covered = covered(by: live, now: now)
        let left = cards.filter { !covered.contains($0.id) }, other = left.filter { !$0.isReady }
        var d = DayList(moment: dayMoment(now), live: live)
        d.dueIDs = Set(ownDue(now).map { "a-" + $0.id.uuidString })
        d.dueMatters = Set(live.filter { isDue($0, now: now) }.map(\.id))
        d.first = live.isEmpty ? Array(other.filter(\.isTopic).prefix(5)) : []
        let shown = Set(d.first.map(\.id))
        d.due = other.filter { !shown.contains($0.id) && d.dueIDs.contains($0.id) }
        d.rest = other.filter { !shown.contains($0.id) && !d.dueIDs.contains($0.id) }
        d.ready = left.filter(\.isReady)
        d.answers = Array(openAnswers(now).prefix(4))
        d.unrecorded = unrecorded(now)
        if d.isEvening { d.checks = eveningChecks(now).list }
        return d
    }

    /// What the tab and the sidebar count: the same as the page.
    func todayCount(now: Date, hasKey: Bool) -> Int {
        if UserDefaults.standard.string(forKey: "dayDone") == TodayLog.day(now), dayMoment(now) == .evening { return 0 }
        return dayList(todayStack(now: now, hasKey: hasKey, triage: 0), now: now).count
    }
}

extension TodayCard {
    var isTopic: Bool { if case .topic = self { return true } else { return false } }
    /// Something Jonas has ready, or that's due by itself: never folded away.
    var isReady: Bool {
        switch self {
        case .key, .report, .sprintStart, .sprintEnd, .started, .jiraFixes, .tell, .name: return true
        default: return false
        }
    }
}

/// A folded part of Today: its own page on iPhone, the right side on iPad and Mac.
enum DayPart: String { case say, meetings, moved, more }

/// How a project stands, by shape and colour. "Not known yet" isn't a check, not even a faint one (0.54).
struct LevelMark: View {
    let level: ProjectStatus.Level
    var size: CGFloat = 20
    /// Something is late whatever the level says.
    var late = false
    var body: some View {
        if late || level == .atRisk || level == .offTrack { Pic(.warn, size, color: Theme.warning) }
        else if level == .onTrack { Pic(.check, size, color: Theme.live) }
        else { Image(systemName: "circle.dotted").font(Theme.icon).foregroundStyle(Theme.inkSecondary).frame(width: size, height: size).accessibilityHidden(true) }
    }
}

extension TodayTalkView {
    struct MovedLine { var lead: String; var text: String }
    /// What the page shows, worked out once per redraw.
    struct Shown {
        var list: DayList
        var coming: [UpcomingMeeting]
        var todays: [UpcomingMeeting]
        var lines: [ProjectStatus]
        var headline: String
        var isDone: Bool
        var moment: DayMoment { list.moment }
        var live: [Matter] { list.live }
    }

    @ViewBuilder func dayPage(_ cards: [TodayCard], _ coming: [UpcomingMeeting], _ todays: [UpcomingMeeting], _ lines: [ProjectStatus], _ headline: String, _ now: Date) -> some View {
        let list = store.dayList(cards, now: now)
        let v = Shown(list: list, coming: coming, todays: todays, lines: lines, headline: headline, isDone: list.isEvening && dayDone == TodayLog.day(now))
        if let part {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) { partView(part, v, now) }
                    .padding(.horizontal, 18).padding(.top, 12).padding(.bottom, 14).frame(maxWidth: .infinity, alignment: .leading)
            }
            .navigationTitle("").inlineTitle()
        } else {
            PullToRefresh(refresh: { Task { await TodayRefresh.shared.run(store) } }) {
                Group {
                    if wide {
                        HStack(alignment: .top, spacing: 26) {
                            VStack(alignment: .leading, spacing: 0) { column(v, now) }.frame(maxWidth: .infinity, alignment: .topLeading)
                            VStack(alignment: .leading, spacing: 14) { beside(v, now) }.frame(maxWidth: .infinity, alignment: .topLeading)
                        }
                    } else { VStack(alignment: .leading, spacing: 0) { column(v, now) } }
                }
                .padding(.horizontal, wide ? 28 : 18).padding(.top, wide ? 16 : 6).padding(.bottom, wide ? 24 : 14)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .onChange(of: list.topID, initial: true) { _, id in TodayTop.id = id }
            .onAppear { store.countedOnce(.opened); if list.isEvening { store.countedOnce(.evenings) } }
            .onChange(of: list.isEvening) { _, on in if on { store.countedOnce(.evenings) } }
        }
    }

    // MARK: The page

    @ViewBuilder private func column(_ v: Shown, _ now: Date) -> some View {
        let soon = wide ? nil : soonMeeting(v, now)
        topBar(v, soon, now)
        if v.isDone {
            ended(now, more: false).padding(.bottom, 14)
            Button("Show the day again") { dayDone = "" }.buttonStyle(SmallButtonStyle(primary: false)).padding(.bottom, 16)
            tomorrowRow(v, now); movedRow(now); moreRow(v)
        } else if let soon {
            VStack(alignment: .leading, spacing: 12) { meetingTop(soon, briefs[MeetingBrief.id(soon.title, soon.start)] ?? store.meetingBrief(soon, now: now), label: nil, record: true) }.padding(.bottom, 18)
            sayRow(v)
            row("See the day", "", "") { seeDay = MeetingBrief.id(soon.title, soon.start) }
        } else if v.moment == .evening {
            evening(v, now)
        } else {
            VStack(alignment: .leading, spacing: 0) { top(v, now) }.padding(.bottom, 18)
            if !wide { nextRow(v, now) }
            sayRow(v)
            moreRow(v)
        }
        asOf(store.dayRun).padding(.top, 10)
    }

    /// The day, what he's doing right now, Settings on iPhone, and the play button.
    private func topBar(_ v: Shown, _ soon: UpcomingMeeting?, _ now: Date) -> some View {
        HStack(spacing: 8) {
            if worker.working { busy } else { small(soon.map { m in m.start <= now ? "Now" : "In \(max(1, Int((m.start.timeIntervalSince(now) / 60).rounded(.up)))) minutes" } ?? now.formatted(.dateTime.weekday(.wide))) }
            Spacer(minLength: 6)
            // iPad and Mac have Settings in the sidebar.
            if !wide {
                Button(action: settings) { Image(systemName: "gearshape").font(Theme.iconLarge).foregroundStyle(Theme.link).frame(width: 44, height: 50).contentShape(Rectangle()) }
                    .buttonStyle(.plain).padding(.trailing, -6).accessibilityLabel("Settings")
            }
            listen(v, now)
        }
        .padding(.bottom, 6)
    }

    private var busy: some View {
        HStack(spacing: 9) {
            ProgressView().tint(Theme.accentText)
            small(refreshing.on && !refreshing.open ? refreshing.word : "Working through what you follow").contentTransition(.opacity).animation(.easeOut(duration: 0.2), value: refreshing.word)
        }
        .frame(minHeight: 30).accessibilityElement(children: .ignore).accessibilityLabel("Working through what you follow")
    }

    private func small(_ t: String) -> some View { Text(t).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).fixedSize(horizontal: false, vertical: true) }

    /// When it was worked out, how old Jira is, and a way to do it again.
    @ViewBuilder private func asOf(_ run: DayRun?) -> some View {
        if !worker.working {
            if let p = worker.problem { Text(p).font(Theme.Pic.sub).foregroundStyle(Theme.warning).fixedSize(horizontal: false, vertical: true) }
            HStack(spacing: 4) {
                if let run {
                    small("Worked out \(when(run.madeAt))." + (run.jiraAt.map { " Jira from \(TodayTalk.near($0, Date()))." } ?? ""))
                } else if hasKey, !store.followedPages.isEmpty { small("I haven\u{2019}t worked through today yet.") }
                if hasKey, !store.followedPages.isEmpty {
                    Button { Task { await worker.run(store) } } label: { Image(systemName: "arrow.clockwise").font(Theme.icon).foregroundStyle(Theme.link).frame(width: 44, height: 34).contentShape(Rectangle().inset(by: -5)) }
                        .buttonStyle(.plain).accessibilityLabel("Work it through again")
                }
            }
        }
    }

    private func when(_ d: Date) -> String {
        let t = d.formatted(date: .omitted, time: .shortened)
        return Calendar.current.isDateInToday(d) ? "at \(t)" : "\(TodayTalk.near(d, Date())) at \(t)"
    }

    /// The round play button: the morning out loud while it's morning, else this page read aloud.
    private func listen(_ v: Shown, _ now: Date) -> some View {
        let morning = !store.projects.isEmpty && (Calendar.current.component(.hour, from: now) < 13 || store.morningShow() != nil)
        return Button {
            if voice.phase == .speaking { voice.stopSpeaking() } else if morning { push(.morning) } else { voice.say(aloud(v, now)) }
        } label: {
            Group { if voice.phase == .speaking { Image(systemName: "stop.fill").font(Theme.icon).foregroundStyle(Theme.link) } else { Pic(.play, 20, color: Theme.link) } }
                .frame(width: 50, height: 50).overlay(Circle().strokeBorder(Theme.outline, lineWidth: 1.5)).contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(voice.phase == .speaking ? "Stop" : morning ? "Your morning, out loud" : "Listen")
    }

    private func aloud(_ v: Shown, _ now: Date) -> String {
        var said: [String] = store.sayable(now).map { "\($0.project) is \($0.state). \($0.words)" }
        if said.isEmpty { said = [v.headline] + under(v.coming, now) }
        if !v.live.isEmpty { said.append("What needs you.") }
        for m in v.live {
            var t = MeetingBrief.ended(m.title) + " " + MeetingBrief.ended(m.line)
            if let b = m.best { t += " I would pick \(b.label). \(MeetingBrief.ended(b.why))" }
            said.append(t)
        }
        return said.joined(separator: " ")
    }

    // MARK: Lines

    /// A line of the page: a small label, the words, and one under them.
    private func row(_ title: String, _ label: String, _ under: String, on: Bool = false, _ go: @escaping () -> Void) -> some View {
        VStack(spacing: 0) {
            hair
            Button(action: go) {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        if !label.isEmpty { PicLabel(label) }
                        if !title.isEmpty { Text(title).font(Theme.Pic.text).foregroundStyle(Theme.ink) }
                        if !under.isEmpty { Text(under).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary) }
                    }
                    .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: "chevron.right").font(Theme.caption.weight(.semibold)).foregroundStyle(on ? Theme.link : Theme.inkSecondary).accessibilityHidden(true)
                }
                .padding(.vertical, 13).frame(minHeight: 52).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
        }
    }

    /// iPhone: its own page. iPad and Mac: the right side, and the same row puts it back.
    private func openPart(_ p: DayPart) {
        if p == .more { store.countedOnce(.more) }
        if wide { withAnimation(.easeOut(duration: 0.2)) { picked = picked == p.rawValue ? nil : p.rawValue } } else { push(.todayPart(p.rawValue)) }
    }

    private func askLine(_ b: MeetingBrief?) -> String { b.flatMap(question) ?? "Nothing to ask" }
    private func toAsk(_ b: MeetingBrief?) -> Int { b.map { b in b.asks.filter { !store.wasAsked($0, b) }.count } ?? 0 }

    @ViewBuilder private func nextRow(_ v: Shown, _ now: Date) -> some View {
        if let m = v.coming.first {
            row(m.title, m.start <= now ? "NOW" : "NEXT, \(m.start.clock)", askLine(briefs[MeetingBrief.id(m.title, m.start)])) { open(m) }
            let rest = v.coming.dropFirst(), n = rest.reduce(0) { $0 + toAsk(briefs[MeetingBrief.id($1.title, $1.start)]) }
            if !rest.isEmpty { row("\(rest.count) more today" + (n > 0 ? ", \(n) to ask" : ""), "", "") { openPart(.meetings) } }
        } else if Demo.isOn || CalendarReminders.shared.hasCalendarAccess {
            hair
            small(v.todays.isEmpty ? "No meetings today." : "No more meetings today.").padding(.vertical, 15)
        }
    }

    @ViewBuilder private func sayRow(_ v: Shown) -> some View {
        let all = store.sayable()
        if !all.isEmpty || !v.lines.isEmpty {
            row(StandLine.words(all.map { ($0.project, $0.state) }, about: v.live.first?.project, unknown: store.followedPages.filter { $0.level == .unknown }.count), "IF SOMEONE ASKS", "", on: picked == DayPart.say.rawValue) { openPart(.say) }
        }
    }

    @ViewBuilder private func moreRow(_ v: Shown) -> some View {
        let l = v.list
        row(MoreLine.title(l.more, due: l.dueInMore), "", MoreLine.under(answers: l.answers.count, ready: l.ready.count, unrecorded: l.unrecorded.first?.title), on: picked == DayPart.more.rawValue) { openPart(.more) }
    }

    @ViewBuilder private func movedRow(_ now: Date) -> some View {
        let n = movedLines(now).count
        if n > 0 { row("What changed today, \(n)", "", "", on: picked == DayPart.moved.rawValue) { openPart(.moved) } }
    }

    @ViewBuilder private func tomorrowRow(_ v: Shown, _ now: Date) -> some View {
        if !wide, let m = nextDay(now) {
            let n = toAsk(store.meetingBrief(m, now: now))
            row(m.title, "\(TodayTalk.near(m.start, now).uppercased()), \(m.start.clock)", n == 0 ? "Nothing to ask yet" : n == 1 ? "1 thing to ask" : "\(n) things to ask") { open(m) }
        }
    }

    // MARK: The one matter

    @ViewBuilder private func top(_ v: Shown, _ now: Date) -> some View {
        if let m = v.live.first {
            matterTop(m, v, now)
        } else {
            if let to = opens(v.headline, now) {
                Button { push(to) } label: { BigTitle(v.headline, wide: wide).contentShape(Rectangle()) }.buttonStyle(.plain).accessibilityHint("Opens what this is about")
            } else { BigTitle(v.headline, wide: wide) }
            if let c = v.list.first.first {
                item(c, nil, openID != Self.folded, now).padding(.top, 8)
            } else if store.dayRun == nil {
                // Nothing worked through yet: the few sentences from the records (0.48).
                let said = under(v.coming, now)
                if !said.isEmpty { ReadingDoc(said.map { ReadingPart($0, .body, before: 6) }).frame(maxWidth: 760, alignment: .leading).padding(.top, 6) }
            }
            if store.dayRun != nil || !store.keptMeetings.isEmpty, v.list.count == 0 { small("Nothing waiting on you.").padding(.top, 6) }
        }
    }

    @ViewBuilder private func matterTop(_ m: Matter, _ v: Shown, _ now: Date) -> some View {
        let mark = store.work.matterMark(m.id), left = DayRules.left(m, mark ?? MatterMark(id: m.id)), told = mark?.state == "settled"
        let moves = store.moves(m, now: now)
        VStack(alignment: .leading, spacing: 8) {
            BigTitle(told ? "Tell \(left.first?.who == "Leaders" ? "leaders" : MeetingBrief.first(left.first?.who ?? "them"))?" : m.title, wide: wide)
            if told, let s = left.first {
                Text(Matter.words(s.words, date: JiraBook.day(mark?.date ?? "") ?? m.best?.day)).font(Theme.Pic.plain).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                small("You decided this: \(Tell.lower(m.title)). Jonas doesn\u{2019}t send it. You do.")
            } else {
                Text(m.line + (v.moment == .between ? m.minutes.map { " About \($0) \($0 == 1 ? "minute" : "minutes")." } ?? "" : "")).font(Theme.Pic.plain).foregroundStyle(Theme.inkSecondary).fixedSize(horizontal: false, vertical: true)
                if let b = m.best { (Text("What I\u{2019}d do: ").font(Theme.Pic.subStrong).foregroundColor(Theme.link) + Text("\(b.label). \(b.why)").font(Theme.Pic.sub).foregroundColor(Theme.ink)).fixedSize(horizontal: false, vertical: true) }
            }
            if mark?.isStuck == true { Text("Put off \(mark?.putOff.count ?? 0) times").font(Theme.Pic.subStrong).foregroundStyle(Theme.warning) }
            FlowButtons {
                ForEach(Array(moves.prefix(2).enumerated()), id: \.offset) { n, x in Button(x.words) { act(x, m) }.buttonStyle(SmallButtonStyle(primary: n == 0)) }
                Button("Not today") { store.putOff(m) }.buttonStyle(SmallButtonStyle(primary: false))
            }
            .padding(.top, 4)
            let on = wide && picked == m.id
            Button { if on { withAnimation(.easeOut(duration: 0.2)) { picked = nil } } else { show(m) } } label: {
                Text(on ? "Close" : m.choices.count > 1 && !told ? "Why, and other choices \u{203A}" : "Why \u{203A}").font(Theme.Pic.button).foregroundStyle(Theme.link).frame(minWidth: 44, minHeight: 44, alignment: .leading).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityLabel(on ? "Close" : "Why, and everything else you can do with it")
        }
    }

    private func act(_ x: NextMove, _ m: Matter) {
        switch x {
        case .askAt(_, let t, let start, let q): store.askMatter(m, q, title: t, start: start)
        case .write(let s): store.writeTo(s, about: m)
        case .read, .answer: show(m)
        case .choose(let c, _), .jira(let c): store.settle(m, c); TubeDrums.play(.right)
        case .done: store.finishAction(m); TubeDrums.play(.done)
        case .finish: store.finish(m); TubeDrums.play(.done)
        case .help: if let r = m.lead, let mid = r.meeting, let a = store.ownAction(m) { chatting = Target(item: a, meetingID: mid, start: "Help me get this done. If it needs an email, draft it.") }
        case .ask(let who, let q, let p): UndoCenter.shared.telling = .question(q, who: who, project: p)
        }
    }

    private func show(_ m: Matter) { if wide { withAnimation(.easeOut(duration: 0.2)) { picked = m.id } } else { push(.matter(m.id)) } }

    // MARK: A meeting on top

    /// Ten minutes before a meeting, or just into it, unless one is being recorded or the user asked for the day.
    private func soonMeeting(_ v: Shown, _ now: Date) -> UpcomingMeeting? {
        guard ActiveMeeting.shared.session == nil, let m = v.coming.first(where: { $0.start.timeIntervalSince(now) <= 600 && $0.start > now }) ?? v.coming.first(where: { $0.start <= now }) else { return nil }
        guard seeDay != MeetingBrief.id(m.title, m.start), !store.keptMeetings.contains(where: { !$0.isOwn && abs($0.startedAt.timeIntervalSince(m.start)) < 900 }) else { return nil }
        return m
    }

    @ViewBuilder private func meetingTop(_ m: UpcomingMeeting, _ b: MeetingBrief, label: String?, record: Bool) -> some View {
        let who = m.attendees.prefix(2).map(MeetingBrief.first), more = max(m.attendees.count, m.people) - who.count
        VStack(alignment: .leading, spacing: 4) {
            if let label { PicLabel(label) }
            if label == nil { BigTitle(m.title) } else { Text(m.title).font(Theme.Pic.question).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader) }
            if !who.isEmpty { small(who.joined(separator: more > 0 ? ", " : " and ") + (more > 0 ? " and \(more) more" : "")) }
        }
        if b.asks.isEmpty { small("Nothing to ask.") }
        ForEach(b.asks.prefix(3)) { l in
            let on = store.wasAsked(l, b)
            Button { store.setAsked(l, b, !on) } label: {
                HStack(alignment: .top, spacing: 13) {
                    PicBox(done: on).padding(.top, 1)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(l.text).font(Theme.Pic.text).foregroundStyle(Theme.ink)
                        Text(store.askedEarlier(l, b) ?? l.who.map { "\($0) would know" } ?? "Nobody has said").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
                    }
                    .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityLabel("Asked: \(l.text)").accessibilityAddTraits(on ? .isSelected : [])
        }
        FlowButtons {
            if record { Button("Record") { StartRequest.shared.title = m.title }.buttonStyle(SmallButtonStyle(primary: true)).accessibilityHint("Starts recording \(m.title)") }
            Button("Get ready") { open(m) }.buttonStyle(SmallButtonStyle(primary: false)).accessibilityHint("Opens the brief for \(m.title)")
        }
        .padding(.top, 2)
        .onAppear { store.offered(b) }
    }

    // MARK: The evening

    @ViewBuilder private func evening(_ v: Shown, _ now: Date) -> some View {
        let checks = store.eveningChecks(now), next = v.coming.first { $0.start > now }
        let stop = StopLine.words(due: store.ownDue(now).map(\.text), reportDue: v.list.ready.contains { if case .report = $0 { return true } else { return false } }, tonight: next.map { ($0.title, $0.start.clock) },
                                  first: nextDay(now).map { "\($0.start.clock) \(TodayTalk.near($0.start, now))" })
        VStack(alignment: .leading, spacing: 6) {
            BigTitle(stop.title, wide: wide)
            Text(stop.line).font(Theme.Pic.plain).foregroundStyle(Theme.inkSecondary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(.bottom, 16)
        if let m = checks.list.first { check(m, checks.at, checks.total, now).padding(.bottom, 16) }
        else if v.live.isEmpty, let c = v.list.first.first { item(c, nil, openID != Self.folded, now).glassCard().padding(.bottom, 16) }
        if !wide, next != nil { nextRow(v, now) }
        tomorrowRow(v, now)
        movedRow(now)
        moreRow(v)
        Button { withAnimation { dayDone = TodayLog.day(now) }; store.countedOnce(.evening) } label: { Text("Done for today").font(Theme.Pic.buttonWide).frame(maxWidth: .infinity, minHeight: 34) }.buttonStyle(SmallButtonStyle(primary: false)).padding(.top, 8)
    }

    /// One quick check: yes, not yet and when, or not known.
    private func check(_ m: Matter, _ n: Int, _ of: Int, _ now: Date) -> some View {
        let own = store.ownAction(m) != nil
        func after(_ change: () -> Void) {
            withAnimation(.easeOut(duration: 0.2)) { change(); laterFor = nil }
            if store.eveningChecks(now).list.isEmpty { store.countedOnce(.evening) }
        }
        return VStack(alignment: .leading, spacing: 10) {
            PicLabel(of == 1 ? "QUICK CHECK" : "QUICK CHECK, \(n) OF \(of)")
            Text(store.eveningQuestion(m, now: now) ?? m.title).font(Theme.Pic.question).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
            if laterFor == m.id, own {
                small("When, then?")
                FlowButtons {
                    ForEach([1, 2, 5], id: \.self) { k in
                        let d = BackPlan.workday(now, k, .current), t = TodayTalk.near(d, now)
                        Button(t.prefix(1).uppercased() + t.dropFirst()) { after { store.notYet(m, until: d) } }.buttonStyle(SmallButtonStyle(primary: k == 1))
                    }
                    Button("No date") { after { store.putOff(m) } }.buttonStyle(SmallButtonStyle(primary: false))
                }
                DatePicker("Another day", selection: Binding(get: { BackPlan.workday(now, 1, .current) }, set: { d in after { store.notYet(m, until: d) } }), in: now.addingTimeInterval(86_400)..., displayedComponents: .date).font(Theme.Pic.plain).tint(Theme.accentText)
            } else {
                FlowButtons {
                    Button("Yes") { after { store.checkedYes(m) }; TubeDrums.play(.done) }.buttonStyle(SmallButtonStyle(primary: true))
                    Button("Not yet") { if own { withAnimation(.easeOut(duration: 0.2)) { laterFor = m.id } } else { after { store.putOff(m) } } }.buttonStyle(SmallButtonStyle(primary: false))
                    Button("I don\u{2019}t know") { after { store.dontKnow(m, now: now) } }.buttonStyle(SmallButtonStyle(primary: false))
                }
            }
            Button { show(m) } label: { Text("Why \u{203A}").font(Theme.Pic.button).foregroundStyle(Theme.link).frame(minWidth: 44, minHeight: 36, alignment: .leading).contentShape(Rectangle().inset(by: -4)) }.buttonStyle(.plain).accessibilityLabel("Why, and everything else you can do with it")
        }
        .frame(maxWidth: .infinity, alignment: .leading).glassCard()
    }

    private func nextDay(_ now: Date) -> UpcomingMeeting? {
        Demo.isOn ? Demo.tomorrow(now) : CalendarReminders.shared.meetings(from: Calendar.current.startOfDay(for: now.addingTimeInterval(86_400)), to: now.addingTimeInterval(4 * 86_400)).sorted { $0.start < $1.start }.first
    }

    // MARK: iPad and Mac, the right side

    /// The next meeting, until Why or a row puts something else here.
    @ViewBuilder private func beside(_ v: Shown, _ now: Date) -> some View {
        if let p = picked.flatMap(DayPart.init(rawValue:)) {
            HStack { Spacer(); Button("Close") { withAnimation(.easeOut(duration: 0.2)) { picked = nil } }.buttonStyle(SmallButtonStyle(primary: false, compact: true)) }
            partView(p, v, now)
        } else if let n = v.live.firstIndex(where: { $0.id == picked }) {
            let m = v.live[n]
            HStack(spacing: 10) {
                Text("\(n + 1) of \(v.live.count)").font(Theme.Pic.subStrong).foregroundStyle(Theme.inkSecondary).frame(maxWidth: .infinity, alignment: .leading)
                if v.live.count > 1 { Button("Next") { withAnimation(.easeOut(duration: 0.2)) { picked = v.live[(n + 1) % v.live.count].id } }.buttonStyle(SmallButtonStyle(primary: false, compact: true)) }
                Button("Close") { withAnimation(.easeOut(duration: 0.2)) { picked = nil } }.buttonStyle(SmallButtonStyle(primary: false, compact: true))
            }
            // The one on the left isn't said twice.
            MatterPage(matter: m, wide: true, bare: n == 0 && v.moment != .evening, push: push, done: { withAnimation(.easeOut(duration: 0.2)) { picked = nil } }, ask: ask).id(m.id)
        } else if let m = v.coming.first {
            VStack(alignment: .leading, spacing: 14) {
                meetingTop(m, briefs[MeetingBrief.id(m.title, m.start)] ?? store.meetingBrief(m, now: now), label: m.start <= now ? "NOW" : "NEXT, \(m.start.clock)", record: true)
                if v.coming.count > 1 {
                    PicLabel("LATER TODAY").padding(.top, 6)
                    VStack(alignment: .leading, spacing: 0) { ForEach(Array(v.coming.dropFirst()), id: \.self) { laterRow($0) } }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading).glassCard()
        } else if let m = nextDay(now) {
            VStack(alignment: .leading, spacing: 14) { meetingTop(m, store.meetingBrief(m, now: now), label: "\(TodayTalk.near(m.start, now).uppercased()), \(m.start.clock)", record: false) }.frame(maxWidth: .infinity, alignment: .leading).glassCard()
        } else {
            small(v.todays.isEmpty ? "No meetings today." : "No more meetings today.")
            if !v.lines.isEmpty { projectLines(v.lines) }
        }
    }

    private func laterRow(_ m: UpcomingMeeting) -> some View {
        let n = toAsk(briefs[MeetingBrief.id(m.title, m.start)])
        return Button { open(m) } label: {
            HStack(spacing: 10) {
                Text(m.start.clock).font(Theme.Pic.soft).foregroundStyle(Theme.inkSecondary).frame(minWidth: 56, alignment: .leading)
                Text(m.title).font(Theme.Pic.text).foregroundStyle(Theme.ink).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
                if n > 0 { small("\(n) to ask") }
            }
            .frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityHint("Opens the brief for this meeting")
    }

    // MARK: What the rows open

    @ViewBuilder private func partView(_ p: DayPart, _ v: Shown, _ now: Date) -> some View {
        switch p {
        case .say:
            BigTitle("If someone asks", wide: wide)
            sayCard(now, most: 20, label: false)
            if store.dayRun == nil {
                let said = under(v.coming, now)
                if !said.isEmpty { ReadingDoc(said.map { ReadingPart($0, .body, before: 6) }).glassCard() }
            }
            if !v.lines.isEmpty { projectLines(v.lines) }
        case .meetings:
            BigTitle("Your day", wide: wide)
            VStack(alignment: .leading, spacing: 0) { ForEach(v.coming, id: \.self) { meetingRow($0, now) } }.glassCard()
        case .moved:
            BigTitle("What changed today", wide: wide)
            moved(now)
        case .more:
            BigTitle(MoreLine.title(v.list.more, due: v.list.dueInMore), wide: wide)
            everythingElse(v, now)
        }
    }

    /// Everything Today holds behind its first lines, what's due first.
    @ViewBuilder private func everythingElse(_ v: Shown, _ now: Date) -> some View {
        let l = v.list, list = l.otherMatters.filter { l.dueMatters.contains($0.id) } + l.otherMatters.filter { !l.dueMatters.contains($0.id) }, cards = l.due + l.otherFirst
        if !list.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                PicLabel(l.isEvening ? "UNTIL MORNING" : "AFTER THE FIRST").padding(.bottom, 5)
                ForEach(Array(list.enumerated()), id: \.element.id) { n, m in
                    if n > 0 { hair }
                    matterRow(m, due: l.dueMatters.contains(m.id))
                }
            }
            .glassCard()
        }
        if !cards.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                PicLabel(l.due.isEmpty ? "ALSO YOURS" : "DUE TODAY").padding(.bottom, 5)
                ForEach(Array(cards.enumerated()), id: \.element.id) { n, c in
                    if n > 0 { hair }
                    item(c, nil, openID == c.id, now)
                }
            }
            .glassCard()
        }
        answers(l.answers, now)
        readyCard(l, now)
        unrecorded(l.unrecorded)
        if v.moment != .evening { moved(now) }
        restCard(l, now)
        others
        if v.moment == .evening { sayCard(now, most: 20); if !v.lines.isEmpty { projectLines(v.lines) } }
        explain
        handled(now)
    }

    private func matterRow(_ m: Matter, due: Bool) -> some View {
        let mark = store.work.matterMark(m.id), told = mark?.state == "settled", who = DayRules.left(m, mark ?? MatterMark(id: m.id)).first?.who
        return HStack(spacing: 4) {
            Button { show(m) } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(told ? "Tell \(who ?? "them") about \(m.project.isEmpty ? "it" : m.project)" : m.title).font(Theme.Pic.text).foregroundStyle(Theme.ink)
                    Text(told ? "The words are ready." : m.line).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
                    if !told, let b = m.best { (Text("What I\u{2019}d do: ").font(Theme.Pic.subStrong).foregroundColor(Theme.link) + Text(b.label).font(Theme.Pic.sub).foregroundColor(Theme.ink)) }
                    if due { Text("Due today").font(Theme.Pic.subStrong).foregroundStyle(Theme.warning) }
                    if mark?.isStuck == true { Text("Put off \(mark?.putOff.count ?? 0) times").font(Theme.Pic.subStrong).foregroundStyle(Theme.warning) }
                }
                .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityHint(wide ? "Shows it here" : "Opens it")
            Menu { Button("Not today") { store.putOff(m) }; Button("Drop it", role: .destructive) { store.drop(m) } } label: { Image(systemName: "ellipsis").font(Theme.icon).foregroundStyle(Theme.inkSecondary).frame(width: 44, height: 44).contentShape(Rectangle()) }
                .buttonStyle(.plain).accessibilityLabel("More about \(m.title)")
        }
        .padding(.vertical, 8)
    }

    @ViewBuilder private func sayCard(_ now: Date, most: Int, label: Bool = true) -> some View {
        let all = store.sayable(now), list = Array(all.prefix(most))
        if !list.isEmpty {
            VStack(alignment: .leading, spacing: 9) {
                // The page it's on says it already, except in the evening.
                if label { PicLabel("IF SOMEONE ASKS") }
                ForEach(list) { s in
                    Button { push(.project(s.project)) } label: {
                        VStack(alignment: .leading, spacing: 1) {
                            (Text("\(s.project): ").foregroundColor(Theme.ink) + Text(s.state).foregroundColor(s.warn ? Theme.warning : Theme.link)).font(Theme.Pic.text)
                            Text(s.words).font(Theme.Pic.plain).foregroundStyle(Theme.ink)
                        }
                        .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityHint("Opens \(s.project)")
                }
                HStack(spacing: 10) {
                    Button(copiedSay ? "Copied" : "Copy") { Platform.pasteboardString = all.map { "\($0.project): \($0.words)" }.joined(separator: "\n"); copiedSay = true; Platform.announce("Copied") }.buttonStyle(SmallButtonStyle(primary: false, compact: true))
                    if all.count > list.count { small("and \(all.count - list.count) more in the copy") }
                }
            }
            .glassCard()
        }
    }

    // MARK: What meetings answered

    @ViewBuilder private func answers(_ all: [HeardAnswer], _ now: Date) -> some View {
        if !all.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                PicLabel("FROM \((Set(all.map(\.meetingTitle)).count == 1 ? all[0].meetingTitle : "YOUR MEETINGS").uppercased())")
                ForEach(Array(all.enumerated()), id: \.element.id) { n, a in
                    if n > 0 { hair }
                    answerRow(a, now)
                }
            }
            .glassCard()
        }
    }

    private func answerRow(_ a: HeardAnswer, _ now: Date) -> some View {
        let next = a.answered ? nil : store.nextChance(a, now: now)
        return VStack(alignment: .leading, spacing: 7) {
            VStack(alignment: .leading, spacing: 2) {
                Text(a.answered ? a.answer : "It didn\u{2019}t come up: \(Tell.lower(a.question))").font(Theme.Pic.text).foregroundStyle(Theme.ink)
                if a.answered { small("You wanted to know: \(Tell.lower(a.question))") }
                else if let next { small("\(next.title) is the next chance, \(TodayTalk.near(next.start, now)) at \(next.start.clock).") }
            }
            .fixedSize(horizontal: false, vertical: true)
            FlowButtons {
                if a.answered {
                    reply("That\u{2019}s right") { store.keepAnswer(a) }
                    reply("What was said") { push(.meeting(a.meetingID)) }
                    reply("Not that") { store.dropAnswer(a) }
                } else {
                    if let next { reply("Ask then") { store.askLater(a, at: next) } }
                    reply("Drop it") { store.dropAnswer(a) }
                }
            }
        }
    }

    private func question(_ b: MeetingBrief) -> String? {
        guard let a = b.asks.first(where: { !store.wasAsked($0, b) }) else { return nil }
        return "Ask" + (a.who.map { " \($0)" } ?? "") + ": " + Tell.lower(a.text)
    }

    private func meetingRow(_ m: UpcomingMeeting, _ now: Date) -> some View {
        let b = briefs[MeetingBrief.id(m.title, m.start)], q = b.flatMap(question), more = b.map { $0.asks.count + $0.between.count - (q == nil ? 0 : 1) } ?? 0
        let layout = large ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2)) : AnyLayout(HStackLayout(alignment: .top, spacing: 10))
        return Button { open(m) } label: {
            HStack(spacing: 8) {
                layout {
                    Text(m.start <= now ? "Now" : m.start.clock).font(Theme.Pic.time).foregroundStyle(Theme.link).lineLimit(1).fixedSize().frame(minWidth: 50, alignment: .leading)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(m.title).font(Theme.Pic.text).foregroundStyle(Theme.ink)
                        Text(q.map { $0 + (more > 0 ? " And \(more) more." : "") } ?? (more > 0 ? "\(more) \(more == 1 ? "thing" : "things") between you" : "Nothing to ask")).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
                    }
                    .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                }
                Image(systemName: "chevron.right").font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.inkSecondary).accessibilityHidden(true)
            }
            .padding(.vertical, 6).frame(minHeight: 48).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityHint("Opens the brief for this meeting")
    }

    // MARK: What moved, and what wasn't recorded

    private func movedLines(_ now: Date) -> [MovedLine] {
        guard let r = store.dayRun, now.timeIntervalSince(r.madeAt) < 36 * 3600 else { return [] }
        return r.known.map { MovedLine(lead: "Now known: ", text: $0) } + r.changed.map { MovedLine(lead: "", text: $0) } + (r.plan.isEmpty ? [] : [MovedLine(lead: "The plan: ", text: r.plan)])
    }

    @ViewBuilder private func moved(_ now: Date) -> some View {
        let lines = movedLines(now)
        if !lines.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                PicLabel("WHAT MOVED")
                ForEach(Array(lines.enumerated()), id: \.offset) { _, l in
                    (Text(l.lead).font(Theme.Pic.text).foregroundColor(Theme.link) + Text(l.text).font(Theme.Pic.plain).foregroundColor(Theme.ink)).fixedSize(horizontal: false, vertical: true)
                }
            }
            .textSelection(.enabled).glassCard()
        }
    }

    private func unrecorded(_ list: [UpcomingMeeting]) -> some View {
        ForEach(list, id: \.self) { m in
            let id = MeetingBrief.id(m.title, m.start)
            VStack(alignment: .leading, spacing: 9) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(m.title) wasn\u{2019}t recorded").font(Theme.Pic.text).foregroundStyle(Theme.ink)
                    small("Anything to remember from it?")
                }
                if noting == id { SayBox(prompt: "What happened?", button: "Tell Jonas") { t in noting = nil; store.sawUnrecorded(m); ask("\(m.title), today at \(m.start.clock), wasn\u{2019}t recorded. This is what happened: \(t)") } }
                FlowButtons {
                    if noting != id { reply("Add a note") { noting = id } }
                    reply("Nothing") { store.sawUnrecorded(m) }
                }
            }
            .glassCard()
        }
    }

    // MARK: What's ready, and everything else

    @ViewBuilder private func readyCard(_ l: DayList, _ now: Date) -> some View {
        if !l.ready.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                PicLabel("READY FOR YOU").padding(.bottom, 5)
                ForEach(Array(l.ready.enumerated()), id: \.element.id) { n, c in
                    if n > 0 { hair }
                    // The first is open.
                    item(c, nil, openID == c.id || openID == nil && n == 0, now)
                }
            }
            .glassCard()
        }
    }

    @ViewBuilder private func restCard(_ l: DayList, _ now: Date) -> some View {
        if !l.rest.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                PicLabel("NOTHING HERE IS HOLDING ANYTHING UP").padding(.bottom, 5)
                ForEach(Array(l.rest.enumerated()), id: \.element.id) { n, c in
                    if n > 0 { hair }
                    item(c, nil, openID == c.id, now)
                }
            }
            .glassCard()
        }
    }
}

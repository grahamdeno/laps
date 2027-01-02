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
    /// In the evening, the user's own that are late or due today and aren't one of the checks: said on the page itself, with what can be done (0.68).
    var onPage: [MeetingStore.Due] = []
    /// The user's own due today, by id.
    var dueIDs: Set<String> = []
    var dueMatters: Set<String> = []
    /// Taken to do outside the app, asked about tonight (0.76). Several messages are one question.
    var hands: [Handed] = []
    var messages: [Handed] = []
    var handAsks: Int { hands.count + (messages.isEmpty ? 0 : 1) }

    var isEvening: Bool { moment == .evening }
    /// Matters beside what's on the page.
    var otherMatters: [Matter] { isEvening ? live.filter { m in !checks.contains { $0.id == m.id } && !onPage.contains { $0.id.uuidString == m.lead?.id } } : Array(live.dropFirst()) }
    var otherFirst: [TodayCard] { onPage.isEmpty ? Array(first.dropFirst()) : first.filter { c in !onPage.contains { "a-" + $0.id.uuidString == c.id } } }
    private var top: Int { isEvening && !(live.isEmpty && onPage.isEmpty && handAsks == 0) ? checks.count + onPage.count + handAsks : live.isEmpty && first.isEmpty ? 0 : 1 }
    /// Nothing is left on the page tonight.
    var isStopped: Bool { isEvening && top == 0 }
    var more: Int { otherMatters.count + otherFirst.count + due.count + ready.count + answers.count + unrecorded.count }
    var dueCount: Int { onPage.count + checks.filter { dueMatters.contains($0.id) }.count + dueInMore + (!isEvening && (live.first.map { dueMatters.contains($0.id) } ?? first.first.map { dueIDs.contains($0.id) } ?? false) ? 1 : 0) }
    var count: Int { top + more }
    var dueInMore: Int { otherMatters.filter { dueMatters.contains($0.id) }.count + otherFirst.filter { dueIDs.contains($0.id) }.count + due.count }
    var topID: String? { isEvening ? checks.first?.id : live.first?.id ?? first.first?.id }
}

extension MeetingStore {
    func dayList(_ cards: [TodayCard], now: Date) -> DayList {
        // In the order the user settled this morning, once they have (0.75).
        let live = DayOrder.sorted(Array(liveMatters(now).prefix(DayPrompt.most + liveMatters(now).filter { $0.added != nil }.count)), by: DayOrder.ids(TodayLog.day(now))) { $0.id }, covered = covered(by: live, now: now)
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
        if d.isEvening {
            // Two at most, chosen once: finishing one doesn't bring another, and the rest keep until morning (0.75).
            let asks = eveningChecks(now).list, asked = Set(asks.compactMap { $0.lead?.id })
            let owed = ownDue(now).filter { !asked.contains($0.id.uuidString) }.sorted { $0.on < $1.on }
            // What the user took with them comes first (0.76): half an hour old at least, and not for another day.
            let out = handedOpen(now).filter { !$0.waits(now) && (Demo.isOn || now.timeIntervalSince($0.at) > 1800) }, said = out.filter { $0.known == .message }
            let single = out.filter { $0.known != .message || said.count == 1 }
            let ids = single.map { "hand-" + $0.id.uuidString } + (said.count > 1 ? ["hand-messages"] : []) + owed.map { "due-" + $0.id.uuidString } + asks.map { "ask-" + $0.id }
            let two = Demo.isOn ? Array(ids.prefix(EveningTwo.most)) : EveningTwo.chosen(MeetingStore.storyDay(now), from: ids)
            d.hands = single.filter { two.contains("hand-" + $0.id.uuidString) }
            d.messages = two.contains("hand-messages") && said.count > 1 ? said : []
            d.onPage = owed.filter { two.contains("due-" + $0.id.uuidString) }
            d.checks = asks.filter { two.contains("ask-" + $0.id) }
            let shown = Set(d.onPage.map { "a-" + $0.id.uuidString })
            d.due.removeAll { shown.contains($0.id) }
        }
        return d
    }

    /// What the tab and the sidebar count: the same as the page.
    func todayCount(now: Date, hasKey: Bool) -> Int {
        if UserDefaults.standard.string(forKey: "dayDone") == TodayLog.day(now), dayMoment(now) == .evening { return 0 }
        let d = dayList(todayStack(now: now, hasKey: hasKey, triage: 0), now: now)
        // Nothing left tonight is nothing: the rest keeps until morning, a tap away (0.75).
        return d.isStopped ? 0 : d.isEvening ? d.onPage.count + d.checks.count + d.handAsks : d.count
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
enum DayPart: String { case say, meetings, moved, more, settled, hands }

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
            let soon = soonMeeting(v, now), ended = soon == nil && !v.isDone ? store.justEnded(now) : nil
            let (key, title) = onTop(v, soon, ended?.meeting)
            // Today is the conversation (0.65): the page opens it, and what's said goes on under it.
            DiscussionView(today: TodayPage(header: AnyView(topBar(v, now)), item: AnyView(VStack(alignment: .leading, spacing: 0) { column(v, soon, ended, now) }.frame(maxWidth: .infinity, alignment: .leading)),
                                            links: AnyView(VStack(alignment: .leading, spacing: 0) { after(v, soon, ended, now) }),
                                            side: wide ? AnyView(VStack(alignment: .leading, spacing: 14) { beside(v, now) }) : nil, sideFirst: picked != nil, key: key, title: title,
                                            suggestions: key == v.live.first?.id ? TodayTalk.replies(v.live.first) : [], find: { push(.find) },
                                            refresh: { Task { await TodayRefresh.shared.run(store) } }),
                           about: AskAbout.today(store), discussion: store.discussions.first { $0.id == TodayThread.id(now) } ?? Discussion(id: TodayThread.id(now), scope: .all))
                .id(TodayThread.id(now))
            .onChange(of: list.topID, initial: true) { _, id in
                TodayTop.id = id
            }
            // The day's plan as it was first seen, so what's done can be told from what's left. Yesterday's run never sets today's order.
            .onChange(of: "\(list.topID ?? "")\(store.dayRun?.madeAt.timeIntervalSince1970 ?? 0)", initial: true) { _, _ in
                let day = TodayLog.day(now), fresh = store.dayRun.map { Calendar.current.isDate($0.madeAt, inSameDayAs: now) } ?? false
                guard !list.isEvening, !list.live.isEmpty else { return }
                if dayStarted != day { dayStarted = day }
                if fresh, DayOrder.ids(day).isEmpty { DayOrder.set(Array(list.live.map(\.id).prefix(DayOrder.most)), day) }
            }
            .onAppear { store.countedOnce(.opened); if list.isEvening { store.countedOnce(.evenings) } }
            .onChange(of: list.isEvening) { _, on in if on { store.countedOnce(.evenings) } }
        }
    }

    // MARK: The page

    /// What's on top, as a key and in words.
    private func onTop(_ v: Shown, _ soon: UpcomingMeeting?, _ ended: Meeting?) -> (String, String) {
        if v.isDone { return ("done", "") }
        if let soon { return ("meeting " + MeetingBrief.id(soon.title, soon.start), soon.title) }
        if let h = handed(v) { return ("handed " + h.id.uuidString, h.title) }
        if let ended { return ("ended " + ended.id.uuidString, ended.title) }
        if let t = usage.passed(Date()) { return ("usage \(t)", "What Jonas uses this month") }
        if v.moment == .evening { return ("evening", "Before you stop") }
        return (v.list.topID ?? "", v.live.first?.title ?? "")
    }

    /// The one thing on top.
    @ViewBuilder private func column(_ v: Shown, _ soon: UpcomingMeeting?, _ ended: (meeting: Meeting, steps: [Settle.Step])?, _ now: Date) -> some View {
        if v.isDone {
            ended_(now)
        } else if let soon {
            meetingUp(soon, v, now).padding(.bottom, 14)
        } else if let h = handed(v) {
            HandedTold(h: h, now: now, ask: ask).padding(.bottom, 14)
        } else if let ended {
            cameBack(ended.meeting, v, now)
            EndedChanges(meeting: ended.meeting, steps: ended.steps, look: { Give.shared.checking = .init(id: ended.meeting.id) }, later: { UserDefaults.standard.set(ended.meeting.id.uuidString, forKey: "endedLater"); store.objectWillChange.send() }, summary: { push(.meeting(ended.meeting.id)) })
                .padding(.bottom, 14)
            if let f = v.list.answers.first(where: { $0.action != nil }) { SoundsFinished(answer: f).padding(.bottom, 14) }
        } else if let t = usage.passed(now) {
            UsageTold(amount: t) { push(.usage) }.padding(.bottom, 14)
        } else if v.moment == .evening {
            evening(v, now)
        } else if starts(v, now) {
            starting(v, now).padding(.bottom, 14)
        } else {
            VStack(alignment: .leading, spacing: 0) {
                let near = nearMeeting(v, now)
                if let near, near.start.timeIntervalSince(now) <= 1800 { meetingLine(near, now).padding(.bottom, 22) }
                top(v, now)
                if !wide || picked != nil { thenList(v, now) }
                ReportsReady(push: push)
                if !wide || picked != nil { if let near, near.start.timeIntervalSince(now) > 1800 { meetingLine(near, now).padding(.top, 24) } }
            }
            .padding(.bottom, 14)
        }
    }

    /// What was just given, until "What's next?". In the evening it's asked about instead.
    private func handed(_ v: Shown) -> Handed? { v.moment == .evening ? nil : hand.latest.flatMap { id in store.work.handed.first { $0.id == id && $0.isOpen } } }

    /// After a meeting: what was seen to be done, what wasn't heard, and what the meeting turned around (0.76, drawing 90).
    @ViewBuilder private func cameBack(_ m: Meeting, _ v: Shown, _ now: Date) -> some View {
        let seen = store.handedSeen(now, by: m.id)
        // Only what this meeting could have settled: the same project, or the person was there.
        let on = Set(MeetingLibrary.projects(of: m).map(MeetingLibrary.key))
        let left = store.handedOpen(now).filter { h in !h.waits(now) && h.at < m.startedAt && (on.contains(MeetingLibrary.key(h.project)) || h.who.map { MeetingBrief.isHere($0, m.attendees ?? []) } ?? false) }.prefix(2)
        let turned = v.live.first { x in (x.at ?? .distantPast) > m.startedAt && store.dayRun?.updatedAfter == m.title }
        if !seen.isEmpty || !left.isEmpty || turned != nil {
            VStack(alignment: .leading, spacing: 18) {
                Text("Here\u{2019}s what came back").font(Theme.Pic.question).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
                CameBack(list: seen)
                if !left.isEmpty {
                    VStack(alignment: .leading, spacing: 0) {
                        PicLabel("I DIDN\u{2019}T HEAR").padding(.bottom, 4)
                        ForEach(Array(left)) { h in hair; HandedRow(h: h, now: now, ask: ask) }
                    }
                }
                AlsoFinished()
                if let x = turned {
                    VStack(alignment: .leading, spacing: 10) {
                        PicLabel("THIS CHANGES THINGS")
                        sentence(x.line.isEmpty ? x.title : x.line)
                        WideButton("What should I do about it?") {
                            UserDefaults.standard.set(m.id.uuidString, forKey: "endedLater")
                            dayStarted = TodayLog.day(now)
                            bringUp(x.id, v, now)
                            store.objectWillChange.send()
                        }
                    }
                }
            }
            .frame(maxWidth: 760, alignment: .leading).padding(.bottom, 22)
        }
    }

    /// Said on Today, with what it's about: kept with the conversation under the page.
    private func tellWhy(_ m: Matter, _ lead: String, _ t: String) { noting = nil; ask("\(lead): \u{201C}\(m.title)\u{201D}. \(t)") }

    // MARK: Starting the day (0.75, drawing 87)

    /// The plan is on the page from the start (0.77, drawing 97); the order takes the page only while it's being changed.
    private func starts(_ v: Shown, _ now: Date) -> Bool { v.moment != .evening && v.live.count > 1 && ordering != nil }

    /// Today's list: what was settled this morning, with what's done crossed out, then anything newer.
    private func orderRows(_ v: Shown, _ now: Date) -> [DayOrderList.Row] {
        _ = orders
        let ids = DayOrder.ids(TodayLog.day(now)), all = store.dayRun?.matters ?? []
        func row(_ m: Matter, done: Bool) -> DayOrderList.Row { .init(id: m.id, title: m.title, why: done ? "" : why(m, now), done: done) }
        let gone = ids.compactMap { id in v.live.contains { $0.id == id } ? nil : all.first { $0.id == id } }.filter { ["done", "settled", "dropped"].contains(store.work.matterMark($0.id)?.state ?? "") || !store.isOpen($0) }
        let known = v.live.map { row($0, done: false) } + gone.map { row($0, done: true) }
        return DayOrder.sorted(known, by: ids) { $0.id }
    }

    /// Jonas's reason, else how late it is, else what it's about.
    private func why(_ m: Matter, _ now: Date) -> String {
        if let p = m.place, !p.isEmpty { return p }
        if let a = store.ownAction(m), let mt = m.lead?.meeting.flatMap({ store.meeting($0) }), let d = ActionDue.date(from: a.due, meetingDate: mt.startedAt) { return FrontLines.due(d, now: now) }
        return m.line
    }

    @ViewBuilder private func starting(_ v: Shown, _ now: Date) -> some View {
        let rows = orderRows(v, now), shown = ordering.map { ids in DayOrder.sorted(rows, by: ids) { $0.id } } ?? rows
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Here\u{2019}s the order I\u{2019}d work in").font(Theme.Pic.question).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
                if let o = store.dayRun?.opening, store.dayRun.map({ Calendar.current.isDate($0.madeAt, inSameDayAs: now) }) ?? false { Text(store.named(o)).font(Theme.Pic.answer).foregroundStyle(Theme.ink) }
            }
            .fixedSize(horizontal: false, vertical: true)
            DayOrderList(rows: shown, move: { id, by in withAnimation(.easeOut(duration: 0.2)) { ordering = DayOrder.moved(shown.map(\.id), id, by: by) } })
            WideButton("That\u{2019}s my order") { DayOrder.set(shown.map(\.id), TodayLog.day(now)); withAnimation(.easeOut(duration: 0.2)) { ordering = nil; orders += 1 } }
            WordButton("Leave it as it was") { withAnimation(.easeOut(duration: 0.2)) { ordering = nil } }
        }
        .frame(maxWidth: 760, alignment: .leading)
    }

    /// Works on this one now: it goes ahead of the ones still open.
    private func bringUp(_ id: String, _ v: Shown, _ now: Date) {
        let rows = orderRows(v, now), done = rows.filter(\.done).map(\.id), rest = rows.filter { !$0.done && $0.id != id }.map(\.id)
        DayOrder.set(done + [id] + rest, TodayLog.day(now))
        withAnimation(.easeOut(duration: 0.2)) { orders += 1; explaining = nil; if wide { picked = nil } }
    }

    /// What was just finished.
    @ViewBuilder private func placeLine(_ m: Matter, _ v: Shown, _ now: Date) -> some View {
        if let d = orderRows(v, now).last(where: \.done) {
            HStack(alignment: .firstTextBaseline, spacing: 9) { Pic(.check, 18, color: Theme.live); Text("Done: \(d.title)").font(Theme.Pic.subStrong).foregroundStyle(Theme.live).fixedSize(horizontal: false, vertical: true) }.accessibilityElement(children: .combine)
        }
    }

    // MARK: The plan under it (0.77)

    /// Everything else in today's plan, in order, as plain lines. A tap brings one up now.
    @ViewBuilder private func thenList(_ v: Shown, _ now: Date) -> some View {
        if v.live.count > 1 {
            VStack(alignment: .leading, spacing: 0) {
                HStack { PicLabel("THEN").accessibilityAddTraits(.isHeader); Spacer(minLength: 8); WordButton("Change the order", quiet: true) { withAnimation(.easeOut(duration: 0.2)) { ordering = orderRows(v, now).map(\.id) } } }
                ForEach(v.live.dropFirst()) { m in
                    hair
                    Button { bringUp(m.id, v, now) } label: {
                        HStack(alignment: .top, spacing: 10) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(store.named(m.title)).font(Theme.Pic.text).foregroundStyle(Theme.ink)
                                if let x = nextMove(m, now) {
                                    HStack(alignment: .firstTextBaseline, spacing: 6) { Image(systemName: x.symbol).font(Theme.caption.weight(.semibold)).accessibilityHidden(true); Text(x.words).font(Theme.Pic.subStrong) }.foregroundStyle(Theme.ink)
                                }
                                small(([m.minutes.map { "\($0) \($0 == 1 ? "minute" : "minutes")" }, store.toYou(why(m, now))].compactMap { $0 }.filter { !$0.isEmpty }.map { MeetingBrief.ended($0) }.joined(separator: " ")).trimmingCharacters(in: CharacterSet(charactersIn: ".")))
                            }
                            .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                            Image(systemName: "chevron.right").font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.link).padding(.top, 4).accessibilityHidden(true)
                        }
                        .padding(.vertical, 11).frame(minHeight: 48).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityHint("Works on this one now")
                }
            }
            .padding(.top, 26).frame(maxWidth: 760, alignment: .leading)
        }
    }

    private func nearMeeting(_ v: Shown, _ now: Date) -> UpcomingMeeting? { v.coming.first { $0.start > now } }

    /// The next meeting, with what to ask in it. First on the page from half an hour before.
    private func meetingLine(_ m: UpcomingMeeting, _ now: Date) -> some View {
        let b = briefs[MeetingBrief.id(m.title, m.start)], ask = b?.asks.first { l in !(b.map { store.wasAsked(l, $0) } ?? false) }?.text, since = b?.since.first?.text, mins = Int((m.start.timeIntervalSince(now) / 60).rounded(.up))
        return Button { open(m) } label: {
            VStack(alignment: .leading, spacing: 3) {
                Text("\(m.start.clock) \(m.title)" + (mins <= 30 ? ", in \(mins) \(mins == 1 ? "minute" : "minutes")" : "")).font(Theme.Pic.text).foregroundStyle(Theme.ink)
                if let since { small("Last time: " + MeetingBrief.ended(since)) }
                small(ask.map { "Ask: " + $0 } ?? "Nothing to ask.")
                Text("Get ready \u{203A}").font(Theme.Pic.button).foregroundStyle(Theme.link).padding(.top, 2)
            }
            .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true).padding(.leading, 14).frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .leading) { Rectangle().fill(Theme.name).frame(width: 3) }.contentShape(Rectangle())
        }
        .buttonStyle(.plain).frame(maxWidth: 760, alignment: .leading).accessibilityHint("Opens what\u{2019}s worth knowing before it")
    }

    /// "5 things, about 30 minutes", then "4 left, about 25 minutes".
    private func planWords(_ v: Shown, _ now: Date) -> String? {
        guard v.moment != .evening, !v.isDone, !v.live.isEmpty else { return nil }
        let n = v.live.count, mins = v.live.compactMap(\.minutes), did = orderRows(v, now).contains(where: \.done)
        return (did ? "\(n) left" : n == 1 ? "1 thing" : "\(n) things") + (mins.count == n ? ", about \(mins.reduce(0, +)) minutes" : "")
    }

    /// A long one just before a meeting, when a later one fits.
    @ViewBuilder private func clockLine(_ v: Shown, _ now: Date) -> some View {
        if let next = v.coming.first(where: { $0.start > now }) {
            let left = Int(next.start.timeIntervalSince(now) / 60)
            if let n = DayOrder.fits(v.live, minutesLeft: left, minutes: { $0.minutes }) {
                VStack(alignment: .leading, spacing: 0) {
                    Text("\(next.title) is in \(left) \(left == 1 ? "minute" : "minutes"). This takes about \(v.live[0].minutes ?? 0) minutes.").font(Theme.Pic.answer).foregroundStyle(Theme.warning).fixedSize(horizontal: false, vertical: true)
                    WordButton("Do \u{201C}\(v.live[n].title)\u{201D} first, about \(v.live[n].minutes ?? 0) \(v.live[n].minutes == 1 ? "minute" : "minutes")") { bringUp(v.live[n].id, v, now) }
                }
            }
        }
    }

    /// What leads elsewhere, and when the page was worked out.
    @ViewBuilder private func after(_ v: Shown, _ soon: UpcomingMeeting?, _ ended: (meeting: Meeting, steps: [Settle.Step])?, _ now: Date) -> some View {
        if v.isDone { EmptyView() } else if let soon {
            links {
                if let m = v.live.first { WordButton("After it: \(m.title) \u{203A}", quiet: true) { show(m) } }
                WordButton("See the day \u{203A}", quiet: true) { seeDay = MeetingBrief.id(soon.title, soon.start) }
            }
        } else if ended != nil || v.moment != .evening { quiet(v, now) }
        if !v.isDone { PlacedLine(now: now) }
        asOf(store.dayRun).padding(.top, 10)
    }

    @ViewBuilder private func ended_(_ now: Date) -> some View {
        ended(now, more: false).padding(.bottom, 14)
        Button("Show the day again") { dayDone = "" }.buttonStyle(SmallButtonStyle(primary: false)).padding(.bottom, 16)
        links { tomorrowLink(now); settledLink(now); WordButton("Also needs you \u{203A}", quiet: true) { openPart(.more) } }
    }

    /// The day, how many things need him and when it was worked out, the play button and his initial.
    private func topBar(_ v: Shown, _ now: Date) -> some View {
        // In the evening, only what's asked for tonight.
        let two = v.list.isEvening && !v.list.isStopped
        let says = VStack(alignment: wide ? .leading : .center, spacing: 2) {
            if wide { BigTitle(now.formatted(.dateTime.weekday(.wide)), wide: wide) }
            if worker.working { busy } else if let plan = planWords(v, now) { small(plan) } else if v.moment == .evening, !v.isDone, case let r = store.dayRecap(now), r.held > 0 { small(r.saved) } else { small(NeedLine.words(v.isDone ? 0 : two ? v.list.onPage.count + v.list.checks.count + v.list.handAsks : v.list.count, due: two ? v.list.onPage.count + v.list.checks.filter { v.list.dueMatters.contains($0.id) }.count : v.list.dueCount, stopped: v.list.isStopped, at: store.dayRun?.asOf, updated: store.dayRun?.updatedAt != nil, now: now)) }
            // iPad and Mac have them beside the page.
            if !wide, let words = handedLink(now) { WordButton(words + " \u{203A}", quiet: true) { openPart(.hands) } }
        }
        return Group {
            if wide {
                HStack(alignment: .top, spacing: 12) { says; listen(v, now) }
            } else {
                // The app's own picture, which moves while Jonas works or talks (0.83).
                VStack(spacing: 6) {
                    ZStack(alignment: .top) {
                        PicturedName(name: "Today", words: now.formatted(.dateTime.weekday(.wide))) { TodayPicture(mood: voice.phase == .listening ? .listening : voice.phase == .speaking ? .speaking : worker.working || voice.phase == .thinking ? .thinking : .resting, loudness: { voice.loudness }) }
                        HStack(alignment: .top) { listen(v, now); Spacer(minLength: 0); InitialButton(go: settings) }
                    }
                    says.frame(maxWidth: .infinity)
                }
            }
        }
        .padding(.bottom, 18)
    }

    /// "2 out with you, 1 came back", or nothing.
    private func handedLink(_ now: Date) -> String? {
        let all = store.handedOpen(now), out = all.filter { !$0.waits(now) }.count, back = store.handedSeen(now).count
        let parts = [out > 0 ? "\(out) out with you" : all.isEmpty ? nil : "\(all.count) for later", back > 0 ? "\(back) came back" : nil].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }

    private var busy: some View {
        HStack(spacing: 9) {
            ProgressView().tint(Theme.accentText)
            small(refreshing.on && !refreshing.open ? refreshing.word : "Working through what you follow").contentTransition(.opacity).animation(.easeOut(duration: 0.2), value: refreshing.word)
        }
        .frame(minHeight: 30).accessibilityElement(children: .ignore).accessibilityLabel("Working through what you follow")
    }

    /// Quiet words that lead somewhere, under the one thing.
    private func links<C: View>(@ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 4) { hair; WrapRow(gap: 6, between: 0) { content() } }
    }

    /// iPad and Mac have these beside the page.
    @ViewBuilder private func quiet(_ v: Shown, _ now: Date) -> some View {
        if !wide || picked != nil {
            links {
                if let m = v.coming.first, m.start <= now || picked != nil {
                    let n = toAsk(briefs[MeetingBrief.id(m.title, m.start)])
                    WordButton("\(m.start <= now ? "Now" : "Next"): \(m.title)\(m.start <= now ? "" : " at \(m.start.clock)"). \(n == 0 ? "Nothing to ask" : n == 1 ? "1 thing to ask" : "\(n) things to ask") \u{203A}", quiet: true) { open(m) }
                }
                if v.coming.count > 1 { WordButton("\(v.coming.count - 1) more \(v.coming.count == 2 ? "meeting" : "meetings") today \u{203A}", quiet: true) { openPart(.meetings) } }
                waitingLink
                WordButton(UnderWay.link(v.list.more, due: v.list.dueInMore) + " \u{203A}", quiet: true) { openPart(.more) }
                if canSay(v) { WordButton("If someone asks \u{203A}", quiet: true) { openPart(.say) } }
                wrapLink(now)
            }
            if v.coming.isEmpty { CalendarAsk(otherwise: v.todays.isEmpty ? "No meetings today." : "No more meetings today.") }
        }
    }

    /// Meetings with changes still waiting for a yes (0.77; they were on the Meetings page).
    @ViewBuilder private var waitingLink: some View {
        let n = store.meetingsWaiting
        if n > 0 { WordButton("\(n) \(n == 1 ? "meeting waits" : "meetings wait") for your yes \u{203A}", quiet: true) { push(.settle) } }
    }

    /// The evening's page, from the afternoon on.
    @ViewBuilder private func wrapLink(_ now: Date) -> some View { if Calendar.current.component(.hour, from: now) >= 13 { WordButton("Wrap up my day \u{203A}", quiet: true) { withAnimation { WrapUpDay.set(true, now); store.objectWillChange.send() } } } }
    private func canSay(_ v: Shown) -> Bool { !v.lines.isEmpty || !store.sayable().isEmpty }
    @ViewBuilder private func settledLink(_ now: Date) -> some View { if !log.shown(now).isEmpty { WordButton("What you settled \u{203A}", quiet: true) { openPart(.settled) } } }
    @ViewBuilder private func tomorrowLink(_ now: Date) -> some View { if let m = nextDay(now) { WordButton("\(TodayTalk.near(m.start, now).prefix(1).uppercased() + TodayTalk.near(m.start, now).dropFirst()): \(m.title), \(m.start.clock) \u{203A}", quiet: true) { open(m) } } }

    private func small(_ t: String) -> some View { Text(t).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).fixedSize(horizontal: false, vertical: true) }

    /// When it was worked out, how old Jira is, and a way to do it again.
    @ViewBuilder private func asOf(_ run: DayRun?) -> some View {
        if !worker.working {
            if let p = worker.problem { Text(p).font(Theme.Pic.sub).foregroundStyle(Theme.warning).fixedSize(horizontal: false, vertical: true) }
            HStack(spacing: 4) {
                if let run {
                    small((run.updatedAfter.flatMap { t in run.updatedAt.map { "Updated after \(t), \($0.clock). " } } ?? "") + (Calendar.current.isDateInToday(run.madeAt) ? "" : "Worked out \(when(run.madeAt)). ") + (run.jiraAt.map { "Jira from \(TodayTalk.near($0, Date()))." } ?? "Work it through again"))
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
            if voice.phase == .speaking || voice.phase == .thinking { voice.stopSpeaking() } else if morning { push(.morning) } else { voice.sayBrief(aloud(v, now)) }
        } label: {
            Group { if voice.phase == .thinking { ProgressView().controlSize(.small) } else if voice.phase == .speaking { Image(systemName: "stop.fill").font(Theme.icon).foregroundStyle(Theme.link) } else { Pic(.play, 20, color: Theme.link) } }
                .frame(width: 50, height: 50).overlay(Circle().strokeBorder(Theme.outline, lineWidth: 1.5)).contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(voice.phase == .speaking ? "Stop" : voice.phase == .thinking ? "Getting ready. Tap to stop" : morning ? "Your morning, out loud" : "Listen")
    }

    private func aloud(_ v: Shown, _ now: Date) -> String {
        var said: [String] = store.sayable(now).map { "\($0.project) is \($0.state). \($0.words)" }
        if said.isEmpty { said = [v.headline] + under(v.coming, now) }
        for (n, m) in v.live.enumerated() {
            var t = MeetingBrief.ended(m.title) + " " + MeetingBrief.ended(m.line)
            if let b = m.best { t += " I would pick \(b.label). \(MeetingBrief.ended(b.why))" }
            said.append((n == 0 ? "What needs you. " : "") + t)
        }
        // A blank line is a new topic: Alfred stops for a moment (0.81).
        return said.joined(separator: "\n\n")
    }

    /// iPhone: its own page. iPad and Mac: the right side, and the same row puts it back.
    private func openPart(_ p: DayPart) {
        if p == .more { store.countedOnce(.more) }
        if wide { withAnimation(.easeOut(duration: 0.2)) { picked = picked == p.rawValue ? nil : p.rawValue } } else { push(.todayPart(p.rawValue)) }
    }

    private func toAsk(_ b: MeetingBrief?) -> Int { b.map { b in b.asks.filter { !store.wasAsked($0, b) }.count } ?? 0 }

    // MARK: The one matter

    @ViewBuilder private func top(_ v: Shown, _ now: Date) -> some View {
        if let m = v.live.first {
            matterTop(m, v, now)
        } else if v.list.first.isEmpty, v.list.due.isEmpty, store.dayRun != nil {
            finishLine(v, now)
        } else {
            if let to = opens(v.headline, now) {
                Button { push(to) } label: { Text(store.named(v.headline)).font(Theme.Pic.question).foregroundStyle(Theme.ink).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle()) }.buttonStyle(.plain).accessibilityHint("Opens what this is about")
            } else { Text(store.named(v.headline)).font(Theme.Pic.question).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading).accessibilityAddTraits(.isHeader) }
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

    /// Nothing needs the user: said out loud, with until when.
    private func finishLine(_ v: Shown, _ now: Date) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            NewsLabel("Nothing needs you", .ready)
            Text(FinishLine.title(until: v.coming.first { $0.start > now }?.start)).font(Theme.Pic.big).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
            Text(store.named(FinishLine.line(settled: log.shown(now).count, waiting: store.waitingOn(now)))).font(Theme.Pic.answer).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
            if !log.shown(now).isEmpty { WordButton("What you settled, and Undo") { openPart(.settled) } }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func headline(_ first: String?, _ own: String) -> String { MeetingBrief.ended(first ?? own) }

    /// One thing in plain words (0.77, drawing 97, approved 2026-12-31): what to do, what happens then, and one button. Everything else is behind "What it sets free" and the three dots.
    @ViewBuilder private func matterTop(_ m: Matter, _ v: Shown, _ now: Date) -> some View {
        let mark = store.work.matterMark(m.id), left = DayRules.left(m, mark ?? MatterMark(id: m.id)), told = mark?.state == "settled"
        let moves = store.moves(m, now: now), date = JiraBook.day(mark?.date ?? "") ?? m.best?.day
        let ready = told ? nil : readyWork(m), chosen = !told && m.choices.count > 1 && isChoice(moves.first), words = chosen || ready != nil ? nil : moves.first?.draft(date)
        let first = told || ready != nil || chosen ? nil : NextMove.askFirst(moves)
        VStack(alignment: .leading, spacing: 13) {
            placeLine(m, v, now)
            Text(store.named(headline(first, told ? "Tell \(left.first?.who == "Leaders" ? "leaders" : MeetingBrief.first(left.first?.who ?? "them")): \(Tell.lower(m.title))" : m.title))).font(wide ? Theme.Pic.bigWide : Theme.Pic.big).tracking(-0.4)
                .foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                // A tap opens it, with its own conversation (0.83, drawing 104); a name in it still opens the person.
                .onTapGesture { openMatter(m) }.accessibilityAddTraits([.isHeader, .isButton]).accessibilityHint("Opens it").accessibilityAction { openMatter(m) }
            if first != nil { (Text("After that: ").font(Theme.Pic.text) + Text(store.named(MeetingBrief.ended(m.title))).font(Theme.Pic.plain)).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true) }
            sentence(told ? "You decided this, and they haven\u{2019}t heard." : then(m, written: ready != nil || words != nil))
            if first == nil, !told, !m.unknown.isEmpty { (Text("Not known yet: ").font(Theme.Pic.text).foregroundColor(Theme.warning) + Text(store.named(m.unknown + (m.askWho.isEmpty ? "" : " \(MeetingBrief.first(m.askWho)) would know."))).font(Theme.Pic.plain).foregroundColor(Theme.ink)).fixedSize(horizontal: false, vertical: true) }
            if mark?.isStuck == true { Text("Put off \(mark?.putOff.count ?? 0) times. Do it, give it to someone, or drop it.").font(Theme.Pic.subStrong).foregroundStyle(Theme.warning).fixedSize(horizontal: false, vertical: true) }
            if let ready {
                StartedCard(item: ready, onToday: true, open: wide).id(ready.id)
            } else if chosen {
                DecisionCards(m: m, pick: { c in store.settle(m, c); TubeDrums.play(.right) }) { c in choiceWords(c, moves.first) }
                if noting == "neither" + m.id { SayBox(prompt: "What would you do instead?", button: "Tell Jonas") { tellWhy(m, "Neither of those", $0) } }
                else { WordButton("Neither") { noting = "neither" + m.id } }
            } else if let x = moves.first {
                WideButton(x.button) { act(x, m) }
                if first != nil { WordButton(moves[1].sent.map { "Don\u{2019}t ask first. Write to \(MeetingBrief.first($0.who))" } ?? "Don\u{2019}t ask first. Choose now") { if moves[1].sent != nil { act(moves[1], m) } else { show(m) } } }
            }
            clockLine(v, now)
            HStack(spacing: 14) {
                if let f = m.frees, !f.isEmpty { WordButton("What it sets free \u{203A}") { push(.frees(m.id)) } } else { WordButton("Why this one \u{203A}") { show(m) } }
                Spacer(minLength: 0)
                WordButton("Not this one") { store.putOff(m) }.accessibilityHint("Comes back tomorrow")
                MoreButton(spoken: "More: done, help me understand, that\u{2019}s not true") {
                    // Finished some other way, or it was a message and it's sent (0.75).
                    if !told { Button { if store.ownAction(m) != nil { store.finishAction(m) } else { store.finish(m) }; TubeDrums.play(.done) } label: { Label("It\u{2019}s done", systemImage: "checkmark") } }
                    if moves.count > 1 { Button(moves[1].words) { act(moves[1], m) } }
                    Button { withAnimation(.easeOut(duration: 0.2)) { explaining = explaining == m.id ? nil : m.id } } label: { Label(explaining == m.id ? "Hide the explanation" : "Help me understand", systemImage: "questionmark.circle") }
                    if !told { Button { withAnimation(.easeOut(duration: 0.2)) { noting = "wrong" + m.id } } label: { Label("That\u{2019}s not true", systemImage: "exclamationmark.bubble") } }
                    Button { show(m) } label: { Label("Everything about it", systemImage: "doc.text.magnifyingglass") }
                }
            }
            if noting == "wrong" + m.id { SayBox(prompt: "What\u{2019}s true?", button: "Tell Jonas") { tellWhy(m, "That\u{2019}s not true", $0) } }
            if explaining == m.id {
                UnderstandPart(matter: m, push: push) { AskAnywhere.shared.start(store, asking: "Help me understand this: \(m.title). Why does it matter, and what do I need to know to do it?") }
            }
            // With room, the words themselves, to read before opening them.
            if wide, let words { PicLabel("THE MESSAGE").padding(.top, 8); DraftWords(words: words) }
        }
        .frame(maxWidth: wide ? 640 : 760, alignment: .leading)
        .onChange(of: m.title + m.line, initial: true) { _, _ in AskAnywhere.shared.shows("today", "On top: \u{201C}\(m.title)\u{201D}. \(m.line)\(m.project.isEmpty ? "" : " Project: \(m.project).")" + (moves.first?.draft(date).map { " Words written, not sent: \u{201C}\($0)\u{201D}" } ?? "")) }
        .onDisappear { AskAnywhere.shared.left("today") }
    }

    /// Who has the next move on a line of the plan (0.77, asked for 2026-12-31): Jonas wrote it and it only needs sending, or it waits on an answer from the user. Nil: it's simply the user's to do. Told apart by the words and a shape.
    private func nextMove(_ m: Matter, _ now: Date) -> (words: String, symbol: String)? {
        let mark = store.work.matterMark(m.id)
        if mark?.state == "settled" { return ("You decided. They haven\u{2019}t heard", "bubble.left") }
        if readyWork(m) != nil { return ("I wrote it", "checkmark.circle.fill") }
        let first = store.moves(m, now: now).first
        if m.choices.count > 1, isChoice(first) { return ("Needs an answer from you", "questionmark.circle") }
        return first?.draft(JiraBook.day(mark?.date ?? "") ?? m.best?.day) == nil ? nil : ("I wrote it", "checkmark.circle.fill")
    }

    /// What happens once it's done, how long it takes, and whether it's written.
    private func then(_ m: Matter, written: Bool) -> String {
        let what = m.then ?? (m.outcome.map { $0.isEmpty ? m.line : "Then \(Tell.lower($0))" } ?? m.line)
        let mins = m.minutes.map { "\($0) \($0 == 1 ? "minute" : "minutes")" }
        let tail = [mins, written ? (mins == nil ? "I wrote it" : "and I wrote it") : nil].compactMap { $0 }.joined(separator: ", ")
        return [what, tail].filter { !$0.isEmpty }.map { MeetingBrief.ended($0) }.joined(separator: " ")
    }

    private func isChoice(_ x: NextMove?) -> Bool {
        switch x { case .choose?, .jira?: return true; default: return false }
    }
    private func choiceWords(_ c: Matter.Choice, _ x: NextMove?) -> String {
        if case .choose(_, let t)? = x { return NextMove.choose(c, tell: t).words }
        return NextMove.jira(c).words
    }

    /// What Jonas finished for it and nobody has used yet.
    private func readyWork(_ m: Matter) -> Started? {
        guard let r = m.lead, r.kind == "action", let id = UUID(uuidString: r.id) else { return nil }
        return store.waitingStarted.first { $0.actionID == id && $0.kind != .there }
    }

    private func sentence(_ t: String, heading: Bool = false) -> some View {
        Text(store.named(t)).font(heading ? Theme.Pic.say : Theme.Pic.answer).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled)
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
        case .ask(let who, let q, let p): UndoCenter.shared.telling = .question(q, who: who, project: p.isEmpty ? nil : p)
        case .nudge: store.nudge(x, about: m)
        }
    }

    /// The thing itself where it's one action, with everything about it; else the matter's own page.
    private func openMatter(_ m: Matter) {
        if let t = m.lead?.thing, t.kind == "action", store.action(t) != nil { push(.thing(t.kind, t.id)) } else { push(.matter(m.id)) }
    }

    private func show(_ m: Matter) { if wide { withAnimation(.easeOut(duration: 0.2)) { picked = m.id } } else { push(.matter(m.id)) } }

    // MARK: A meeting on top

    /// Ten minutes before a meeting, or just into it, unless one is being recorded or the user asked for the day.
    private func soonMeeting(_ v: Shown, _ now: Date) -> UpcomingMeeting? {
        guard ActiveMeeting.shared.session == nil, let m = v.coming.first(where: { $0.start.timeIntervalSince(now) <= 600 && $0.start > now }) ?? v.coming.first(where: { $0.start <= now }) else { return nil }
        guard seeDay != MeetingBrief.id(m.title, m.start), !store.keptMeetings.contains(where: { !$0.isOwn && abs($0.startedAt.timeIntervalSince(m.start)) < 900 }) else { return nil }
        return m
    }

    private func meetingUp(_ m: UpcomingMeeting, _ v: Shown, _ now: Date) -> some View {
        let b = briefs[MeetingBrief.id(m.title, m.start)] ?? store.meetingBrief(m, now: now), mins = max(1, Int((m.start.timeIntervalSince(now) / 60).rounded(.up)))
        return VStack(alignment: .leading, spacing: 12) {
            NewsLabel(m.start <= now ? "\(m.title), now" : "\(m.title) in \(mins) \(mins == 1 ? "minute" : "minutes")", .question)
            if !b.since.isEmpty { sentence("Since you last met: " + b.since.prefix(2).map { MeetingBrief.ended($0.text) }.joined(separator: " ")) }
            sentence(b.asks.isEmpty ? "Nothing to ask." : b.asks.count == 1 ? "I\u{2019}d ask this:" : "I\u{2019}d ask these \(min(3, b.asks.count)):")
            meetingTop(m, b, label: nil, record: true, bare: true)
        }
        .frame(maxWidth: 760, alignment: .leading)
    }

    @ViewBuilder private func meetingTop(_ m: UpcomingMeeting, _ b: MeetingBrief, label: String?, record: Bool, bare: Bool = false) -> some View {
        let who = m.attendees.prefix(2).map(MeetingBrief.first), more = max(m.attendees.count, m.people) - who.count
        if !bare { VStack(alignment: .leading, spacing: 4) {
            if let label { PicLabel(label) }
            if label == nil { BigTitle(m.title) } else { Text(m.title).font(Theme.Pic.question).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader) }
            if !who.isEmpty { small(who.joined(separator: more > 0 ? ", " : " and ") + (more > 0 ? " and \(more) more" : "")) }
        } }
        if b.asks.isEmpty, !bare { small("Nothing to ask.") }
        ForEach(b.asks.prefix(3)) { l in
            let on = store.wasAsked(l, b)
            Button { store.setAsked(l, b, !on) } label: {
                HStack(alignment: .top, spacing: 13) {
                    PicBox(done: on).padding(.top, 1)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(store.named(l.text)).font(Theme.Pic.text).foregroundStyle(Theme.ink)
                        Text(store.named(store.askedEarlier(l, b) ?? l.who.map { "\($0) would know" } ?? "Nobody has said")).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
                    }
                    .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityLabel("Asked: \(l.text)").accessibilityAddTraits(on ? .isSelected : [])
        }
        if bare {
            WideButton("Record") { StartRequest.shared.title = m.title }.accessibilityHint("Starts recording \(m.title)")
            WrapRow(gap: 6, between: 0) {
                WordButton("Get ready") { open(m) }.accessibilityHint("Opens the brief for \(m.title)")
                if !store.sayable().isEmpty { WordButton("If someone asks") { openPart(.say) } }
            }
            .onAppear { store.offered(b) }
        } else { FlowButtons {
            if record { Button("Record") { StartRequest.shared.title = m.title }.buttonStyle(SmallButtonStyle(primary: true)).accessibilityHint("Starts recording \(m.title)") }
            Button("Get ready") { open(m) }.buttonStyle(SmallButtonStyle(primary: false)).accessibilityHint("Opens the brief for \(m.title)")
        }
        .padding(.top, 2)
        .onAppear { store.offered(b) } }
    }

    // MARK: The evening

    @ViewBuilder private func evening(_ v: Shown, _ now: Date) -> some View {
        let checks = store.eveningChecks(now).list, next = v.coming.first { $0.start > now }, first = nextDay(now)
        let due = v.list.onPage
        // What's due is on the page itself, so the line speaks only of the rest.
        let stop = StopLine.words(due: [], reportDue: v.list.ready.contains { if case .report = $0 { return true } else { return false } }, tonight: next.map { ($0.title, $0.start.clock) },
                                  first: first.map { "\($0.start.clock) \(TodayTalk.near($0.start, now))" })
        let n = due.count + checks.count + v.list.handAsks, clear = stop.title == "You can stop", story = store.story(now)
        let recap = store.newRecap(now)
        if !recap.isEmpty {
            VStack(alignment: .leading, spacing: 18) {
                Text(DayRecap.title(recap.yours.count)).font(Theme.Pic.question).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                EveningRecap(recap: recap, now: now, push: push)
                WideButton("That\u{2019}s right") { TubeDrums.play(.right); withAnimation(.easeOut(duration: 0.2)) { store.keepRecap(recap, now: now) } }
            }
            .frame(maxWidth: 760, alignment: .leading).padding(.bottom, 30)
        }
        ReportsReady(push: push).padding(.top, -26).padding(.bottom, store.unreadReports.isEmpty ? 0 : 24)
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 11) {
                if n == 0, clear { NewsMark(mark: .ready) }
                Text(clear ? EveningTwo.title(n) : stop.title).font(Theme.Pic.question).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
            }
            if n == 0 || !clear { sentence(stop.line) }
            VStack(spacing: 0) {
                ForEach(v.list.hands) { h in hair; HandedCheck(h: h, now: now, ask: ask).padding(.vertical, 12) }
                if !v.list.messages.isEmpty { hair; HandedMessages(list: v.list.messages, now: now, ask: ask).padding(.vertical, 12) }
                AlsoFinished()
                ForEach(due, id: \.id) { d in hair; dueRow(d, now).padding(.vertical, 12) }
                ForEach(checks) { m in hair; check(m, now).padding(.vertical, 12) }
            }
            if story == nil, n == 0 { ForEach(log.shown(now).suffix(3)) { handledRow($0) } }
        }
        .frame(maxWidth: 760, alignment: .leading).padding(.bottom, 14)
        if let story {
            StoryView(story: story, wide: wide)
            FlowButtons {
                Button(voice.phase == .speaking || voice.phase == .thinking ? "Stop" : "Listen") { if voice.phase == .speaking || voice.phase == .thinking { voice.stopSpeaking() } else { voice.sayBrief(store.toYou(story.words)) } }.buttonStyle(SmallButtonStyle(primary: false))
                Button("Copy it") { Platform.pasteboardString = story.words; Platform.announce("Copied") }.buttonStyle(SmallButtonStyle(primary: false))
            }
            .padding(.bottom, 14)
        }
        storyState(now)
        if WrapUpDay.isOn(now), Calendar.current.component(.hour, from: now) < 18 { WordButton("Not done yet, back to my day", quiet: true) { withAnimation { WrapUpDay.set(false, now); store.objectWillChange.send() } } }
        WordButton("Done for today", quiet: true) { withAnimation { dayDone = TodayLog.day(now) }; store.countedOnce(.evening) }
        if wide, !log.shown(now).isEmpty || !movedLines(now).isEmpty { links { settledLink(now); if !movedLines(now).isEmpty { WordButton("What changed today, \(movedLines(now).count) \u{203A}", quiet: true) { openPart(.moved) } } } }
        // iPad and Mac have the rest beside the page.
        if !wide { links {
            tomorrowLink(now)
            settledLink(now)
            if let next { WordButton("Tonight: \(next.title), \(next.start.clock) \u{203A}", quiet: true) { open(next) } }
            if !movedLines(now).isEmpty { WordButton("What changed today, \(movedLines(now).count) \u{203A}", quiet: true) { openPart(.moved) } }
            WordButton(UnderWay.link(v.list.more, due: v.list.dueInMore) + " \u{203A}", quiet: true) { openPart(.more) }
        } }
    }

    /// The story being written, or a way to write it.
    @ViewBuilder private func storyState(_ now: Date) -> some View {
        StoryState(now: now)
    }

    /// Late or due today: done, another day, or the person it waits on (0.68, drawing 81, approved 2026-12-30).
    @ViewBuilder private func dueRow(_ d: MeetingStore.Due, _ now: Date) -> some View {
        if let (a, m) = store.openAction(d.id) {
            let isLate = d.on < Calendar.current.startOfDay(for: now), key = "due-" + d.id.uuidString, who = store.personIn(a.text)
            let ask = who.flatMap { Tell.asking(a.text, who: $0, project: a.project ?? MeetingLibrary.projects(of: m).first ?? m.title, due: d.on, now: now) }
            VStack(alignment: .leading, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(store.named(a.text)).font(Theme.Pic.text).foregroundStyle(Theme.ink)
                    Text(isLate ? "Late. It was due \(TodayTalk.near(d.on, now))" : "Due today").font(isLate ? Theme.Pic.subStrong : Theme.Pic.sub).foregroundStyle(isLate ? Theme.warning : Theme.inkSecondary)
                }
                .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
                if laterFor == key {
                    FlowButtons {
                        ForEach(NewDays.list(now), id: \.self) { day in
                            let t = TodayTalk.near(day, now)
                            Button(t.prefix(1).uppercased() + t.dropFirst()) { move(a, m, to: day, now) }.buttonStyle(SmallButtonStyle(primary: false))
                        }
                        Button("Keep it") { withAnimation(.easeOut(duration: 0.2)) { laterFor = nil } }.buttonStyle(SmallButtonStyle(primary: false))
                    }
                    if let who, let next = store.nextWith(who) { small("You see \(MeetingBrief.first(who)) \(TodayTalk.near(next.start, now)) at \(next.start.clock).") }
                    DatePicker("Another day", selection: Binding(get: { BackPlan.workday(now, 1, .current) }, set: { move(a, m, to: $0, now) }), in: now.addingTimeInterval(86_400)..., displayedComponents: .date).font(Theme.Pic.plain).tint(Theme.accentText)
                } else {
                    let next = BackPlan.workday(now, 1, .current), t = TodayTalk.near(next, now)
                    FlowButtons {
                        Button("Move it to \(t)") { move(a, m, to: next, now) }.buttonStyle(SmallButtonStyle(primary: true))
                        Button("Another day") { withAnimation(.easeOut(duration: 0.2)) { laterFor = key } }.buttonStyle(SmallButtonStyle(primary: false))
                        Button("Done") {
                            TubeDrums.play(.done)
                            withAnimation(.easeOut(duration: 0.2)) { log.did("Done: \(a.text)", back: .done(meeting: m.id, action: a.id)) { store.setAction(meetingID: m.id, actionID: a.id, done: true) } }
                        }
                        .buttonStyle(SmallButtonStyle(primary: false))
                        if let ask { WordButton("Ask \(MeetingBrief.first(ask.who))", tall: true) { UndoCenter.shared.telling = ask } }
                        WordButton("Open it", tall: true) { push(.sheet(a.id)) }
                    }
                }
            }
        }
    }

    private func move(_ a: ActionItem, _ m: Meeting, to day: Date, _ now: Date) {
        withAnimation(.easeOut(duration: 0.2)) {
            let words = ActionDue.words(day)
            log.did("Moved to \(TodayTalk.near(day, now)): \(a.text)", back: .due(meeting: m.id, action: a.id, was: a.due, now: words)) { store.updateAction(meetingID: m.id, actionID: a.id, label: "Moved to \(TodayTalk.near(day, now))") { $0.due = words } }
            laterFor = nil
        }
    }

    /// One quick check: yes, not yet and when, or not known.
    private func check(_ m: Matter, _ now: Date) -> some View {
        let own = store.ownAction(m) != nil
        func after(_ change: () -> Void) {
            withAnimation(.easeOut(duration: 0.2)) { change(); laterFor = nil }
            if store.eveningChecks(now).list.isEmpty { store.countedOnce(.evening) }
        }
        return VStack(alignment: .leading, spacing: 10) {
            Text(store.named(store.eveningQuestion(m, now: now) ?? m.title)).font(Theme.Pic.text).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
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
                    Button("Yes") { after { store.checkedYes(m) }; TubeDrums.play(.done) }.buttonStyle(SmallButtonStyle(primary: false))
                    Button("Not yet") { if own { withAnimation(.easeOut(duration: 0.2)) { laterFor = m.id } } else { after { store.putOff(m) } } }.buttonStyle(SmallButtonStyle(primary: false))
                    WordButton("I don\u{2019}t know", tall: true) { after { store.dontKnow(m, now: now) } }
                    WordButton("Why", tall: true) { show(m) }.accessibilityHint("Why, and everything else you can do with it")
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func nextDay(_ now: Date) -> UpcomingMeeting? {
        Demo.isOn ? Demo.tomorrow(now) : CalendarReminders.shared.meetings(from: Calendar.current.startOfDay(for: now.addingTimeInterval(86_400)), to: now.addingTimeInterval(4 * 86_400)).sorted { $0.start < $1.start }.first
    }

    // MARK: iPad and Mac, the right side

    /// The next meeting, until Why or a row puts something else here.
    @ViewBuilder private func beside(_ v: Shown, _ now: Date) -> some View {
        if v.moment == .evening, let i = storyOpen.item, let story = store.story(now) {
            StoryBeside(item: i, story: story)
        } else if let p = picked.flatMap(DayPart.init(rawValue:)) {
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
        } else {
            VStack(alignment: .leading, spacing: 30) {
                if v.moment != .evening, v.live.count > 1, !starts(v, now) { thenList(v, now).padding(.top, -26) } else if let m = v.live.first, v.moment != .evening, !starts(v, now), !m.how.isEmpty, soonMeeting(v, now) == nil, store.justEnded(now) == nil { howIKnow(m) }
                if handed(v) == nil, !store.handedOpen(now).isEmpty || hand.finishing != nil { HandedList(now: now, ask: ask) }
                listening(now)
                CameBack(list: store.handedSeen(now), label: "CAME BACK TODAY")
                yourDay(v, now)
                underWay(v, now)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// People who were written to and haven't answered.
    @ViewBuilder private func listening(_ now: Date) -> some View {
        let list = store.pushing(now).waiting.prefix(3)
        if !list.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                PicLabel("I\u{2019}M LISTENING FOR").padding(.bottom, 4)
                ForEach(Array(list.enumerated()), id: \.offset) { _, w in
                    hair
                    Button { push(.project(w.0.project)) } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(store.named("\(MeetingBrief.first(w.1)), about \(Tell.lower(w.0.title))")).font(Theme.Pic.text).foregroundStyle(Theme.ink)
                            small("You wrote \(TodayTalk.near(w.2, now))")
                        }
                        .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).padding(.vertical, 6).accessibilityHint("Opens \(w.0.project)")
                }
            }
        }
    }

    private func howIKnow(_ m: Matter) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            PicLabel("HOW I KNOW")
            ForEach(Array(m.how.prefix(2).enumerated()), id: \.offset) { _, s in
                VStack(alignment: .leading, spacing: 2) {
                    Text(store.named(s.text)).font(Theme.Pic.plain).foregroundStyle(Theme.ink)
                    if !s.from.isEmpty { Text(store.named(s.from)).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary) }
                }
                .fixedSize(horizontal: false, vertical: true).padding(.leading, 14)
                .overlay(alignment: .leading) { Rectangle().fill(s.label == "NOT SURE YET" ? Theme.warning : Theme.name).frame(width: 3) }
            }
        }
    }

    @ViewBuilder private func yourDay(_ v: Shown, _ now: Date) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            PicLabel("YOUR DAY").padding(.bottom, 6)
            ForEach(v.coming.prefix(3), id: \.self) { m in hair; meetingRow(m, now) }
            if v.coming.count > 3 { hair; WordButton("\(v.coming.count - 3) more today") { openPart(.meetings) } }
            if v.coming.isEmpty {
                CalendarAsk(otherwise: v.todays.isEmpty ? "No meetings today." : "No more meetings today.")
                if let m = nextDay(now) { hair; WordButton("\(TodayTalk.near(m.start, now).prefix(1).uppercased() + TodayTalk.near(m.start, now).dropFirst()): \(m.title), \(m.start.clock)") { open(m) } }
            }
        }
    }

    private func underWay(_ v: Shown, _ now: Date) -> some View {
        // Already in the day's order, on the page or above.
        let others = v.moment != .evening && v.live.count > 1 ? [] : v.list.otherMatters.prefix(3)
        return VStack(alignment: .leading, spacing: 0) {
            PicLabel(UnderWay.link(v.list.more, due: v.list.dueInMore).uppercased()).padding(.bottom, 6)
            ForEach(others) { m in hair; matterRow(m, due: v.list.dueMatters.contains(m.id), acts: false) }
            WrapRow(gap: 6, between: 0) {
                WordButton(v.list.more == 0 ? "Everything else" : "All \(v.list.more)") { openPart(.more) }
                if canSay(v) { WordButton("If someone asks") { openPart(.say) } }
                if v.moment != .evening { wrapLink(now) }
                waitingLink
            }
            .padding(.top, 4)
        }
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
        case .hands:
            BigTitle("Yours to do out there", wide: wide)
            small("You have these. I\u{2019}ll listen for them in your meetings and your next Jira export.")
            HandedList(now: now, label: false, ask: ask)
            listening(now)
            CameBack(list: store.handedSeen(now), label: "CAME BACK TODAY")
        case .meetings:
            BigTitle("Your day", wide: wide)
            VStack(alignment: .leading, spacing: 0) { ForEach(v.coming, id: \.self) { meetingRow($0, now) } }.glassCard()
        case .moved:
            BigTitle("What changed today", wide: wide)
            moved(now)
        case .settled:
            BigTitle("What you settled", wide: wide)
            VStack(spacing: 0) { ForEach(log.shown(now)) { handledRow($0) } }
        case .more:
            BigTitle("Also needs you", wide: wide)
            small(MoreLine.title(v.list.more, due: v.list.dueInMore))
            everythingElse(v, now)
        }
    }

    /// Everything Today holds behind its first lines, what's due first.
    @ViewBuilder private func everythingElse(_ v: Shown, _ now: Date) -> some View {
        let l = v.list, list = l.otherMatters.filter { l.dueMatters.contains($0.id) } + l.otherMatters.filter { !l.dueMatters.contains($0.id) }, cards = l.due + l.otherFirst
        if !list.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                if l.isEvening { PicLabel("UNTIL MORNING").padding(.bottom, 5) }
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

    /// `acts`: with its first step and Not now under it, where there's room.
    private func matterRow(_ m: Matter, due: Bool, acts: Bool = true) -> some View {
        let mark = store.work.matterMark(m.id), told = mark?.state == "settled", say = DayRules.left(m, mark ?? MatterMark(id: m.id)).first
        let title = told ? say.map { s in TellNews.line(Matter.words(s.words, date: JiraBook.day(mark?.date ?? "") ?? m.best?.day), who: s.who, short: s.who == "Leaders" ? "leaders" : MeetingFocus.matchPerson(s.who, people: store.people)?.short ?? s.who) } ?? m.title : m.title
        return VStack(alignment: .leading, spacing: 4) { HStack(spacing: 4) {
            Button { show(m) } label: {
                let news = store.news(m, now: Date())
                HStack(alignment: .top, spacing: 12) {
                NewsMark(mark: news.mark).padding(.top, 2)
                VStack(alignment: .leading, spacing: 2) {
                    Text(store.named(title)).font(Theme.Pic.text).foregroundStyle(Theme.ink)
                    Text(store.named(news.words + (news == .answer && !m.askWho.isEmpty ? ". \(MeetingBrief.first(m.askWho)) would know" : ""))).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
                    if due { Text("Due today").font(Theme.Pic.subStrong).foregroundStyle(Theme.warning) }
                    if mark?.isStuck == true { Text("Put off \(mark?.putOff.count ?? 0) times").font(Theme.Pic.subStrong).foregroundStyle(Theme.warning) }
                }
                }
                .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityHint(wide ? "Shows it here" : "Opens it")
            Menu { Button("Not today") { store.putOff(m) }; Button("Drop it", role: .destructive) { store.drop(m) } } label: { Image(systemName: "ellipsis").font(Theme.icon).foregroundStyle(Theme.inkSecondary).frame(width: 44, height: 44).contentShape(Rectangle()) }
                .buttonStyle(.plain).accessibilityLabel("More about \(m.title)")
        }
        if acts, let x = store.moves(m, now: Date()).first {
            FlowButtons {
                Button(x.words) { act(x, m) }.buttonStyle(SmallButtonStyle(primary: true, compact: true))
                Button("Not now") { store.putOff(m) }.buttonStyle(SmallButtonStyle(primary: false, compact: true)).accessibilityHint("Comes back tomorrow")
            }
            .padding(.leading, 40)
        }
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

    @ViewBuilder private func answerRow(_ a: HeardAnswer, _ now: Date) -> some View { if a.action != nil { SoundsFinished(answer: a) } else { heardRow(a, now) } }

    private func heardRow(_ a: HeardAnswer, _ now: Date) -> some View {
        let next = a.answered ? nil : store.nextChance(a, now: now)
        return VStack(alignment: .leading, spacing: 7) {
            VStack(alignment: .leading, spacing: 2) {
                Text(a.answered ? a.answer : "It didn\u{2019}t come up: \(Tell.lower(a.question))").font(Theme.Pic.text).foregroundStyle(Theme.ink)
                if a.answered { small("You wanted to know: \(Tell.lower(a.question))") }
                else if let next { small("\(next.title) is the next chance, \(TodayTalk.near(next.start, now)) at \(next.start.clock).") }
            }
            .fixedSize(horizontal: false, vertical: true)
            // Heard wrong: what was really said is kept, not only thrown away (0.75).
            if noting == "a" + a.id.uuidString {
                SayBox(prompt: "What was really said?", button: "Keep that") { t in noting = nil; var right = a; right.answer = t; store.keepAnswer(right) }
                WordButton("It wasn\u{2019}t answered") { noting = nil; store.dropAnswer(a) }
            } else { FlowButtons {
                if a.answered {
                    reply("That\u{2019}s right") { store.keepAnswer(a) }
                    reply("What was said") { push(.meeting(a.meetingID)) }
                    reply("Not quite") { noting = "a" + a.id.uuidString }
                } else {
                    if let next { reply("Ask then") { store.askLater(a, at: next) } }
                    reply("Drop it") { store.dropAnswer(a) }
                }
            } }
        }
    }

    private func question(_ b: MeetingBrief) -> String? {
        guard let a = b.asks.first(where: { !store.wasAsked($0, b) }) else { return nil }
        return "Ask" + (a.who.map { " \($0)" } ?? "") + ": " + Tell.lower(a.text)
    }

    private func meetingRow(_ m: UpcomingMeeting, _ now: Date) -> some View {
        let b = briefs[MeetingBrief.id(m.title, m.start)], q = b.flatMap(question), // The same count as Meetings (0.74); what's between them is said only when there's nothing to ask.
            more = q == nil ? b?.between.count ?? 0 : toAsk(b) - 1
        let layout = large ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2)) : AnyLayout(HStackLayout(alignment: .top, spacing: 10))
        return Button { open(m) } label: {
            HStack(spacing: 8) {
                layout {
                    Text(m.start <= now ? "Now" : m.start.clock).font(Theme.Pic.time).foregroundStyle(Theme.link).lineLimit(1).fixedSize().frame(minWidth: 50, alignment: .leading)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(m.title).font(Theme.Pic.text).foregroundStyle(Theme.ink)
                        Text(q.map { $0 + (more > 0 ? " And \(more) more to ask." : "") } ?? (more > 0 ? "\(more) \(more == 1 ? "thing" : "things") between you" : "Nothing to ask")).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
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

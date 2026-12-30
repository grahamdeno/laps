import SwiftUI

// Today, worked through (0.49, approved 2026-12-29): what to say if someone asks, what needs the user with what Jonas would do, the day's meetings with one question each, and everything else in one place.
// Morning, between meetings and evening each have their own order. Only what the user follows.

extension MeetingStore {
    /// What the tab and the sidebar count: the same as the page.
    func todayCount(now: Date, hasKey: Bool) -> Int {
        if UserDefaults.standard.string(forKey: "dayDone") == TodayLog.day(now) { return 0 }
        let live = liveMatters(now), stack = todayStack(now: now, hasKey: hasKey, triage: 0)
        guard live.isEmpty else { return live.count + stack.filter(\.isReady).count }
        let covered = covered(by: [], now: now), left = stack.filter { !covered.contains($0.id) }
        return left.filter(\.isReady).count + min(left.filter(\.isTopic).count, 5)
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

extension TodayTalkView {
    struct MovedLine { var lead: String; var text: String }
    /// What the page shows, worked out once per redraw.
    struct Shown {
        var moment: DayMoment
        var live: [Matter]
        /// Cards standing in for matters, when nothing has been worked through yet.
        var first: [TodayCard]
        var ready: [TodayCard]
        var rest: [TodayCard]
        var coming: [UpcomingMeeting]
        var todays: [UpcomingMeeting]
        var lines: [ProjectStatus]
        var headline: String
        var isDone: Bool
        var needs: Int { live.isEmpty ? first.count : live.count }
    }

    func dayPage(_ cards: [TodayCard], _ coming: [UpcomingMeeting], _ todays: [UpcomingMeeting], _ lines: [ProjectStatus], _ headline: String, _ now: Date) -> some View {
        let live = Array(store.liveMatters(now).prefix(DayPrompt.most)), covered = store.covered(by: live, now: now)
        let left = cards.filter { !covered.contains($0.id) }, ready = left.filter(\.isReady), other = left.filter { !$0.isReady }
        let topics = live.isEmpty ? Array(other.filter(\.isTopic).prefix(5)) : []
        let next = coming.first { $0.start > now }
        let had = todays.contains { $0.start <= now } || store.keptMeetings.contains { !$0.isOwn && Calendar.current.isDate($0.startedAt, inSameDayAs: now) }
        let moment = Demo.isOn ? Demo.moment ?? .now(now, had: had, next: next?.start) : DayMoment.now(now, had: had, next: next?.start)
        let v = Shown(moment: moment, live: live, first: topics, ready: ready, rest: other.filter { c in !topics.contains { $0.id == c.id } }, coming: coming, todays: todays, lines: lines, headline: headline,
                      isDone: moment == .evening && dayDone == TodayLog.day(now))
        return PullToRefresh(refresh: { Task { await TodayRefresh.shared.run(store) } }) {
            Group { if wide { wideDay(v, now) } else { VStack(alignment: .leading, spacing: 14) { head(v, now); column(v, now) } } }
                .padding(.horizontal, wide ? 28 : 18).padding(.top, wide ? 16 : 12).padding(.bottom, wide ? 24 : 14)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// iPad and Mac: the page on the left, the matter that's open beside it.
    private func wideDay(_ v: Shown, _ now: Date) -> some View {
        let on = opened(v)
        return VStack(alignment: .leading, spacing: 16) {
            head(v, now)
            HStack(alignment: .top, spacing: 18) {
                VStack(alignment: .leading, spacing: 16) { column(v, now) }.frame(maxWidth: .infinity, alignment: .topLeading)
                VStack(alignment: .leading, spacing: 16) {
                    if let m = on, let n = v.live.firstIndex(where: { $0.id == m.id }) {
                        HStack(spacing: 10) {
                            Text("\(n + 1) of \(v.live.count)").font(Theme.Pic.subStrong).foregroundStyle(Theme.inkSecondary).frame(maxWidth: .infinity, alignment: .leading)
                            if v.live.count > 1 { Button("Next") { withAnimation(.easeOut(duration: 0.2)) { picked = v.live[(n + 1) % v.live.count].id } }.buttonStyle(SmallButtonStyle(primary: false, compact: true)) }
                            Button("Close") { withAnimation(.easeOut(duration: 0.2)) { picked = "-" } }.buttonStyle(SmallButtonStyle(primary: false, compact: true))
                        }
                        MatterPage(matter: m, wide: true, push: push, done: { withAnimation(.easeOut(duration: 0.2)) { picked = nil } }, ask: ask).id(m.id)
                    } else { below(v, now) }
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
        }
    }

    private func opened(_ v: Shown) -> Matter? {
        guard wide, picked != "-", !v.isDone else { return nil }
        return v.live.first { $0.id == picked } ?? v.live.first
    }

    // MARK: The top

    @ViewBuilder private func head(_ v: Shown, _ now: Date) -> some View {
        let next = v.coming.first { $0.start > now }, run = store.dayRun
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .top, spacing: 12) {
                switch v.moment {
                case .between where next != nil:
                    BigTitle("Next: \(next?.title ?? ""), \(next?.start.clock ?? "")", wide: wide)
                case .evening: BigTitle(v.isDone ? "That\u{2019}s it for today" : "Before you stop", wide: wide)
                default:
                    if run == nil, let to = opens(v.headline, now) {
                        Button { push(to) } label: { BigTitle(v.headline, wide: wide).contentShape(Rectangle()) }.buttonStyle(.plain).accessibilityHint("Opens what this is about")
                    } else { BigTitle(run == nil ? v.headline : "Where you left things", wide: wide) }
                }
                // iPhone: Settings was only at the end of what "Ask or find" opens, where nobody looks (0.51). iPad and Mac have it in the sidebar.
                if !wide {
                    Button(action: settings) { Image(systemName: "gearshape").font(Theme.iconLarge).foregroundStyle(Theme.link).frame(width: 44, height: 50).contentShape(Rectangle()) }
                        .buttonStyle(.plain).padding(.trailing, -6).accessibilityLabel("Settings")
                }
                listen(v, now)
            }
            if v.moment == .between, let next, let b = briefs[MeetingBrief.id(next.title, next.start)] {
                Text(question(b).map { "Ask \($0)" } ?? "Nothing to ask").font(Theme.Pic.plain).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
                Button("Get ready") { open(next) }.buttonStyle(SmallButtonStyle(primary: false, compact: true)).padding(.top, 4).accessibilityHint("Opens the brief for \(next.title)")
            }
            if v.moment == .evening, !v.isDone, v.needs > 0 { small(v.needs == 1 ? "One quick check. You can skip it." : "\(min(v.needs, 3)) quick checks. You can skip them.") }
            asOf(run)
            // Nothing worked through yet: the few sentences from the records (0.48).
            if run == nil, v.moment != .between {
                let said = under(v.coming, now)
                if !said.isEmpty {
                    ReadingDoc(said.map { ReadingPart($0, .body, before: 6) })
                        .frame(maxWidth: 760, alignment: .leading).padding(.top, 6)
                }
            }
        }
    }

    private func small(_ t: String) -> some View { Text(t).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).fixedSize(horizontal: false, vertical: true) }

    /// When it was worked out, how old Jira is, and a way to do it again.
    @ViewBuilder private func asOf(_ run: DayRun?) -> some View {
        if worker.working {
            HStack(spacing: 9) {
                ProgressView().tint(Theme.accentText)
                small(refreshing.on && !refreshing.open ? refreshing.word : "Working through what you follow").contentTransition(.opacity).animation(.easeOut(duration: 0.2), value: refreshing.word)
            }
            .frame(minHeight: 30).accessibilityElement(children: .ignore).accessibilityLabel("Working through what you follow")
        } else {
            HStack(spacing: 4) {
                if let run {
                    small("Worked out \(when(run.madeAt))." + (run.jiraAt.map { " Jira from \(TodayTalk.near($0, Date()))." } ?? ""))
                } else if hasKey, !store.followedPages.isEmpty { small("I haven\u{2019}t worked through today yet.") }
                if hasKey, !store.followedPages.isEmpty {
                    Button { Task { await worker.run(store) } } label: { Image(systemName: "arrow.clockwise").font(Theme.icon).foregroundStyle(Theme.link).frame(width: 44, height: 34).contentShape(Rectangle().inset(by: -5)) }
                        .buttonStyle(.plain).accessibilityLabel("Work it through again")
                }
            }
            if let p = worker.problem { Text(p).font(Theme.Pic.sub).foregroundStyle(Theme.warning).fixedSize(horizontal: false, vertical: true) }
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

    // MARK: The order

    @ViewBuilder private func column(_ v: Shown, _ now: Date) -> some View {
        if v.isDone {
            ended(now, more: false).glassCard()
            Button("Show the day again") { dayDone = "" }.buttonStyle(SmallButtonStyle(primary: false))
            if !wide { below(v, now) }
        } else {
            switch v.moment {
            case .evening:
                needs(v, now); answers(now); moved(now, "WHAT CHANGED TODAY"); unrecorded(now); tomorrow(now)
                Button { withAnimation { dayDone = TodayLog.day(now) } } label: { Text("Done for today").font(Theme.Pic.buttonWide).frame(maxWidth: .infinity, minHeight: 34) }.buttonStyle(SmallButtonStyle(primary: false))
                readyCard(v, now)
            case .between:
                sayCard(now, most: 2); needs(v, now); answers(now); dayRows(v, now); readyCard(v, now); moved(now, "WHAT MOVED")
            case .morning:
                sayCard(now, most: wide ? 5 : 3); needs(v, now); answers(now); dayRows(v, now); readyCard(v, now); moved(now, "WHAT MOVED")
            }
            if !wide || opened(v) != nil { below(v, now) }
        }
    }

    /// Everything else, the projects, and what was dealt with today.
    @ViewBuilder private func below(_ v: Shown, _ now: Date) -> some View {
        restCard(v, now)
        others
        if !v.lines.isEmpty { projectLines(v.lines) }
        explain
        handled(now)
    }

    // MARK: If someone asks

    @ViewBuilder private func sayCard(_ now: Date, most: Int) -> some View {
        let all = store.sayable(now), list = Array(all.prefix(most))
        if !list.isEmpty {
            VStack(alignment: .leading, spacing: 9) {
                PicLabel("IF SOMEONE ASKS")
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

    // MARK: What needs the user

    @ViewBuilder private func needs(_ v: Shown, _ now: Date) -> some View {
        let list = v.moment == .evening ? Array(v.live.prefix(3)) : v.live, on = opened(v)
        let next = v.coming.first { $0.start > now }
        if !list.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                PicLabel(v.moment == .evening ? "CHECK THESE, \(list.count)" : v.moment == .between ? "BEFORE \(next?.start.clock ?? "THE NEXT ONE")" : "NEEDS YOU, \(list.count)").padding(.bottom, 7)
                ForEach(Array(list.enumerated()), id: \.element.id) { n, m in
                    if n > 0, on?.id != m.id, on?.id != list[n - 1].id { hair }
                    matterRow(m, n, first: n == 0 && !wide, on: on?.id == m.id, v.moment)
                }
                if v.live.count > list.count { small("\(v.live.count - list.count) more can wait until morning").padding(.top, 8) }
            }
            .glassCard()
        } else if !v.first.isEmpty {
            let open = openID == Self.folded ? nil : openID ?? v.first.first?.id
            VStack(alignment: .leading, spacing: 0) {
                PicLabel("NEEDS YOU, \(v.first.count)").padding(.bottom, 7)
                ForEach(Array(v.first.enumerated()), id: \.element.id) { n, c in
                    if n > 0 { hair }
                    item(c, nil, open == c.id, now)
                }
            }
            .glassCard()
        } else if v.ready.isEmpty, v.moment != .evening || v.rest.isEmpty { ended(now, more: !v.coming.isEmpty).glassCard() }
    }

    private func matterRow(_ m: Matter, _ n: Int, first: Bool, on: Bool, _ moment: DayMoment) -> some View {
        let mark = store.work.matterMark(m.id), told = mark?.state == "settled", who = DayRules.left(m, mark ?? MatterMark(id: m.id)).first?.who
        let title = told ? "Tell \(who ?? "them") about \(m.project.isEmpty ? "it" : m.project)" : moment == .evening && !m.check.isEmpty ? m.check : "\(n + 1). \(m.title)"
        let minutes = m.minutes.map { moment == .between ? "\($0) \($0 == 1 ? "minute" : "minutes"). " : "" } ?? ""
        // Only the user's own action, and only when that's what it's about.
        let own = m.lead.flatMap { r in r.kind == "action" ? r.meeting.flatMap { store.meeting($0) }?.actions?.first { $0.id.uuidString == r.id } : nil }
        let mine = own?.mine == true && m.choices.isEmpty
        return VStack(alignment: .leading, spacing: 8) {
            Button { show(m) } label: {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title).font(first || on ? Theme.Pic.item : Theme.Pic.text).foregroundStyle(Theme.ink)
                        Text(told ? "The words are ready." : minutes + m.line).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
                        if !told, first || on || wide, let b = m.best {
                            (Text("What I\u{2019}d do: ").font(Theme.Pic.subStrong).foregroundColor(Theme.link) + Text("\(b.label). \(b.why)").font(Theme.Pic.sub).foregroundColor(Theme.ink))
                        }
                        if mark?.isStuck == true { Text("Put off \(mark?.putOff.count ?? 0) times").font(Theme.Pic.subStrong).foregroundStyle(Theme.warning) }
                    }
                    .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                    if !first, !on { Image(systemName: "chevron.right").font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.inkSecondary).accessibilityHidden(true) }
                }
                .frame(minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : []).accessibilityHint(wide ? "Shows it beside the page" : "Opens it")
            if first {
                FlowButtons {
                    if mine, moment == .evening, !told {
                        reply("Yes", first: true) { store.finishAction(m); TubeDrums.play(.done) }
                        reply("Not yet") { store.putOff(m) }
                    } else {
                        reply(told || m.choices.isEmpty && !m.tell.isEmpty ? "Read the message" : m.choices.contains { !$0.date.isEmpty } ? "See the dates" : m.choices.contains { !$0.who.isEmpty } ? "Choose who" : m.choices.isEmpty ? "Open it" : "See the change", first: true) { show(m) }
                        reply(moment == .evening ? "Tomorrow" : "Not today") { store.putOff(m) }
                    }
                }
            }
        }
        .padding(.vertical, 10).padding(.horizontal, on ? 10 : 0)
        .background { if on { RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(Theme.selected) } }
        .padding(.horizontal, on ? -10 : 0)
    }

    private func show(_ m: Matter) { if wide { withAnimation(.easeOut(duration: 0.2)) { picked = m.id } } else { push(.matter(m.id)) } }

    // MARK: What meetings answered

    @ViewBuilder private func answers(_ now: Date) -> some View {
        let all = Array(store.openAnswers(now).prefix(4))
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

    // MARK: The day

    private func question(_ b: MeetingBrief) -> String? {
        guard let a = b.asks.first(where: { !store.wasAsked($0, b) }) else { return nil }
        return a.who.map { "\($0): \(Tell.lower(a.text))" } ?? Tell.lower(a.text)
    }

    @ViewBuilder private func dayRows(_ v: Shown, _ now: Date) -> some View {
        let list = v.moment == .between ? Array(v.coming.dropFirst(v.coming.first.map { $0.start > now } == true ? 1 : 0)) : v.coming
        if !list.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                PicLabel(v.moment == .between ? "LATER TODAY" : "YOUR DAY").padding(.bottom, 5)
                ForEach(Array((showMeetings ? list : Array(list.prefix(large ? 3 : 5))).enumerated()), id: \.element) { _, m in meetingRow(m, now) }
                if list.count > (large ? 3 : 5) { fold(showMeetings ? "Show fewer" : "\(list.count - (large ? 3 : 5)) more today", open: showMeetings) { showMeetings.toggle() }.padding(.bottom, -8) }
            }
            .glassCard()
        } else if v.moment == .morning, Demo.isOn || CalendarReminders.shared.hasCalendarAccess { small(v.todays.isEmpty ? "No meetings today." : "No more meetings today.") }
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
                        Text(q.map { "Ask \($0)" + (more > 0 ? " And \(more) more." : "") } ?? (more > 0 ? "\(more) \(more == 1 ? "thing" : "things") between you" : "Nothing to ask")).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
                    }
                    .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                }
                Image(systemName: "chevron.right").font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.inkSecondary).accessibilityHidden(true)
            }
            .padding(.vertical, 6).frame(minHeight: 48).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityHint("Opens the brief for this meeting")
    }

    /// The next day with a meeting, its first one and what to ask there.
    @ViewBuilder private func tomorrow(_ now: Date) -> some View {
        if let m = Demo.isOn ? Demo.tomorrow(now) : CalendarReminders.shared.meetings(from: Calendar.current.startOfDay(for: now.addingTimeInterval(86_400)), to: now.addingTimeInterval(4 * 86_400)).sorted(by: { $0.start < $1.start }).first {
            let b = store.meetingBrief(m, now: now)
            VStack(alignment: .leading, spacing: 5) {
                PicLabel(TodayTalk.near(m.start, now).uppercased())
                HStack(alignment: .top, spacing: 10) {
                    Text(m.start.clock).font(Theme.Pic.time).foregroundStyle(Theme.link).fixedSize().frame(minWidth: 50, alignment: .leading)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(m.title).font(Theme.Pic.text).foregroundStyle(Theme.ink)
                        Text(question(b).map { "Ask \($0)" } ?? "Nothing to ask yet").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
                    }
                    .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                }
                .accessibilityElement(children: .combine)
            }
            .glassCard()
        }
    }

    // MARK: What moved, and what wasn't recorded

    @ViewBuilder private func moved(_ now: Date, _ title: String) -> some View {
        if let r = store.dayRun, now.timeIntervalSince(r.madeAt) < 36 * 3600 {
            let lines: [MovedLine] = r.known.map { MovedLine(lead: "Now known: ", text: $0) } + r.changed.map { MovedLine(lead: "", text: $0) } + (r.plan.isEmpty ? [] : [MovedLine(lead: "The plan: ", text: r.plan)])
            if !lines.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    PicLabel(title)
                    ForEach(Array(lines.enumerated()), id: \.offset) { _, l in
                        (Text(l.lead).font(Theme.Pic.text).foregroundColor(Theme.link) + Text(l.text).font(Theme.Pic.plain).foregroundColor(Theme.ink)).fixedSize(horizontal: false, vertical: true)
                    }
                }
                .textSelection(.enabled).glassCard()
            }
        }
    }

    @ViewBuilder private func unrecorded(_ now: Date) -> some View {
        if let m = store.unrecorded(now).first {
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

    @ViewBuilder private func readyCard(_ v: Shown, _ now: Date) -> some View {
        if !v.ready.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                PicLabel("READY FOR YOU").padding(.bottom, 5)
                ForEach(Array(v.ready.enumerated()), id: \.element.id) { n, c in
                    if n > 0 { hair }
                    // With nothing else to do, the first is open.
                    item(c, nil, openID == c.id || openID == nil && n == 0 && v.needs == 0, now)
                }
            }
            .glassCard()
        }
    }

    @ViewBuilder private func restCard(_ v: Shown, _ now: Date) -> some View {
        if !v.rest.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                Button { withAnimation(.easeOut(duration: 0.2)) { showRest.toggle() } } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Everything else, \(v.rest.count)").font(Theme.Pic.text).foregroundStyle(Theme.ink)
                            small("Nothing here holds up what\u{2019}s above")
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        Image(systemName: showRest ? "chevron.up" : "chevron.down").font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.inkSecondary).accessibilityHidden(true)
                    }
                    .frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityValue(showRest ? "Open" : "Folded")
                if showRest {
                    ForEach(v.rest) { c in
                        hair
                        item(c, nil, openID == c.id, now)
                    }
                }
            }
            .glassCard()
        }
    }
}

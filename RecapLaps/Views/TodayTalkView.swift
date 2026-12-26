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

/// Today, talking with the user (0.11): the point of the day, one thing at a time, and answers that do the work.
struct TodayTalkView: View {
    /// iPad and Mac: what it rests on and what's ahead sit beside the conversation.
    var wide = false
    /// Something typed or said, answered in Ask.
    let ask: (String) -> Void
    var push: (DeskRoute) -> Void = { _ in }
    /// The place's own cards, under the conversation. Saying it your way opens on the card it's about (0.12).
    var extra: AnyView? = nil
    @State private var saying: String?
    @State private var showHandled = false
    @EnvironmentObject private var store: MeetingStore
    @ObservedObject private var log = TodayLog.shared
    @ObservedObject private var follow = FollowUps.shared
    @StateObject private var voice = VoiceTalk()
    @State private var draft = ""
    /// A meeting whose brief the user opened early, and one they put aside to see the whole day.
    @State private var opened: UpcomingMeeting?
    @State private var aside: String?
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
        TimelineView(.periodic(from: .now, by: 60)) { ctx in page(now: ctx.date) }
            .screenBackground()
            .onDisappear { voice.cancel() }
            .sheet(item: $scheduling) { ScheduleSheet(item: $0.item, meetingID: $0.meetingID).environmentObject(store).sheetStyle() }
            .sheet(item: $chatting) { t in
                ActionChatView(actionID: t.item.id, meetingID: t.meetingID, existing: store.discussions.first { $0.actionID == t.item.id }, start: t.start)
                    .environmentObject(store).sheetStyle()
            }
    }

    @ViewBuilder private func page(now: Date) -> some View {
        let today = CalendarReminders.shared.todaysMeetings(now: now)
        // Close to a meeting, Today is about that meeting.
        let early = opened.flatMap { now < $0.start.addingTimeInterval(600) ? $0 : nil }
        if let m = early ?? MeetingBrief.focus(today, now: now), early != nil || aside != MeetingBrief.id(m.title, m.start) {
            ScrollView {
                MeetingBriefView(meeting: m, wide: wide, now: now, close: { aside = MeetingBrief.id(m.title, m.start); opened = nil }, voice: voice)
                    .padding(wide ? 24 : 16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .id(MeetingBrief.id(m.title, m.start))
                ownWords("brief", nil, about: m.title).frame(maxWidth: 760, alignment: .leading).frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, wide ? 24 : 16).padding(.bottom, 16)
            }
        } else {
            day(now: now)
        }
    }

    private func day(now: Date) -> some View {
        // One with a follow-up already written is on its own card.
        let written = Set(follow.items.filter { FollowUps.ready($0, store) != nil }.map { "a-" + $0.id })
        let topics = store.todayTopics(now: now, left: log.left(now).union(written))
        let topic = log.inRound < TodayTalk.round ? topics.first : nil
        let opening = store.todayOpening(now: now)
        return ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                deskTitle("Today", now.formatted(.dateTime.weekday(.wide).month(.wide).day()))
                if wide {
                    DeskColumns {
                        talk(opening, topic, topics.count, now)
                    } right: {
                        if let topic { DeskCard(title: "WHAT I'M GOING ON") { basis(topic) } }
                        ahead(now)
                        if let extra { extra }
                    }
                } else {
                    talk(opening, topic, topics.count, now)
                    ahead(now)
                    if let extra { extra }
                }
            }
            .padding(wide ? 24 : 16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder private func talk(_ opening: String, _ topic: TodayTalk.Topic?, _ count: Int, _ now: Date) -> some View {
        Text(opening).font(Theme.title()).foregroundStyle(Theme.ink).textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
        Button {
            if voice.phase == .speaking { voice.stopSpeaking() } else { voice.say([opening, topic?.say].compactMap { $0 }.joined(separator: " ")) }
        } label: {
            Label(voice.phase == .speaking ? "Stop" : "Listen", systemImage: voice.phase == .speaking ? "stop.fill" : "speaker.wave.2")
                .font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.accentText).frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        FollowUpToday(wide: wide, push: push)
        if let topic {
            VStack(alignment: .leading, spacing: 12) {
                Text(leftWords(min(count, TodayTalk.round - log.inRound))).sectionLabel()
                Text(topic.say).font(Theme.heading()).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
                if !wide { basis(topic) }
                if answering == topic.id { answerBox(topic) } else { FlowButtons { options(topic, now) } }
                if answering != topic.id { ownWords(topic.id, topic) }
            }
            .glassCard()
            .id(topic.id)
            handled
        } else {
            VStack(alignment: .leading, spacing: 12) {
                Text(count == 0 ? "That is all that needs you right now." : "Those were the ones that matter most. \(count == 1 ? "1 more can wait." : "\(count) more can wait.")")
                    .font(Theme.heading()).foregroundStyle(Theme.ink)
                if count > 0 { Button("Keep going") { log.keepGoing() }.buttonStyle(SmallButtonStyle(primary: true)) }
            }
            .glassCard()
            handled
        }
    }

    /// What was settled or put aside today: one line under the card, opened to undo any of it (0.16; it used to push the card off the screen).
    @ViewBuilder private var handled: some View {
        if !log.lines.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                Button { withAnimation(.easeOut(duration: 0.2)) { showHandled.toggle() } } label: {
                    HStack(spacing: 6) {
                        Text(log.words).font(Theme.caption)
                        Image(systemName: showHandled ? "chevron.up" : "chevron.down").font(Theme.caption2.weight(.semibold)).accessibilityHidden(true)
                    }
                    .foregroundStyle(Theme.inkSecondary).frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityValue(showHandled ? "Open" : "Folded")
                if showHandled {
                    ForEach(log.lines) { line in
                        HStack(spacing: 10) {
                            Text(line.text).font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                            Spacer(minLength: 0)
                            Button("Undo") { log.undo(line) }
                                .font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.accentText).frame(minWidth: 44, minHeight: 44)
                                .accessibilityLabel("Undo: \(line.text)")
                        }
                        Divider().overlay(Theme.hairline)
                    }
                }
            }
        }
    }

    private func leftWords(_ n: Int) -> String { n == 1 ? "1 THING NEEDS YOU" : "\(n) THINGS NEED YOU" }

    private func basis(_ t: TodayTalk.Topic) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(t.why).font(wide ? Theme.callout : Theme.caption).foregroundStyle(wide ? Theme.ink : Theme.inkSecondary)
            Text(t.source).font(Theme.caption).foregroundStyle(Theme.inkSecondary)
        }
    }

    @ViewBuilder private func ahead(_ now: Date) -> some View {
        let next = CalendarReminders.shared.todaysMeetings(now: now).filter { $0.start > now }
        if !next.isEmpty {
            DeskCard(title: "STILL AHEAD TODAY") {
                ForEach(next, id: \.self) { m in
                    Button { opened = m } label: {
                        HStack {
                            (Text(m.start.formatted(date: .omitted, time: .shortened) + "  ").foregroundColor(Theme.inkSecondary) + Text(m.title).foregroundColor(Theme.ink))
                                .font(Theme.callout).multilineTextAlignment(.leading)
                            Spacer(minLength: 8)
                            Image(systemName: "chevron.right").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                        }
                        .frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Opens the brief for this meeting")
                }
            }
        }
    }

    // MARK: Answers

    @ViewBuilder private func options(_ t: TodayTalk.Topic, _ now: Date) -> some View {
        switch t.kind {
        case .mine(let mid, let aid):
            if let m = store.meeting(mid), let item = m.actions?.first(where: { $0.id == aid }) {
                let next = TodayTalk.nextMove(due: ActionDue.date(from: item.due, meetingDate: m.startedAt), now: now)
                reply("Yes, it's done", first: true) { done(t, mid, aid) }
                if NextStep.needsMeeting(item.text) { reply("Schedule it") { scheduling = Target(item: item, meetingID: mid) } }
                else { reply("Help me with it") { chatting = Target(item: item, meetingID: mid, start: "Help me get this done. If it needs an email, draft it.") } }
                reply("Move it to \(next.name)") {
                    log.did("Moved to \(next.name): \(t.subject)", leaving: (t.id, next.until)) {
                        store.updateAction(meetingID: mid, actionID: aid, label: "Moved to \(next.name)") { $0.due = next.due }
                    }
                }
                reply("Not today") { log.leave(t.id, "Left for tomorrow: \(t.subject)") }
            }
        case .theirs(let mid, let aid, let owner):
            if let item = store.meeting(mid)?.actions?.first(where: { $0.id == aid }) {
                reply("Draft it", first: true) {
                    chatting = Target(item: item, meetingID: mid, start: "Draft a short, friendly email to \(owner) asking how this is going and whether anything is in the way.")
                }
                reply("It's done") { done(t, mid, aid) }
                reply("Not today") { log.leave(t.id, "Left for tomorrow: \(t.subject)") }
            }
        case .question(_, _, let meeting):
            reply("I'll ask it", first: true) { log.leave(t.id, "To ask in \(meeting): \(t.subject)") }
            reply("I know the answer") { answer = ""; answering = t.id }
            reply("Not today") { log.leave(t.id, "Left for tomorrow: \(t.subject)") }
        }
    }

    private func reply(_ title: String, first: Bool = false, _ action: @escaping () -> Void) -> some View {
        Button(title) { voice.stopSpeaking(); withAnimation(.easeOut(duration: 0.2)) { action() } }
            .buttonStyle(SmallButtonStyle(primary: first))
    }

    private func done(_ t: TodayTalk.Topic, _ mid: UUID, _ aid: UUID) {
        TubeDrums.play(.done)
        log.did("Done: \(t.subject)") { store.setAction(meetingID: mid, actionID: aid, done: true) }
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
                log.did("Answered: \(text)") { store.setGap(text, .answered, answer: said, in: project) }
                answering = nil
            }
            .buttonStyle(SmallButtonStyle(primary: true))
            .disabled(answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            Button("Cancel") { answering = nil }.buttonStyle(SmallButtonStyle(primary: false))
        }
    }

    // MARK: Say it your way

    /// On the card itself: "Say it your way", then the field and the microphone.
    @ViewBuilder private func ownWords(_ id: String, _ topic: TodayTalk.Topic?, about meeting: String? = nil) -> some View {
        if saying == id {
            sayRow { self.send($0, topic, about: meeting) }
        } else {
            Button { withAnimation(.easeOut(duration: 0.2)) { saying = id }; typing = true } label: {
                Label(meeting == nil ? "Say it your way" : "Ask about this meeting", systemImage: "text.bubble")
                    .font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.accentText).frame(minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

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

    private func send(_ text: String, _ topic: TodayTalk.Topic?, about meeting: String? = nil) {
        let said = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !said.isEmpty else { return }
        draft = ""
        typing = false
        saying = nil
        voice.cancel()
        ask(meeting.map { "Before \u{201C}\($0)\u{201D}: \(said)" } ?? TodayTalk.question(said, about: topic))
    }
}

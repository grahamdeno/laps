import SwiftUI

/// The lines written for meetings around now, kept on this device so each is asked for once.
@MainActor
final class LeadLines: ObservableObject {
    static let shared = LeadLines()
    @Published private(set) var lines: [String: String]
    @Published private(set) var writing: Set<String> = []
    private var tried: Set<String> = []
    private static let key = "meetingLeadLines"

    init() { lines = (UserDefaults.standard.dictionary(forKey: Self.key) as? [String: String]) ?? [:] }

    func write(_ b: MeetingBrief, now: Date = Date()) async {
        guard !Demo.isOn, !Features.paused, !b.isEmpty, lines[b.id] == nil, tried.insert(b.id).inserted, let client = ClaudeClient.current() else { return }
        writing.insert(b.id)
        defer { writing.remove(b.id) }
        do {
            let line = MeetingBriefPrompt.parse(try await client.send(MeetingBriefPrompt.request(b, sendNames: AppSettings.sendInvitees)))
            // Yesterday's go: a line is only for its own meeting.
            var kept = lines.filter { id, _ in (id.split(separator: "|").last.flatMap { Double($0) } ?? 0) > now.timeIntervalSince1970 - 86_400 }
            // Nothing worth a line is an answer too: it isn't asked again.
            kept[b.id] = line ?? ""
            lines = kept
            UserDefaults.standard.set(kept, forKey: Self.key)
        } catch {
            // Offline or refused: the brief already opens with the first question. The next time it's opened, it tries again.
            tried.remove(b.id)
        }
    }

    func line(_ id: String) -> String? { if Demo.isOn, Demo.screen == "p-ready" { return "Leave with a firm cutover date." }; return lines[id].flatMap { $0.isEmpty ? nil : $0 } }
}

extension MeetingStore {
    /// `project`: the user's answer when the app couldn't tell what a meeting is about.
    func meetingBrief(_ u: UpcomingMeeting, project: String? = nil, now: Date) -> MeetingBrief {
        let title = seriesName(forCalendarTitle: u.title) ?? u.title
        var prep = PrepSheet.build(title: title, attendees: u.attendees, meetings: keptMeetings, projects: projects, glossary: glossary, chosen: project)
        if prep.projects.isEmpty {
            var m = Meeting.new(startedAt: u.start)
            m.title = title
            m.attendees = u.attendees
            if let p = MeetingFocus.project(m, projects: projects, past: keptMeetings) {
                prep = PrepSheet.build(title: title, attendees: u.attendees, meetings: keptMeetings, projects: projects, glossary: glossary, chosen: p)
            }
        }
        // Only what the user follows is suggested to ask; on the page they picked, or said to follow, all of it is (0.37).
        prep.asks.removeAll { a in a.project.map { !follows(OpenQuestion(text: a.text, projects: [$0], meetingID: a.meetingID)) } ?? false }
        return MeetingBrief.build(title: title, start: u.start, attendees: u.attendees, prep: prep, pages: projects, meetings: keptMeetings,
                                  jira: { self.jiraItems(forPage: $0.name) },
                                  answers: { q, page in
                                      guard let area = self.knowHow.area(for: q, tagged: page?.gapAreas[MeetingLibrary.key(q)]) else { return [] }
                                      return self.whoCanAnswer(q, in: area, on: prep.projects).map(\.name)
                                  },
                                  asked: AskAt.questions(MeetingBrief.id(u.title, u.start)), missing: inviteGaps(u, projects: prep.projects), now: now)
    }

    /// Areas with a serious open risk on the meeting's projects when nobody from them is coming; one at most.
    private func inviteGaps(_ u: UpcomingMeeting, projects names: [String]) -> [MeetingBrief.InviteGap] {
        guard !u.attendees.isEmpty else { return [] }
        for name in names {
            guard let page = project(named: name) else { continue }
            for r in page.open(.risk) where r.outOfPlan != true && (r.likelihood ?? 0) * (r.impact ?? 0) >= 6 {
                guard let area = knowHow.area(for: r.text, tagged: r.area) else { continue }
                let who = knowHow.whoToAsk(area, projects: [page.name]).map(\.name).filter { KnowHow.plain($0) != KnowHow.plain(AppSettings.userName) }
                guard !who.isEmpty, !area.everyone.contains(where: { MeetingBrief.isHere($0, u.attendees) }) else { continue }
                return [.init(area: area.name, people: Array(who.prefix(2)), why: "A serious risk is theirs: \(MeetingBrief.ended(r.text))")]
            }
        }
        return []
    }
}

extension MeetingStore {
    /// The page that keeps this question, one of the meeting's own first, and the question in that page's words.
    func gap(for q: String, _ b: MeetingBrief) -> (page: ProjectStatus, text: String)? {
        let mine = projects.filter { p in b.projects.contains { MeetingLibrary.key($0) == MeetingLibrary.key(p.name) } }
        for p in mine + projects { if let g = p.openGaps.first(where: { GapMatch.similar($0, q) }) { return (p, g) } }
        return nil
    }

    /// Whether it was ticked in this meeting. One asked in an earlier meeting and still open starts unticked again.
    func wasAsked(_ l: MeetingBrief.Line, _ b: MeetingBrief) -> Bool { AskedHere.shared.has(l.text, b.id) }

    /// "Asked at 9:05", in a later meeting the same day.
    func askedEarlier(_ l: MeetingBrief.Line, _ b: MeetingBrief) -> String? {
        guard !wasAsked(l, b), let g = gap(for: l.text, b), let st = g.page.gapState(g.text), st.state == .asked, Calendar.current.isDateInToday(st.at) else { return nil }
        return "Asked at \(st.at.clock)"
    }

    /// The question behind a line, for why it's worth asking.
    func openQuestion(_ l: MeetingBrief.Line, _ b: MeetingBrief) -> OpenQuestion? {
        if let g = gap(for: l.text, b) { return OpenQuestion(text: g.text, projects: [g.page.name], meetingID: g.page.lastMeetingID) }
        return l.from.map { OpenQuestion(text: l.text, projects: [], meetingID: $0, unasked: true) }
    }

    /// Someone else's to ask (0.36): it leaves this page and isn't raised again. With Undo.
    func notMine(_ l: MeetingBrief.Line, _ b: MeetingBrief) {
        UndoCenter.shared.together("Not mine to ask") {
            if AskAt.questions(b.id).contains(l.text) {
                AskAt.set(l.text, b.id, false)
                UndoCenter.shared.record("Not mine to ask") { [weak self] in AskAt.set(l.text, b.id, true); self?.objectWillChange.send() }
            }
            if let q = openQuestion(l, b) { answerQuestion(q, .notNeeded) }
        }
        objectWillChange.send()
    }

    /// Ticks a question for this meeting, or takes the tick off. Every kind answers the tap, with Undo.
    func setAsked(_ l: MeetingBrief.Line, _ b: MeetingBrief, _ on: Bool) {
        let before = UndoCenter.shared.recent.first?.id
        if let g = gap(for: l.text, b) { setGap(g.text, on ? .asked : nil, in: g.page.name) }
        else if on, let m = l.from { markAsked(l.text, inMeeting: m); return }
        AskedHere.shared.set(l.text, b.id, on)
        if on { counted(.asked) }
        let back: () -> Void = { AskedHere.shared.set(l.text, b.id, !on) }
        if let made = UndoCenter.shared.recent.first?.id, made != before { UndoCenter.shared.whenUndone(made, back) }
        else { UndoCenter.shared.record(on ? "Marked asked" : "Back to ask", undo: back) }
    }
}

/// Getting ready for one meeting (0.31), in Meetings.
struct ReadyPage: View {
    let id: String
    let wide: Bool
    let push: (DeskRoute) -> Void
    @StateObject private var voice = VoiceTalk()
    @EnvironmentObject private var store: MeetingStore

    /// Today's, or one in the next days, from the evening (0.54).
    private func meeting(_ now: Date) -> UpcomingMeeting? {
        (CalendarReminders.shared.todaysMeetings(now: now) + (Demo.isOn ? [Demo.tomorrow(now)].compactMap { $0 } : CalendarReminders.shared.meetings(from: now, to: now.addingTimeInterval(4 * 86_400)))).first { MeetingBrief.id($0.title, $0.start) == id }
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { ctx in
            ScrollView {
                if let m = meeting(ctx.date), store.wasMissed(m, now: ctx.date) {
                    VStack(alignment: .leading, spacing: 18) { BigTitle(m.title, wide: wide); PageMoveView(move: store.move(missed: m, now: ctx.date)) }
                        .padding(.horizontal, wide ? 28 : 18).padding(.top, 12).padding(.bottom, 24).frame(maxWidth: .infinity, alignment: .leading)
                } else if let m = meeting(ctx.date) {
                    MeetingBriefView(meeting: m, wide: wide, now: ctx.date, push: push, voice: voice)
                        .padding(.horizontal, wide ? 28 : 18).padding(.top, 12).padding(.bottom, wide ? 24 : 14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    Text("This meeting isn't on your calendar any more.").font(Theme.Pic.plain).foregroundStyle(Theme.inkSecondary).padding(28)
                }
            }
        }
        .screenBackground()
        .navigationTitle("").inlineTitle()
        .onDisappear { voice.cancel() }
    }
}

/// A meeting's brief, as the approved picture draws it (0.31): what to leave with, what to ask and who can answer, and what's between you.
struct MeetingBriefView: View {
    let meeting: UpcomingMeeting
    var wide = false
    let now: Date
    let push: (DeskRoute) -> Void
    @ObservedObject var voice: VoiceTalk
    @EnvironmentObject private var store: MeetingStore
    @ObservedObject private var leads = LeadLines.shared
    @ObservedObject private var askedHere = AskedHere.shared
    @State private var chosen: String?
    /// Each meeting starts folded (0.32).
    @State private var everything = false
    @State private var why: OpenQuestion?
    @State private var agendaProblem = false
    private var agenda: [MeetingItem] { Demo.isOn && Demo.screen == "p-note-agenda" ? Demo.agenda : store.agendaAhead(meeting.title, near: meeting.start)?.items ?? [] }
    @State private var showAgenda = false

    var body: some View {
        let b = store.meetingBrief(meeting, project: chosen, now: now)
        let lead = leads.line(b.id) ?? b.opening
        VStack(alignment: .leading, spacing: wide ? 16 : 14) {
            Text("\(b.title), \(Self.when(meeting.start, now: now))").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
            BigTitle(lead, wide: wide)
            if leads.writing.contains(b.id) { Text("Working out what to leave with\u{2026}").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary) }
            if b.projects.isEmpty, !store.projects.isEmpty { which }
            if wide, let p = b.projects.first.flatMap({ store.project(named: $0) }) { PicLineView(line: PicLine.build(store.line(for: p.name), page: p)).glassCard() }
            if wide {
                HStack(alignment: .top, spacing: 18) {
                    VStack(alignment: .leading, spacing: 10) {
                        PicLabel("ASK")
                        asks(b)
                        if let p = b.projects.first { practice(p).buttonStyle(SmallButtonStyle(primary: false)); prepare(p) }
                    }
                    .glassCard()
                    VStack(alignment: .leading, spacing: 10) { PicLabel("BETWEEN YOU"); between(b) }.glassCard()
                }
            } else {
                VStack(alignment: .leading, spacing: 10) { PicLabel("ASK"); asks(b) }.glassCard()
                if !b.between.isEmpty || !b.missing.isEmpty { VStack(alignment: .leading, spacing: 10) { PicLabel("BETWEEN YOU"); between(b) }.glassCard() }
                if let p = b.projects.first { practice(p).buttonStyle(SecondaryButtonStyle()); prepare(p) }
            }
            if let n = store.unexplained(meeting) { SomeoneNew(name: n).id(n) }
            let say = store.standUpWords(meeting.title, now: now)
            if !say.isEmpty { StandUpWords(title: b.title, words: say, voice: voice) }
            agendaCard(b)
            if everything { rest(b, lead) }
            Button { withAnimation(.easeOut(duration: 0.2)) { everything.toggle() } } label: { Text(everything ? "Less" : "The plan, who\u{2019}s coming, and listen").font(Theme.Pic.button).foregroundStyle(Theme.link).frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle()) }.buttonStyle(.plain)
        }
        .onChange(of: b.id, initial: true) { old, new in if old != new { everything = false }; store.offered(b); if Demo.isOn, Demo.screen == "p-note-agenda" { showAgenda = true } }
        .alert("The agenda couldn\u{2019}t be saved. Try again.", isPresented: $agendaProblem) { Button("OK", role: .cancel) {} }
        .sheet(isPresented: $showAgenda) {
            AgendaSheet(title: b.title, when: "Today at \(meeting.start.clock)", items: agenda, save: { if !store.setAgendaAhead($0, title: meeting.title, start: meeting.start) { agendaProblem = true } }, start: { StartRequest.shared.title = meeting.title })
                .sheetStyle()
        }
        .sheet(item: $why) { q in WhySheet(q: q) { push(.newDiscussion(WhyAsk.explain(q.text), (q.projects.first.map { DiscussionScope.project($0) } ?? .all).raw)) }.environmentObject(store).sheetStyle() }
        .task(id: b.id + b.projects.joined()) { await leads.write(b) }
    }

    /// The items a change board or a standup goes through (0.53).
    private func agendaCard(_ b: MeetingBrief) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            PicLabel("AGENDA")
            PicRow(title: agenda.isEmpty ? "Going through a list?" : agenda.count == 1 ? "1 item" : "\(agenda.count) items",
                   detail: agenda.isEmpty ? "Give him the agenda, and Note this writes one for each item." : agenda.prefix(3).map(\.name).joined(separator: "; ") + (agenda.count > 3 ? " and \(agenda.count - 3) more" : "")) { EmptyView() } end: {
                Button(agenda.isEmpty ? "Give it" : "Open") { showAgenda = true }.buttonStyle(SmallButtonStyle(primary: false, compact: true)).fixedSize()
            }
        }
        .glassCard()
    }

    @ViewBuilder private func asks(_ b: MeetingBrief) -> some View {
        if b.asks.isEmpty { Text("Nothing is open to ask.").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary) }
        ForEach(Array(b.asks.enumerated()), id: \.element.id) { n, l in
            PicRow(title: l.text, detail: store.askedEarlier(l, b) ?? l.who.map { "\($0) can answer" } ?? l.detail, first: n == 0) {
                let on = store.wasAsked(l, b)
                Button { store.setAsked(l, b, !on) } label: { PicBox(done: on).padding(10).contentShape(Rectangle()) }.buttonStyle(.plain).padding(-10)
                    .accessibilityLabel("Asked: \(l.text)").accessibilityAddTraits(on ? .isSelected : [])
            } end: {
                Menu {
                    Button { store.notMine(l, b) } label: { Label("Not mine to ask", systemImage: "person.slash") }
                    if let q = store.openQuestion(l, b) { Button { why = q } label: { Label("Why ask it", systemImage: "questionmark.bubble") } }
                } label: { Image(systemName: "ellipsis").font(Theme.icon).foregroundStyle(Theme.inkSecondary).frame(width: 44, height: 44).contentShape(Rectangle()) }
                    .accessibilityLabel("More about: \(l.text)")
            }
        }
    }

    @ViewBuilder private func between(_ b: MeetingBrief) -> some View {
        if b.between.isEmpty, b.missing.isEmpty { Text("Nothing is owed either way.").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary) }
        ForEach(Array(b.between.enumerated()), id: \.element.id) { n, l in
            let who = l.who ?? ""
            PicRow(title: l.mine ? "You owe \(who)" : "\(who) owes you", detail: Tell.thing(l.text) + (l.late ? ", late" : l.when.isEmpty ? "" : ", " + l.when.prefix(1).lowercased() + l.when.dropFirst()), warn: l.late, first: n == 0) { EmptyView() } end: {
                if wide { PicFace(name: b.room.first { MeetingBrief.first($0) == who } ?? who) }
            }
        }
        ForEach(Array(b.missing.enumerated()), id: \.element.id) { n, l in
            PicRow(title: l.text, detail: wide ? "" : "A serious risk is theirs", first: n == 0 && b.between.isEmpty) { EmptyView() } end: {
                if let who = l.who {
                    Button("Invite \(MeetingBrief.first(who))") { UndoCenter.shared.telling = .invite(who, meeting: meeting.title, at: meeting.start, why: l.detail) }
                        .buttonStyle(SmallButtonStyle(primary: false, compact: true)).fixedSize()
                }
            }
        }
    }

    private func practice(_ project: String) -> some View {
        Button { push(.make(.practice, project)) } label: { Text("Practice the hard question").frame(maxWidth: .infinity) }
    }

    /// The other two ways to get ready, which were on other pages (0.33).
    @ViewBuilder private func prepare(_ project: String) -> some View {
        if store.isOn(.jobs) {
            FlowButtons {
                Button("Write an agenda") { push(.jobStart(.agenda, project)) }.buttonStyle(SmallButtonStyle(primary: false, compact: true))
                Button("Imagine it failed") { push(.jobStart(.premortem, project)) }.buttonStyle(SmallButtonStyle(primary: false, compact: true))
            }
        }
    }

    private var which: some View {
        DeskCard(title: "WHICH PROJECT IS THIS ABOUT?") {
            Text("I can't tell from the title or past meetings, so this goes by who's coming.").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
            Menu("Choose a project") { ForEach(store.projects.map(\.name).sorted(), id: \.self) { p in Button(p) { chosen = p } } }
                .font(Theme.Pic.button).tint(Theme.link).frame(minHeight: 44)
        }
    }

    /// Below the first screen: the plan, what moved, who's coming, and hearing it.
    @ViewBuilder private func rest(_ b: MeetingBrief, _ lead: String) -> some View {
        Group {
            if wide { HStack(alignment: .top, spacing: 18) { plan(b); since(b) } } else { plan(b); since(b) }
        }
        if !b.room.isEmpty {
            DeskCard(title: "COMING") {
                Text(b.room.prefix(8).map(MeetingBrief.first).joined(separator: ", ") + (b.room.count > 8 ? " and \(b.room.count - 8) more" : "")).font(Theme.Pic.plain).foregroundStyle(Theme.ink)
            }
        }
        Button { if voice.phase == .speaking || voice.phase == .thinking { voice.stopSpeaking() } else { voice.sayBrief(b.spoken(lead)) } } label: {
            Label(voice.phase == .speaking ? "Stop" : voice.phase == .thinking ? "Getting ready. Tap to stop" : "Listen, about a minute", systemImage: voice.phase == .speaking || voice.phase == .thinking ? "stop.fill" : "speaker.wave.2")
        }
        .buttonStyle(SmallButtonStyle(primary: false))
        Text("From your meetings, project pages, Jira import and calendar. The AI writes only the first line, once.").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
    }

    @ViewBuilder private func plan(_ b: MeetingBrief) -> some View { card("ON THE PLAN", b.plan) }
    @ViewBuilder private func since(_ b: MeetingBrief) -> some View {
        card(b.lastTime.map { "SINCE LAST TIME, \($0.formatted(.dateTime.month(.abbreviated).day()).uppercased())" } ?? "THIS WEEK", b.since)
    }

    @ViewBuilder private func card(_ title: String, _ lines: [MeetingBrief.Line]) -> some View {
        if !lines.isEmpty {
            DeskCard(title: title) {
                ForEach(lines) { l in
                    VStack(alignment: .leading, spacing: 0) {
                        Text(l.text).font(Theme.Pic.text).foregroundStyle(Theme.ink)
                        ((l.key.map { JiraIcon.key($0, type: l.type) + Text("  ") } ?? Text("")) + Text(l.detail)).font(Theme.Pic.sub).foregroundStyle(l.late ? Theme.warning : Theme.inkSecondary)
                    }
                    .fixedSize(horizontal: false, vertical: true).frame(minHeight: 46)
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    /// "in 5 minutes", or "at 9:00" when it's further off: after the meeting's name.
    static func when(_ start: Date, now: Date) -> String {
        let mins = Int((start.timeIntervalSince(now) / 60).rounded(.up))
        return mins <= 0 ? "started at \(start.clock)" : mins <= 90 ? "in \(mins) minute\(mins == 1 ? "" : "s")" : "at \(start.clock)"
    }
}

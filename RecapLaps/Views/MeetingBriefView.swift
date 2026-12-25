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
        guard !Demo.isOn, !b.isEmpty, lines[b.id] == nil, tried.insert(b.id).inserted, let client = ClaudeClient.current() else { return }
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

    func line(_ id: String) -> String? { lines[id].flatMap { $0.isEmpty ? nil : $0 } }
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
        return MeetingBrief.build(title: title, start: u.start, attendees: u.attendees, prep: prep, pages: projects, meetings: keptMeetings,
                                  jira: { self.jiraItems(forPage: $0.name) },
                                  answers: { q, page in
                                      guard let area = self.knowHow.area(for: q, tagged: page?.gapAreas[MeetingLibrary.key(q)]) else { return [] }
                                      return self.knowHow.whoToAsk(area, projects: prep.projects).map(\.name)
                                  },
                                  missing: inviteGaps(u, projects: prep.projects), now: now)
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

/// Going into a meeting: what to leave with, then only what fits this meeting.
struct MeetingBriefView: View {
    let meeting: UpcomingMeeting
    var wide = false
    /// Whether the brief shows Record itself: not where the screen already has it.
    var recordHere = true
    let now: Date
    let close: () -> Void
    @ObservedObject var voice: VoiceTalk
    @EnvironmentObject private var store: MeetingStore
    @ObservedObject private var leads = LeadLines.shared
    @State private var chosen: String?

    var body: some View {
        let b = store.meetingBrief(meeting, project: chosen, now: now)
        let lead = leads.line(b.id) ?? b.opening
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                Text("\(b.title). \(MeetingBriefView.when(meeting.start, now: now))").font(Theme.callout).foregroundStyle(Theme.inkSecondary)
                Text(lead).font(Theme.title()).foregroundStyle(Theme.ink).textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                if leads.writing.contains(b.id) {
                    Text("Working out what to leave with…").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                }
            }
            FlowButtons {
                // The desk keeps Record in its sidebar, shown once.
                if recordHere && !wide {
                    Button { StartRequest.shared.title = b.title } label: { Label("Record", systemImage: "record.circle") }
                        .buttonStyle(SmallButtonStyle(primary: true)).accessibilityHint("Starts listening at once")
                }
                Button { if voice.phase == .speaking { voice.stopSpeaking() } else { voice.say(b.spoken(lead)) } } label: {
                    Label(voice.phase == .speaking ? "Stop" : "Listen, about a minute", systemImage: voice.phase == .speaking ? "stop.fill" : "speaker.wave.2")
                }
                .buttonStyle(SmallButtonStyle(primary: false))
                Button("See the whole day", action: close).buttonStyle(SmallButtonStyle(primary: false))
            }
            if b.projects.isEmpty, !store.projects.isEmpty {
                DeskCard(title: "WHICH PROJECT IS THIS ABOUT?") {
                    Text("I can't tell from the title or past meetings, so this goes by who's coming.").font(Theme.callout).foregroundStyle(Theme.inkSecondary)
                    Menu("Choose a project") { ForEach(store.projects.map(\.name).sorted(), id: \.self) { p in Button(p) { chosen = p } } }
                        .font(Theme.callout.weight(.semibold)).tint(Theme.accentText).frame(minHeight: 44)
                }
            }
            if wide {
                DeskColumns(rightWidth: 380) { left(b) } right: { right(b) }
            } else {
                left(b)
                right(b)
            }
            Text("From your meetings, project pages, Jira import and calendar. The AI writes only the first line, once.")
                .font(Theme.caption).foregroundStyle(Theme.inkSecondary)
        }
        .task(id: b.id + b.projects.joined()) { await leads.write(b) }
    }

    @ViewBuilder private func left(_ b: MeetingBrief) -> some View {
        card("ASK", b.asks)
        card("BETWEEN YOU AND THE ROOM", b.between)
        if !b.room.isEmpty {
            DeskCard(title: "IN THE ROOM") {
                Text(b.room.prefix(8).map(MeetingBrief.first).joined(separator: ", ") + (b.room.count > 8 ? " and \(b.room.count - 8) more" : ""))
                    .font(Theme.callout).foregroundStyle(Theme.ink)
                ForEach(b.missing) { row($0) }
            }
        }
    }

    @ViewBuilder private func right(_ b: MeetingBrief) -> some View {
        card("ON THE PLAN", b.plan)
        card(b.lastTime.map { "SINCE LAST TIME, \($0.formatted(.dateTime.month(.abbreviated).day()).uppercased())" } ?? "THIS WEEK", b.since)
    }

    @ViewBuilder private func card(_ title: String, _ lines: [MeetingBrief.Line]) -> some View {
        if !lines.isEmpty { DeskCard(title: title) { ForEach(lines) { row($0) } } }
    }

    private func row(_ l: MeetingBrief.Line) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(l.text).font(Theme.callout).foregroundStyle(Theme.ink)
            ((l.key.map { JiraIcon.key($0, type: l.type) + Text("  ") } ?? Text("")) + Text(l.detail))
                .font(Theme.caption).foregroundStyle(l.late ? Theme.warning : Theme.inkSecondary)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }

    static func when(_ start: Date, now: Date) -> String {
        let mins = Int((start.timeIntervalSince(now) / 60).rounded(.up))
        let at = start.formatted(date: .omitted, time: .shortened)
        if mins <= 0 { return "Started at \(at)." }
        return mins <= 90 ? "In \(mins) minute\(mins == 1 ? "" : "s"), at \(at)." : "At \(at)."
    }
}

import SwiftUI

// Follow-ups (0.20): the email Jonas already wrote, and everything that went quiet.

/// On Today: one follow-up at a time, ready to open in Mail.
struct FollowUpToday: View {
    var wide = false
    let push: (DeskRoute) -> Void
    @EnvironmentObject private var store: MeetingStore
    @ObservedObject private var follow = FollowUps.shared
    @ObservedObject private var log = TodayLog.shared
    @State private var changing = false
    @State private var own = ""
    @State private var rewriting = false
    @State private var mail: OutgoingMail?
    @State private var sending: (item: QuietItem, discussion: UUID, turn: UUID)?
    @State private var said: String?
    @State private var failed = false
    @Environment(\.openURL) private var openURL

    private static let ways = ["Shorter", "Warmer", "Firmer", "Ask for a call"]

    var body: some View {
        let left = log.left()
        let ready = follow.items.compactMap { i in left.contains("f-" + i.id) ? nil : FollowUps.ready(i, store).map { (item: i, at: $0) } }
        VStack(alignment: .leading, spacing: 12) {
            if let said {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Image(systemName: "checkmark").foregroundStyle(Theme.live).accessibilityHidden(true)
                    Text(said).font(Theme.callout).foregroundStyle(Theme.ink)
                }
                .accessibilityElement(children: .combine)
            }
            if let first = ready.first {
                Text(ready.count == 1 ? "One thing went quiet. I wrote the follow-up." : "\(ready.count) things went quiet. I wrote the follow-ups.")
                    .font(Theme.heading()).foregroundStyle(Theme.ink)
                card(first.item, first.at).id(first.at.turn.id)
                if ready.count > 1 { Text("Next: \(ready[1].item.who), \(ready[1].item.days) days").font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.inkSecondary) }
            } else if follow.writing {
                HStack(spacing: 8) {
                    ProgressView().tint(Theme.accentText)
                    Text("Writing a follow-up…").font(Theme.callout).foregroundStyle(Theme.inkSecondary)
                }
            }
        }
        .mailing($mail, notice: { said = $0 }, outcome: finished)
        .onChange(of: store.quietStamp, initial: true) { _, _ in follow.refresh(store) }
    }

    private func card(_ i: QuietItem, _ r: (discussion: Discussion, turn: Discussion.Turn, draft: MailDraft)) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("READY TO SEND").sectionLabel()
                Spacer()
                Menu {
                    Button("They answered") { store.notQuiet(i, label: "They answered") }
                    Button("It's done") { TubeDrums.play(.done); if let m = i.meetingID, let a = i.actionID { store.setAction(meetingID: m, actionID: a, done: true) } }
                    Button("Never follow up with \(i.who)") { store.neverFollowUp(i.who, true) }
                } label: { Image(systemName: "ellipsis").foregroundStyle(Theme.accentText).frame(width: 44, height: 32).contentShape(Rectangle()) }
                .accessibilityLabel("More about this follow-up")
            }
            Text("To \(r.draft.to.isEmpty ? i.who : r.draft.to.joined(separator: ", "))").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
            Text(r.draft.subject).font(Theme.heading()).foregroundStyle(Theme.ink)
            ReadingText(r.draft.body)
            Text(i.why).font(Theme.caption).foregroundStyle(Theme.inkSecondary)
            if let m = meetsToday(i.who) {
                HStack {
                    Text("\(MeetingBrief.first(i.who)) is coming to \(m.title) at \(m.start.formatted(date: .omitted, time: .shortened)).").font(Theme.caption).foregroundStyle(Theme.ink)
                    Spacer(minLength: 8)
                    // The meeting's brief already lists what someone coming owes.
                    Button("Ask it there") { log.leave("f-" + i.id, "To ask in \(m.title): \(i.text)") }.buttonStyle(SmallButtonStyle(primary: false))
                }
            }
            if changing || wide {
                FlowButtons { ForEach(Self.ways, id: \.self) { w in Button(w) { rewrite(i, w) }.buttonStyle(SmallButtonStyle(primary: false)) } }
            }
            if changing {
                HStack(spacing: 8) {
                    TextField("Or say it your way", text: $own, axis: .vertical).lineLimit(1...3).font(Theme.callout).padding(12)
                        .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(Theme.surfaceRaised))
                    Button("Rewrite") { rewrite(i, own) }.buttonStyle(SmallButtonStyle(primary: true)).disabled(own.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            if rewriting {
                HStack(spacing: 8) { ProgressView().tint(Theme.accentText); Text("Writing it again…").font(Theme.caption).foregroundStyle(Theme.inkSecondary) }
            }
            if failed { Text("That couldn't be written just now. Try again in a moment.").font(Theme.caption).foregroundStyle(Theme.warning) }
            FlowButtons {
                if let u = teams(i, r.draft) {
                    Button("Open in Teams") {
                        sending = (i, r.discussion.id, r.turn.id)
                        said = nil
                        Platform.pasteboardString = r.draft.body
                        openURL(u)
                        finished("Opened in Teams")
                    }
                    .buttonStyle(SmallButtonStyle(primary: true))
                }
                Button("Open in Mail") {
                    sending = (i, r.discussion.id, r.turn.id)
                    said = nil
                    mail = OutgoingMail(to: (r.draft.to.isEmpty ? [i.who] : r.draft.to).compactMap { store.knowHow.address(for: $0) }, subject: r.draft.mailSubject, body: r.draft.body)
                }
                .buttonStyle(SmallButtonStyle(primary: teams(i, r.draft) == nil))
                Button(changing ? "Go back" : "Change it") { withAnimation(.easeOut(duration: 0.2)) { changing.toggle() } }.buttonStyle(SmallButtonStyle(primary: false))
                Button("Not now") { log.leave("f-" + i.id, "Follow-up left for tomorrow: \(i.text)") }.buttonStyle(SmallButtonStyle(primary: false))
            }
            .disabled(rewriting)
            ThumbBar(kind: "draft", target: r.turn.id.uuidString, text: "\(r.draft.subject)\n\(r.draft.body)", project: i.project, meetingID: i.meetingID)
        }
        .glassCard()
    }

    /// One person with a work address: a message is quicker than an email.
    private func teams(_ i: QuietItem, _ d: MailDraft) -> URL? {
        let to = d.to.isEmpty ? [i.who] : d.to
        return to.count == 1 ? store.knowHow.address(for: to[0]).flatMap { TeamsLink.chat(to: $0, message: d.body) } : nil
    }

    private func meetsToday(_ who: String) -> UpcomingMeeting? {
        CalendarReminders.shared.todaysMeetings(now: Date()).first { $0.start > Date() && MeetingBrief.isHere(who, $0.attendees) }
    }

    private func rewrite(_ i: QuietItem, _ how: String) {
        rewriting = true
        failed = false
        Task {
            let ok = await follow.write(i, ask: "\(FollowUps.marker) again: \(how). Give the whole email.", store: store)
            rewriting = false
            failed = !ok
            if ok { changing = false; own = "" }
        }
    }

    private func finished(_ outcome: String) {
        guard let s = sending else { return }
        sending = nil
        if store.recordFollowUp(s.discussion, s.turn, outcome: outcome) {
            said = "\(outcome == "Sent" ? "Sent to" : "\(outcome) for") \(MeetingBrief.first(s.item.who)). If it's still quiet in \(FollowUps.days) days, it comes back."
            TubeDrums.play(.done)
        } else { said = outcome == "Not sent" ? nil : outcome + "." }
    }
}

/// Everything nobody has mentioned for a while.
struct QuietPage: View {
    var wide = false
    let push: (DeskRoute) -> Void
    @EnvironmentObject private var store: MeetingStore
    @ObservedObject private var follow = FollowUps.shared
    @State private var chatting: Chat?
    private struct Chat: Identifiable { var id: UUID; let meetingID: UUID; let start: String? }

    var body: some View {
        let waiting = follow.items.filter { $0.kind == .waiting }, owed = follow.items.filter { $0.kind == .owed }, projects = follow.items.filter { $0.kind == .project }
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                deskTitle("Gone quiet")
                if follow.items.isEmpty { Text("Nothing has gone quiet.").font(Theme.callout).foregroundStyle(Theme.inkSecondary) }
                if wide, !waiting.isEmpty, !(owed + projects).isEmpty {
                    DeskColumns { section("WAITING ON SOMEONE", waiting) } right: { section("SOMEONE IS WAITING ON YOU", owed); section("PROJECTS NOBODY MENTIONS", projects) }
                } else {
                    section("WAITING ON SOMEONE", waiting); section("SOMEONE IS WAITING ON YOU", owed); section("PROJECTS NOBODY MENTIONS", projects)
                }
                Text("Jonas can't see your email. Quiet means no meeting mentioned it for \(FollowUps.days) days and you haven't marked it done; for a project, no meeting for \(Quiet.projectDays) days.")
                    .font(Theme.caption).foregroundStyle(Theme.inkSecondary)
            }
            .padding(wide ? 24 : 16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .screenBackground()
        .deskPageTitle("Gone quiet")
        .task(id: store.quietStamp) { await follow.find(store) }
        .onAppear { store.used(Feature.quiet.rawValue) }
        .sheet(item: $chatting) { c in
            ActionChatView(actionID: c.id, meetingID: c.meetingID, existing: store.discussions.first { $0.actionID == c.id }, start: c.start).environmentObject(store).sheetStyle()
        }
    }

    @ViewBuilder private func section(_ title: String, _ list: [QuietItem]) -> some View {
        if !list.isEmpty {
            Text(title).sectionLabel()
            ForEach(list) { row($0) }
        }
    }

    private func row(_ i: QuietItem) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(i.text).font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.ink)
                    Text(i.why).font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                }
                Spacer(minLength: 0)
                VStack(alignment: .trailing, spacing: 0) {
                    Text("\(i.days)").font(Theme.title()).foregroundStyle(Theme.ink)
                    Text("days").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                }
            }
            .accessibilityElement(children: .combine)
            FlowButtons {
                switch i.kind {
                case .waiting:
                    let has = FollowUps.ready(i, store) != nil
                    Button(has ? "See the draft" : "Write a follow-up") { open(i, has ? nil : FollowUps.question(i)) }.buttonStyle(SmallButtonStyle(primary: true))
                    Button("They answered") { store.notQuiet(i, label: "They answered") }.buttonStyle(SmallButtonStyle(primary: false))
                    done(i)
                case .owed:
                    Button("Help me with it") { open(i, "Help me get this done. If it needs an email, draft it.") }.buttonStyle(SmallButtonStyle(primary: true))
                    done(i)
                case .project:
                    Button("Ask the team") { push(.newDiscussion("Write a short note I can send the team asking where \(i.text) stands and what's next.", DiscussionScope.project(i.text).raw)) }.buttonStyle(SmallButtonStyle(primary: true))
                    Button("It's fine") { store.notQuiet(i, label: "\(i.text) is fine") }.buttonStyle(SmallButtonStyle(primary: false))
                }
            }
        }
        .glassCard()
        .contextMenu { if i.kind == .waiting { Button("Never follow up with \(i.who)") { store.neverFollowUp(i.who, true) } } }
        .accessibilityAction(named: "Never follow up") { if i.kind == .waiting { store.neverFollowUp(i.who, true) } }
    }

    private func done(_ i: QuietItem) -> some View {
        Button("Done") {
            guard let m = i.meetingID, let a = i.actionID else { return }
            TubeDrums.play(.done)
            store.setAction(meetingID: m, actionID: a, done: true)
        }
        .buttonStyle(SmallButtonStyle(primary: false))
    }

    private func open(_ i: QuietItem, _ start: String?) {
        guard let a = i.actionID, let m = i.meetingID else { return }
        chatting = Chat(id: a, meetingID: m, start: start)
    }
}

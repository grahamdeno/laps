import SwiftUI

/// Sets up a meeting an action asks for (0.10): two questions, then the title, reason and agenda written by the AI from the
/// action's meeting, who should be there with their addresses, and one email to the user with all of it. The app never
/// invites anyone or picks a time.
struct ScheduleView: View {
    let item: ActionItem
    let meetingID: UUID
    var finished: () -> Void = {}
    @EnvironmentObject private var store: MeetingStore
    @State private var length = "30 minutes"
    @State private var by = "Next week"
    @State private var draft: MailDraft?
    /// Everyone who could be there, and who is.
    @State private var people: [Choice] = []
    @State private var working = false
    @State private var problem: String?
    @State private var notice: String?
    /// Asked in an alert, not a field: on the desk, letters typed on the page are the Inbox's keys.
    @State private var askingEmail = false
    @State private var workEmail = ""
    @State private var addressing: Choice?
    @State private var typedAddress = ""
    @State private var outgoing: OutgoingMail?
    @State private var sentTurn: UUID?

    struct Choice: Identifiable, Equatable {
        var name: String
        var why: String
        var on: Bool
        var id: String { KnowHow.plain(name) }
    }

    private static let lengths = ["30 minutes", "45 minutes", "1 hour"]
    private static let times = ["This week", "Next week", "No rush"]

    private var meeting: Meeting? { store.meeting(meetingID) }
    private var invited: [Choice] { people.filter(\.on) }
    private var addresses: [String] { invited.compactMap { store.knowHow.address(for: $0.name) } }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 10) {
                Text("TWO THINGS I NEED FROM YOU").sectionLabel()
                question("How long?", Self.lengths, $length)
                question("By when?", Self.times, $by)
            }
            .glassCard()
            if let draft {
                details(draft)
                who
                send
            } else {
                Button { Task { await write() } } label: {
                    HStack(spacing: 8) {
                        if working { ProgressView().tint(Theme.onAccent) }
                        Text(working ? "Working out the details…" : "Work out the details")
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(working)
                Text("The action, its meeting's record, your notes that apply, glossary and people list go to the AI to write them. Email addresses never do.")
                    .font(Theme.caption).foregroundStyle(Theme.inkSecondary)
            }
            if let problem { Text(problem).font(Theme.callout).foregroundStyle(Theme.warning) }
        }
        .task {
            await store.refreshAddresses()
            if draft == nil, let d = store.discussions.first(where: { $0.actionID == item.id })?.turns.last(where: { $0.draft?.kind == .meeting })?.draft { take(d) }
        }
        .mailing($outgoing, notice: { notice = $0 }, outcome: record)
        .alert("Your work email", isPresented: $askingEmail) {
            TextField("you@work.com", text: $workEmail).emailContent()
            Button("Continue") {
                let e = workEmail.trimmingCharacters(in: .whitespaces)
                guard e.contains("@") else { notice = "That doesn't look like an email address."; return }
                AppSettings.workEmail = e
                email()
            }
            Button("Cancel", role: .cancel) {}
        } message: { Text("Meeting details go here. It's kept on this \(Platform.deviceWord) only.") }
        .alert("Address for \(addressing?.name ?? "")", isPresented: Binding(get: { addressing != nil }, set: { if !$0 { addressing = nil } })) {
            TextField("name@work.com", text: $typedAddress).emailContent()
            Button("Save") {
                if let c = addressing, !store.setAddress(typedAddress, for: c.name) {
                    notice = "That doesn't look like an email address, so nothing was saved."
                }
                addressing = nil
            }
            Button("Cancel", role: .cancel) { addressing = nil }
        }
    }

    private func question(_ title: String, _ options: [String], _ value: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(Theme.callout).foregroundStyle(Theme.ink)
            Picker(title, selection: value) { ForEach(options, id: \.self) { Text($0).tag($0) } }
                .pickerStyle(.segmented)
                .labelsHidden()
        }
    }

    private func details(_ d: MailDraft) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("FILLED IN FROM YOUR MEETINGS").sectionLabel()
            Text(d.subject).font(Theme.heading()).foregroundStyle(Theme.ink)
            if let p = d.purpose { Text(p).font(Theme.callout).foregroundStyle(Theme.ink) }
            ForEach(Array((d.agenda ?? []).enumerated()), id: \.offset) { i, a in
                Text("\(i + 1). \(a)").font(Theme.callout).foregroundStyle(Theme.ink)
            }
            Button(working ? "Writing it again…" : "Write it again") { Task { await write() } }
                .font(Theme.callout).foregroundStyle(Theme.accentText).frame(minHeight: 44).disabled(working)
        }
        .textSelection(.enabled)
        .glassCard()
    }

    private var who: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("WHO").sectionLabel()
            if people.isEmpty { Text("Nobody was named. Add them in your calendar.").font(Theme.callout).foregroundStyle(Theme.inkSecondary) }
            ForEach(people) { c in
                HStack(alignment: .top, spacing: 8) {
                    Button { if let i = people.firstIndex(where: { $0.id == c.id }) { people[i].on.toggle() } } label: {
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: c.on ? "checkmark.square.fill" : "square").font(Theme.iconLarge).foregroundStyle(Theme.accentText)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(c.name).font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.ink)
                                Text(c.why).font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                                if let e = store.knowHow.address(for: c.name) { Text(e).font(Theme.caption).foregroundStyle(Theme.ink) }
                            }
                            .multilineTextAlignment(.leading)
                            Spacer(minLength: 0)
                        }
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(c.on ? .isSelected : [])
                    if store.knowHow.address(for: c.name) == nil {
                        Button("Add address") { typedAddress = ""; addressing = c }
                            .font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.accentText).frame(minHeight: 44)
                    }
                }
            }
            if !addresses.isEmpty {
                Button("Copy \(addresses.count) \(addresses.count == 1 ? "address" : "addresses")") {
                    Platform.pasteboardString = addresses.joined(separator: "; ")
                    say("Copied. Paste into your invite.")
                }
                .buttonStyle(SecondaryButtonStyle())
            }
            Text("Addresses come from your own calendar invites. They're kept with your meetings and never go to the AI.")
                .font(Theme.caption).foregroundStyle(Theme.inkSecondary)
        }
        .glassCard()
    }

    private var send: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button("Email it to me") { if AppSettings.workEmail.isEmpty { askingEmail = true } else { email() } }
                .buttonStyle(PrimaryButtonStyle())
            if let notice { Text(notice).font(Theme.caption).foregroundStyle(Theme.ink) }
            Text("You pick the time in your calendar. Nobody is invited yet.").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
        }
    }

    // MARK: The AI writes it

    private func write() async {
        guard !working, let meeting else { return }
        guard let client = ClaudeClient.current(deep: true) else { problem = ClaudeError.noKey.userMessage; return }
        working = true
        problem = nil
        defer { working = false }
        let ask = "Set up a meeting for this: \(length), \(by.lowercased()). Write the DRAFT MEETING now without asking me anything. "
            + "Name who is needed only from the records. If something isn't known, leave it out."
        let projects = item.projects(in: meeting)
        let request = ActionChatPrompt.request(action: item, meeting: meeting, question: ask, earlier: [], glossary: store.glossary,
                                               people: store.people, readerName: AppSettings.userName,
                                               standing: store.standingText(about: item.text, projects: projects, action: item.id, area: item.area))
        do {
            let reply = ActionChatReply.parse(ChatProposal.read(try await client.send(request), in: store.chatRecords(this: item.id, addTo: meetingID)).text)
            guard var d = reply.draft, d.kind == .meeting else {
                problem = "The AI didn't write the details this time. Try again."
                return
            }
            d.to = d.to.map { MeetingFocus.matchPerson($0, people: store.people)?.name ?? $0 }
            take(d)
        } catch {
            problem = ClaudeClient.message(for: error)
        }
    }

    /// Shows a draft, and who could be there: the ones it names, the owner and whoever handles the topic; then the rest of
    /// the meeting it came from, not ticked.
    private func take(_ d: MailDraft) {
        draft = d
        if let l = d.length, Self.lengths.contains(l), sentTurn == nil, people.isEmpty { length = l }
        let me = KnowHow.plain(AppSettings.userName)
        let area = store.knowHow.area(for: item.text + " " + d.subject, tagged: item.area)
        let known = area.map { store.knowHow.whoToAsk($0, projects: meeting.map { item.projects(in: $0) } ?? []) } ?? []
        var out: [Choice] = []
        func add(_ name: String?, _ why: String, on: Bool) {
            guard let name, !name.isEmpty, !["you", "unknown", "none"].contains(name.lowercased()) else { return }
            let c = Choice(name: name, why: why, on: on)
            guard c.id != me, !c.id.isEmpty, !out.contains(where: { $0.id == c.id }) else { return }
            out.append(c)
        }
        for n in d.to { add(n, "Named for this", on: true) }
        add(item.mine == true ? nil : item.owner, "Owns the action", on: true)
        for p in known { add(p.name, p.why, on: true) }
        for n in (meeting?.attendees ?? []).prefix(12) {
            add(MeetingFocus.matchPerson(n, people: store.people)?.name ?? n, "Was invited to \(meeting?.title ?? "that meeting")", on: false)
        }
        // Someone the user already ticked or cleared stays that way.
        for i in out.indices { if let was = people.first(where: { $0.id == out[i].id }) { out[i].on = was.on } }
        people = out
    }

    // MARK: Mail

    private func email() {
        guard var d = draft, let meeting else { return }
        d.length = length
        d.to = invited.map(\.name)
        d.body = by == "No rush" ? "" : "When: \(by.lowercased())"
        d.openedAt = nil
        d.outcome = nil
        // Kept with the action's chat, so it shows as under way and can be opened again.
        var talk = store.discussions.first { $0.actionID == item.id } ?? Discussion(scope: .meeting(meetingID))
        talk.actionID = item.id
        var turn = Discussion.Turn(id: UUID(), askedAt: Date(), question: "Schedule a meeting for this", scopeWords: "Action from \(meeting.title)")
        turn.answer = "Here are the meeting details."
        turn.draft = d
        talk.turns.append(turn)
        store.saveDiscussion(talk)
        sentTurn = turn.id
        outgoing = OutgoingMail(to: [AppSettings.workEmail], subject: d.mailSubject,
                                body: d.mailBody(action: item.text, meetingTitle: meeting.title, meetingDate: meeting.startedAt, invite: addresses))
    }

    private func record(_ outcome: String) {
        guard let sentTurn, var talk = store.discussions.first(where: { $0.actionID == item.id }),
              let i = talk.turns.firstIndex(where: { $0.id == sentTurn }) else { return }
        talk.turns[i].draft?.openedAt = Date()
        talk.turns[i].draft?.outcome = outcome
        store.saveDiscussion(talk)
        say(outcome == "Sent" ? "Sent to you. It's under way until the meeting is on your calendar." : outcome)
        if outcome == "Sent" { finished() }
    }

    private func say(_ s: String) {
        notice = s
        Platform.announce(s)
    }
}

/// Scheduling on its own page, from the iPhone's Inbox or an action's menu.
struct ScheduleSheet: View {
    let item: ActionItem
    let meetingID: UUID
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text(item.text).font(Theme.heading()).foregroundStyle(Theme.ink)
                    ScheduleView(item: item, meetingID: meetingID) { dismiss() }
                }
                .padding(16)
                .frame(maxWidth: 760, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .screenBackground()
            .navigationTitle("Schedule it")
            .inlineTitle()
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}

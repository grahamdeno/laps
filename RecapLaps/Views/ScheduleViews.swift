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
    @State private var put: CalendarPut?
    @State private var addressing: PersonEntry?
    @State private var adding = false
    @State private var allOthers = false
    /// Names the user said aren't the same person, or not to ask about.
    @AppStorage("namesSettled") private var settledRaw = ""
    @State private var outgoing: OutgoingMail?
    @State private var sentTurn: UUID?

    struct Choice: Identifiable, Equatable {
        var name: String
        var why: String
        var on: Bool
        var id: String { PersonName.key(name) }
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
        .puttingOnCalendar($put, outcome: record)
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
        .sheet(item: $addressing) { AddressSheet(entry: $0).environmentObject(store).sheetStyle() }
        .sheet(isPresented: $adding) {
            AddPeopleSheet(invite: include, coming: Set(people.filter(\.on).map(\.id))).environmentObject(store).sheetStyle()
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
        let book = store.peopleBook()
        let coming = people.filter(\.on), others = people.filter { !$0.on }
        let checks = sameChecks(book)
        return VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("COMING, \(coming.count)").sectionLabel()
                if coming.isEmpty { Text("Nobody yet.").font(Theme.callout).foregroundStyle(Theme.inkSecondary) }
                rows(coming, book)
                Button { adding = true } label: { Label("Find or add someone", systemImage: "plus") }.buttonStyle(SmallButtonStyle(primary: false)).padding(.top, 6)
                if !addresses.isEmpty {
                    Button("Copy \(addresses.count) \(addresses.count == 1 ? "address" : "addresses")") {
                        Platform.pasteboardString = addresses.joined(separator: "; ")
                        say("Copied. Paste into your invite.")
                    }
                    .buttonStyle(SecondaryButtonStyle())
                }
            }
            .glassCard()
            ForEach(checks) { c in same(c, book).glassCard() }
            if !others.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("ALSO AT \((meeting?.title ?? "that meeting").uppercased())").sectionLabel()
                    rows(allOthers ? others : Array(others.prefix(6)), book)
                    if !allOthers, others.count > 6 {
                        Button("Show \(others.count - 6) more") { allOthers = true }
                            .buttonStyle(.plain).font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.accentText).frame(minHeight: 44)
                    }
                }
                .glassCard()
            }
            Text("Addresses come from your own calendar invites or from you. They're kept with your meetings and never go to the AI.")
                .font(Theme.caption).foregroundStyle(Theme.inkSecondary)
        }
    }

    private func rows(_ list: [Choice], _ book: PeopleBook) -> some View {
        ForEach(list) { c in
            let e = book.person(c.name) ?? PersonEntry(name: c.name, detail: "", emails: [], known: true)
            HStack(spacing: 8) {
                Button { if let i = people.firstIndex(where: { $0.id == c.id }) { people[i].on.toggle() } } label: {
                    PersonRow(entry: e, why: c.on && !c.why.isEmpty ? c.why : nil, on: c.on)
                }
                .buttonStyle(.plain)
                .accessibilityHint(c.on ? "Takes them out" : "Adds them to the meeting")
                if e.email == nil {
                    Button(e.emails.isEmpty ? "Add" : "Pick") { addressing = e }
                        .buttonStyle(.plain).font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.accentText).frame(minWidth: 44, minHeight: 44)
                        .accessibilityLabel(e.emails.isEmpty ? "Add an address for \(e.name)" : "Pick an address for \(e.name)")
                }
            }
        }
    }

    /// Two entries that may be one person: a first name alone, or a name spelled the way it sounded.
    private func sameChecks(_ book: PeopleBook) -> [OwnerNames.Check] {
        let on = people.filter(\.on).map(\.name)
        let bare = on.filter { (book.person($0)?.emails ?? []).isEmpty }.map { PersonName.key($0).split(separator: " ").map(String.init) }.filter { $0.count > 1 }
        let sounds = book.entries.filter { e in
            let w = e.id.split(separator: " ").map(String.init)
            return !e.emails.isEmpty && w.count > 1 && bare.contains { $0 != w && OwnerNames.close($0[0], w[0]) && OwnerNames.close($0[$0.count - 1], w[w.count - 1]) }
        }.map(\.name)
        let known = people.map(\.name).filter { $0.contains(" ") } + sounds
        return OwnerNames.checks([(people: on, team: nil)], known: known, teams: [], me: AppSettings.userName,
                                 settled: Set(settledRaw.split(separator: "\n").map(String.init)))
    }

    @ViewBuilder private func same(_ c: OwnerNames.Check, _ book: PeopleBook) -> some View {
        switch c.kind {
        case .spelling(let a, let b):
            // The one with an address is how they spell it themselves.
            let right = (book.person(b)?.emails.isEmpty == false && book.person(a)?.emails.isEmpty != false) ? b : a
            let wrong = right == a ? b : a
            sameRow("Is \(wrong) the same person as \(right)?", [right], c) { _ in join(wrong, right) }
        case .short(let n, let could):
            sameRow(could.count == 1 ? "Is \(n) the same person as \(could[0])?" : "Who is \(n)?", could, c) { join(n, $0) }
        case .team: EmptyView()
        }
    }

    private func sameRow(_ title: String, _ could: [String], _ c: OwnerNames.Check, _ yes: @escaping (String) -> Void) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.ink)
            FlowButtons {
                ForEach(could, id: \.self) { n in
                    Button(could.count == 1 ? "Yes, same person" : n) { yes(n) }.buttonStyle(SmallButtonStyle(primary: n == could.first))
                }
                Button(could.count == 1 ? "No" : "Someone else") { settledRaw = settledRaw.isEmpty ? c.id : settledRaw + "\n" + c.id }
                    .buttonStyle(SmallButtonStyle(primary: false))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// One person from here on, everywhere in the app, with Undo.
    private func join(_ from: String, _ to: String) {
        store.sameName(from, to)
        let old = PersonName.key(from), new = PersonName.key(to)
        guard let i = people.firstIndex(where: { $0.id == old }) else { return }
        let was = people.remove(at: i)
        if let j = people.firstIndex(where: { $0.id == new }) { people[j].on = people[j].on || was.on }
        else { people.insert(Choice(name: to, why: was.why, on: was.on), at: min(i, people.count)) }
        say("Got it. \(from) is \(to).")
    }

    private func include(_ names: [String]) {
        for n in names {
            if let i = people.firstIndex(where: { $0.id == PersonName.key(n) }) { people[i].on = true }
            else { people.append(Choice(name: PersonName.clean(n), why: "Added by you", on: true)) }
        }
    }

    private var send: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button("Put it on my calendar") { if let d = keep() { put = CalendarPut(d, addresses: addresses) } }
                .buttonStyle(PrimaryButtonStyle()).accessibilityHint("Opens a filled-in event for you to check and add")
            Button("Email it to me") { if AppSettings.workEmail.isEmpty { askingEmail = true } else { email() } }
                .buttonStyle(SmallButtonStyle(primary: false))
            if let notice { Text(notice).font(Theme.caption).foregroundStyle(Theme.ink) }
            Text("It opens at a time you have free. You check it and tap Add. Nobody is invited yet.").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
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
            d.to = d.to.map(fullName)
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
        let me = PersonName.key(AppSettings.userName), mail = AppSettings.workEmail.lowercased()
        let area = store.knowHow.area(for: item.text + " " + d.subject, tagged: item.area)
        let known = area.map { store.knowHow.whoToAsk($0, projects: meeting.map { item.projects(in: $0) } ?? []) } ?? []
        var out: [Choice] = []
        func add(_ raw: String?, _ why: String, on: Bool) {
            guard let raw, !raw.isEmpty, !["you", "unknown", "none"].contains(raw.lowercased()) else { return }
            let c = Choice(name: fullName(raw), why: why, on: on)
            // The user is going already, whatever name their invites use.
            let isMe = c.id == me || (!mail.isEmpty && store.knowHow.addresses(for: c.name).contains { $0.lowercased() == mail })
            guard !isMe, !c.id.isEmpty, !out.contains(where: { $0.id == c.id }) else { return }
            out.append(c)
        }
        for n in d.to { add(n, "Named for this", on: true) }
        // "Dana and Ravi" is two people.
        if item.mine != true { for n in OwnerNames.read(item.owner, knowHow: store.knowHow).people { add(n, "Owns the action", on: true) } }
        for p in known { add(p.name, p.why, on: true) }
        for n in (meeting?.attendees ?? []).prefix(60) { add(n, "", on: false) }
        // Anyone the user added stays.
        for p in people where p.why == "Added by you" && !out.contains(where: { $0.id == p.id }) { out.append(p) }
        // Someone the user already ticked or cleared stays that way.
        for i in out.indices { if let was = people.first(where: { $0.id == out[i].id }) { out[i].on = was.on } }
        people = out
    }

    /// Clean, and in full when it's clear whose first name it is.
    private func fullName(_ raw: String) -> String {
        let n = PersonName.clean(raw), words = n.split(separator: " ")
        // "Sam" or "Sam K." can be matched to the people list; a full name is only ever itself.
        guard words.count == 1 || (words.count == 2 && words[1].filter(\.isLetter).count == 1) else { return n }
        return MeetingFocus.matchPerson(n, people: store.people).map { PersonName.clean($0.name) } ?? n
    }

    // MARK: Mail

    private func email() {
        guard let d = keep(), let meeting else { return }
        let f = PutOnCalendar.file(d)
        outgoing = OutgoingMail(to: [AppSettings.workEmail], subject: d.mailSubject,
                                body: f.note + d.mailBody(action: item.text, meetingTitle: meeting.title, meetingDate: meeting.startedAt, invite: addresses), files: f.files)
    }

    /// Kept with the action's chat, so it shows as under way and can be opened again.
    private func keep() -> MailDraft? {
        guard var d = draft, let meeting else { return nil }
        d.length = length
        d.to = invited.map(\.name)
        d.body = by == "No rush" ? "" : "When: \(by.lowercased())"
        d.openedAt = nil
        d.outcome = nil
        var talk = store.discussions.first { $0.actionID == item.id } ?? Discussion(scope: .meeting(meetingID))
        talk.actionID = item.id
        var turn = Discussion.Turn(id: UUID(), askedAt: Date(), question: "Schedule a meeting for this", scopeWords: "Action from \(meeting.title)")
        turn.answer = "Here are the meeting details."
        turn.draft = d
        talk.turns.append(turn)
        store.saveDiscussion(talk)
        sentTurn = turn.id
        return d
    }

    private func record(_ outcome: String) {
        guard let sentTurn, var talk = store.discussions.first(where: { $0.actionID == item.id }),
              let i = talk.turns.firstIndex(where: { $0.id == sentTurn }) else { return }
        talk.turns[i].draft?.openedAt = Date()
        talk.turns[i].draft?.outcome = outcome
        store.saveDiscussion(talk)
        say(outcome == "Sent" ? "Sent to you. It's under way until the meeting is on your calendar." : outcome)
        if outcome == "Sent" || outcome == "On your calendar" { finished() }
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

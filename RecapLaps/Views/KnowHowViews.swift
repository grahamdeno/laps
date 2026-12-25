import SwiftUI

// How the team works (0.10): writing a note and saying where it applies, topics with who handles them, and the two
// prompts the Inbox shows: a meeting said something else, or the right person isn't in the room.

/// Writes or changes a note. From an action it can stay there, or apply to a project, a topic or everything.
struct NoteSheet: View {
    var action: ActionItem?
    var meetingID: UUID?
    var existing: StandingNote?
    var topic: String?
    /// For a Maybe idea: saving can move it to Actions.
    var moves = false
    @EnvironmentObject private var store: MeetingStore
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var scope = StandingNote.Scope.everything
    @State private var project = ""
    @State private var topicName = ""
    @State private var move = true
    @State private var ready = false
    @State private var waiting = false

    private var meeting: Meeting? { meetingID.flatMap { store.meeting($0) } }
    private var scopes: [StandingNote.Scope] {
        StandingNote.Scope.allCases.filter { $0 != .action || action != nil || existing?.actionID != nil }
    }
    private var about: String? { scope == .project ? project : scope == .topic ? topicName : nil }
    private var canSave: Bool {
        !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && (about.map { !$0.trimmingCharacters(in: .whitespaces).isEmpty } ?? true)
    }

    private func title(_ s: StandingNote.Scope) -> (String, String) {
        switch s {
        case .action: return ("Just this action", "A reminder for you, used when you ask about it")
        case .project: return ("A project", "Used whenever that project comes up")
        case .topic: return ("A topic", "Used whenever the topic comes up, in any project")
        case .everything: return ("Everything", "Always kept in mind")
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                if let action { Section { Text(action.text).font(Theme.callout) } header: { Text("The action") } }
                Section {
                    TextField("How you do it, or what to remember", text: $text, axis: .vertical).lineLimit(3...10)
                } header: { Text("Your note") } footer: {
                    Text("Notes go to the AI when they apply. Describe how it's done; never write down a password or key.")
                }
                Section {
                    ForEach(scopes, id: \.self) { s in
                        Button { scope = s } label: {
                            HStack(spacing: 12) {
                                Image(systemName: scope == s ? "largecircle.fill.circle" : "circle").foregroundStyle(Theme.accentText)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(title(s).0).font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.ink)
                                    Text(title(s).1).font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                                }
                                Spacer(minLength: 0)
                            }
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(scope == s ? .isSelected : [])
                    }
                    if scope == .project {
                        Picker("Project", selection: $project) {
                            Text("Choose").tag("")
                            ForEach(store.projects.map(\.name).sorted(), id: \.self) { Text($0).tag($0) }
                            if !project.isEmpty, store.project(named: project)?.name != project { Text(project).tag(project) }
                        }
                    }
                    if scope == .topic {
                        TextField("Topic, like \u{201C}partner sites\u{201D}", text: $topicName)
                        let known = store.topicBook.topics.map(\.name).filter { topicName.isEmpty || $0.localizedCaseInsensitiveContains(topicName) }
                            .filter { $0.caseInsensitiveCompare(topicName) != .orderedSame }.prefix(5)
                        ForEach(Array(known), id: \.self) { t in
                            Button(t) { topicName = t }.foregroundStyle(Theme.accentText).frame(minHeight: 44)
                        }
                    }
                } header: { Text("Where should I use it?") }
                if moves { Section { Toggle("Move it to Actions too", isOn: $move) } }
                if let existing {
                    Section { Button("Delete this note", role: .destructive) { store.deleteNote(existing.id); dismiss() } }
                }
            }
            .scrollContentBackground(.hidden)
            .screenBackground()
            .navigationTitle(existing == nil ? "Add a note" : "Your note")
            .inlineTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save", action: save).disabled(!canSave) }
            }
            .onAppear(perform: fill)
            .alert("Not saved yet", isPresented: $waiting) { Button("OK") { dismiss() } } message: {
                Text("Your notes are still coming from iCloud, or their file can't be read. Copy this note if it matters: it's kept only until Jonas closes.")
            }
        }
    }

    private func fill() {
        guard !ready else { return }
        ready = true
        if let n = existing {
            text = n.text
            scope = n.scope
            if n.scope == .project { project = n.about ?? "" }
            if n.scope == .topic { topicName = n.about ?? "" }
            return
        }
        scope = action != nil ? .action : topic != nil ? .topic : .everything
        topicName = topic ?? action.flatMap { store.topicBook.about($0.text).first?.name } ?? ""
        if let action, let meeting { project = action.projects(in: meeting).first.flatMap { store.project(named: $0)?.name } ?? "" }
    }

    private func save() {
        var n = existing ?? StandingNote(text: text, scope: scope, actionID: action?.id, meetingID: meetingID)
        n.text = text
        n.scope = scope
        n.about = about
        guard store.saveNote(n) else { return }
        if moves, move, let action, let meetingID {
            store.updateAction(meetingID: meetingID, actionID: action.id, label: "Moved to Actions") { $0.kind = "action" }
        }
        guard !store.knowHowWaiting else { waiting = true; return }
        Platform.announce("Note saved")
        dismiss()
    }
}

/// A note in a list: what it says, and when. Tap to change it.
struct NoteRow: View {
    let note: StandingNote
    var showAbout = false
    @EnvironmentObject private var store: MeetingStore
    @State private var editing = false

    var body: some View {
        Button { editing = true } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(note.text).font(Theme.callout).foregroundStyle(Theme.ink).multilineTextAlignment(.leading)
                Text([showAbout ? note.about : nil, "Your note, \(note.updatedAt.formatted(.dateTime.month(.abbreviated).day()))"].compactMap { $0 }.joined(separator: " · "))
                    .font(Theme.caption).foregroundStyle(Theme.inkSecondary)
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Changes the note")
        .sheet(isPresented: $editing) { NoteSheet(existing: note).environmentObject(store).sheetStyle() }
    }
}

// MARK: Topics

/// Every topic with a pattern or a note, most talked about first (iPhone and the desk).
struct TopicsView: View {
    let open: (String) -> Void
    @EnvironmentObject private var store: MeetingStore
    @State private var query = ""
    @State private var writing = false

    var body: some View {
        let all = store.topicBook.topics
        let shown = query.isEmpty ? Array(all.prefix(60)) : all.filter { $0.name.localizedCaseInsensitiveContains(query) }
        let everywhere = store.knowHow.notes.filter { $0.scope == .everything }
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                deskTitle("Topics", "Who handles it, and how you do it")
                TextField("Find a topic", text: $query)
                    .padding(12).background(RoundedRectangle(cornerRadius: Theme.Radius.control).fill(Theme.surfaceRaised))
                if query.isEmpty {
                    DeskCard(title: "FOR EVERYTHING") {
                        ForEach(everywhere) { NoteRow(note: $0) }
                        Button("Add a note") { writing = true }.font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.accentText).frame(minHeight: 44)
                    }
                }
                if shown.isEmpty {
                    Text(all.isEmpty ? "A topic appears here once it comes up in two meetings, or when you write a note about it." : "No topic matches.")
                        .font(Theme.callout).foregroundStyle(Theme.inkSecondary)
                }
                ForEach(shown) { t in
                    Button { open(t.name) } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(t.name).font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.ink)
                            Text(line(t)).font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                        }
                        .multilineTextAlignment(.leading)
                        .glassCard()
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(20)
            .frame(maxWidth: 760, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .screenBackground()
        .navigationTitle("Topics")
        .inlineTitle()
        .sheet(isPresented: $writing) { NoteSheet().environmentObject(store).sheetStyle() }
    }

    private func line(_ t: TopicBook.Topic) -> String {
        let notes = store.knowHow.notes.filter { $0.scope == .topic && TopicBook.key($0.about ?? "") == t.id }.count
        return [t.handlers.isEmpty ? "No clear pattern yet" : t.handlers.prefix(3).map(\.name).joined(separator: ", "),
                notes == 0 ? nil : notes == 1 ? "1 note" : "\(notes) notes"].compactMap { $0 }.joined(separator: " · ")
    }
}

/// One topic: how you do it, who handles it with the evidence, and what's open on it.
struct TopicView: View {
    let name: String
    @EnvironmentObject private var store: MeetingStore
    @State private var writing = false

    var body: some View {
        let t = store.topicBook.topic(name) ?? TopicBook.Topic(name: name, meetings: [], since: nil, people: [])
        let notes = store.knowHow.notes.filter { $0.scope == .topic && TopicBook.key($0.about ?? "") == t.id }
        let open = store.keptMeetings.flatMap { m in
            (m.actions ?? []).filter { !$0.done && !$0.isDismissed && !$0.isMaybe && TopicBook.names(t.name, in: $0.text) }.map { (meeting: m, item: $0) }
        }
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                deskTitle(t.name, heard(t))
                DeskCard(title: "HOW YOU DO IT") {
                    ForEach(notes) { NoteRow(note: $0) }
                    if notes.isEmpty { Text("Nothing written down yet.").font(Theme.callout).foregroundStyle(Theme.inkSecondary) }
                    Button("Add a note") { writing = true }.font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.accentText).frame(minHeight: 44)
                }
                DeskCard(title: "USUALLY HANDLES IT") {
                    if t.handlers.isEmpty {
                        Text("No clear pattern yet. It comes from who owns actions and risks on this, and who's tagged as speaking about it.")
                            .font(Theme.callout).foregroundStyle(Theme.inkSecondary)
                    }
                    ForEach(t.handlers) { person($0, t) }
                    let addresses = t.handlers.compactMap { store.knowHow.address(for: $0.name) }
                    if !addresses.isEmpty {
                        Button("Copy \(addresses.count) \(addresses.count == 1 ? "address" : "addresses")") {
                            Platform.pasteboardString = addresses.joined(separator: "; ")
                            Platform.announce("Copied")
                        }
                        .buttonStyle(SmallButtonStyle(primary: false))
                    }
                }
                if !t.onlyThere.isEmpty {
                    DeskCard(title: "OFTEN THERE") {
                        ForEach(t.onlyThere) { person($0, t) }
                    }
                }
                if !open.isEmpty {
                    DeskCard(title: "OPEN ON THIS · \(open.count)") {
                        ForEach(open.prefix(12), id: \.item.id) { ActionRow(item: $0.item, meeting: $0.meeting, showSource: true) }
                    }
                }
            }
            .padding(20)
            .frame(maxWidth: 760, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .screenBackground()
        .navigationTitle(t.name)
        .inlineTitle()
        .task { await store.refreshAddresses() }
        .sheet(isPresented: $writing) { NoteSheet(topic: t.name).environmentObject(store).sheetStyle() }
    }

    private func heard(_ t: TopicBook.Topic) -> String {
        guard !t.meetings.isEmpty else { return "Not heard in a meeting yet" }
        let n = "Came up in \(t.meetings.count) \(t.meetings.count == 1 ? "meeting" : "meetings")"
        return t.since.map { n + " since \($0.formatted(.dateTime.month(.wide)))" } ?? n
    }

    private func person(_ p: TopicBook.Handler, _ t: TopicBook.Topic) -> some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(p.name).font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.ink)
                Text(p.why(of: t.meetings.count)).font(Theme.caption).foregroundStyle(Theme.inkSecondary)
            }
            Spacer(minLength: 0)
            if p.confirmed == true {
                Menu {
                    Button("They don't handle this") { store.setHandles(p.name, topic: t.name, false) }
                } label: { Label("Confirmed", systemImage: "checkmark").font(Theme.callout).foregroundStyle(Theme.accentText).frame(minHeight: 44) }
            } else {
                Button("That's right") { store.setHandles(p.name, topic: t.name, true) }
                    .buttonStyle(SmallButtonStyle(primary: true))
                    .accessibilityLabel("\(p.name) handles \(t.name)")
                Button("No") { store.setHandles(p.name, topic: t.name, false) }
                    .buttonStyle(SmallButtonStyle(primary: false))
                    .accessibilityLabel("\(p.name) doesn't handle \(t.name)")
            }
        }
    }
}

// MARK: What the Inbox asks

/// A meeting said something that doesn't match a note, or someone who handles a topic isn't invited to a meeting about it
/// today. Shown above the Inbox's own list.
struct InboxPrompts: View {
    @EnvironmentObject private var store: MeetingStore
    @State private var changing: StandingNote?
    @AppStorage("inviteChecksDone") private var done = ""

    var body: some View {
        let differs = store.notesThatDiffer
        let gaps = InviteCheck.today(store).filter { !done.contains($0.id) }
        if !differs.isEmpty || !gaps.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(differs, id: \.said.id) { d in
                    DeskCard(title: "THIS DIFFERS FROM YOUR NOTE") {
                        Text("\u{201C}\(d.said.said)\u{201D}").font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.ink)
                        Text("\(store.meeting(d.said.meetingID)?.title ?? "A meeting"), \(d.said.date.formatted(.dateTime.month(.abbreviated).day())). Your note says: \(d.note.text)")
                            .font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                        FlowButtons {
                            Button("Keep my note") { store.answerDiffers(d.said.id, note: d.note.id) }.buttonStyle(SmallButtonStyle(primary: true))
                            Button("Change it") { changing = d.note; store.answerDiffers(d.said.id, note: d.note.id) }.buttonStyle(SmallButtonStyle(primary: false))
                        }
                    }
                }
                ForEach(gaps) { g in
                    DeskCard(title: "MEETING TODAY AT \(g.start.formatted(date: .omitted, time: .shortened).uppercased())") {
                        Text("\(g.meeting) is about \(g.topic), and \(g.missing.joined(separator: " and ")) \(g.missing.count == 1 ? "isn't" : "aren't") invited")
                            .font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.ink)
                        Text("They usually handle it, going by your meetings.").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                        FlowButtons {
                            let addresses = g.missing.compactMap { store.knowHow.address(for: $0) }
                            if !addresses.isEmpty {
                                Button(addresses.count == 1 ? "Copy the address" : "Copy the addresses") {
                                    Platform.pasteboardString = addresses.joined(separator: "; ")
                                    Platform.announce("Copied")
                                }
                                .buttonStyle(SmallButtonStyle(primary: true))
                            }
                            Button("It's fine") { done = String((done + " " + g.id).suffix(2000)) }.buttonStyle(SmallButtonStyle(primary: false))
                        }
                    }
                }
            }
            .sheet(item: $changing) { NoteSheet(existing: $0).environmentObject(store).sheetStyle() }
        }
    }
}

/// Today's meetings whose title names a topic somebody handles, when that person isn't invited. Only people the user
/// confirmed, or a clear pattern; never someone just often there.
struct InviteCheck: Identifiable, Equatable {
    var meeting: String
    var start: Date
    var topic: String
    var missing: [String]
    var id: String { "\(TopicBook.key(topic))-\(Int(start.timeIntervalSince1970))" }

    @MainActor static func today(_ store: MeetingStore, now: Date = Date()) -> [InviteCheck] {
        guard !Demo.isOn else { return [] }
        return check(CalendarReminders.shared.todaysMeetings(now: now), book: store.topicBook, now: now)
    }

    static func check(_ meetings: [UpcomingMeeting], book: TopicBook, now: Date) -> [InviteCheck] {
        meetings.filter { $0.start > now && !$0.attendees.isEmpty }.compactMap { m in
            guard let (topic, people) = book.whoHandles(m.title) else { return nil }
            let invited = m.attendees.map(KnowHow.plain)
            let missing = people.map(\.name).filter { name in
                let p = KnowHow.plain(name)
                let first = p.split(separator: " ").first.map(String.init) ?? p
                // A first name alone can't say who's missing if someone by that name is there.
                return !invited.contains { $0 == p || ($0.split(separator: " ").first.map(String.init) == first && !p.contains(" ")) }
            }
            return missing.isEmpty ? nil : InviteCheck(meeting: m.title, start: m.start, topic: topic.name, missing: missing)
        }
    }
}

/// For an action nobody took: who usually handles it, and one tap to ask them or make one of them the owner.
struct WhoHandlesCard: View {
    let item: ActionItem
    let meetingID: UUID
    let openTopic: (String) -> Void
    @EnvironmentObject private var store: MeetingStore
    @State private var asking = false

    var body: some View {
        if let who = store.topicBook.whoHandles(item.text) {
            DeskCard(title: "WHO TO ASK") {
                Button(NextStep.usually(who.people, who.topic.name)) { openTopic(who.topic.name) }
                    .font(Theme.callout.weight(.medium)).foregroundStyle(Theme.accentText).frame(minHeight: 44)
                    .accessibilityHint("Shows the topic")
                FlowButtons {
                    Button("Ask \(NextStep.names(who.people))") { asking = true }.buttonStyle(SmallButtonStyle(primary: true))
                    if let first = who.people.first {
                        Button("Make \(NextStep.names([first])) the owner") {
                            store.updateAction(meetingID: meetingID, actionID: item.id, label: "\(first.name) owns it") { $0.owner = first.name }
                        }
                        .buttonStyle(SmallButtonStyle(primary: false))
                    }
                }
            }
            .sheet(isPresented: $asking) {
                ActionChatView(actionID: item.id, meetingID: meetingID, existing: store.discussions.first { $0.actionID == item.id },
                               start: "Draft an email to \(who.people.map(\.name).joined(separator: " and ")) asking whether they can take this, since they usually handle \(who.topic.name).")
                    .environmentObject(store).sheetStyle()
            }
        }
    }
}

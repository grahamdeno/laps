import SwiftUI

/// The due badge: words first, colour second, a symbol for overdue. From 0.8.3.
struct DueBadge: View {
    let due: Date?
    var body: some View {
        let b = ActionDue.bucket(due)
        HStack(spacing: 4) {
            if b == .overdue { Image(systemName: "exclamationmark.triangle.fill") }
            Text(ActionDue.badge(due))
        }
        .font(Theme.caption.weight(b == .today || b == .tomorrow || b == .overdue ? .bold : .semibold))
        .foregroundStyle(b == .overdue ? Theme.warning : b == .today || b == .tomorrow ? Theme.accentText : Theme.inkSecondary)
        .padding(.horizontal, 8).padding(.vertical, 3)
        .background(Capsule().fill((b == .overdue ? Theme.warning : Theme.line).opacity(b == .none ? 0.06 : 0.14)))
        .accessibilityLabel("Due: \(ActionDue.badge(due))")
    }
}

/// Checking an action off (0.9.1): the row shows it done (app-coloured check and strike-through)
/// for 4 seconds, then it's marked done and drops from the list, with the usual Undo. Tapping again in those 4 seconds
/// takes it back. Kept here rather than in the row, so scrolling the row away doesn't lose it.
@MainActor
final class PendingDone: ObservableObject {
    static let shared = PendingDone()
    static let delay: UInt64 = 4_000_000_000
    @Published private(set) var pending: Set<UUID> = []
    private var tasks: [UUID: Task<Void, Never>] = [:]

    func isPending(_ id: UUID) -> Bool { pending.contains(id) }

    /// Done for an open item (after the pause); not done for a done item (at once); a pending item is taken back.
    func toggle(_ item: ActionItem, meetingID: UUID, store: MeetingStore) {
        if pending.contains(item.id) {
            tasks[item.id]?.cancel()
            tasks[item.id] = nil
            pending.remove(item.id)
            Platform.announce("Not done")
            return
        }
        guard !item.done else {
            store.setAction(meetingID: meetingID, actionID: item.id, done: false)
            return
        }
        pending.insert(item.id)
        TubeDrums.play(.done)
        Platform.announce("Done")
        tasks[item.id] = Task { [weak self] in
            try? await Task.sleep(nanoseconds: Self.delay)
            guard !Task.isCancelled, let self, self.pending.contains(item.id) else { return }
            withAnimation(.easeOut(duration: 0.3)) {
                store.setAction(meetingID: meetingID, actionID: item.id, done: true)
            }
            self.pending.remove(item.id)
            self.tasks[item.id] = nil
        }
    }
}

/// One action item: check it off, or open its menu (Not an action, Not mine, Move to Maybe or Actions, Edit). Every
/// choice can be undone. From 0.8.3.
struct ActionRow: View {
    let item: ActionItem
    let meeting: Meeting
    var showSource = false
    /// Why it ranks where it does, and how big it is (0.8.4, ranked list only).
    var reason: String? = nil
    var size: ActionSize? = nil
    /// On a meeting's page: who has it and since when, when it has no date (0.36).
    var since: Date? = nil
    /// Moves for the ranked list: top, up, down (0.8.4). Nil outside it.
    var moves: RankMoves? = nil
    /// On its own page (0.83): only the menu, with everything a row can do.
    var onlyMenu = false
    @Environment(\.openPerson) private var openPerson
    @EnvironmentObject private var store: MeetingStore
    @ObservedObject private var pendingDone = PendingDone.shared
    @State private var opened = Demo.isOn && Demo.screen == "p-tojira"
    @State private var editing = false
    @State private var chatting = false
    @State private var noting = false
    @State private var scheduling = false
    @State private var toJira = false
    @State private var placing = false

    /// Shown as done: done, or checked in the last 4 seconds.
    private var showsDone: Bool { item.done || pendingDone.isPending(item.id) }
    private func toggleDone() { pendingDone.toggle(item, meetingID: meeting.id, store: store) }

    private var due: Date? { ActionDue.date(from: item.due, meetingDate: meeting.startedAt) }
    private var nobody: Bool { item.mine != true && ["", "unknown", "none"].contains((item.owner ?? "").trimmingCharacters(in: .whitespaces).lowercased()) }
    /// One line under it: nobody has it, else when it's due.
    private var under: (words: String, warn: Bool) {
        if showsDone { return ("Done", false) }
        if item.isDismissed { return (item.dismissed == GoneQuiet.mark ? "Set aside" : "Not an action", false) }
        if nobody, !isMaybe { return ("No owner heard yet", true) }
        guard let due else {
            if let since { return ((isMaybe ? "An idea" : item.mine == true ? "You" : TeamName.owner(item.owner ?? "")) + ", since \(since.formatted(.dateTime.month(.abbreviated).day()))", false) }
            return (isMaybe ? "An idea" : "No date", false)
        }
        let late = ActionDue.bucket(due) == .overdue, day = TodayTalk.near(due, Date())
        return (late ? "Late, was due \(day)" : day.prefix(1).uppercased() + day.dropFirst(), late || ActionDue.bucket(due) == .today)
    }
    private var isMaybe: Bool { ActionLearning.showsAsMaybe(item) }

    /// On iPhone it opens a page with its own conversation (0.83, drawing 104). In a sheet there's nowhere to put one.
    private func open() {
        if Platform.isPhone, openPerson != nil { AskAnywhere.shared.go = .thing("action", item.id.uuidString) } else { opened = true }
    }

    var body: some View {
        Group { if onlyMenu { Menu { menu } label: { Text("More") }.menuStyle(.button).buttonStyle(SmallButtonStyle(primary: false)) } else { row } }
        .detail(isPresented: $opened) { ActionPage(actionID: item.id, meetingID: meeting.id, reason: reason, menu: AnyView(menu)).environmentObject(store) }
        .sheet(isPresented: $editing) { ActionEditSheet(item: item, meetingID: meeting.id).environmentObject(store).sheetStyle() }
        .sheet(isPresented: $noting) { NoteSheet(action: item, meetingID: meeting.id, moves: isMaybe).environmentObject(store).sheetStyle() }
        .sheet(isPresented: $scheduling) { ScheduleSheet(item: item, meetingID: meeting.id).environmentObject(store).sheetStyle() }
        .sheet(isPresented: $placing) {
            ForWhomSheet(item: item.text, now: item.project ?? { let p = item.projects(in: meeting); return p.count == 1 ? p[0] : nil }(),
                         back: item.project == nil ? nil : { store.updateAction(meetingID: meeting.id, actionID: item.id, label: "Back to its meeting's projects") { $0.project = nil } }) { n in
                UndoCenter.shared.together("Moved to \(n)") {
                    store.makeTeamPage(n)
                    store.updateAction(meetingID: meeting.id, actionID: item.id, label: "Moved to \(n)") { $0.project = n }
                }
            }
            .environmentObject(store).sheetStyle()
        }
        .sheet(isPresented: $toJira) { ToJiraSheet(actionID: item.id, meetingID: meeting.id).environmentObject(store).sheetStyle() }
        .sheet(isPresented: $chatting) {
            ActionChatView(actionID: item.id, meetingID: meeting.id,
                           existing: store.discussions.first { $0.actionID == item.id })
                .environmentObject(store).sheetStyle()
        }
    }

    private var row: some View {
        HStack(spacing: 12) {
            Button(action: toggleDone) { PicBox(done: showsDone).padding(10).contentShape(Rectangle()) }
                .buttonStyle(.plain).padding(-10)
                .accessibilityLabel(showsDone ? "Done" : "Not done")
                .accessibilityHint(showsDone ? "Marks it open" : "Marks it done")
            Button { open() } label: {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(item.text).font(Theme.Pic.text).foregroundStyle(item.done || item.isDismissed ? Theme.inkSecondary : Theme.ink)
                            .strikethrough(showsDone, color: Theme.link).animation(.easeOut(duration: 0.2), value: showsDone)
                        let u = under
                        if !u.words.isEmpty { Text(u.words).font(u.warn ? Theme.Pic.subStrong : Theme.Pic.sub).foregroundStyle(u.warn ? Theme.warning : Theme.inkSecondary) }
                    }
                    .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens it")
            if item.mine == true || nobody {
                Button { open() } label: { PicFace(name: item.mine == true ? "Me" : nil).contentShape(Rectangle()) }.buttonStyle(.plain).accessibilityHidden(true)
            } else { PersonFace(name: item.owner) }
        }
        .frame(minHeight: 46)
        .contentShape(Rectangle())
        .contextMenu { menu }
        .accessibilityAction(named: showsDone ? "Mark not done" : "Mark done") { toggleDone() }
        .accessibilityAction(named: "Not an action") { dismiss("discussion") }
        .accessibilityAction(named: "Edit") { editing = true }
        .accessibilityAction(named: "Ask about this") { chatting = true }
        .accessibilityAction(named: "Add a note") { noting = true }
        .accessibilityAction(named: "Schedule a meeting") { scheduling = true }
        .accessibilityAction(named: "Add to Jira") { toJira = true }
        .accessibilityActions {
            if let moves {
                Button("Move to the top") { moves.top() }
                Button("Move up") { moves.up() }
                Button("Move down") { moves.down() }
            }
        }
    }

    @ViewBuilder private var menu: some View {
        Button(action: toggleDone) {
            Label(showsDone ? "Mark not done" : "Done", systemImage: "checkmark.square")
        }
        if item.isDismissed {
            Button { store.updateAction(meetingID: meeting.id, actionID: item.id, label: "Back in the list") { $0.dismissed = nil } } label: {
                Label("It is an action", systemImage: "arrow.uturn.backward")
            }
        } else {
            Menu {
                Button("Just discussion") { dismiss("discussion") }
                Button("Already done") { dismiss("done") }
                Button("Duplicate") { dismiss("duplicate") }
                Button("Too vague") { dismiss("vague") }
            } label: { Label("Not an action", systemImage: "xmark.circle") }
        }
        if item.mine == true {
            Button { store.updateAction(meetingID: meeting.id, actionID: item.id, label: "Moved to Others") { $0.mine = false; $0.owner = SharedOwner.without(AppSettings.userName, $0.owner, people: store.people) } } label: {
                Label("Not mine", systemImage: "person.badge.minus")
            }
        } else {
            Button { store.updateAction(meetingID: meeting.id, actionID: item.id, label: "Marked as mine") { $0.mine = true } } label: {
                Label("This is mine", systemImage: "person.badge.plus")
            }
        }
        if isMaybe {
            Button { store.updateAction(meetingID: meeting.id, actionID: item.id, label: "Moved to Actions") { $0.kind = "action" } } label: {
                Label("Move to Actions", systemImage: "arrow.up")
            }
        } else {
            Button { store.updateAction(meetingID: meeting.id, actionID: item.id, label: "Moved to Maybe") { $0.kind = "maybe" } } label: {
                Label("Move to Maybe", systemImage: "arrow.down")
            }
        }
        // Meetings cover several projects: put the action on the right one (0.9.2).
        Button { placing = true } label: { Label(item.project.map { "For: \($0)" } ?? "Who is it for?", systemImage: "folder") }
        Button { chatting = true } label: { Label("Ask about this", systemImage: "bubble.left.and.text.bubble.right") }
        Button { noting = true } label: { Label("Add a note", systemImage: "note.text.badge.plus") }
        Button { scheduling = true } label: { Label("Schedule a meeting", systemImage: "calendar.badge.plus") }
        Button { toJira = true } label: { Label("Add to Jira", systemImage: "list.bullet.rectangle") }
        Button { editing = true } label: { Label("Edit", systemImage: "pencil") }
        if let moves {
            Divider()
            Button { moves.top() } label: { Label("Move to the top", systemImage: "arrow.up.to.line") }
            Button { moves.up() } label: { Label("Move up", systemImage: "chevron.up") }
            Button { moves.down() } label: { Label("Move down", systemImage: "chevron.down") }
        }
    }

    private func dismiss(_ reason: String) {
        store.dismissAction(meetingID: meeting.id, actionID: item.id, reason: reason)
    }
}

/// One action by itself (0.31): whose it is and when, where it came from, and what to do about it.
struct ActionPage: View {
    let actionID: UUID
    let meetingID: UUID
    var reason: String?
    /// Everything else the row can do.
    let menu: AnyView
    var hasMenu = true
    /// Beside the list on Work (0.63): nothing to close.
    var bare = false
    /// A page of its own, its conversation under it (0.83).
    var full = false
    @EnvironmentObject private var store: MeetingStore
    @Environment(\.dismiss) private var leave
    @Environment(\.closeDetail) private var closeDetail
    @Environment(\.showsDetails) private var details
    @State private var chat: Chat?
    @State private var telling: Tell?
    @State private var scheduling = false
    @State private var editing = false
    @State private var hearing = false
    @State private var toJira = Demo.isOn && Demo.screen == "p-tojira"

    struct Chat: Identifiable { let id = UUID(); var start: String? }

    /// In the panel beside the page there's nothing to dismiss: the panel closes (0.33).
    private func dismiss() { if bare || full { return }; if let closeDetail { closeDetail() } else { leave() } }

    var body: some View {
        if full { whole } else if bare { if let m = store.meeting(meetingID), let a = m.actions?.first(where: { $0.id == actionID }) { page(a, m) } } else { NavigationStack {
            Group {
                if let m = store.meeting(meetingID), let a = m.actions?.first(where: { $0.id == actionID }) { page(a, m) } else { Color.clear.onAppear { dismiss() } }
            }
            .screenBackground()
            .navigationTitle("").inlineTitle()
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
        } }
    }

    private var whole: some View {
        Group {
            if !details, store.action(.action(actionID)) != nil { TalkScroll { _ in VStack(alignment: .leading, spacing: 18) { ThingMove(thing: .action(actionID)); GoesWithTickets(thing: .action(actionID)) }.padding(.horizontal, 18).padding(.top, 12).padding(.bottom, 14).frame(maxWidth: 756, alignment: .leading).frame(maxWidth: .infinity) } }
            else if let m = store.meeting(meetingID), let a = m.actions?.first(where: { $0.id == actionID }) { page(a, m) } else { Text("This isn\u{2019}t kept any more.").font(Theme.Pic.answer).foregroundStyle(Theme.inkSecondary).padding(18) }
        }
        .screenBackground().navigationTitle("").inlineTitle()
        .toolbar {
            if let a = store.meeting(meetingID)?.actions?.first(where: { $0.id == actionID }) {
                ToolbarItem(placement: .primaryAction) {
                    Button(a.done ? "Not done" : "Done") { if !a.done { TubeDrums.play(.done) }; store.setAction(meetingID: meetingID, actionID: a.id, done: !a.done) }.font(Theme.Pic.button)
                }
            }
        }
    }

    /// Its own page, in place of this one.
    private func talkThrough(_ a: ActionItem) { AskAnywhere.shared.go = .sheet(a.id); dismiss() }

    private func page(_ a: ActionItem, _ m: Meeting) -> some View {
        let due = ActionDue.date(from: a.due, meetingDate: m.startedAt)
        let whose = a.mine == true ? "Yours" : (a.owner ?? "").isEmpty ? "No owner heard yet" : "\(a.owner ?? "") \(Tell.several(a.owner ?? "") ? "have" : "has") it"
        return TalkScroll { _ in
            VStack(alignment: .leading, spacing: 14) {
                if full { DetailsHead(); Text(store.named(a.text)).font(Theme.Pic.question).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader) } else { BigTitle(a.text) }
                Text(a.done ? "Done. \(whose)" : a.projects(in: m).first ?? m.title).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
                if !a.done, !a.isDismissed {
                    ActionLead(item: a, meeting: m, due: due, talk: { talkThrough(a) }, done: { TubeDrums.play(.done); store.setAction(meetingID: m.id, actionID: a.id, done: true); dismiss() }).padding(.bottom, 16)
                }
                if full { said(a, m) }
                HappenedList(id: a.id) { id in AskAnywhere.shared.go = .meeting(id); dismiss() }
                // Where it came from, once: its date and project are at the top (0.75). Opens what was said.
                Rectangle().fill(Theme.hairline).frame(height: 1)
                Button { hearing = true } label: {
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("From \(m.title), \(ShelfView.day(m.startedAt))").font(Theme.Pic.text).foregroundStyle(Theme.ink)
                            let more = ActionOrigin.words(reason: reason, due: a.due)
                            if !more.isEmpty { Text(more).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary) }
                        }
                        .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                        Image(systemName: "chevron.right").font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.link).accessibilityHidden(true)
                    }
                    .frame(minHeight: 48).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityHint("Opens what was said")
                if let t = store.ticket(for: a.id) {
                    let words = t.key != nil && t.started.state == .done ? "In Jira as \(t.key ?? "")" : t.started.state == .done ? "Jira ticket written. \(t.started.outcome ?? "")" : "A Jira ticket is ready to look at"
                    Button { toJira = true } label: { Label(words, systemImage: "list.bullet.rectangle").font(Theme.Pic.subStrong).foregroundStyle(Theme.link).frame(minHeight: 44).contentShape(Rectangle()) }.buttonStyle(.plain)
                }
                if full { GoesWithTickets(thing: .action(a.id)) }
                ForEach(store.notes(on: a.id)) { NoteRow(note: $0) }
                if !a.done, let s = store.sheet(a.id) {
                    Button { talkThrough(a) } label: { Label(s.words, systemImage: "list.bullet.clipboard").font(Theme.Pic.subStrong).foregroundStyle(Theme.link).frame(minHeight: 44).contentShape(Rectangle()) }.buttonStyle(.plain).accessibilityHint("Opens what we know about it")
                }
                PicLabel("EVERYTHING ELSE").padding(.top, 12)
                FlowButtons {
                    // What's above isn't said twice.
                    if !a.done, a.isDismissed || a.mine != true { Button("Talk it through") { talkThrough(a) }.buttonStyle(SmallButtonStyle(primary: false)).accessibilityHint("What we know, what we don't, and what Jira should say") }
                    if a.done || a.isDismissed { Button(a.done ? "Not done" : "Done") {
                        if !a.done { TubeDrums.play(.done) }
                        store.setAction(meetingID: m.id, actionID: a.id, done: !a.done)
                        dismiss()
                    }
                    .buttonStyle(SmallButtonStyle(primary: a.done)) }
                    Button("Schedule it") { scheduling = true }.buttonStyle(SmallButtonStyle(primary: false))
                    if a.mine != true, let who = a.owner, !who.isEmpty, !store.isMe(who), a.done || a.isDismissed || !store.isKnown(who) {
                        Button("Ask \(MeetingBrief.first(who))") { telling = .status(a.text, who: who, project: a.project ?? m.title, due: due) }.buttonStyle(SmallButtonStyle(primary: false)).accessibilityHint("Asks how it's going, in Teams or Mail")
                    }
                    Button("Email") { chat = Chat(start: a.mine == true ? "Draft the email for this." : "Draft a short, friendly email about this to whoever has it.") }.buttonStyle(SmallButtonStyle(primary: false))
                    Button("Add to Jira") { toJira = true }.buttonStyle(SmallButtonStyle(primary: false))
                    Button("Change") { editing = true }.buttonStyle(SmallButtonStyle(primary: false))
                    if full { ActionRow(item: a, meeting: m, onlyMenu: true) } else if hasMenu { Menu { menu } label: { Text("More") }.menuStyle(.button).buttonStyle(SmallButtonStyle(primary: false)) }
                }
                if !full { AskField(text: "Ask about this action") { chat = Chat() } talk: { chat = Chat() }.padding(.top, 6) }
            }
            .padding(18)
        }
        .sheet(item: $chat) { c in
            ActionChatView(actionID: a.id, meetingID: m.id, existing: store.discussions.first { $0.actionID == a.id }, start: c.start).environmentObject(store).sheetStyle()
        }
        .sheet(item: $telling) { t in TellPanel(tell: t) { telling = nil }.environmentObject(store).presentationDetents([.height(430), .large]).presentationDragIndicator(.visible).sheetStyle() }
        .sheet(isPresented: $hearing) { ActionSaidSheet(item: a, meeting: m) { hearing = false; AskAnywhere.shared.go = .meeting(m.id); dismiss() }.environmentObject(store).sheetStyle() }
        .sheet(isPresented: $scheduling) { ScheduleSheet(item: a, meetingID: m.id).environmentObject(store).sheetStyle() }
        .sheet(isPresented: $toJira) { ToJiraSheet(actionID: a.id, meetingID: m.id).environmentObject(store).sheetStyle() }
        .sheet(isPresented: $editing) { ActionEditSheet(item: a, meetingID: m.id).environmentObject(store).sheetStyle() }
    }
}

extension ActionPage {
    /// The line from the meeting, word for word.
    @ViewBuilder fileprivate func said(_ a: ActionItem, _ m: Meeting) -> some View {
        if let l = HeardContext.window(m, heard: a.originalText ?? a.text, before: 0, after: 0).lines.first(where: \.isHeard) {
            VStack(alignment: .leading, spacing: 4) {
                PicLabel("WHAT WAS SAID")
                Text("\u{201C}\(String(l.text.prefix(280)))\(l.text.count > 280 ? "\u{2026}" : "")\u{201D}").font(Theme.Pic.plain).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
                if !l.speakers.isEmpty { Text(l.speakers.joined(separator: ", ")).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary) }
            }
        }
    }
}

/// What was said when an action came up, with a little before and after it, and the way to the meeting (0.75).
struct ActionSaidSheet: View {
    let item: ActionItem
    let meeting: Meeting
    let open: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let w = HeardContext.window(meeting, heard: item.originalText ?? item.text, before: 4, after: 4)
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    ReadingText(item.text, .title)
                    Text("\(meeting.title), \(meeting.startedAt.formatted(date: .abbreviated, time: .shortened))").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                    if w.found {
                        ForEach(w.lines) { l in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(l.at.formatted(date: .omitted, time: .shortened) + (l.speakers.isEmpty ? "" : ", " + l.speakers.joined(separator: ", "))).font(Theme.caption.weight(.bold)).foregroundStyle(Theme.inkSecondary)
                                ReadingText(l.text, .body, color: l.isHeard ? Theme.ink : Theme.inkSecondary)
                            }
                            .padding(l.isHeard ? 12 : 0).frame(maxWidth: .infinity, alignment: .leading)
                            .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(l.isHeard ? Theme.surfaceRaised : Color.clear))
                        }
                    } else { Text("I can\u{2019}t find the exact words. The meeting has everything that was said.").font(Theme.Pic.plain).foregroundStyle(Theme.inkSecondary).fixedSize(horizontal: false, vertical: true) }
                    Button("Open the meeting", action: open).buttonStyle(SmallButtonStyle(primary: false)).padding(.top, 6)
                }
                .padding(18).frame(maxWidth: .infinity, alignment: .leading)
            }
            .screenBackground().navigationTitle("What was said").inlineTitle()
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        #if os(macOS)
        .frame(width: 560, height: 560)
        #endif
    }
}

/// The ranked list's moves for one row, so every drag is also a menu item and a VoiceOver action (0.8.4).
struct RankMoves {
    let top: () -> Void
    let up: () -> Void
    let down: () -> Void
}

/// Who owns an action, chosen from the people list (Settings, Team knowledge, People), or a new name added to it
/// right here with a role (0.9). Typing filters the list; "No owner" clears it.
struct OwnerPicker: View {
    @Binding var owner: String
    @EnvironmentObject private var store: MeetingStore
    @State private var role = ""

    private var typed: String { owner.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var known: Person? { everyone.first { $0.name.caseInsensitiveCompare(typed) == .orderedSame } }
    /// The same people as Settings, People (0.27).
    private var everyone: [Person] { store.everyone.map { n in Person(name: n, role: store.people.first { PersonName.key($0.name) == PersonName.key(n) }?.role ?? "") } }
    private var matches: [Person] {
        let q = typed.lowercased()
        let sorted = everyone
        guard !q.isEmpty, known == nil else { return known == nil ? sorted : [] }
        return sorted.filter { $0.name.lowercased().contains(q) || $0.role.lowercased().contains(q) }
    }

    var body: some View {
        Section {
            TextField("Name", text: $owner)
                .nameContent()
                .accessibilityLabel("Owner")
            if let p = known {
                Label { Text(p.role.isEmpty ? p.name : "\(p.name), \(p.role)") } icon: { Image(systemName: "checkmark.circle.fill") }
                    .font(Theme.callout).foregroundStyle(Theme.ink)
                    .accessibilityLabel("Owner: \(p.name)\(p.role.isEmpty ? "" : ", \(p.role)")")
            }
            ForEach(matches.prefix(8)) { p in
                Button { owner = p.name } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(GoesBy.shown(p.name)).font(Theme.callout).foregroundStyle(Theme.ink)
                        if !p.role.isEmpty { Text(p.role).font(Theme.caption).foregroundStyle(Theme.inkSecondary) }
                    }
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Makes \(p.name) the owner")
            }
            if !typed.isEmpty, known == nil, !Tell.several(typed) {
                TextField("Role, like \"Platform lead\"", text: $role)
                    .accessibilityLabel("Role for \(typed)")
                Button {
                    let added = Person(name: typed, role: role)
                    let before = store.people
                    store.importPeople([added])
                    UndoCenter.shared.record("Added \(typed) to your people") { [store] in store.setPeople(before) }
                    role = ""
                    Platform.announce("\(typed) added to your people")
                } label: {
                    Label("Add \(typed) to my people", systemImage: "person.badge.plus")
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
                .foregroundStyle(Theme.accentText)
            }
            if !typed.isEmpty {
                Button("No owner") { owner = "" }
                    .frame(minHeight: 44)
                    .foregroundStyle(Theme.inkSecondary)
            }
        } header: {
            Text("Who")
        } footer: {
            Text(store.people.isEmpty
                 ? "Type a name. Add it to your people with a role, and it's there to pick next time."
                 : "Pick from your people, or type a new name and add it with a role.")
        }
    }
}

/// Fix the wording, owner or due words Claude wrote.
struct ActionEditSheet: View {
    let item: ActionItem
    let meetingID: UUID
    @EnvironmentObject private var store: MeetingStore
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var owner = ""
    @State private var due = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("What") { TextField("What", text: $text, axis: .vertical) }
                OwnerPicker(owner: $owner)
                Section {
                    TextField("When, in words", text: $due)
                } header: { Text("When") } footer: { Text("Like \"Friday\", \"Jan 5\" or \"end of the week\".") }
            }
            .scrollContentBackground(.hidden)
            .screenBackground()
            .navigationTitle("Edit action")
            .inlineTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        store.updateAction(meetingID: meetingID, actionID: item.id, label: "Edited an action") { a in
                            if a.originalText == nil, a.text != text { a.originalText = a.text }
                            a.text = text.trimmingCharacters(in: .whitespacesAndNewlines)
                            a.owner = owner.isEmpty ? nil : owner
                            let said = store.meeting(meetingID)?.startedAt ?? Date()
                            if due != (item.due ?? "") { a.due = due.isEmpty ? nil : ActionDue.typed(due, meetingDate: said) }
                        }
                        dismiss()
                    }
                    .disabled(text.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onAppear { text = item.text; owner = item.owner ?? ""; due = item.due ?? "" }
        }
    }
}


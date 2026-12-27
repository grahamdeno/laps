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
    /// Moves for the ranked list: top, up, down (0.8.4). Nil outside it.
    var moves: RankMoves? = nil
    @EnvironmentObject private var store: MeetingStore
    @ObservedObject private var pendingDone = PendingDone.shared
    @State private var editing = false
    @State private var chatting = false
    @State private var noting = false
    @State private var scheduling = false

    /// Shown as done: done, or checked in the last 4 seconds.
    private var showsDone: Bool { item.done || pendingDone.isPending(item.id) }
    private func toggleDone() { pendingDone.toggle(item, meetingID: meeting.id, store: store) }

    private var due: Date? { ActionDue.date(from: item.due, meetingDate: meeting.startedAt) }
    private var isMaybe: Bool { ActionLearning.showsAsMaybe(item) }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Button(action: toggleDone) {
                Image(systemName: showsDone ? "checkmark.square.fill" : "square")
                    .font(Theme.iconLarge)
                    .foregroundStyle(Theme.accentText)
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 44, height: 44, alignment: .top)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(showsDone ? "Done" : "Not done")
            .accessibilityHint(showsDone ? "Marks it open" : "Marks it done")
            VStack(alignment: .leading, spacing: 4) {
                if !showsDone && !item.isDismissed {
                    HStack(spacing: 6) {
                        DueBadge(due: due)
                        if let size { Text(size.words).font(Theme.caption).foregroundStyle(Theme.inkSecondary) }
                    }
                }
                Text(item.text)
                    .foregroundStyle(item.done || item.isDismissed ? Theme.inkSecondary : Theme.ink)
                    .strikethrough(showsDone, color: Theme.accentText)
                    .animation(.easeOut(duration: 0.2), value: showsDone)
                    .multilineTextAlignment(.leading)
                let who = [item.owner, item.due.map { "said: \($0)" }].compactMap { $0 }.joined(separator: " · ")
                if !who.isEmpty {
                    Text(who).font(Theme.caption).foregroundStyle(item.mine == true ? Theme.accentText : Theme.inkSecondary)
                }
                if let reason {
                    Text(reason).font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                        .accessibilityLabel("Why: \(reason)")
                }
                if let p = item.project { Text("Project: \(p)").font(Theme.caption).foregroundStyle(Theme.accentText) }
                ForEach(store.notes(on: item.id)) { NoteRow(note: $0) }
                if showSource { Text(meeting.title.uppercased()).sectionLabel() }
            }
            Spacer(minLength: 0)
            Menu { menu } label: {
                Image(systemName: "ellipsis").font(Theme.callout).foregroundStyle(Theme.inkSecondary)
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel("More for this item")
        }
        .contentShape(Rectangle())
        .contextMenu { menu }
        .accessibilityAction(named: showsDone ? "Mark not done" : "Mark done") { toggleDone() }
        .accessibilityAction(named: "Not an action") { dismiss("discussion") }
        .accessibilityAction(named: "Edit") { editing = true }
        .accessibilityAction(named: "Ask about this") { chatting = true }
        .accessibilityAction(named: "Add a note") { noting = true }
        .accessibilityAction(named: "Schedule a meeting") { scheduling = true }
        .accessibilityActions {
            if let moves {
                Button("Move to the top") { moves.top() }
                Button("Move up") { moves.up() }
                Button("Move down") { moves.down() }
            }
        }
        .sheet(isPresented: $editing) { ActionEditSheet(item: item, meetingID: meeting.id).environmentObject(store).sheetStyle() }
        .sheet(isPresented: $noting) { NoteSheet(action: item, meetingID: meeting.id, moves: isMaybe).environmentObject(store).sheetStyle() }
        .sheet(isPresented: $scheduling) { ScheduleSheet(item: item, meetingID: meeting.id).environmentObject(store).sheetStyle() }
        .sheet(isPresented: $chatting) {
            ActionChatView(actionID: item.id, meetingID: meeting.id,
                           existing: store.discussions.first { $0.actionID == item.id })
                .environmentObject(store).sheetStyle()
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
            Button { store.updateAction(meetingID: meeting.id, actionID: item.id, label: "Moved to Others") { $0.mine = false } } label: {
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
        Menu {
            let mine = MeetingLibrary.projects(of: meeting)
            let others = store.projects.map(\.name).filter { n in !mine.contains { MeetingLibrary.key($0) == MeetingLibrary.key(n) } }
                .sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
            ForEach(mine + others, id: \.self) { n in
                Button {
                    store.updateAction(meetingID: meeting.id, actionID: item.id, label: "Moved to \(n)") { $0.project = n }
                } label: {
                    if item.project.map({ MeetingLibrary.key($0) == MeetingLibrary.key(n) }) == true { Label(n, systemImage: "checkmark") } else { Text(n) }
                }
            }
            if item.project != nil {
                Divider()
                Button("Back to its meeting's projects") {
                    store.updateAction(meetingID: meeting.id, actionID: item.id, label: "Back to its meeting's projects") { $0.project = nil }
                }
            }
        } label: { Label(item.project.map { "Project: \($0)" } ?? "Move to a project", systemImage: "folder") }
        Button { chatting = true } label: { Label("Ask about this", systemImage: "bubble.left.and.text.bubble.right") }
        Button { noting = true } label: { Label("Add a note", systemImage: "note.text.badge.plus") }
        Button { scheduling = true } label: { Label("Schedule a meeting", systemImage: "calendar.badge.plus") }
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
                        Text(p.name).font(Theme.callout).foregroundStyle(Theme.ink)
                        if !p.role.isEmpty { Text(p.role).font(Theme.caption).foregroundStyle(Theme.inkSecondary) }
                    }
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Makes \(p.name) the owner")
            }
            if !typed.isEmpty, known == nil {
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
                            a.due = due.isEmpty ? nil : due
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


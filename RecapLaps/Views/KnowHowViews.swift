import SwiftUI

// Standing notes (0.10): writing one and saying where it applies.

/// Writes or changes a note. From an action it can stay there, or apply to a project, a functional area, a subject or everything.
struct NoteSheet: View {
    var action: ActionItem?
    var meetingID: UUID?
    var existing: StandingNote?
    var area: String?
    /// For a Maybe idea: saving can move it to Actions.
    var moves = false
    @EnvironmentObject private var store: MeetingStore
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var scope = StandingNote.Scope.everything
    @State private var project = ""
    @State private var areaName = ""
    @State private var topicName = ""
    @State private var move = true
    @State private var ready = false
    @State private var waiting = false

    private var meeting: Meeting? { meetingID.flatMap { store.meeting($0) } }
    private var scopes: [StandingNote.Scope] {
        StandingNote.Scope.allCases.filter { ($0 != .action || action != nil || existing?.actionID != nil) && ($0 != .area || !store.knowHow.areas.isEmpty || existing?.scope == .area) }
    }
    private var about: String? { scope == .project ? project : scope == .area ? areaName : scope == .topic ? topicName : nil }
    private var canSave: Bool {
        !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && (about.map { !$0.trimmingCharacters(in: .whitespaces).isEmpty } ?? true)
    }

    private func title(_ s: StandingNote.Scope) -> (String, String) {
        switch s {
        case .action: return ("Just this action", "A reminder for you, used when you ask about it")
        case .project: return ("A project", "Used whenever that project comes up")
        case .area: return ("A functional area", "Used whenever that area's work comes up")
        case .topic: return ("A subject", "Your own words, used whenever they come up in any project")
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
                    if scope == .area {
                        Picker("Functional area", selection: $areaName) {
                            Text("Choose").tag("")
                            ForEach(store.knowHow.areas) { Text($0.name).tag($0.name) }
                            if !areaName.isEmpty, store.knowHow.area(named: areaName)?.name != areaName { Text(areaName).tag(areaName) }
                        }
                    }
                    if scope == .topic { TextField("Subject, like \u{201C}partner sites\u{201D}", text: $topicName) }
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
            if n.scope == .area { areaName = n.about ?? "" }
            if n.scope == .topic { topicName = n.about ?? "" }
            return
        }
        scope = action != nil ? .action : area != nil ? .area : .everything
        areaName = area ?? action.flatMap { store.knowHow.area(for: $0.text, tagged: $0.area)?.name } ?? ""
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

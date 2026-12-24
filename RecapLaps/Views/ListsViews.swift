import SwiftUI


/// Archived meetings, or Recently Deleted.
struct MeetingListView: View {
    enum Kind { case archived, deleted }
    let kind: Kind
    @EnvironmentObject private var store: MeetingStore
    @State private var confirmEmpty = false

    private var meetings: [Meeting] { kind == .archived ? store.archivedMeetings : store.deletedMeetings }

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 2) {
                    Text(kind == .archived ? "STILL USED AS BACKGROUND AND IN SEARCH" : "REMOVED FOR GOOD AFTER 30 DAYS")
                        .sectionLabel()
                    Text(kind == .archived ? "Archived" : "Recently Deleted").font(Theme.title()).foregroundStyle(Theme.ink)
                }
                if meetings.isEmpty {
                    Text(kind == .archived ? "No archived meetings." : "Nothing deleted.").foregroundStyle(Theme.inkSecondary)
                }
                ForEach(meetings) { m in
                    NavigationLink(value: HomeView.Route.meeting(m.id)) {
                        MeetingRow(meeting: m)
                    }
                    .swipeActions(edge: .trailing) {
                        if kind == .archived {
                            Button { store.setArchived(m.id, false) } label: { Label("Unarchive", systemImage: "tray.and.arrow.up") }
                                .tint(Theme.switchOn)
                        } else {
                            Button(role: .destructive) { store.delete(m.id) } label: { Label("Delete now", systemImage: "trash") }
                            Button { store.restore(m.id) } label: { Label("Restore", systemImage: "arrow.uturn.backward") }
                                .tint(Theme.switchOn)
                        }
                    }
                }
            }
            .listRowBackground(Color.clear)
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .screenBackground()
        .inlineTitle()
        .toolbar {
            if kind == .deleted && !meetings.isEmpty {
                ToolbarItem(placement: .primaryAction) {
                    Button("Delete all", role: .destructive) { confirmEmpty = true }
                }
            }
        }
        .confirmationDialog("Delete these meetings for good?", isPresented: $confirmEmpty, titleVisibility: .visible) {
            Button("Delete \(meetings.count) for good", role: .destructive) {
                for m in meetings { store.delete(m.id) }
            }
        } message: {
            Text("This can't be undone.")
        }
    }
}

/// People who come up in meetings, so briefs can say who said what.
struct PeopleView: View {
    @EnvironmentObject private var store: MeetingStore
    @State private var name = ""
    @State private var role = ""
    @State private var showPaste = false

    var body: some View {
        Form {
            Section {
                ForEach(store.people) { p in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(p.name).font(Theme.body.weight(.semibold))
                        if !p.role.isEmpty { Text(p.role).font(Theme.subheadline).foregroundStyle(Theme.inkSecondary) }
                    }
                }
                .onDelete { offsets in
                    var list = store.people
                    list.remove(atOffsets: offsets)
                    store.changePeople("Removed a person", list)
                }
                TextField("Name, like Chris", text: $name).nameContent()
                TextField("Role, like infrastructure engineer", text: $role)
                Button("Add person") {
                    store.changePeople("Added \(name)", [Person(name: name, role: role)] + store.people)
                    name = ""
                    role = ""
                }
                .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                Button { showPaste = true } label: { Label("Paste a list", systemImage: "doc.on.clipboard") }
            } footer: {
                Text("Touch and hold a brief to tag who was talking. Names and roles go to the AI with briefs, so Claude can say who said what.")
            }
        }
        .scrollContentBackground(.hidden)
        .screenBackground()
        .navigationTitle("People")
        .sheet(isPresented: $showPaste) { PeoplePasteView().environmentObject(store).sheetStyle() }
    }
}

/// Paste many people at once, one "Name: role" per line.
struct PeoplePasteView: View {
    @EnvironmentObject private var store: MeetingStore
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""

    private var found: [Person] { Glossary.parse(text).map { Person(name: $0.term, role: $0.meaning) } }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 12) {
                Text("One person per line, like Chris: infrastructure engineer.")
                    .font(Theme.callout).foregroundStyle(Theme.inkSecondary)
                Button {
                    if let s = Platform.pasteboardString { text = s }
                } label: {
                    Label("Paste from clipboard", systemImage: "doc.on.clipboard").frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)
                TextEditor(text: $text)
                    .font(Theme.callout)
                    .scrollContentBackground(.hidden)
                    .padding(8)
                    .background(RoundedRectangle(cornerRadius: Theme.Radius.control).fill(Theme.surfaceRaised))
                    .accessibilityLabel("People list")
                Text(found.count == 1 ? "1 person found" : "\(found.count) people found")
                    .font(Theme.subheadline).foregroundStyle(Theme.inkSecondary)
            }
            .padding()
            .screenBackground()
            .navigationTitle("Paste people")
            .inlineTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add \(found.count)") {
                        store.changePeople(found.count == 1 ? "Added 1 person" : "Added \(found.count) people", found + store.people)
                        dismiss()
                    }
                    .disabled(found.isEmpty)
                }
            }
        }
    }
}

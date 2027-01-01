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
        .navigationTitle(!Platform.isMac ? "" : kind == .archived ? "Archived" : "Recently deleted").inlineTitle()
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

import SwiftUI

// What was given, kept together, and each project's documents (0.64, drawing 70, approved 2026-12-30).

/// On a given record's page: the user's words, everything kept with them, and what was added later.
struct GivenTogether: View {
    let meeting: Meeting
    @EnvironmentObject private var store: MeetingStore
    @State private var open: Meeting?
    @State private var typing = false
    @State private var words = ""

    var body: some View {
        let group = GivenGroup.members(meeting, in: store.keptMeetings)
        VStack(alignment: .leading, spacing: 0) {
            ForEach(group.isEmpty ? [meeting] : group) { m in
                if let n = m.given?.note, !n.isEmpty { quote(n, m) }
            }
            if meeting.given?.note == nil {
                Button("Add your words") { words = ""; typing = true }.buttonStyle(.plain).font(Theme.Pic.button).foregroundStyle(Theme.link).frame(minHeight: 44)
            }
            HStack(alignment: .firstTextBaseline) {
                Text("Kept together").font(Theme.Pic.question).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
                Spacer()
                Menu("Add") { GiveKinds { Give.shared.add($0, to: GivenGroup.root(meeting, in: store.keptMeetings)) } }
                    .font(Theme.Pic.subStrong).foregroundStyle(Theme.link).frame(minHeight: 44).fixedSize().accessibilityLabel("Add something to keep with this")
            }
            .padding(.top, 14)
            ForEach(group.isEmpty ? [meeting] : group) { m in
                ForEach(GivenGroup.parts(m)) { p in
                    Button { open = m } label: { DocumentRow(title: p.name, under: under(p, m), symbol: GivenGroup.symbol(p)) }
                        .buttonStyle(.plain).accessibilityHint("Shows the original")
                }
            }
        }
        .sheet(item: $open) { m in NavigationStack { GivenOriginal(meeting: m, marks: []).screenBackground() }.environmentObject(store).sheetStyle() }
        .alert("Your words", isPresented: $typing) {
            TextField("What is this, and what should he know?", text: $words, axis: .vertical)
            Button("Keep") { store.setGivenNote(words, on: meeting.id) }
            Button("Cancel", role: .cancel) {}
        } message: { Text("They stay with it, and go to the AI if its summary is written again.") }
    }

    private func under(_ p: Given.Part, _ m: Meeting) -> String {
        [p.detail, m.id == meeting.id && m.given?.with == nil ? nil : "Added \(ShelfView.day(m.startedAt))"].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ". ")
    }

    private func quote(_ n: String, _ m: Meeting) -> some View {
        Button { words = n; typing = true } label: {
            HStack(spacing: 12) {
                Capsule().fill(Theme.link).frame(width: 4)
                VStack(alignment: .leading, spacing: 3) {
                    Text(store.named(n)).font(Theme.Pic.plain).foregroundStyle(Theme.ink)
                    if m.id == meeting.id { Text("Your words. Tap to change them").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary) }
                }
                .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain).disabled(m.id != meeting.id).padding(.vertical, 6)
    }
}

/// One document in a list.
struct DocumentRow: View {
    let title: String
    let under: String
    let symbol: String
    @EnvironmentObject private var store: MeetingStore
    var body: some View {
        VStack(spacing: 0) {
            Rectangle().fill(Theme.hairline).frame(height: 1)
            HStack(spacing: 12) {
                Image(systemName: symbol).font(Theme.icon).foregroundStyle(Theme.link).frame(width: 38, height: 38)
                    .background(RoundedRectangle(cornerRadius: Theme.Radius.small, style: .continuous).fill(Theme.track)).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(store.named(title)).font(Theme.Pic.text).foregroundStyle(Theme.ink)
                    if !under.isEmpty { Text(under).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary) }
                }
                .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.right").font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.link).accessibilityHidden(true)
            }
            .padding(.vertical, 8).frame(minHeight: 56).contentShape(Rectangle())
        }
    }
}

/// What a project was given: the newest three, then all of them.
struct ProjectDocuments: View {
    let name: String
    let push: (DeskRoute) -> Void
    @EnvironmentObject private var store: MeetingStore
    @State private var all = false

    var body: some View {
        let page = store.project(named: name)
        let same: (String) -> Bool = { page?.matches($0) ?? (MeetingLibrary.key($0) == MeetingLibrary.key(name)) }
        let list = GivenGroup.documents(for: name, matches: same, in: store.keptMeetings)
        if !list.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Documents").font(Theme.Pic.question).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
                    Spacer()
                    Menu("Add") { GiveKinds { Give.shared.start($0, project: name) } }.font(Theme.Pic.subStrong).foregroundStyle(Theme.link).frame(minHeight: 44).fixedSize().accessibilityLabel("Give \(name) a document")
                }
                ForEach(all ? list : Array(list.prefix(3))) { m in
                    Button { push(.meeting(m.id)) } label: {
                        DocumentRow(title: m.title, under: GivenGroup.under(m, besides: same, day: ShelfView.day(m.startedAt)), symbol: GivenGroup.parts(m).first.map(GivenGroup.symbol) ?? "doc")
                    }
                    .buttonStyle(.plain)
                }
                if list.count > 3 { WordButton(all ? "Fewer" : "All \(list.count)") { withAnimation { all.toggle() } } }
            }
            .padding(.top, 12)
        }
    }
}

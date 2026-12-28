import SwiftUI

/// What the user follows (0.37, drawing approved 2026-12-28): their people, and how much of each project. Set once; each choice can be undone.
struct FollowPage: View {
    var wide = false
    @EnvironmentObject private var store: MeetingStore
    @AppStorage(MeetingStore.holdupsKey) private var holdups = true
    @State private var choosing = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                BigTitle("What I follow", wide: wide)
                if wide {
                    HStack(alignment: .top, spacing: 16) {
                        VStack(alignment: .leading, spacing: 14) { people; rest }.frame(maxWidth: .infinity, alignment: .topLeading)
                        VStack(alignment: .leading, spacing: 14) { projects }.frame(maxWidth: .infinity, alignment: .topLeading)
                    }
                } else { people; projects; rest }
            }
            .padding(.horizontal, wide ? 28 : 18).padding(.top, wide ? 22 : 12).padding(.bottom, 20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .screenBackground()
        .navigationTitle("").inlineTitle()
        .safeAreaInset(edge: .bottom) { InlineUndo().padding(.horizontal, 16) }
        .sheet(isPresented: $choosing) { MyPeopleSheet(chosen: store.myPeople).environmentObject(store).sheetStyle() }
    }

    @ViewBuilder private var people: some View {
        let mine = store.myPeople
        PicLabel("MY PEOPLE, \(mine.count)")
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                ForEach(mine.prefix(wide ? 5 : 3), id: \.self) { PicFace(name: $0) }
                if mine.count > (wide ? 5 : 3) { Text("+\(mine.count - (wide ? 5 : 3))").font(Theme.Pic.subStrong).foregroundStyle(Theme.inkSecondary) }
                if mine.isEmpty { Text("Nobody yet").font(Theme.Pic.text).foregroundStyle(Theme.ink) }
                Spacer(minLength: 0)
                Button(mine.isEmpty ? "Choose" : "Change") { choosing = true }.buttonStyle(SmallButtonStyle(primary: mine.isEmpty, compact: true)).fixedSize()
            }
            .accessibilityElement(children: .contain)
            Text(mine.isEmpty ? "Their work is what you see on projects set to My people." : NextStep.list(mine.map(MeetingBrief.first)) + (store.knowHow.myPeople == nil ? ". Everyone in your team, until you change it." : "."))
                .font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading).glassCard()
    }

    @ViewBuilder private var projects: some View {
        let f = store.follow, all = store.projectsForUpdates
        PicLabel("WHAT I WANT TO SEE FROM EACH PROJECT")
        VStack(alignment: .leading, spacing: 12) {
            if all.isEmpty { Text("No projects yet.").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary) }
            ForEach(all) { p in
                if p.id != all.first?.id { Rectangle().fill(Theme.hairline).frame(height: 1) }
                VStack(alignment: .leading, spacing: 7) {
                    Text(p.name).font(Theme.Pic.text).foregroundStyle(Theme.ink)
                    let n = theirs(p)
                    if n > 0 { Text(n == 1 ? "1 of your people is on it" : "\(n) of your people are on it").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary) }
                    PicSegments(choices: Follow.Level.allCases.map(\.words), picked: Binding(get: { f.level(p.name).words }, set: { w in
                        if let l = Follow.Level.allCases.first(where: { $0.words == w }) { store.setFollow(l, for: p.name) }
                    }))
                    .accessibilityElement(children: .contain).accessibilityLabel(p.name)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading).glassCard()
    }

    /// How many of the user's people have open work on it.
    private func theirs(_ p: ProjectStatus) -> Int {
        let f = store.follow
        return Set(store.rankedActions(for: p.name).compactMap(\.item.owner).filter(f.isMine).map(KnowHow.plain)).count
    }

    @ViewBuilder private var rest: some View {
        Toggle(isOn: $holdups) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Tell me when something else holds us up").font(Theme.Pic.text).foregroundStyle(Theme.ink)
                Text("Work you don\u{2019}t follow that your people or projects are waiting on").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .tint(Theme.accent).glassCard()
        .onChange(of: holdups) { _, _ in store.objectWillChange.send() }
        Text("The rest stays in each meeting\u{2019}s summary, and you can always find it or ask about it.").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).fixedSize(horizontal: false, vertical: true)
    }
}

/// Ticks the user's people, or a whole team at once.
private struct MyPeopleSheet: View {
    @State var chosen: [String]
    @EnvironmentObject private var store: MeetingStore
    @Environment(\.dismiss) private var dismiss
    @State private var find = ""

    private func has(_ n: String) -> Bool { chosen.contains { KnowHow.plain($0) == KnowHow.plain(n) } }
    private func set(_ n: String, _ on: Bool) { if on { if !has(n) { chosen.append(n) } } else { chosen.removeAll { KnowHow.plain($0) == KnowHow.plain(n) } } }

    var body: some View {
        let everyone = store.everyone.filter { !store.isMe($0) && (find.isEmpty || $0.localizedCaseInsensitiveContains(find)) }
        NavigationStack {
            List {
                if find.isEmpty, !store.knowHow.areas.isEmpty {
                    Section("Teams") {
                        ForEach(store.knowHow.areas) { a in
                            let them = a.everyone.filter { !store.isMe($0) }, all = !them.isEmpty && them.allSatisfy(has)
                            row("Everyone in \(a.name)", all) { for n in them { set(n, !all) } }.disabled(them.isEmpty)
                        }
                    }
                }
                Section("People") { ForEach(everyone, id: \.self) { n in row(n, has(n)) { set(n, !has(n)) } } }
            }
            .searchable(text: $find, prompt: "Find someone")
            .scrollContentBackground(.hidden).screenBackground()
            .navigationTitle("My people").inlineTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { store.setMyPeople(chosen); dismiss() } }
            }
        }
    }

    private func row(_ t: String, _ on: Bool, _ go: @escaping () -> Void) -> some View {
        Button(action: go) {
            HStack {
                Text(t).font(Theme.body).foregroundStyle(Theme.ink)
                Spacer()
                if on { Image(systemName: "checkmark").foregroundStyle(Theme.link).accessibilityHidden(true) }
            }
            .frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// The actions the user doesn't follow, by project.
struct NotFollowedPage: View {
    var wide = false
    let push: (DeskRoute) -> Void
    @EnvironmentObject private var store: MeetingStore

    var body: some View {
        let sets = Dictionary(grouping: store.notFollowed) { $0.item.projects(in: $0.meeting).first ?? "No project" }.sorted { $0.key < $1.key }
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                BigTitle("What you don\u{2019}t follow", wide: wide)
                ForEach(sets, id: \.key) { name, rows in
                    PicLabel(name.uppercased())
                    VStack(alignment: .leading, spacing: 9) { ForEach(rows) { r in ActionRow(item: r.item, meeting: r.meeting, since: r.meeting.startedAt) } }.frame(maxWidth: .infinity, alignment: .leading).glassCard()
                }
                Button { push(.follows) } label: { Text("Change what I follow").font(Theme.Pic.button).foregroundStyle(Theme.link).frame(maxWidth: .infinity, minHeight: 44) }.buttonStyle(.plain)
            }
            .padding(.horizontal, wide ? 28 : 18).padding(.top, wide ? 22 : 12).padding(.bottom, 20)
        }
        .screenBackground()
        .navigationTitle("").inlineTitle()
    }
}

/// "14 more you don't follow": opens them where they are, and puts them away again.
struct NotFollowed: View {
    let count: Int
    @Binding var open: Bool

    var body: some View {
        if count > 0 || open {
            Button { withAnimation(.easeOut(duration: 0.2)) { open.toggle() } } label: {
                Text(open ? "Only what I follow" : "\(count) more you don\u{2019}t follow").font(Theme.Pic.button).foregroundStyle(Theme.link)
                    .frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }
}

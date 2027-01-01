import SwiftUI

/// Pick a team, tap everyone on it (0.43, drawing approved 2026-12-28).
struct TeamSortPage: View {
    var wide = false
    @EnvironmentObject private var store: MeetingStore
    @State private var team = ""
    @State private var picked: Set<String> = []
    @State private var naming = false
    @State private var typed = ""
    @State private var showOff = false

    var body: some View {
        let g = store.teamGuesses(), left = store.peopleWithNoTeam.count, area = store.knowHow.areas.first { $0.id == team }
        let mine = g[team] ?? [], rest = g.filter { $0.key != team }.values.flatMap { $0 }.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                BigTitle(left == 0 ? "Everyone is sorted" : "Sort into teams", wide: wide)
                if left > 0 { Text("Pick a team, then tap everyone on it. \(left) \(left == 1 ? "person has" : "people have") no team.").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary) }
                FlowButtons {
                    ForEach(store.knowHow.areas) { a in chip(a.name, on: a.id == team) { choose(a.id, g) } }
                    chip("New team", on: false) { typed = ""; naming = true }
                }
                if left > 0, let area {
                    if wide {
                        HStack(alignment: .top, spacing: 18) {
                            VStack(alignment: .leading, spacing: 14) { guesses(mine, area); act(area, g) }.frame(maxWidth: .infinity)
                            VStack(alignment: .leading, spacing: 14) { others(rest, first: mine.isEmpty) }.frame(maxWidth: .infinity)
                        }
                    } else { guesses(mine, area); act(area, g); others(rest, first: mine.isEmpty) }
                }
                off
            }
            .padding(.horizontal, wide ? 28 : 18).padding(.vertical, 14)
            .frame(maxWidth: 1140, alignment: .leading).frame(maxWidth: .infinity)
        }
        .screenBackground().deskPageTitle("Sort into teams")
        .modifier(AskSpot(about: AskAbout(), phone: !wide, inBar: true))
        .onAppear { if team.isEmpty { choose(store.knowHow.areas.max { (g[$0.id]?.count ?? 0) < (g[$1.id]?.count ?? 0) }?.id ?? "", g) } }
        .alert("New team", isPresented: $naming) {
            TextField("Its name", text: $typed)
            Button("Add") {
                let n = typed.trimmingCharacters(in: .whitespacesAndNewlines)
                store.addArea(n)
                if let a = store.knowHow.area(named: n) { choose(a.id, store.teamGuesses()) }
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    private func choose(_ id: String, _ g: [String: [TeamSort.Someone]]) { team = id; picked = Set((g[id] ?? []).map(\.name)) }

    private func chip(_ t: String, on: Bool, _ go: @escaping () -> Void) -> some View {
        Button(action: go) {
            Text(t).font(Theme.Pic.subStrong).foregroundStyle(on ? Theme.onButton : Theme.link).padding(.horizontal, 14).frame(minHeight: 44).background(Capsule().fill(on ? Theme.button : Theme.selected))
        }
        .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }

    @ViewBuilder private func guesses(_ l: [TeamSort.Someone], _ a: FunctionalArea) -> some View {
        if !l.isEmpty {
            Text("I THINK \(l.count == 1 ? "THIS ONE IS" : "THESE \(l.count) ARE") \(a.name.uppercased())").sectionLabel()
            rows(l)
        }
    }

    @ViewBuilder private func others(_ l: [TeamSort.Someone], first: Bool) -> some View {
        if !l.isEmpty { Text(first ? "NO TEAM YET" : "EVERYONE ELSE").sectionLabel(); rows(l) }
    }

    private func rows(_ l: [TeamSort.Someone]) -> some View {
        VStack(spacing: 9) {
            ForEach(Array(l.enumerated()), id: \.element.id) { i, p in
                let on = picked.contains(p.name)
                Button { if on { picked.remove(p.name) } else { picked.insert(p.name) } } label: {
                    PicRow(title: GoesBy.shown(p.name), detail: p.why, first: i == 0) {
                        Image(systemName: on ? "checkmark.square.fill" : "square").font(Theme.icon).foregroundStyle(on ? Theme.link : Theme.inkSecondary).frame(width: 26)
                    } end: { EmptyView() }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .glassCard()
    }

    private func act(_ a: FunctionalArea, _ g: [String: [TeamSort.Someone]]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            FlowButtons {
                Button(picked.isEmpty ? "Put them on \(a.name)" : "Put \(picked.count) on \(a.name)") {
                    store.putOnTeam(picked.sorted(), a.name)
                    next(after: a.id)
                }
                .buttonStyle(SmallButtonStyle(primary: true)).disabled(picked.isEmpty)
                Button(picked.count == 1 ? "Not on my teams" : "They aren\u{2019}t on my teams") {
                    store.offTeams(picked.sorted())
                    choose(a.id, store.teamGuesses())
                }
                .buttonStyle(SmallButtonStyle(primary: false)).disabled(picked.isEmpty)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading).glassCard()
    }

    /// The next team Jonas has a guess for; with none left it stays here.
    private func next(after id: String) {
        let g = store.teamGuesses(), ids = store.knowHow.areas.map(\.id), at = ids.firstIndex(of: id) ?? 0
        let order = Array(ids[(at + 1)...]) + Array(ids[..<at])
        choose(order.first { !(g[$0] ?? []).isEmpty } ?? id, g)
    }

    @ViewBuilder private var off: some View {
        let l = store.everyone.filter { store.isOffTeams($0) && store.knowHow.area(of: $0).isEmpty }
        if !l.isEmpty {
            DisclosureGroup(isExpanded: $showOff) {
                ForEach(l, id: \.self) { n in
                    HStack {
                        Text(GoesBy.shown(n)).font(Theme.Pic.plain).foregroundStyle(Theme.ink)
                        Spacer()
                        Button("Put back") { store.backOnTeams(n) }.buttonStyle(SmallButtonStyle(primary: false, compact: true))
                    }
                    .frame(minHeight: 44)
                }
            } label: { Text("NOT ON MY TEAMS · \(l.count)").sectionLabel() }
            .tint(Theme.inkSecondary)
        }
    }
}

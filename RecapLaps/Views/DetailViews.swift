import SwiftUI

// Show details (0.84, drawing 121): every field, one per line. Tap a line, change it, Save. Or tell Jonas, who shows each change first.

/// A field on its own line.
struct FieldRow: View {
    let label: String
    let value: String
    var empty = "Add"
    /// Saves new words. Nil: `open` does it, or it can't be changed here.
    var save: ((String) -> Void)? = nil
    var open: (() -> Void)? = nil
    @State private var editing = false
    @State private var words = ""
    @FocusState private var typing: Bool
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Rectangle().fill(Theme.hairline).frame(height: 1)
            if editing {
                VStack(alignment: .leading, spacing: 8) {
                    Text(label).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
                    HStack(alignment: .bottom, spacing: 10) {
                        TextField(label, text: $words, axis: .vertical).font(Theme.Pic.plain).lineLimit(1...6).focused($typing)
                            .padding(.horizontal, 12).padding(.vertical, 10)
                            .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(Theme.surface))
                            .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).strokeBorder(Theme.link, lineWidth: 2))
                        Button("Save") { let t = words.trimmingCharacters(in: .whitespacesAndNewlines); editing = false; if t != value { save?(t) } }.buttonStyle(SmallButtonStyle(primary: true, compact: true)).fixedSize()
                    }
                }
                .padding(.vertical, 10).onAppear { typing = true }
            } else if save != nil || open != nil {
                Button { if let open { open() } else { words = value; editing = true } } label: { row }.buttonStyle(.plain).accessibilityHint("Changes it")
            } else { row }
        }
    }

    private var row: some View {
        let layout = size >= .accessibility1 ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))
        return HStack(spacing: 10) {
            layout {
                Text(label).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).frame(width: size >= .accessibility1 ? nil : 104, alignment: .leading)
                Text(value.isEmpty ? empty : value).font(Theme.Pic.plain).foregroundStyle(value.isEmpty ? Theme.link : Theme.ink).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
            }
            if save != nil || open != nil { Image(systemName: "chevron.right").font(Theme.icon).foregroundStyle(Theme.link).accessibilityHidden(true) }
        }
        .frame(minHeight: 48).contentShape(Rectangle()).accessibilityElement(children: .combine)
    }
}

/// The last line: it goes, with Undo.
struct FieldDelete: View {
    let title: String
    let go: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Rectangle().fill(Theme.hairline).frame(height: 1)
            Button(role: .destructive, action: go) { Text(title).font(Theme.Pic.button).foregroundStyle(Theme.warning).frame(maxWidth: .infinity, minHeight: 50, alignment: .leading).contentShape(Rectangle()) }.buttonStyle(.plain)
        }
    }
}

/// A line on a project's page: its words, who has it, its day, and the rest of what's kept.
struct LineDetails: View {
    let thing: ThingRef
    @EnvironmentObject private var store: MeetingStore
    @Environment(\.dismiss) private var dismiss
    @State private var who = false
    @State private var dating: DateAsk?

    var body: some View {
        if let l = store.line(thing) {
            let i = l.item, page = l.project
            VStack(alignment: .leading, spacing: 0) {
                FieldRow(label: "Words", value: i.text, save: { t in guard !t.isEmpty else { return }; edit(l, "New words") { $0.previousText = $0.text; $0.text = t; $0.confirmed = true } })
                FieldRow(label: "Project", value: page.name, open: { AskAnywhere.shared.go = .project(page.name) })
                if i.kind == .milestone || i.kind == .ask { FieldRow(label: "Who has it", value: i.holder ?? "", empty: "Nobody yet", open: { who = true }) }
                if i.kind == .milestone {
                    FieldRow(label: "Day", value: store.knownDate(thing)?.day.map(ThingStory.day) ?? "", empty: "No day yet", open: { dating = DateAsk(id: i.id, title: ProjectLine.title(i.text), date: store.knownDate(thing)?.day ?? Date().addingTimeInterval(7 * 86_400)) })
                    if let k = i.jiraKey, !k.isEmpty { FieldRow(label: "Ticket", value: k, open: { AskAnywhere.shared.go = .jiraItem(k) }) }
                }
                if i.kind == .decision { FieldRow(label: "Who knows", value: (i.knows ?? []).map(GoesBy.shown).joined(separator: ", "), empty: "Names, with commas", save: { t in edit(l, "Who knows") { $0.knows = t.isEmpty ? nil : t.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } } }) }
                FieldRow(label: "Heard", value: i.firmWords)
                FieldDelete(title: "Delete this \(ThingKind(i.kind).word.lowercased())") { store.editProject(page.name, label: UndoWords.named("Deleted", ProjectLine.title(i.text))) { p in p.items.removeAll { $0.id == i.id }; p.proposals.removeAll { $0.itemID == i.id } }; dismiss() }
            }
            .sheet(isPresented: $who) { WhoSheet(title: "Who has it?", likely: store.likelyOwners(i, in: page.name), now: i.holder, me: { store.setMilestoneOwner(i.id, store.myFullName, in: page.name) }, nobody: ("Nobody has it", { store.setMilestoneOwner(i.id, nil, in: page.name) })) { store.setMilestoneOwner(i.id, $0, in: page.name) }.environmentObject(store).sheetStyle() }
            .sheet(item: $dating) { MilestoneDateSheet(ask: $0, project: page.name).environmentObject(store).sheetStyle() }
            if i.kind == .risk { RiskStory(risk: i, page: page); RiskEditor(it: i, project: page.name, moved: { dismiss() }) }
        }
    }

    private func edit(_ l: (item: ProjectStatus.Item, project: ProjectStatus), _ label: String, _ change: @escaping (inout ProjectStatus.Item) -> Void) {
        store.editProject(l.project.name, label: UndoWords.named(label, ProjectLine.title(l.item.text))) { p in
            guard let i = p.items.firstIndex(where: { $0.id == l.item.id }) else { return }
            change(&p.items[i]); p.items[i].updatedAt = Date()
        }
    }
}

struct QuestionDetails: View {
    let text: String
    let page: ProjectStatus
    @EnvironmentObject private var store: MeetingStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let key = MeetingLibrary.key(text), s = page.gapState(text)
        VStack(alignment: .leading, spacing: 0) {
            FieldRow(label: "Project", value: page.name, open: { AskAnywhere.shared.go = .project(page.name) })
            FieldRow(label: "Answer", value: s?.answer ?? "", empty: "Nobody has answered", save: { store.setGap(text, $0.isEmpty ? nil : .answered, answer: $0, in: page.name) })
            FieldRow(label: "Why it matters", value: page.gapWhys[key] ?? "", save: { t in store.editProject(page.name, label: "Why it matters") { $0.gapWhys[key] = t.isEmpty ? nil : t } })
            FieldRow(label: "Whose work", value: page.gapAreas[key] ?? "", empty: "Which team would know", save: { t in store.editProject(page.name, label: "Whose work it is") { $0.gapAreas[key] = t.isEmpty ? nil : store.knowHow.area(named: t)?.name ?? t } })
            FieldDelete(title: "Delete this question") { store.editProject(page.name, label: "Deleted a question") { p in p.gaps.removeAll { MeetingLibrary.key($0) == key }; p.gapStates.removeAll { $0.key == key } }; dismiss() }
        }
    }
}

/// Everything kept about someone.
struct PersonFields: View {
    let name: String
    let entry: PersonEntry
    /// The name was changed.
    let renamed: (String) -> Void
    /// Teams, addresses, photo, who they help and what they cover.
    let edit: () -> Void
    @EnvironmentObject private var store: MeetingStore
    @Environment(\.dismiss) private var dismiss
    @State private var awaying = false
    @State private var noting = false
    @State private var day = Date()

    var body: some View {
        let p = store.people.first { PersonName.key($0.name) == entry.id }, f = store.knowHow.facts(name), covers = store.knowHow.covers.filter { $0.yes && KnowHow.plain($0.person) == KnowHow.plain(name) }
        VStack(alignment: .leading, spacing: 0) {
            FieldRow(label: "Name", value: entry.name, save: { t in guard !t.isEmpty else { return }; save(name: t); if t != name { renamed(t) } })
            FieldRow(label: "Goes by", value: p?.called ?? "", save: { save(called: $0) })
            FieldRow(label: "Role", value: entry.detail, save: { save(role: $0) })
            FieldRow(label: "Team", value: store.knowHow.area(of: name).map(\.name).joined(separator: ", "), empty: "No team yet", open: edit)
            FieldRow(label: "Also helps", value: (f?.helps ?? []).map(\.words).joined(separator: ", "), open: edit)
            FieldRow(label: "Go to for", value: covers.map { $0.area + ($0.project.map { " on \($0)" } ?? "") }.joined(separator: ", "), open: edit)
            FieldRow(label: "Email", value: entry.emails.first ?? "", open: edit)
            FieldRow(label: "Photo", value: "", empty: "Add or change it", open: edit)
            FieldRow(label: "Notes", value: f?.says ?? "", save: { t in store.editFacts(name, "Notes on \(MeetingBrief.first(name))") { $0.says = t } })
            FieldRow(label: "Away until", value: f?.awayUntil.flatMap { $0 > Date() ? ThingStory.day($0) : nil } ?? "", empty: "Not away", open: { day = f?.awayUntil ?? Date().addingTimeInterval(7 * 86_400); awaying = true })
            if entry.known || !entry.emails.isEmpty { FieldDelete(title: "Remove \(MeetingBrief.first(name))") { store.removePerson(entry); dismiss() } }
        }
        .sheet(isPresented: $awaying) {
            NavigationStack {
                VStack(alignment: .leading, spacing: 16) {
                    DatePicker("Back on", selection: $day, in: Date()..., displayedComponents: .date).datePickerStyle(.graphical)
                    Text("I won\u{2019}t suggest \(MeetingBrief.first(name)) until then. I keep only the day.").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
                    if f?.awayUntil != nil { Button("Not away") { store.editFacts(name, "Not away") { $0.awayUntil = nil }; awaying = false }.buttonStyle(SmallButtonStyle(primary: false)) }
                    Spacer(minLength: 0)
                }
                .padding(20).screenBackground().navigationTitle("Away until").inlineTitle()
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { awaying = false } }
                    ToolbarItem(placement: .confirmationAction) { Button("Save") { store.editFacts(name, "\(MeetingBrief.first(name)) is away") { $0.awayUntil = day }; awaying = false } }
                }
            }
            .sheetStyle()
            #if os(macOS)
            .frame(minWidth: 400, minHeight: 460)
            #endif
        }
    }

    private func save(name n: String? = nil, role: String? = nil, called: String? = nil) {
        let p = store.people.first { PersonName.key($0.name) == entry.id }
        store.editPerson(entry, name: n ?? entry.name, role: role ?? entry.detail, emails: entry.emails, teams: store.knowHow.area(of: name).map(\.name), goesBy: called ?? p?.called ?? "", also: p?.also ?? [])
    }
}

/// Everything kept about a team.
struct TeamFields: View {
    let area: FunctionalArea
    /// Adds people and picks the lead.
    let edit: () -> Void
    let renamed: (String) -> Void
    /// What someone does on it, and what they cover.
    let about: (String) -> String
    @EnvironmentObject private var store: MeetingStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let mine = store.knowHow.myTeam == area.id
        VStack(alignment: .leading, spacing: 0) {
            FieldRow(label: "Name", value: area.name, save: { t in
                guard !t.isEmpty else { return }
                store.changeArea(area.id, label: "Renamed \(area.name)") { $0.name = t }
                if mine { store.setMyTeam(Subject.key(t)) }
                renamed(Subject.key(t))
            })
            FieldRow(label: "Lead", value: area.lead.map(GoesBy.shown) ?? "", empty: "Nobody listed", open: edit)
            FieldRow(label: "Your team", value: mine ? "Yes" : "No", open: { store.setMyTeam(mine ? "" : area.id) })
            Text("People").font(Theme.Pic.text).foregroundStyle(Theme.ink).padding(.top, 20).padding(.bottom, 7).accessibilityAddTraits(.isHeader)
            ForEach(area.everyone, id: \.self) { n in
                Rectangle().fill(Theme.hairline).frame(height: 1)
                HStack(spacing: 10) {
                    Button { AskAnywhere.shared.go = .person(n) } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(GoesBy.shown(n)).font(Theme.Pic.plain).foregroundStyle(Theme.ink)
                            let role = about(n)
                            if !role.isEmpty { Text(role).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary) }
                        }
                        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    Button("Take off") { store.changeArea(area.id, label: "\(GoesBy.shown(n)) isn\u{2019}t on \(area.name)") { a in a.members.removeAll { $0 == n }; if a.lead == n { a.lead = nil } } }
                        .font(Theme.Pic.button).foregroundStyle(Theme.link).buttonStyle(.plain).frame(minHeight: 44).accessibilityLabel("Take \(GoesBy.shown(n)) off")
                }
            }
            FieldRow(label: "Add", value: "", empty: "Someone to the team", open: edit)
            FieldDelete(title: "Delete this team") { store.deleteArea(area.id); dismiss() }
        }
    }
}

/// A project's own fields, over everything its page shows.
struct ProjectFields: View {
    let page: ProjectStatus
    let rename: () -> Void
    let status: () -> Void
    @EnvironmentObject private var store: MeetingStore
    @State private var leading = false

    var body: some View {
        let rest = page.rest == "hold" ? "On hold" : page.rest == "finished" ? "Finished" : "Going on"
        VStack(alignment: .leading, spacing: 0) {
            FieldRow(label: "Name", value: page.name, open: rename)
            FieldRow(label: "Status", value: page.level.words, open: status)
            FieldRow(label: "Lead", value: page.lead.map(GoesBy.shown) ?? "", empty: "Nobody yet", open: { leading = true })
            Menu {
                Button("Going on") { set(nil, "\(page.name) is back") }
                Button("On hold") { set("hold", "\(page.name) is on hold") }
                Button("Finished") { set("finished", "\(page.name) is finished") }
            } label: { FieldRow(label: "Is it going on?", value: rest) }
                .buttonStyle(.plain)
        }
        .sheet(isPresented: $leading) { WhoSheet(title: "Who leads it?", now: page.lead, me: { lead(store.myFullName) }, nobody: ("Nobody leads it", { lead(nil) })) { lead($0) }.environmentObject(store).sheetStyle() }
    }
    private func lead(_ n: String?) { store.editProject(page.name, label: n.map { "\($0) leads it" } ?? "Nobody leads it") { $0.lead = n } }
    private func set(_ r: String?, _ label: String) { store.editProject(page.name, label: label) { $0.rest = r; $0.restAt = Date() } }
}

import SwiftUI

// People by functional area (0.10; it replaced Topics before it shipped): telling Jonas how the organization is set up,
// an area, a person, and the two moments it's used: work nobody took, and a meeting the right person isn't in.

// MARK: Telling Jonas

/// Paste, photograph or choose the organization; check what was read; save.
struct OrgSetupView: View {
    @EnvironmentObject private var store: MeetingStore
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var files: [BriefImage] = []
    @State private var draft: OrgDraft?
    @State private var working = false
    @State private var problem: String?
    @State private var editing: FunctionalArea?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let draft { check(draft) } else { form }
                }
                .padding(20)
                .frame(maxWidth: 760, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .screenBackground()
            .navigationTitle(draft == nil ? "Your organization" : "Check it")
            .inlineTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    if draft == nil { Button("Cancel") { dismiss() } } else { Button("Back") { draft = nil } }
                }
            }
            .sheet(item: $editing) { a in
                AreaEditSheet(area: a) { new in
                    guard let i = draft?.areas.firstIndex(where: { $0.id == a.id }) else { return }
                    if let new { draft?.areas[i] = new } else { draft?.areas.remove(at: i) }
                }
                .environmentObject(store).sheetStyle()
            }
        }
    }

    @ViewBuilder private var form: some View {
        deskTitle("Who does what?", "Do this once. Jonas uses your own teams.")
        DeskCard(title: "PASTE NAMES AND ROLES, ANY WAY YOU HAVE THEM") {
            TextEditor(text: $text)
                .font(Theme.callout).frame(minHeight: 150).scrollContentBackground(.hidden).padding(8)
                .background(RoundedRectangle(cornerRadius: Theme.Radius.control).fill(Theme.surfaceRaised))
                .accessibilityLabel("Names and roles")
            AddButton(addPhoto: addPhoto, addFile: addFile, waiting: files.count, words: "Add a photo or file of the chart")
            ForEach(files.indices, id: \.self) { i in
                HStack {
                    Text(files[i].label).font(Theme.callout).foregroundStyle(Theme.ink)
                    Spacer()
                    Button("Remove") { files.remove(at: i) }.font(Theme.callout).foregroundStyle(Theme.accentText).frame(minHeight: 44)
                }
            }
        }
        if !store.people.isEmpty {
            DeskCard(title: "ALREADY ON YOUR PEOPLE LIST") {
                let named = store.people.filter { !$0.role.isEmpty }.count
                Text("\(store.people.count) \(store.people.count == 1 ? "person" : "people"), \(named) with a role. They're placed too.")
                    .font(Theme.callout).foregroundStyle(Theme.ink)
            }
        }
        Button { Task { await read() } } label: {
            HStack(spacing: 8) {
                if working { ProgressView().tint(Theme.onAccent) }
                Text(working ? "Reading it…" : "Read it")
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(PrimaryButtonStyle())
        .disabled(working || (text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && files.isEmpty && store.people.isEmpty))
        Text("What you add, and your people list, go to the AI once, with full names, to sort them into teams. The photo or file isn't kept.")
            .font(Theme.caption).foregroundStyle(Theme.inkSecondary)
        if let problem { Text(problem).font(Theme.callout).foregroundStyle(Theme.warning) }
    }

    @ViewBuilder private func check(_ d: OrgDraft) -> some View {
        let empty = d.areas.filter { $0.everyone.isEmpty }.count
        Text("\(d.areas.count) \(d.areas.count == 1 ? "team" : "teams"), \(d.peopleCount) \(d.peopleCount == 1 ? "person" : "people")."
             + (empty == 0 ? "" : " \(empty) with no one listed."))
            .font(Theme.callout).foregroundStyle(Theme.inkSecondary)
        ForEach(d.areas.sorted { $0.everyone.isEmpty && !$1.everyone.isEmpty }) { a in
            DeskCard {
                HStack {
                    Text(a.name).font(Theme.heading()).foregroundStyle(Theme.ink)
                    Spacer()
                    Button("Edit") { editing = a }.buttonStyle(SmallButtonStyle(primary: false)).accessibilityLabel("Edit \(a.name)")
                }
                if a.everyone.isEmpty { Text("Nobody is listed for this team.").font(Theme.callout).foregroundStyle(Theme.inkSecondary) }
                ForEach(a.everyone, id: \.self) { n in
                    HStack(alignment: .firstTextBaseline) {
                        Text(GoesBy.shown(n)).font(Theme.callout).foregroundStyle(Theme.ink)
                        Spacer()
                        Text(n == a.lead ? "Lead" : d.role(of: n) ?? "").font(Theme.callout).foregroundStyle(Theme.inkSecondary)
                    }
                }
            }
        }
        Button("Save") { store.saveOrg(d); Platform.announce("Saved"); dismiss() }
            .buttonStyle(PrimaryButtonStyle()).disabled(d.areas.isEmpty)
    }

    private func addPhoto(_ data: Data) -> Bool {
        guard let jpeg = PhotoStore.scaledJPEG(data) else { return false }
        files.append(BriefImage(label: "Photo \(files.count + 1)", jpeg: jpeg))
        return true
    }

    private func addFile(_ name: String, _ type: String, _ data: Data) -> Bool {
        if name.lowercased().hasSuffix(".pdf") {
            guard data.count <= 10_000_000 else { return false }
            files.append(BriefImage(label: name, jpeg: data, mediaType: "application/pdf"))
            return true
        }
        if addPhoto(data) { return true }
        guard let s = String(data: data, encoding: .utf8), !s.isEmpty else { return false }
        text += (text.isEmpty ? "" : "\n") + s.prefix(40_000)
        return true
    }

    private func read() async {
        guard !working else { return }
        guard let client = ClaudeClient.current(deep: true) else { problem = ClaudeError.noKey.userMessage; return }
        working = true
        problem = nil
        defer { working = false }
        do {
            let reply = try await client.send(OrgPrompt.request(text: text, files: files, people: store.people, known: store.knowHow.areas))
            if let d = OrgPrompt.parse(reply) { draft = d } else { problem = "No teams could be read from that. Try pasting the names with their teams." }
        } catch { problem = ClaudeClient.message(for: error) }
    }
}

/// One area's name, lead and people. `done` gets nil when it's deleted.
struct AreaEditSheet: View {
    let area: FunctionalArea
    let done: (FunctionalArea?) -> Void
    @EnvironmentObject private var store: MeetingStore
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var lead = ""
    @State private var members: [String] = []
    @State private var adding = ""
    @State private var ready = false

    private var everyone: [String] { (lead.isEmpty || members.contains(lead) ? [] : [lead]) + members }

    var body: some View {
        NavigationStack {
            Form {
                Section("Name") { TextField("Team", text: $name) }
                Section("People") {
                    ForEach(everyone, id: \.self) { n in
                        HStack {
                            Text(GoesBy.shown(n))
                            Spacer()
                            Button("Remove") { members.removeAll { $0 == n }; if lead == n { lead = "" } }
                                .foregroundStyle(Theme.accentText).buttonStyle(.borderless).accessibilityLabel("Remove \(n)")
                        }
                        .frame(minHeight: 44)
                    }
                    HStack {
                        TextField("Add a name", text: $adding).nameContent()
                        Button("Add") { add(adding) }.buttonStyle(.borderless).disabled(adding.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                    NavigationLink("Choose from your people") { PeopleChecklist(chosen: Binding(get: { everyone }, set: { pick($0) })).environmentObject(store) }.frame(minHeight: 44)
                }
                Section("Lead") {
                    Picker("Who leads it", selection: $lead) {
                        Text("No one listed").tag("")
                        ForEach(everyone, id: \.self) { Text($0).tag($0) }
                    }
                }
                Section { Button("Delete this team", role: .destructive) { done(nil); dismiss() } }
            }
            .scrollContentBackground(.hidden)
            .screenBackground()
            .navigationTitle(area.name)
            .inlineTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        done(FunctionalArea(name: name.trimmingCharacters(in: .whitespaces), lead: lead.isEmpty ? nil : lead, members: everyone.filter { $0 != lead }))
                        dismiss()
                    }
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onAppear {
                guard !ready else { return }
                ready = true
                name = area.name
                lead = area.lead ?? ""
                members = area.everyone
            }
        }
    }

    private func pick(_ names: [String]) {
        members = names
        if !lead.isEmpty, !names.contains(lead) { lead = "" }
    }

    private func add(_ raw: String) {
        let n = raw.trimmingCharacters(in: .whitespaces)
        if !n.isEmpty, !everyone.contains(where: { KnowHow.plain($0) == KnowHow.plain(n) }) { members.append(n) }
        adding = ""
    }
}

// MARK: People

/// Functional areas, or everyone. On the desk the chosen area opens beside the list; on iPhone it's pushed.
struct OrgView: View {
    @State private var calls = false
    @State private var names = false
    var beside = false
    let openArea: (String) -> Void
    let openPerson: (String) -> Void
    /// Opens Explain my work (0.32; Maps before that).
    let openMaps: () -> Void
    var openAcross: (() -> Void)? = nil
    /// Who is on what, by project and team (here since 0.56; Projects before).
    var openWho: (() -> Void)? = nil
    /// Ask or find, in this page's own top row.
    var bar: AnyView? = nil
    @EnvironmentObject private var store: MeetingStore
    /// iPad and Mac: whose page is beside the list.
    @State private var chosen: String?
    @State private var setup = false

    /// Each team's people, then everyone who isn't in one.
    private var groups: [(id: String, title: String, people: [(name: String, role: String)])] {
        let areas = store.knowHow.areas, book = store.peopleBook()
        var out: [(id: String, title: String, people: [(name: String, role: String)])] = areas.map { a in
            // Someone on it under two names shows once (0.75).
            var seen = Set<String>()
            return (a.id, a.name, a.everyone.compactMap { raw in
                let n = book.person(raw)?.name ?? raw
                guard seen.insert(PersonName.key(n)).inserted else { return nil }
                return (n, a.lead.map(PersonName.key) == PersonName.key(raw) ? "Leads" : "")
            })
        }
        let placed = Set(areas.flatMap(\.everyone).flatMap { n in [n] + (book.person(n).map { [$0.name] } ?? []) }.map(KnowHow.plain))
        let loose = store.everyone.filter { !placed.contains(KnowHow.plain($0)) && !store.isOffTeams($0) }, off = store.everyone.filter { !placed.contains(KnowHow.plain($0)) && store.isOffTeams($0) }
        if !loose.isEmpty {
            out.append(("", areas.isEmpty ? "Everyone" : "No team yet", loose.map { n in (n, store.people.first { PersonName.key($0.name) == PersonName.key(n) }?.role ?? "") }))
        }
        if !off.isEmpty { out.append(("off", "Not on my teams", showOff ? off.map { ($0, "") } : [])) }
        return out
    }
    @State private var showOff = false

    /// Work that's for a whole team, and who is on what: both were on Projects until 0.56.
    @ViewBuilder private var teams: some View {
        ForEach(store.teamPages) { t in
            Button { openArea(Subject.key(t.name)) } label: {
                let w = store.wholeTeam(t.name).map { store.teamWork($0) }, n = (w?.own.count ?? 0) + t.items.filter { !$0.closed && $0.kind != .decision }.count
                PlaceRow(title: t.name, detail: n == 0 ? "Work that isn\u{2019}t for one project" : "\(n) for the whole team", symbol: "person.3")
            }
            .buttonStyle(.plain)
        }
        if let openWho, !store.products.isEmpty, !store.knowHow.areas.isEmpty {
            Button(action: openWho) { PlaceRow(title: "Who is on what", detail: "Everyone, by project and team", symbol: "person.2") }.buttonStyle(.plain)
        }
    }

    var body: some View {
        let list = groups
        HStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: beside ? 16 : 14) {
                    HStack(alignment: .top, spacing: 12) {
                        BigTitle("People", wide: beside)
                        if beside, let bar { bar }
                        Button("Add") { setup = true }.buttonStyle(SmallButtonStyle(primary: false, compact: true)).fixedSize().accessibilityLabel("Add or update people")
                    }
                    WordButton("What people go by \u{203A}") { calls = true }
                    if store.knowHow.areas.isEmpty { intro } else {
                        let left = store.peopleWithNoTeam.count
                        if left > 1 {
                            PageLink { TeamSortPage(wide: beside).roomForBar() } label: {
                                PicRow(title: "Not known yet, \(left) people", detail: "Pick a team, then tap everyone on it") {
                                    Image(systemName: "person.2.badge.plus").font(Theme.callout).foregroundStyle(Theme.link).frame(width: 26)
                                } end: { Image(systemName: "chevron.right").font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.inkSecondary) }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain).glassCard()
                        }
                    }
                    if beside {
                        HStack(alignment: .top, spacing: 18) {
                            VStack(spacing: 18) { ForEach(Array(list.enumerated()).filter { $0.offset % 2 == 0 }.map(\.element), id: \.id) { card($0) } }.frame(maxWidth: .infinity)
                            VStack(spacing: 18) { ForEach(Array(list.enumerated()).filter { $0.offset % 2 == 1 }.map(\.element), id: \.id) { card($0) } }.frame(maxWidth: .infinity)
                        }
                    } else { ForEach(list, id: \.id) { card($0) } }
                    teams
                    NoticedCards()
                    ComponentsAsAreas()
                    Menu {
                        Button("Explain my work", systemImage: "point.3.connected.trianglepath.dotted", action: openMaps)
                        Button("Names, roles and addresses", systemImage: "person.text.rectangle") { names = true }
                        Button("What people go by", systemImage: "quote.bubble") { calls = true }
                    } label: { Text("Explain my work, names and addresses").font(Theme.Pic.button).foregroundStyle(Theme.link).frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle()) }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, beside ? 28 : 18).padding(.top, beside ? 22 : 12).padding(.bottom, 14)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if beside, let n = chosen ?? list.first?.people.first?.name {
                Rectangle().fill(Theme.hairline).frame(width: 1)
                PersonView(name: n, beside: true, sort: openAcross).id(n).frame(width: 356).background(Theme.surface.ignoresSafeArea())
            }
        }
        .screenBackground()
        .onAppear { if beside { UndoCenter.shared.panels["people"] = 356 } }
        .onDisappear { UndoCenter.shared.panels["people"] = nil }
        .navigationTitle(beside ? "People" : "").inlineTitle()
        .navigationDestination(isPresented: $calls) { GoesByPage(wide: beside).environmentObject(store).roomForBar() }
        .navigationDestination(isPresented: $names) { PeopleView().environmentObject(store).roomForBar() }
        .task { await store.refreshAddresses() }
        .sheet(isPresented: $setup) { OrgSetupView().environmentObject(store).sheetStyle() }
    }

    private func card(_ g: (id: String, title: String, people: [(name: String, role: String)])) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if g.id == "off" {
                Button { withAnimation(.easeOut(duration: 0.2)) { showOff.toggle() } } label: {
                    HStack { PicLabel(g.title.uppercased()); Spacer(); Image(systemName: showOff ? "chevron.up" : "chevron.down").font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.inkSecondary) }.frame(minHeight: 30).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            } else if g.id.isEmpty { PicLabel(g.title.uppercased()) } else {
                Button { openArea(g.id) } label: { PicLabel(g.title.uppercased()).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle().inset(by: -12)) }.buttonStyle(.plain).accessibilityHint("Opens the team")
            }
            if g.people.isEmpty, g.id != "off" { Text("Nobody listed").font(Theme.Pic.sub).foregroundStyle(Theme.warning) }
            ForEach(Array(g.people.enumerated()), id: \.offset) { i, p in
                Button { if beside { chosen = p.name } else { openPerson(p.name) } } label: {
                    PicRow(title: GoesBy.shown(p.name), detail: p.role, first: i == 0) { EmptyView() } end: { PicFace(name: p.name) }.contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityAddTraits(beside && chosen == p.name ? .isSelected : [])
            }
        }
        .glassCard()
    }

    private var intro: some View {
        DeskCard(title: "YOUR ORGANIZATION") {
            Text("Tell Jonas who does what").font(Theme.heading()).foregroundStyle(Theme.ink)
            Text("Then it can say who to ask when nobody took something, by your own teams.").font(Theme.callout).foregroundStyle(Theme.inkSecondary)
            Button("Set it up") { setup = true }.buttonStyle(SmallButtonStyle(primary: true))
        }
    }
}

/// "Owen took the last 3 security items on Orion. Is he the security person?"
struct NoticedCards: View {
    var area: String?
    @EnvironmentObject private var store: MeetingStore

    var body: some View {
        ForEach(store.noticed.filter { n in area.map { Subject.key(n.area) == $0 } ?? true }.prefix(3)) { n in
            DeskCard(title: "JONAS NOTICED") {
                Text("\(n.person) took the last 3 \(n.area) items on \(n.project)").font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.ink)
                Text("Should Jonas go to them for \(n.area) on \(n.project)?").font(Theme.callout).foregroundStyle(Theme.inkSecondary)
                FlowButtons {
                    Button("Yes") { store.setCover(n.person, area: n.area, project: n.project, true) }.buttonStyle(SmallButtonStyle(primary: true))
                    Button("No") { store.setCover(n.person, area: n.area, project: n.project, false) }.buttonStyle(SmallButtonStyle(primary: false))
                }
            }
        }
    }
}

struct AreaView: View {
    let id: String
    var wide = false
    var push: (DeskRoute) -> Void = { _ in }
    let openPerson: (String) -> Void
    @EnvironmentObject private var store: MeetingStore
    @Environment(\.dismiss) private var dismiss
    @State private var editing = false
    @State private var writing = false
    @Environment(\.pageTop) private var pageTop
    @Environment(\.showsDetails) private var details
    /// Renamed here: its id is its name.
    @State private var now: String?

    var body: some View {
        TalkScroll { _ in
            if let a = store.knowHow.areas.first(where: { $0.id == now ?? id }) {
                if details { page(a) } else {
                    VStack(alignment: .leading, spacing: 20) { if pageTop?.big != true { BigTitle(a.name, wide: wide) }; PageMoveView(move: store.move(team: a), details: { AskAnywhere.shared.go = .details(.area(a.id)) }) }
                        .padding(.horizontal, 20).padding(.vertical, 14).frame(maxWidth: .infinity)
                }
            }
            else { Text("This team was deleted.").font(Theme.callout).foregroundStyle(Theme.inkSecondary).padding(20) }
        }
        .screenBackground()
    }

    private func page(_ a: FunctionalArea) -> some View {
        let w = store.teamWork(a), count = w.own.count + w.projects.reduce(0) { $0 + $1.items.count }
        let notes = store.knowHow.notes.filter { $0.scope == .area && Subject.key($0.about ?? "") == a.id }
        return VStack(alignment: .leading, spacing: 14) {
            DetailsHead()
            deskTitle(pageTop?.big == true ? "" : a.name, "\(a.everyone.count) \(a.everyone.count == 1 ? "person" : "people"), \(count) open")
            TeamFields(area: a, edit: { editing = true }, renamed: { now = $0 }, about: { line($0, a) })
            TeamAndYou(area: a, push: push)
            TeamHelpers(area: a, openPerson: openPerson)
            NoticedCards(area: a.id)
            Text("ALL THEIR WORK").sectionLabel().padding(.top, 8)
            TeamWorkCards(area: a, wide: wide, push: push)
            DeskCard(title: "HOW YOU DO IT") {
                ForEach(notes) { NoteRow(note: $0) }
                if notes.isEmpty { Text("Nothing written down yet.").font(Theme.callout).foregroundStyle(Theme.inkSecondary) }
                Button("Add a note") { writing = true }.font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.accentText).frame(minHeight: 44)
            }
        }
        .padding(20)
        .frame(maxWidth: wide ? 1140 : 760, alignment: .leading)
        .frame(maxWidth: .infinity)
        .sheet(isPresented: $writing) { NoteSheet(area: a.name).environmentObject(store).sheetStyle() }
        .sheet(isPresented: $editing) {
            AreaEditSheet(area: a) { new in
                if let new { store.changeArea(a.id, label: "Changed \(a.name)") { $0 = new } } else { store.deleteArea(a.id); dismiss() }
            }
            .environmentObject(store).sheetStyle()
        }
    }

    private func line(_ n: String, _ a: FunctionalArea) -> String {
        let covers = store.knowHow.covers.filter { $0.yes && Subject.key($0.area) == a.id && KnowHow.plain($0.person) == KnowHow.plain(n) }
            .map { $0.project ?? "every project" }
        let parts = [n == a.lead ? "Leads. Go to them first" : nil, covers.isEmpty ? nil : "Covers " + covers.joined(separator: ", ")].compactMap { $0 }
        return parts.isEmpty ? store.people.first { KnowHow.plain($0.name) == KnowHow.plain(n) }?.role ?? "In \(a.name)" : parts.joined(separator: ". ")
    }
}

struct PersonView: View {
    let name: String
    /// In the panel beside People.
    var beside = false
    /// Opens who is wanted in two places.
    var sort: (() -> Void)? = nil
    /// A new name stays on this page (0.77.1).
    @State private var renamed: String?

    var body: some View { let n = renamed ?? name; PersonPage(name: n, beside: beside, sort: sort, renamed: { renamed = $0 }).id(n) }
}

private struct PersonPage: View {
    let name: String
    var beside = false
    var sort: (() -> Void)? = nil
    let renamed: (String) -> Void
    @Environment(\.openURL) private var openURL
    @Environment(\.pageTop) private var pageTop
    @State private var giving = false
    @State private var all = false
    @State private var showHas = false
    @State private var showMet = false
    /// Not now, on this one.
    @State private var quiet: UUID?
    /// Name, role, addresses, teams, what they cover and their photo, in one place (0.77.1): the two rows that said "Role, team, address, photo" opened a fold at the end of the page, and neither could change a name.
    @State private var editing: PersonEntry?
    @State private var opened: Opened?
    @EnvironmentObject private var store: MeetingStore
    @State private var addressing = false
    @State private var mail: OutgoingMail?
    @State private var notice: String?
    @Environment(\.showsDetails) private var details

    var body: some View {
        let areas = store.knowHow.area(of: name)
        let plain = KnowHow.plain(name)
        let open = store.keptMeetings.flatMap { m in
            (m.actions ?? []).filter { a in !a.done && !a.isDismissed && !a.isMaybe && a.owner.map { o in
                KnowHow.plain(MeetingFocus.matchPerson(o, people: store.people)?.name ?? o) == plain } == true }.map { (meeting: m, item: $0) }
        }
        let address = store.knowHow.address(for: name)
        TalkScroll { _ in
            if !details, !store.isMe(name) {
                VStack(alignment: .leading, spacing: 20) {
                    if !pictured { HStack(spacing: 14) { PicFace(name: name, large: true).accessibilityHidden(true); Text(GoesBy.shown(name)).font(Theme.Pic.big).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader) } }
                    PageMoveView(move: store.move(person: name), details: { AskAnywhere.shared.go = .details(.person(name)) })
                }
                .padding(.horizontal, beside ? 20 : 18).padding(.top, beside ? 28 : 12).padding(.bottom, 14).frame(maxWidth: .infinity, alignment: beside ? .leading : .center)
            } else {
            VStack(alignment: .leading, spacing: 14) {
                if details { DetailsHead() }
                top(areas, address)
                if details { PersonFields(name: name, entry: entry, renamed: renamed, edit: { editing = entry }) }
                if let notice { Text(notice).font(Theme.Pic.sub).foregroundStyle(Theme.ink) }
                if !store.isMe(name) { lead(open) }
                theirProjects
                if !store.isMe(name) { nextTime }
                pulled.padding(.top, 14)
                between(open)
            }
            .padding(.horizontal, beside ? 20 : 18).padding(.top, beside ? 28 : 12).padding(.bottom, 14)
            .frame(maxWidth: 760, alignment: .leading)
            .frame(maxWidth: .infinity)
            }
        }
                .screenBackground()
        .navigationTitle("").inlineTitle()
        .detail(item: $opened) { o in ActionPage(actionID: o.id, meetingID: o.meetingID, menu: AnyView(EmptyView()), hasMenu: false).environmentObject(store) }
        .sheet(isPresented: $giving) { NewActionView(person: name, handing: true).environmentObject(store).sheetStyle() }
        .task { await store.refreshAddresses() }
        .mailing($mail, notice: { notice = $0 }, outcome: { notice = $0 })
        .sheet(item: $editing) { e in
            PersonEditSheet(entry: e, saved: { if $0 != name { renamed($0) } }, removed: { notice = "Removed. Undo puts them back." }).environmentObject(store).sheetStyle()
        }
        .sheet(isPresented: $addressing) {
            AddressSheet(entry: store.peopleBook().person(name) ?? PersonEntry(name: name, detail: "", emails: store.knowHow.everyAddress(for: name), known: true)).environmentObject(store).sheetStyle()
        }
    }

    /// Who they are, in one line, and everything that can be done with them.
    /// On iPhone their photo and name are at the very top.
    private var pictured: Bool { pageTop?.big == true }
    private func top(_ areas: [FunctionalArea], _ address: String?) -> some View {
        HStack(alignment: .center, spacing: 14) {
            if !pictured { PicFace(name: name, large: true).accessibilityHidden(true) }
            VStack(alignment: .leading, spacing: 2) {
                if !pictured { Text(GoesBy.shown(name)).font(Theme.Pic.big).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader) }
                if GoesBy.shown(name) != name { Text(name).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary) }
                if areas.isEmpty { Text(about(areas)).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary) } else {
                    WrapRow(gap: 8, between: 0) {
                        ForEach(areas) { TeamLink(name: $0.name) }
                        ForEach(store.knowHow.facts(name)?.helps ?? [], id: \.self) { h in HStack(spacing: 4) { Text(h.much ?? "helps").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary); TeamLink(name: h.team) } }
                    }
                }
                if let s = store.knowHow.facts(name)?.says, !s.isEmpty { Text(s).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary) }
            }
            .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
            Button("Edit") { editing = entry }.buttonStyle(SmallButtonStyle(primary: false, compact: true)).fixedSize().accessibilityLabel("Edit \(MeetingBrief.first(name)): name, role, teams, addresses and photo")
            MoreButton(spoken: "More with \(MeetingBrief.first(name)): give something, Teams, email") {
                Button { giving = true } label: { Label("Give \(MeetingBrief.first(name)) something", systemImage: "plus") }
                Button {
                    if let address, let u = TeamsLink.chat(to: address, message: "") { openURL(u) } else { notice = "Teams needs their work address."; addressing = true }
                } label: { Label("Teams", systemImage: "bubble.left.and.bubble.right") }
                let all = address == nil ? [] : store.knowHow.addresses(for: name)
                if all.count > 1 { Menu { ForEach(all, id: \.self) { e in Button(e) { mail = OutgoingMail(to: [e], subject: "", body: "") } } } label: { Label("Email", systemImage: "envelope") } }
                else { Button { mail = OutgoingMail(to: address.map { [$0] } ?? [], subject: "", body: "") } label: { Label("Email", systemImage: "envelope") } }
                if let address { Button { Platform.pasteboardString = address; Platform.announce("Copied"); notice = "Copied \(address)" } label: { Label("Copy their address", systemImage: "doc.on.doc") } }
            }
        }
    }

    /// The one thing to do about them (0.63): late work and its nudge, or what the user owes them.
    @ViewBuilder private func lead(_ open: [(meeting: Meeting, item: ActionItem)]) -> some View {
        let now = Date(), first = MeetingBrief.first(name), k = KnowHow.plain(name)
        let rows = FrontLines.latestFirst(open.map { (o: $0, due: ActionDue.date(from: $0.item.due, meetingDate: $0.meeting.startedAt)) }) { $0.due }
        let owed = store.followedRows.first { r in r.item.mine == true && r.input.waitingOn.map(KnowHow.plain) == k }
        let today = store.mattersWith(name, now: now)
        VStack(alignment: .leading, spacing: 11) {
            if let m = today.first {
                NewsLabel(today.count == 1 ? "On Today" : "On Today: \(today.count) things", .clock)
                let ask = NextMove.askFirst(store.moves(m, now: now))
                say(MeetingBrief.ended(ask ?? m.title))
                if ask == nil, !m.unknown.isEmpty { Text(store.named("Not known yet: \(m.unknown)")).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).fixedSize(horizontal: false, vertical: true) }
                WideButton("Open it") { AskAnywhere.shared.go = .matter(m.id) }
                ForEach(today.dropFirst().prefix(3)) { n in FrontRow(title: n.title, under: n.project, open: { AskAnywhere.shared.go = .matter(n.id) }) }
            } else if let l = rows.first, FrontLines.daysLate(l.due, now: now) > 0, quiet != l.o.item.id {
                let t = Tell.status(l.o.item.text, who: name, project: l.o.item.projects(in: l.o.meeting).first ?? l.o.meeting.title, due: l.due)
                NewsLabel(.quiet)
                say("\(first) has this: \(MeetingBrief.ended(Tell.lower(l.o.item.text))) \(FrontLines.due(l.due, now: now)).")
                DraftWords(words: t.words)
                WideButton("Open message to \(first)") { UndoCenter.shared.telling = t }
                WrapRow(gap: 6, between: 0) {
                    WordButton("Not now") { withAnimation { quiet = l.o.item.id } }
                    WordButton("\(first) answered") { AskAnywhere.shared.start(store, about: AskAbout.page(.person(name), store)) }
                }
            } else if let r = owed {
                NewsLabel(.promise)
                say("Yours for \(first): \(MeetingBrief.ended(Tell.lower(r.item.text))) \(FrontLines.due(r.input.due, now: now)).")
                WideButton("Talk it through") { AskAnywhere.shared.go = .sheet(r.id) }
            } else if !details {   // the page above it says what's next
                NewsLabel("Nothing needs you with \(first)", .ready)
                if let l = rows.first, l.due != nil { say("Next from them: \(MeetingBrief.ended(Tell.lower(l.o.item.text))) \(FrontLines.due(l.due, now: now)).") }
            }
        }
        .padding(.top, 10)
    }
    private func say(_ t: String) -> some View { Text(store.named(t)).font(Theme.Pic.say).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true) }

    private func onToday(_ p: MeetingStore.OnProject) -> String {
        let n = store.mattersWith(name).filter { MeetingLibrary.key($0.project) == MeetingLibrary.key(p.project) }.count
        guard n > 0 else { return p.words }
        let had = p.words.replacingOccurrences(of: ". Nothing open", with: "").replacingOccurrences(of: "Nothing open", with: "")
        return (had.isEmpty ? "" : had + ". ") + (n == 1 ? "1 thing on Today" : "\(n) things on Today")
    }

    /// How they connect to the user's projects (0.76).
    @ViewBuilder private var theirProjects: some View {
        let list = store.onProjects(name)
        if !list.isEmpty {
            FrontSection(title: "\(store.isMe(name) ? "You" : MeetingBrief.first(name)) and your projects") {
                ForEach(list) { p in FrontRow(title: p.project, under: onToday(p), warn: p.late, open: { AskAnywhere.shared.go = .project(p.project) }) }
            }
        }
    }

    /// What to raise with them, and the next meeting they're in today.
    @ViewBuilder private var nextTime: some View {
        let asks = store.toAsk(name).flatMap { s in s.open.map { (project: s.sheet.project, text: $0.text) } }
        let next = CalendarReminders.shared.todaysMeetings().first { $0.start > Date() && MeetingBrief.isHere(name, $0.attendees) }
        if !asks.isEmpty || next != nil {
            FrontSection(title: "Next time you talk", link: next.map { "\($0.title), \($0.start.clock)" }, go: { if let n = next { AskAnywhere.shared.go = .ready(MeetingBrief.id(n.title, n.start)) } }) {
                if asks.isEmpty { Text("Nothing to ask yet.").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).padding(.vertical, 8) }
                ForEach(Array(asks.prefix(3).enumerated()), id: \.offset) { _, a in
                    FrontRow(title: a.text, step: "Ask", open: { AskAnywhere.shared.go = .askPerson(name) }, act: { UndoCenter.shared.telling = .question(a.text, who: name, project: a.project.isEmpty ? nil : a.project) })
                }
                if asks.count > 3 { WordButton("All \(asks.count)") { AskAnywhere.shared.go = .askPerson(name) } }
            }
        }
    }

    /// Everything else, each part folded in one line.
    @ViewBuilder private func between(_ open: [(meeting: Meeting, item: ActionItem)]) -> some View {
        let now = Date(), first = MeetingBrief.first(name)
        let late = open.filter { FrontLines.daysLate(ActionDue.date(from: $0.item.due, meetingDate: $0.meeting.startedAt), now: now) > 0 }.count
        let met = store.once("met|" + name) { store.activeMeetings.filter { m in MeetingBrief.isHere(name, m.attendees ?? []) && now.timeIntervalSince(m.startedAt) < 30 * 86_400 }.sorted { $0.startedAt > $1.startedAt } }
        FrontSection(title: "Everything between you") {
            FrontRow(title: open.isEmpty ? "\(first) has nothing open" : open.count == 1 ? "\(first) has 1 thing" : "\(first) has \(open.count) things", under: late == 0 ? "" : "\(late) late", open: { withAnimation(.easeOut(duration: 0.2)) { showHas.toggle() } })
            if showHas, !open.isEmpty { has(open).padding(.bottom, 12) }
            FrontRow(title: "Meetings with \(first)", under: met.isEmpty ? "None this month" : met.count == 1 ? "1 in the last month" : "\(met.count) in the last month", open: { withAnimation(.easeOut(duration: 0.2)) { showMet.toggle() } })
            if showMet { ForEach(met.prefix(12)) { m in FrontRow(title: m.title, under: "\(ShelfView.day(m.startedAt)). \(FrontLines.cameOut(m))", open: { AskAnywhere.shared.go = .meeting(m.id) }).padding(.leading, 14) } }
        }
    }

    private func has(_ open: [(meeting: Meeting, item: ActionItem)]) -> some View {
        let rows = open.map { o in (o: o, due: ActionDue.date(from: o.item.due, meetingDate: o.meeting.startedAt), project: o.item.projects(in: o.meeting).first) }
            .sorted { ($0.due ?? .distantPast) < ($1.due ?? .distantPast) }
        return VStack(alignment: .leading, spacing: 10) {
            PicLabel("HAS NOW")
            if rows.isEmpty { Text("Nothing open.").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary) }
            ForEach(Array(rows.prefix(all ? 60 : 6).enumerated()), id: \.element.o.item.id) { i, r in
                let late = ActionDue.bucket(r.due) == .overdue, day = r.due.map { TodayTalk.near($0, Date()) } ?? "no date"
                Button { if Platform.isPhone { AskAnywhere.shared.go = .thing("action", r.o.item.id.uuidString) } else { opened = Opened(id: r.o.item.id, meetingID: r.o.meeting.id) } } label: {
                    PicRow(title: r.o.item.text, detail: [r.project, late ? "Late, \(day)" : day.prefix(1).uppercased() + day.dropFirst()].compactMap { $0 }.joined(separator: ". "), warn: r.due == nil || late, first: i == 0) { EmptyView() } end: { EmptyView() }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            if rows.count > 6 { Button(all ? "Fewer" : "\(rows.count - 6) more") { all.toggle() }.font(Theme.Pic.subStrong).foregroundStyle(Theme.link).buttonStyle(.plain).frame(minHeight: 44) }
        }
    }

    /// Two projects, or two teams, wanting them at once.
    @ViewBuilder private var pulled: some View {
        if let p = AcrossProjects.pulls(store.wanted()).first(where: { $0.id == KnowHow.plain(name) }) {
            let first = MeetingBrief.first(name)
            Button { sort?() } label: {
                PicRow(title: "\(p.items.count == 2 ? "Two" : "\(p.items.count)") projects want \(store.isMe(name) ? "you" : first) \(TodayTalk.near(p.from, Date()))", detail: NextStep.list(p.items.map(\.project))) { Pic(.warn, 24, color: Theme.warning) } end: {
                    Text("Sort it").font(Theme.Pic.subStrong).foregroundStyle(Theme.ink).padding(.horizontal, 14).frame(minHeight: 41)
                        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).strokeBorder(Theme.outline, lineWidth: 1.5))
                }
                .glassCard()
            }
            .buttonStyle(.plain).disabled(sort == nil)
        } else if let s = stretched {
            let first = MeetingBrief.first(name)
            PicRow(title: "\(s.areas.count) teams want \(first)", detail: "\(NextStep.list(s.areas)), \(ShelfView.day(s.from)) to \(ShelfView.day(s.to))") { Pic(.warn, 24, color: Theme.warning) } end: { EmptyView() }.glassCard()
        }
    }

    /// Three or more teams wanting them within a few days (0.15).
    private var stretched: Stretched? {
        let homes = store.knowHow.area(of: name), plain = KnowHow.plain(name)
        let open = store.keptMeetings.flatMap { m in
            (m.actions ?? []).filter { a in !a.done && !a.isDismissed && !a.isMaybe && a.owner.map { KnowHow.plain(MeetingFocus.matchPerson($0, people: store.people)?.name ?? $0) == plain } == true }.map { (meeting: m, item: $0) }
        }
        return Stretched.find(open.compactMap { o in
            let area = ProductWork.areaName(o.item.text, tagged: o.item.area, components: [], knowHow: store.knowHow) ?? (homes.count == 1 ? homes[0].name : nil)
            return area.map { ($0, ActionDue.date(from: o.item.due, meetingDate: o.meeting.startedAt)) }
        })
    }

    private struct Opened: Identifiable { let id: UUID; let meetingID: UUID }

    /// Them as they're kept, or the name alone when it's only been heard.
    private var entry: PersonEntry {
        let e = store.peopleBook().person(name)
        return e.flatMap { $0.id == PersonName.key(name) ? $0 : nil } ?? PersonEntry(name: name, detail: store.people.first { PersonName.key($0.name) == PersonName.key(name) }?.role ?? "", emails: store.knowHow.everyAddress(for: name), known: true)
    }

    private func about(_ areas: [FunctionalArea]) -> String {
        guard let a = areas.first else {
            return store.people.first { KnowHow.plain($0.name) == KnowHow.plain(name) }?.role ?? "Not in a team yet"
        }
        if a.lead.map(KnowHow.plain) == KnowHow.plain(name) { return "Leads \(a.name)" }
        return a.name + (a.lead.map { ". \($0) leads." } ?? "")
    }
}

/// Someone's photo on their page: tap to choose one, take one, or go back to initials (0.52).
struct PersonPhotoButton: View {
    let name: String
    @ObservedObject private var photos = PersonPhotos.shared
    @State private var adding: AddKind?

    var body: some View {
        Menu {
            Button { adding = .photo } label: { Label("Choose a photo", systemImage: "photo") }
            if PhotoButton.hasCamera { Button { adding = .camera } label: { Label("Take a photo", systemImage: "camera") } }
            if photos.has(name) { Button { photos.set(nil, for: name) } label: { Label("Use initials instead", systemImage: "person.crop.circle") } }
        } label: {
            VStack(spacing: 4) {
                PicFace(name: name, huge: true)
                Text(photos.has(name) ? "Change photo" : "Add a photo").font(Theme.Pic.subStrong).foregroundStyle(Theme.link)
            }
            .contentShape(Rectangle())
        }
        .menuOrder(.fixed).buttonStyle(.plain)
        .accessibilityLabel(photos.has(name) ? "Change \(MeetingBrief.first(name))\u{2019}s photo" : "Add a photo of \(MeetingBrief.first(name))")
        .adding($adding, photo: { photos.set($0, for: name) }, file: { _, _, d in photos.set(d, for: name) })
    }
}

extension MeetingStore {
    /// Open actions that are an area's work, newest meeting first.
    func openItems(in area: FunctionalArea) -> [(meeting: Meeting, item: ActionItem)] {
        keptMeetings.sorted { $0.startedAt > $1.startedAt }.flatMap { m in
            (m.actions ?? []).filter { a in
                !a.done && !a.isDismissed && !a.isMaybe && knowHow.area(for: a.text, tagged: a.area)?.id == area.id
            }.map { (meeting: m, item: $0) }
        }
    }
}

// MARK: Who to ask

/// For an action nobody took: whose work it is, who to ask, and one tap to make someone the owner.
struct WhoToAskCard: View {
    let item: ActionItem
    let meetingID: UUID
    let openArea: (String) -> Void
    @EnvironmentObject private var store: MeetingStore
    @State private var asking = false

    var body: some View {
        let areas = store.knowHow.areas
        if !areas.isEmpty, let meeting = store.meeting(meetingID) {
            let area = store.knowHow.area(for: item.text, tagged: item.area)
            let who = area.map { store.knowHow.whoToAsk($0, projects: item.projects(in: meeting)) } ?? []
            DeskCard(title: "WHO TO ASK") {
                if let area {
                    Button("This is \(area.name)") { openArea(area.id) }
                        .font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.accentText).frame(minHeight: 44)
                        .accessibilityHint("Shows the team")
                    if who.isEmpty { Text("No one is listed for this team, so I won't guess.").font(Theme.callout).foregroundStyle(Theme.inkSecondary) }
                    ForEach(who) { p in
                        HStack(alignment: .firstTextBaseline) {
                            Text(GoesBy.shown(p.name)).font(Theme.callout).foregroundStyle(Theme.ink)
                            Spacer()
                            Text(p.why).font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                        }
                    }
                } else { Text("Not clearly one team's work.").font(Theme.callout).foregroundStyle(Theme.inkSecondary) }
                FlowButtons {
                    if let first = who.first {
                        Button("Make \(NextStep.names([first])) the owner") { store.give(item, meetingID: meetingID, to: first.name) }
                            .buttonStyle(SmallButtonStyle(primary: true))
                        Button("Ask \(NextStep.names(who))") { asking = true }.buttonStyle(SmallButtonStyle(primary: false))
                    }
                    WhoButton(title: "Give it to", likely: who.map { .init(name: $0.name, why: $0.why) }, pick: { store.give(item, meetingID: meetingID, to: $0) }) {
                        Text("Someone else").font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.accentText).frame(minHeight: 44)
                    }
                    .buttonStyle(.plain)
                    Menu {
                        ForEach(areas) { a in
                            Button(a.name) { store.updateAction(meetingID: meetingID, actionID: item.id, label: "Moved to \(a.name)") { $0.area = a.name } }
                        }
                    } label: { Text("Another team\u{2019}s work").font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.accentText).frame(minHeight: 44) }
                }
            }
            .sheet(isPresented: $asking) {
                ActionChatView(actionID: item.id, meetingID: meetingID, existing: store.discussions.first { $0.actionID == item.id },
                               start: "Draft an email to \(who.map(\.name).joined(separator: " and ")) asking whether they can take this, since it's \(area?.name ?? "their") work.")
                    .environmentObject(store).sheetStyle()
            }
        }
    }
}

extension View {
    /// After someone is given an area's work: go to them next time? Asked once.
    func asksWhoCovers(_ store: MeetingStore) -> some View { modifier(AskWhoCovers(store: store)) }
}

private struct AskWhoCovers: ViewModifier {
    @ObservedObject var store: MeetingStore

    func body(content: Content) -> some View {
        let q = store.coverQuestion
        content.alert("Go to \(q?.person ?? "") for \(q?.area ?? "") next time?",
                      isPresented: Binding(get: { store.coverQuestion != nil }, set: { if !$0 { store.coverQuestion = nil } })) {
            if let q {
                if let p = q.project { Button("On \(p)") { store.setCover(q.person, area: q.area, project: p, true) } }
                Button("Every project") { store.setCover(q.person, area: q.area, project: nil, true) }
                Button("Just this time", role: .cancel) {}
            }
        } message: { Text("You can change it on their page.") }
    }
}

// MARK: What the Inbox asks

/// Above the Inbox's own list: a meeting said something else than a note or an answer, a serious risk nobody owns, or
/// today's meeting is missing the person whose area it's about.
struct InboxPrompts: View {
    @EnvironmentObject private var store: MeetingStore
    @State private var changing: StandingNote?
    @AppStorage("inviteChecksDone") private var done = ""

    var body: some View {
        let notes = store.notesThatDiffer
        let gaps = InviteCheck.today(store).filter { !done.contains($0.id) }
        let risks = store.risksToOwn.filter { !done.contains($0.item.id.uuidString) }.prefix(3)
        VStack(alignment: .leading, spacing: 10) {
            ForEach(notes, id: \.said.id) { d in
                DeskCard(title: "THIS DIFFERS FROM YOUR NOTE") {
                    said(d.said, "Your note says: \(d.note.text)")
                    FlowButtons {
                        Button("Keep my note") { store.answerDiffers(d.said.id, note: d.note.id) }.buttonStyle(SmallButtonStyle(primary: true))
                        Button("Change it") { changing = d.note; store.answerDiffers(d.said.id, note: d.note.id) }.buttonStyle(SmallButtonStyle(primary: false))
                    }
                }
            }
            AnswerDiffers()
            ForEach(gaps) { g in
                DeskCard(title: "MEETING TODAY AT \(g.start.formatted(date: .omitted, time: .shortened).uppercased())") {
                    Text("\(g.meeting) is about \(g.area), and \(g.missing.joined(separator: " and ")) \(g.missing.count == 1 ? "isn't" : "aren't") invited")
                        .font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.ink)
                    FlowButtons {
                        let addresses = g.missing.compactMap { store.knowHow.address(for: $0) }
                        if !addresses.isEmpty {
                            Button(addresses.count == 1 ? "Copy the address" : "Copy the addresses") {
                                Platform.pasteboardString = addresses.joined(separator: "; ")
                                Platform.announce("Copied")
                            }
                            .buttonStyle(SmallButtonStyle(primary: true))
                        }
                        Button("It's fine") { finish(g.id) }.buttonStyle(SmallButtonStyle(primary: false))
                    }
                }
            }
            ForEach(risks, id: \.item.id) { r in
                DeskCard(title: "RISK, NO OWNER · \(r.project.uppercased())") {
                    Text(r.item.text).font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.ink)
                    Text("\(r.area.name). \(r.who[0].name): \(r.who[0].why.prefix(1).lowercased() + r.who[0].why.dropFirst()).").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                    FlowButtons {
                        Button("Make \(NextStep.names([r.who[0]])) the owner") {
                            store.editRisk(r.item.id, in: r.project, label: "Owner: \(r.who[0].name)") { $0.roamOwner = r.who[0].name }
                        }
                        .buttonStyle(SmallButtonStyle(primary: true))
                        Button("Not now") { finish(r.item.id.uuidString) }.buttonStyle(SmallButtonStyle(primary: false))
                    }
                }
            }
        }
        .sheet(item: $changing) { NoteSheet(existing: $0).environmentObject(store).sheetStyle() }
    }

    private func finish(_ id: String) { done = String((done + "\n" + id).suffix(4000)) }

    @ViewBuilder private func said(_ s: StandingNote.Differs, _ yours: String) -> some View {
        Text("\u{201C}\(s.said)\u{201D}").font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.ink)
        Text("\(store.meeting(s.meetingID)?.title ?? "A meeting"), \(s.date.formatted(.dateTime.month(.abbreviated).day())). \(yours)")
            .font(Theme.caption).foregroundStyle(Theme.inkSecondary)
    }
}

extension MeetingStore {
    /// Serious open risks nobody owns, whose area has someone to ask.
    var risksToOwn: [(project: String, item: ProjectStatus.Item, area: FunctionalArea, who: [KnowHow.Ask])] { once("risksToOwn") { findRisksToOwn() } }
    private func findRisksToOwn() -> [(project: String, item: ProjectStatus.Item, area: FunctionalArea, who: [KnowHow.Ask])] {
        guard !knowHow.areas.isEmpty else { return [] }
        return projects.flatMap { p in
            p.open(.risk).compactMap { it in
                guard it.outOfPlan != true, follows(it, on: p), (it.roamOwner ?? "").isEmpty, (it.likelihood ?? 0) * (it.impact ?? 0) >= ChangeLines.serious,
                      let area = knowHow.area(for: it.text, tagged: it.area) else { return nil }
                let who = knowHow.whoToAsk(area, projects: [p.name])
                return who.isEmpty ? nil : (project: p.name, item: it, area: area, who: who)
            }
        }
    }
}

/// Today's meetings whose title names a functional area, when nobody who leads it or covers it is invited.
struct InviteCheck: Identifiable, Equatable {
    var meeting: String
    var start: Date
    var area: String
    var missing: [String]
    var id: String { "\(Subject.key(area))-\(Int(start.timeIntervalSince1970))" }

    @MainActor static func today(_ store: MeetingStore, now: Date = Date()) -> [InviteCheck] {
        guard !Demo.isOn, !store.knowHow.areas.isEmpty else { return [] }
        return check(CalendarReminders.shared.todaysMeetings(now: now), knowHow: store.knowHow, projects: store.projects.map(\.name), me: AppSettings.userName, now: now)
    }

    static func check(_ meetings: [UpcomingMeeting], knowHow: KnowHow, projects: [String] = [], me: String = "", now: Date) -> [InviteCheck] {
        meetings.filter { $0.start > now && !$0.attendees.isEmpty }.compactMap { m in
            guard let area = knowHow.area(for: m.title, tagged: nil) else { return nil }
            let invited = (m.attendees + [me]).map(KnowHow.plain)
            // Just being in the area isn't enough to be missed.
            let who = knowHow.whoToAsk(area, projects: projects.filter { Subject.names($0, in: m.title) }).filter { !$0.why.hasPrefix("In ") }
            func here(_ name: String) -> Bool {
                let p = KnowHow.plain(name)
                let first = p.split(separator: " ").first.map(String.init) ?? p
                // A first name alone can't say who's missing if someone by that name is there.
                return invited.contains { $0 == p || ($0.split(separator: " ").first.map(String.init) == first && !p.contains(" ")) }
            }
            // One of them there is enough.
            guard !who.isEmpty, !who.contains(where: { here($0.name) }) else { return nil }
            return InviteCheck(meeting: m.title, start: m.start, area: area.name, missing: who.map(\.name))
        }
    }
}

/// What someone looks after, on every project or on one: who Jonas suggests asking.
struct CoversCard: View {
    let name: String
    @EnvironmentObject private var store: MeetingStore

    var body: some View {
        let plain = KnowHow.plain(name), covers = store.knowHow.covers.filter { $0.yes && KnowHow.plain($0.person) == plain }
        DeskCard(title: "COVERS") {
            ForEach(covers, id: \.key) { c in
                HStack {
                    Text("\(c.area) on \(c.project ?? "every project")").font(Theme.callout).foregroundStyle(Theme.ink)
                    Spacer()
                    Button("Remove") { store.removeCover(c) }.font(Theme.callout).foregroundStyle(Theme.accentText).frame(minHeight: 44)
                        .accessibilityLabel("Remove \(c.area) on \(c.project ?? "every project")")
                }
            }
            if covers.isEmpty { Text("Nothing in particular yet.").font(Theme.callout).foregroundStyle(Theme.inkSecondary) }
            if !store.knowHow.areas.isEmpty {
                Menu("Add what they cover") {
                    ForEach(store.knowHow.areas) { a in
                        Menu(a.name) {
                            Button("Every project") { store.setCover(name, area: a.name, project: nil, true) }
                            ForEach(store.projects.map(\.name).sorted(), id: \.self) { p in
                                Button(p) { store.setCover(name, area: a.name, project: p, true) }
                            }
                        }
                    }
                }
                .font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.accentText).frame(minHeight: 44)
            }
        }
    }
}

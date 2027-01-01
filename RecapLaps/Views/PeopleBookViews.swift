import SwiftUI

extension MeetingStore {
    /// Everyone the user works with, once each (0.16).
    func peopleBook() -> PeopleBook {
        let since = Date().addingTimeInterval(-45 * 86_400)
        let met = keptMeetings.filter { $0.startedAt > since }.flatMap { $0.attendees ?? [] }
        return PeopleBook(people: people, teams: knowHow.areas, met: met, contacts: knowHow.contacts, gone: Set(knowHow.gone), me: AppSettings.userName)
    }

    /// Adds people to the list and keeps their addresses, as one Undo. Returns the names kept.
    @discardableResult
    func addPeople(_ found: [PastedPeople.One]) -> [String] {
        var names: [String] = [], list = people
        let label = found.count == 1 ? "Saved \(found[0].name)" : "Saved \(found.count) people"
        UndoCenter.shared.together(label) {
            for f in found {
                let name = f.name.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !name.isEmpty else { continue }
                if let i = list.firstIndex(where: { PersonName.key($0.name) == PersonName.key(name) }) {
                    if !f.role.isEmpty { list[i].role = f.role }
                    names.append(list[i].name)
                } else {
                    list.append(Person(name: name, role: f.role))
                    names.append(name)
                }
            }
            if list != people { changePeople(label, list) }
            for f in found {
                guard let e = f.email else { continue }
                // Ones the user keeps for them stay; one that's new joins as the main one.
                let kept = knowHow.contacts.contains { $0.byUser && PersonName.key($0.name) == PersonName.key(f.name) } ? knowHow.addresses(for: f.name) : []
                if !kept.contains(where: { $0.lowercased() == e.lowercased() }) { setAddresses([e] + kept, for: f.name) }
            }
        }
        return names
    }

    /// Off the list, their teams and what they cover, and a later invite doesn't bring them back (0.35). Meetings and actions keep their name.
    func removePerson(_ e: PersonEntry) {
        UndoCenter.shared.together("Removed \(e.name)") {
            setTeams([], for: e.name)
            PersonPhotos.shared.set(nil, for: e.name)
            for c in knowHow.covers where c.yes && PersonName.key(c.person) == e.id { removeCover(c) }
            if !e.id.isEmpty, !knowHow.gone.contains(e.id) {
                changeKnowHow { $0.gone.append(e.id) }
                UndoCenter.shared.record("Removed \(e.name)") { [weak self] in self?.changeKnowHow { k in k.gone.removeAll { $0 == e.id } } }
            }
            let left = people.filter { PersonName.key($0.name) != e.id }
            if left != people { changePeople("Removed \(e.name)", left) }
            forgetAddresses(of: e.name)
        }
    }

    func editPerson(_ e: PersonEntry, name: String, role: String, emails: [String], teams: [String]? = nil, goesBy: String? = nil, also: [String]? = nil) {
        let new = name.trimmingCharacters(in: .whitespacesAndNewlines), addresses = emails.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        guard !new.isEmpty else { return }
        UndoCenter.shared.together("Changed \(e.name)") {
            // Named as somebody already here: they keep the job and teams they have, and gain any set here (0.75).
            let there = PersonName.key(new) == e.id ? nil : peopleBook().person(new)
            if new != e.name { sameName(e.name, new) }
            var list = people
            if let i = list.firstIndex(where: { PersonName.key($0.name) == PersonName.key(new) }) { if there == nil || list[i].role.isEmpty || !role.isEmpty && role != e.detail { list[i].role = role } } else { list.append(Person(name: new, role: role)) }
            if let goesBy, let i = list.firstIndex(where: { PersonName.key($0.name) == PersonName.key(new) }) {
                let c = goesBy.trimmingCharacters(in: .whitespacesAndNewlines)
                list[i].called = c.isEmpty || c == new ? nil : c
                // Full names they had stay known, so their invites still match; the rest is what's typed.
                if let also { let had = (list[i].also ?? []).filter { o in o.contains(" ") && PersonName.key(o) != PersonName.key(new) && !entryShown(e).contains(o) }; list[i].also = had + also.filter { !had.contains($0) && $0 != c } }
            }
            if list != people { changePeople("Changed \(new)", list) }
            if !addresses.isEmpty, addresses != knowHow.addresses(for: new) { setAddresses(addresses, for: new) }
            if let teams { setTeams(teams + (there?.teams ?? []).filter { !teams.contains($0) }, for: new) }
        }
    }

    /// The other ways someone is called, as the Edit page shows them.
    func entryShown(_ e: PersonEntry) -> [String] { people.first { PersonName.key($0.name) == e.id }?.also ?? [] }

    /// One person's, as typed: an empty "Goes by" puts them back to first name and last initial.
    func changeGoesBy(_ l: GoesBy.Line) {
        var list = people
        let i = list.firstIndex { PersonName.key($0.name) == l.id } ?? { list.append(Person(name: l.name, role: "")); return list.count - 1 }()
        list[i].called = l.goesBy.isEmpty || l.goesBy == list[i].name ? nil : l.goesBy
        list[i].also = l.also.isEmpty ? nil : l.also.filter { $0 != l.goesBy }
        if list != people { changePeople("Changed what \(l.name) goes by", list) }
    }

    /// What people go by, from a list the user checked (0.78). One Undo; someone not on the list yet joins it.
    func keepGoesBy(_ lines: [GoesBy.Line]) {
        var list = people
        for l in lines where !l.goesBy.isEmpty {
            let i = list.firstIndex { PersonName.key($0.name) == l.id } ?? list.firstIndex { $0.others.contains { $0.contains(" ") && PersonName.key($0) == l.id } } ?? { list.append(Person(name: l.name, role: "")); return list.count - 1 }()
            list[i].called = l.goesBy == list[i].name ? nil : l.goesBy
            list[i].also = (list[i].also ?? []) + l.also.filter { a in !(list[i].also ?? []).contains(a) && a != l.goesBy }
        }
        if list != people { changePeople("Kept what \(lines.count == 1 ? "1 person goes" : "\(lines.count) people go") by", list) }
    }

    /// Puts someone in exactly these teams, making any that aren't on the list yet (0.27). One Undo.
    func setTeams(_ names: [String], for person: String) {
        let k = PersonName.key(person), want = Set(names.map(Subject.key))
        let had = Set(knowHow.areas.filter { $0.everyone.contains { PersonName.key($0) == k } }.map(\.id))
        guard !k.isEmpty, want != had else { return }
        UndoCenter.shared.together(want.isEmpty ? "\(person) is in no team" : "\(person) is in \(names.joined(separator: ", "))") {
            for n in names where knowHow.area(named: n) == nil { addArea(n) }
            for a in knowHow.areas {
                if want.contains(a.id), !had.contains(a.id) { changeArea(a.id, label: "\(person) is in \(a.name)") { $0.members.append(person) } }
                if !want.contains(a.id), had.contains(a.id) {
                    changeArea(a.id, label: "\(person) left \(a.name)") { x in
                        x.members.removeAll { PersonName.key($0) == k }
                        if let l = x.lead, PersonName.key(l) == k { x.lead = nil }
                    }
                }
            }
        }
    }
}

/// One person: who, their address, and what's missing.
struct PersonRow: View {
    let entry: PersonEntry
    var why: String? = nil
    /// Coming or not; nil where there's nothing to choose.
    var on: Bool? = nil

    var body: some View {
        HStack(spacing: 10) {
            if let on {
                Image(systemName: on ? "checkmark.circle.fill" : "circle").font(Theme.iconLarge).foregroundStyle(on ? Theme.accentText : Theme.inkSecondary)
            }
            Face(worker: ProductWork.Worker(name: entry.name, helping: false))
            VStack(alignment: .leading, spacing: 1) {
                Text(GoesBy.shown(entry.name)).font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.ink)
                if let line { Text(line).font(Theme.caption).foregroundStyle(Theme.inkSecondary) }
                Text(address).font(Theme.caption).foregroundStyle(entry.email != nil || entry.mine ? Theme.inkSecondary : Theme.warning)
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
        }
        .padding(.vertical, 6)
        .frame(minHeight: 52)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(on == true ? .isSelected : [])
    }

    private var line: String? { why ?? [GoesBy.shown(entry.name) == entry.name ? nil : entry.name, entry.detail.isEmpty ? nil : entry.detail, entry.teamWords].compactMap { $0 }.joined(separator: " · ").nonEmpty }
    private var address: String {
        if entry.mine { return "You" }
        switch entry.emails.count {
        case 0: return "No address yet"
        case 1: return entry.emails[0]
        case let n where entry.hasMain: return "\(entry.emails[0]) and \(n - 1) more"
        default: return "\(entry.emails.count) addresses. Which one?"
        }
    }
}

/// Someone's addresses: ticked from the ones on their invites, or typed; three at most, one of them the main one. Kept for every meeting after.
struct AddressSheet: View {
    let entry: PersonEntry
    @EnvironmentObject private var store: MeetingStore
    @Environment(\.dismiss) private var dismiss
    @State private var all: [String] = []
    /// The ones to use, the main one first.
    @State private var picked: [String] = []
    @State private var typed = ""
    @State private var used: [String: CalendarReminders.Use] = [:]

    private var extra: String { typed.trimmingCharacters(in: .whitespaces) }
    private var full: Bool { picked.count >= Contact.most }
    private var list: [String] { PersonField.isAddress(extra) && !full ? picked + [extra] : picked }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if !all.isEmpty {
                        DeskCard(title: "ADDRESSES") {
                            ForEach(all, id: \.self) { e in choice(e) }
                            Text("Tick up to \(Contact.most). Jonas writes to the main one, and knows them by any of them.").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                        }
                    }
                    if !full {
                        DeskCard(title: all.isEmpty ? "ADDRESS" : "ADD ANOTHER") {
                            HStack(spacing: 8) {
                                PersonField("name@work.com", text: $typed).emailContent()
                                Button("Add") { add() }.buttonStyle(SmallButtonStyle(primary: false)).disabled(!PersonField.isAddress(extra))
                            }
                        }
                    }
                    Button(list.count > 1 ? "Save \(list.count) addresses" : "Save") {
                        if store.setAddresses(list, for: entry.name) { dismiss() }
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(list.isEmpty || (!extra.isEmpty && !PersonField.isAddress(extra)))
                    Text("Addresses stay on your own devices. They never go to the AI.").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                }
                .padding(20).frame(maxWidth: 620, alignment: .leading).frame(maxWidth: .infinity)
            }
            .screenBackground()
            .navigationTitle(entry.name)
            .inlineTitle()
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .task {
                all = store.knowHow.everyAddress(for: entry.name)
                if all.isEmpty { all = entry.emails }
                let kept = store.knowHow.contacts.contains { $0.byUser && PersonName.key($0.name) == PersonName.key(entry.name) }
                picked = kept ? store.knowHow.addresses(for: entry.name) : Array(all.prefix(1))
                used = await CalendarReminders.use(of: all)
                // The one on the most invites is the likeliest; the user still says so.
                if !kept, picked == Array(all.prefix(1)), let most = used.max(by: { $0.value.count < $1.value.count })?.key, let e = all.first(where: { $0.lowercased() == most }) { picked = [e] }
            }
        }
    }

    private func add() {
        guard PersonField.isAddress(extra), !full else { return }
        let e = extra
        if let had = all.first(where: { $0.lowercased() == e.lowercased() }) { if !picked.contains(had) { picked.append(had) } } else { all.append(e); picked.append(e) }
        typed = ""
    }

    private func choice(_ e: String) -> some View {
        let on = picked.contains(e), main = picked.first == e
        return HStack(spacing: 10) {
            Button { if on { picked.removeAll { $0 == e } } else if !full { picked.append(e) } } label: {
                HStack(spacing: 10) {
                    Image(systemName: on ? "checkmark.square.fill" : "square").font(Theme.iconLarge).foregroundStyle(on ? Theme.accentText : full ? Theme.inkFaint : Theme.inkSecondary)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(e).font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.ink).multilineTextAlignment(.leading)
                        if let u = used[e.lowercased()] {
                            let day = u.last.formatted(.dateTime.month(.abbreviated).day())
                            Text(u.count == 1 ? "On 1 invite, \(day)" : "On \(u.count) invites, last \(day)").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .frame(minHeight: 48).contentShape(Rectangle())
            }
            .buttonStyle(.plain).disabled(!on && full)
            .accessibilityAddTraits(on ? .isSelected : [])
            if on, picked.count > 1 {
                if main { Text("Main").font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.accentText).frame(minHeight: 44) } else {
                    Button("Make main") { picked.removeAll { $0 == e }; picked.insert(e, at: 0) }.font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.accentText).buttonStyle(.plain).frame(minHeight: 44)
                        .accessibilityLabel("Make \(e) the main one")
                }
            }
        }
    }
}

/// A plain field in the app's look.
struct PersonField: View {
    let prompt: String
    @Binding var text: String
    init(_ prompt: String, text: Binding<String>) { self.prompt = prompt; _text = text }

    var body: some View {
        TextField(prompt, text: $text)
            .font(Theme.callout).padding(12).frame(minHeight: 44)
            .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(Theme.surfaceRaised))
    }

    static func isAddress(_ s: String) -> Bool {
        s.contains("@") && !s.hasPrefix("@") && !s.hasSuffix("@") && !s.contains(where: { $0.isWhitespace || $0 == ";" || $0 == "," })
    }
}

/// Find someone already saved, add someone new, or paste a To line from Outlook. Whoever is added is saved for next time.
struct AddPeopleSheet: View {
    /// Scheduling: the people chosen join the meeting. Nil in Settings, where they're only saved.
    var invite: (([String]) -> Void)? = nil
    /// Already coming, so not offered again.
    var coming: Set<String> = []
    @EnvironmentObject private var store: MeetingStore
    @Environment(\.dismiss) private var dismiss
    @State private var find = ""
    @State private var name = ""
    @State private var email = ""
    @State private var role = ""
    @State private var pasted = ""
    @State private var leftOut: Set<String> = []

    private var found: [PastedPeople.One] { PastedPeople.read(pasted).filter { !$0.name.isEmpty } }
    private var taking: [PastedPeople.One] { found.filter { !leftOut.contains($0.id) } }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if invite != nil { finder }
                    new
                    paste
                    Text("Names and roles go to the AI with briefs, as what they go by, or a first name and last initial. Addresses never do.")
                        .font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                }
                .padding(20).frame(maxWidth: 620, alignment: .leading).frame(maxWidth: .infinity)
            }
            .screenBackground()
            .navigationTitle("Add someone")
            .inlineTitle()
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }

    private var finder: some View {
        let hits = store.peopleBook().list(find).filter { !coming.contains($0.id) }
        return DeskCard(title: "SOMEONE YOU'VE SAVED") {
            PersonField("Find by name, role or address", text: $find)
            ForEach(hits.prefix(find.isEmpty ? 4 : 8)) { e in
                Button { invite?([e.name]); dismiss() } label: { PersonRow(entry: e) }.buttonStyle(.plain).accessibilityHint("Adds them to the meeting")
            }
            if hits.isEmpty { Text("Nobody by that name yet. Add them here.").font(Theme.callout).foregroundStyle(Theme.inkSecondary) }
        }
    }

    private var new: some View {
        let address = email.trimmingCharacters(in: .whitespaces)
        return DeskCard(title: "NEW PERSON") {
            PersonField("Name", text: $name).nameContent()
            PersonField("name@work.com", text: $email).emailContent()
            PersonField("Role or team, if you know it", text: $role)
            Button(invite == nil ? "Save" : "Save and add") {
                let clean = PersonName.clean(name)
                keep([PastedPeople.One(name: clean, email: address.isEmpty ? nil : address, role: role.trimmingCharacters(in: .whitespaces))])
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || !(address.isEmpty || PersonField.isAddress(address)))
        }
    }

    private var paste: some View {
        let book = store.peopleBook()
        return DeskCard(title: "PASTE FROM OUTLOOK") {
            Text("Copy the To line from an email or invite and paste it here. Several people at once is fine, and so is a list like \u{201C}Chris: engineer\u{201D}.")
                .font(Theme.callout).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
            Button { if let s = Platform.pasteboardString { pasted = s; leftOut = [] } } label: { Label("Paste", systemImage: "doc.on.clipboard") }
                .buttonStyle(SmallButtonStyle(primary: pasted.isEmpty))
            if !pasted.isEmpty {
                Text(found.isEmpty ? "No names in what you copied." : found.count == 1 ? "Found 1 person" : "Found \(found.count) people")
                    .font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.ink)
                ForEach(found) { f in
                    let had = book.person(f.name)
                    let e = PersonEntry(name: f.name, detail: f.role, emails: f.email.map { [$0] } ?? had?.emails ?? [], known: true)
                    Button { if leftOut.contains(f.id) { leftOut.remove(f.id) } else { leftOut.insert(f.id) } } label: {
                        PersonRow(entry: e, why: had != nil && had?.email == f.email ? "Already saved" : nil, on: !leftOut.contains(f.id))
                    }
                    .buttonStyle(.plain)
                }
                Button(taking.count == 1 ? "Save 1 person" : "Save \(taking.count) people") { keep(taking) }
                    .buttonStyle(PrimaryButtonStyle()).disabled(taking.isEmpty)
            }
        }
    }

    private func keep(_ people: [PastedPeople.One]) {
        // A team's name typed as their role puts them in the team (0.33).
        let team = people.count == 1 ? store.knowHow.area(named: people[0].role) : nil
        var names: [String] = []
        if let team, let one = people.first {
            UndoCenter.shared.together("\(one.name) is in \(team.name)") {
                names = store.addPeople([PastedPeople.One(name: one.name, email: one.email, role: "")])
                if let n = names.first { store.setTeams(Array(Set(store.knowHow.area(of: n).map(\.name) + [team.name])).sorted(), for: n) }
            }
        } else { names = store.addPeople(people) }
        guard !names.isEmpty else { return }
        invite?(names)
        Platform.announce(names.count == 1 ? "Saved" : "Saved \(names.count) people")
        dismiss()
    }
}

// MARK: Settings, People

/// Everyone in one list, the ones who need something first (0.16).
struct PeopleView: View {
    @EnvironmentObject private var store: MeetingStore
    @AppStorage("namesSettled") private var settledRaw = ""
    @State private var find = ""
    @State private var adding = false
    @State private var addressing: PersonEntry?
    @State private var editing: PersonEntry?

    var body: some View {
        let book = store.peopleBook()
        let everyone = book.list(find), fix = find.isEmpty ? book.toFix : []
        let checks = find.isEmpty ? store.namesToCheck(settled: Set(settledRaw.split(separator: "\n").map(String.init))) : []
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top) {
                    deskTitle("People", words(book.list().count, book.toFix.count))
                    Spacer(minLength: 8)
                    Button { adding = true } label: { Label("Add", systemImage: "plus") }.buttonStyle(SmallButtonStyle(primary: true))
                        .accessibilityLabel("Add someone")
                }
                PersonField("Find by name, role or address", text: $find)
                ForEach(checks.prefix(3)) { c in NameCheckRow(check: c, settledRaw: $settledRaw).glassCard() }
                if !fix.isEmpty {
                    Text("NEED AN ADDRESS, \(fix.count)").sectionLabel().padding(.top, 6)
                    rows(fix) { if $0.emails.isEmpty { editing = $0 } else { addressing = $0 } }   // the whole person, unless it's only which address
                }
                Text(find.isEmpty ? "EVERYONE" : "FOUND, \(everyone.count)").sectionLabel().padding(.top, 6)
                if everyone.isEmpty { Text(find.isEmpty ? "Nobody yet." : "Nobody by that name.").font(Theme.callout).foregroundStyle(Theme.inkSecondary) }
                else { rows(everyone) { editing = $0 } }
                Text("Names and roles go to the AI with briefs, as what they go by, or a first name and last initial, so it can say who said what. Addresses come from your own calendar or from you, and never go to the AI.")
                    .font(Theme.caption).foregroundStyle(Theme.inkSecondary)
            }
            .padding(20).frame(maxWidth: 760, alignment: .leading).frame(maxWidth: .infinity)
        }
        .screenBackground()
        .navigationTitle("People")
        .inlineTitle()
        .task { await store.refreshAddresses() }
        .sheet(isPresented: $adding) { AddPeopleSheet().environmentObject(store).sheetStyle() }
        .sheet(item: $addressing) { AddressSheet(entry: $0).environmentObject(store).sheetStyle() }
        .sheet(item: $editing) { PersonEditSheet(entry: $0).environmentObject(store).sheetStyle() }
    }

    private func words(_ all: Int, _ need: Int) -> String {
        let n = all == 1 ? "1 person." : "\(all) people."
        return need == 0 ? n : n + " \(need) \(need == 1 ? "needs" : "need") an address."
    }

    private func rows(_ list: [PersonEntry], _ open: @escaping (PersonEntry) -> Void) -> some View {
        LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(list) { e in
                if e.id != list.first?.id { Rectangle().fill(Theme.hairline).frame(height: 0.5) }
                Button { open(e) } label: { PersonRow(entry: e) }.buttonStyle(.plain)
            }
        }
        .glassCard()
    }
}

/// Everything kept about someone, in one place (0.77.1): from their page, and from Names, roles and addresses.
struct PersonEditSheet: View {
    let entry: PersonEntry
    /// The name they have now.
    var saved: (String) -> Void = { _ in }
    var removed: () -> Void = {}
    @State private var addressing = false
    @EnvironmentObject private var store: MeetingStore
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var role = ""
    @State private var goesBy = ""
    @State private var also = ""
    @State private var emails: [String] = [""]
    @State private var teams: [String] = []

    var body: some View {
        let fine = emails.map { $0.trimmingCharacters(in: .whitespaces) }.allSatisfy { $0.isEmpty || PersonField.isAddress($0) }
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack { Spacer(); PersonPhotoButton(name: entry.name); Spacer() }
                    DeskCard {
                        field("Name") { PersonField("Name", text: $name).nameContent() }
                        Text("The full name. It stays on their page and matches their invites.").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                        GoesByFields(name: name.isEmpty ? entry.name : name, goesBy: $goesBy, also: $also)
                        field("Role") { PersonField("What they do", text: $role) }
                        Text("Email").font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.inkSecondary)
                        ForEach(emails.indices, id: \.self) { i in PersonField(i == 0 ? "name@work.com" : "Another address", text: $emails[i]).emailContent() }
                        if emails.count < Contact.most, !(emails.last ?? "").isEmpty {
                            Button { emails.append("") } label: { Label("Add another address", systemImage: "plus") }.font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.accentText).buttonStyle(.plain).frame(minHeight: 44)
                        }
                        if emails.count > 1 { Text("The first is the main one: Jonas writes to it.").font(Theme.caption).foregroundStyle(Theme.inkSecondary) }
                    }
                    if store.knowHow.everyAddress(for: entry.name).count > 1 { Button("Choose from their invites") { addressing = true }.font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.accentText).frame(minHeight: 44) }
                    DeskCard { TeamPicks(teams: $teams) }
                    if name.trimmingCharacters(in: .whitespaces) != entry.name {
                        Text("Their new name goes on every action, team and risk that has the old one.").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                    }
                    FactsCard(name: entry.name)
                    CoversCard(name: entry.name)
                    Text("Who they help and what they cover are kept as you change them. The rest when you tap Save.").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                    if entry.known || !entry.emails.isEmpty {
                        Button("Remove \(entry.name)", role: .destructive) { store.removePerson(entry); removed(); dismiss() }
                            .font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.warning).frame(minHeight: 44)
                        Text("Off the list and their teams, and a later invite won\u{2019}t bring them back. Meetings and actions keep their name.").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                    }
                }
                .padding(20).frame(maxWidth: 620, alignment: .leading).frame(maxWidth: .infinity)
            }
            .screenBackground()
            .navigationTitle(GoesBy.shown(entry.name))
            .inlineTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { store.editPerson(entry, name: name, role: role.trimmingCharacters(in: .whitespaces), emails: emails, teams: teams, goesBy: goesBy, also: GoesBy.parts(also)); saved(name.trimmingCharacters(in: .whitespacesAndNewlines)); dismiss() }
                        .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || !fine)
                }
            }
            .sheet(isPresented: $addressing, onDismiss: { let e = store.knowHow.addresses(for: entry.name); if !e.isEmpty { emails = Array(e.prefix(Contact.most)) } }) { AddressSheet(entry: entry).environmentObject(store).sheetStyle() }
            .onAppear { guard name.isEmpty else { return }; name = entry.name; role = entry.detail; let p = store.people.first { PersonName.key($0.name) == entry.id }; goesBy = p?.called ?? ""; also = (p?.also ?? []).joined(separator: ", "); teams = entry.teams ?? store.peopleBook().person(entry.name)?.teams ?? []; emails = entry.email == nil ? [""] : Array(entry.emails.prefix(Contact.most)) }
        }
    }
}

private extension PersonEditSheet {
    func field<F: View>(_ label: String, @ViewBuilder _ f: () -> F) -> some View {
        VStack(alignment: .leading, spacing: 4) { Text(label).font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.inkSecondary); f() }
    }
}

// MARK: Teams (0.27)

extension PersonEntry {
    /// "Operations", or "No team".
    var teamWords: String? { teams.map { $0.isEmpty ? "No team" : $0.joined(separator: ", ") } }
}

private extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}

/// Which teams someone is in: tick them, or make a new one.
struct TeamPicks: View {
    @Binding var teams: [String]
    @EnvironmentObject private var store: MeetingStore
    @State private var naming = false
    @State private var typed = ""

    var body: some View {
        let known = store.knowHow.areas.map(\.name)
        HStack {
            Text(teams.count > 1 ? "Teams" : "Team").font(Theme.callout).foregroundStyle(Theme.ink)
            Spacer(minLength: 12)
            Menu {
                ForEach(known + teams.filter { store.knowHow.area(named: $0) == nil }, id: \.self) { t in
                    Toggle(t, isOn: Binding(get: { has(t) }, set: { on in
                        if on { if !has(t) { teams.append(t) } } else { teams.removeAll { Subject.key($0) == Subject.key(t) } }
                    }))
                }
                Divider()
                Button { typed = ""; naming = true } label: { Label("New team\u{2026}", systemImage: "plus") }
            } label: {
                HStack(spacing: 4) {
                    Text(teams.isEmpty ? "No team" : teams.joined(separator: ", ")).multilineTextAlignment(.trailing)
                    Image(systemName: "chevron.up.chevron.down").font(Theme.caption2).accessibilityHidden(true)
                }
                .font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.accentText).frame(minHeight: 44)
            }
            .accessibilityLabel("Team: \(teams.isEmpty ? "none" : teams.joined(separator: ", "))")
        }
        .alert("New team", isPresented: $naming) {
            TextField("Name", text: $typed)
            Button("Add") {
                let t = typed.trimmingCharacters(in: .whitespacesAndNewlines)
                if !t.isEmpty, !has(t) { teams.append(store.knowHow.area(named: t)?.name ?? t) }
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    private func has(_ t: String) -> Bool { teams.contains { Subject.key($0) == Subject.key(t) } }
}

/// Everyone in Settings, People, to tick for a team. Find by name, role or address.
struct PeopleChecklist: View {
    @Binding var chosen: [String]
    @EnvironmentObject private var store: MeetingStore
    @State private var find = ""

    var body: some View {
        let book = store.peopleBook()
        let q = find.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let found = Set(book.list(find).map(\.id))
        let names = store.everyone.filter { q.isEmpty || found.contains(PersonName.key($0)) || $0.lowercased().contains(q) }
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                PersonField("Find by name, role or address", text: $find).padding(.bottom, 10)
                if names.isEmpty { Text("Nobody by that name.").font(Theme.callout).foregroundStyle(Theme.inkSecondary) }
                ForEach(names, id: \.self) { n in
                    let on = has(n), about = [book.person(n)?.detail, book.person(n)?.teamWords].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
                    Button { if on { chosen.removeAll { PersonName.key($0) == PersonName.key(n) } } else { chosen.append(n) } } label: {
                        HStack(spacing: 10) {
                            Image(systemName: on ? "checkmark.circle.fill" : "circle").font(Theme.iconLarge).foregroundStyle(on ? Theme.accentText : Theme.inkSecondary)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(n).font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.ink)
                                if !about.isEmpty { Text(about).font(Theme.caption).foregroundStyle(Theme.inkSecondary) }
                            }
                            .multilineTextAlignment(.leading)
                            Spacer(minLength: 0)
                        }
                        .frame(minHeight: 52).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityElement(children: .combine).accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
                    Rectangle().fill(Theme.hairline).frame(height: 0.5)
                }
            }
            .padding(20).frame(maxWidth: 760, alignment: .leading).frame(maxWidth: .infinity)
        }
        .screenBackground()
        .navigationTitle(chosen.count == 1 ? "1 person" : "\(chosen.count) people")
        .inlineTitle()
    }

    private func has(_ n: String) -> Bool { chosen.contains { PersonName.key($0) == PersonName.key(n) } }
}

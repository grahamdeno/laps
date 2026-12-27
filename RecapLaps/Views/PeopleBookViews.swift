import SwiftUI

extension MeetingStore {
    /// Everyone the user works with, once each (0.16).
    func peopleBook() -> PeopleBook {
        let since = Date().addingTimeInterval(-45 * 86_400)
        let met = keptMeetings.filter { $0.startedAt > since }.flatMap { $0.attendees ?? [] }
        return PeopleBook(people: people, teams: knowHow.areas, met: met, contacts: knowHow.contacts, me: AppSettings.userName)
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

    func removePerson(_ e: PersonEntry) {
        UndoCenter.shared.together("Removed \(e.name)") {
            let left = people.filter { PersonName.key($0.name) != e.id }
            if left != people { changePeople("Removed \(e.name)", left) }
            forgetAddresses(of: e.name)
        }
    }

    func editPerson(_ e: PersonEntry, name: String, role: String, emails: [String]) {
        let new = name.trimmingCharacters(in: .whitespacesAndNewlines), addresses = emails.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        guard !new.isEmpty else { return }
        UndoCenter.shared.together("Changed \(e.name)") {
            if new != e.name { sameName(e.name, new) }
            var list = people
            if let i = list.firstIndex(where: { PersonName.key($0.name) == PersonName.key(new) }) { list[i].role = role } else { list.append(Person(name: new, role: role)) }
            if list != people { changePeople("Changed \(new)", list) }
            if !addresses.isEmpty, addresses != knowHow.addresses(for: new) { setAddresses(addresses, for: new) }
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
                Text(entry.name).font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.ink)
                if let line { Text(line).font(Theme.caption).foregroundStyle(Theme.inkSecondary) }
                Text(address).font(Theme.caption).foregroundStyle(entry.email != nil ? Theme.inkSecondary : Theme.warning)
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

    private var line: String? { why ?? (entry.detail.isEmpty ? nil : entry.detail) }
    private var address: String {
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
                    Text("Names and roles go to the AI with briefs, as a first name and last initial. Addresses never do.")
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
        let names = store.addPeople(people)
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
                    rows(fix) { addressing = $0 }
                }
                Text(find.isEmpty ? "EVERYONE" : "FOUND, \(everyone.count)").sectionLabel().padding(.top, 6)
                if everyone.isEmpty { Text(find.isEmpty ? "Nobody yet." : "Nobody by that name.").font(Theme.callout).foregroundStyle(Theme.inkSecondary) }
                else { rows(everyone) { editing = $0 } }
                Text("Names and roles go to the AI with briefs, as a first name and last initial, so it can say who said what. Addresses come from your own calendar or from you, and never go to the AI.")
                    .font(Theme.caption).foregroundStyle(Theme.inkSecondary)
            }
            .padding(20).frame(maxWidth: 760, alignment: .leading).frame(maxWidth: .infinity)
        }
        .screenBackground()
        .navigationTitle("People")
        .inlineTitle()
        .safeAreaInset(edge: .bottom) { InlineUndo().padding(.horizontal, 16) }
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

struct PersonEditSheet: View {
    let entry: PersonEntry
    @EnvironmentObject private var store: MeetingStore
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var role = ""
    @State private var emails: [String] = [""]

    var body: some View {
        let fine = emails.map { $0.trimmingCharacters(in: .whitespaces) }.allSatisfy { $0.isEmpty || PersonField.isAddress($0) }
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    DeskCard {
                        PersonField("Name", text: $name).nameContent()
                        PersonField("Role or team", text: $role)
                        ForEach(emails.indices, id: \.self) { i in PersonField(i == 0 ? "name@work.com" : "Another address", text: $emails[i]).emailContent() }
                        if emails.count < Contact.most, !(emails.last ?? "").isEmpty {
                            Button { emails.append("") } label: { Label("Add another address", systemImage: "plus") }.font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.accentText).buttonStyle(.plain).frame(minHeight: 44)
                        }
                        if emails.count > 1 { Text("The first is the main one: Jonas writes to it.").font(Theme.caption).foregroundStyle(Theme.inkSecondary) }
                    }
                    if name.trimmingCharacters(in: .whitespaces) != entry.name {
                        Text("Their new name goes on every action, team and risk that has the old one.").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                    }
                    if entry.listed || !entry.emails.isEmpty {
                        Button("Remove \(entry.name)", role: .destructive) { store.removePerson(entry); dismiss() }
                            .font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.warning).frame(minHeight: 44)
                    }
                }
                .padding(20).frame(maxWidth: 620, alignment: .leading).frame(maxWidth: .infinity)
            }
            .screenBackground()
            .navigationTitle(entry.name)
            .inlineTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { store.editPerson(entry, name: name, role: role.trimmingCharacters(in: .whitespaces), emails: emails); dismiss() }
                        .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || !fine)
                }
            }
            .onAppear { name = entry.name; role = entry.detail; emails = entry.email == nil ? [""] : Array(entry.emails.prefix(Contact.most)) }
        }
    }
}

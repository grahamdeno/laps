import SwiftUI

// Jira, from review to email (0.30, approved 2026-12-27): one card at a time with its answers as buttons, then one email with the files and the steps.

/// Every suggestion about Jira, one at a time.
struct JiraReviewView: View {
    var wide = false
    let push: (DeskRoute) -> Void
    @EnvironmentObject private var store: MeetingStore
    @State private var fresh: [TriageLook]?
    @State private var start = 0
    @State private var picking: Pick?

    struct Pick: Identifiable { let id = UUID(); let keys: [String]; let card: String }

    var body: some View {
        let cards = store.jiraCards(fresh ?? [])
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                deskTitle("Review Jira", store.jira.importedAt.map { "From your export, \(ShelfView.day($0))" })
                if fresh == nil { ProgressView().tint(Theme.accentText) } else if wide { DeskColumns(rightWidth: 420) { stage(cards) } right: { list } } else { stage(cards) }
            }
            .padding(wide ? 24 : 16).frame(maxWidth: .infinity, alignment: .leading)
        }
        .screenBackground().deskPageTitle("Review Jira")
        .task(id: store.triageStamp) {
            let now = store.isOn(.triage) ? await store.buildTriage().fresh : []
            guard !Task.isCancelled else { return }
            fresh = now
            start = max(start, store.jiraCards(now).count)
        }
        .sheet(item: $picking) { p in
            JiraDatesSheet(keys: p.keys) { store.jiraDates($0); TubeDrums.play(.right) }.environmentObject(store).sheetStyle()
        }
    }

    @ViewBuilder private func stage(_ cards: [JiraCard]) -> some View {
        if let c = cards.first {
            let done = max(0, start - cards.count)
            VStack(alignment: .leading, spacing: 14) {
                ProgressView(value: Double(done), total: Double(max(start, 1))).tint(Theme.line).accessibilityHidden(true)
                Text("\(min(done + 1, max(start, 1))) of \(max(start, 1))").font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.inkSecondary)
                DeskCard {
                    Text(c.from).font(Theme.caption.weight(.bold)).foregroundStyle(Theme.accentText)
                    Text(c.title).font(Theme.title()).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                    Text(c.detail).font(Theme.callout).foregroundStyle(Theme.inkSecondary).fixedSize(horizontal: false, vertical: true)
                    FlowButtons {
                        ForEach(Array(c.choices.enumerated()), id: \.element.id) { n, x in
                            Button(x.label) { answer(x.answer, c) }.buttonStyle(SmallButtonStyle(primary: n == 0))
                        }
                        Button("Skip") { store.jiraSkip(c.id) }.buttonStyle(SmallButtonStyle(primary: false)).accessibilityHint("It comes back with your next export")
                    }
                    .padding(.top, 4)
                }
                .id(c.id)
                if !store.jira.changes.isEmpty, !wide {
                    Button { push(.jiraSend) } label: { PlaceRow(title: "Email what's decided so far", symbol: "envelope", count: store.jira.changes.count) }.buttonStyle(.plain)
                }
            }
        } else {
            JiraEmailCard(skipped: store.jira.skipped)
        }
    }

    /// iPad and Mac: what's been decided, beside the card.
    private var list: some View {
        let changes = store.jira.changes
        return DeskCard(title: "FOR JIRA · \(changes.count)") {
            if changes.isEmpty { Text("What you decide collects here.").font(Theme.callout).foregroundStyle(Theme.inkSecondary) }
            ForEach(changes.suffix(12).reversed()) { c in
                HStack(alignment: .firstTextBaseline) {
                    Text((c.kind == .create ? "New: " : "\(c.key), \(c.field): ") + String(c.to.prefix(80))).font(Theme.callout).foregroundStyle(Theme.ink).lineLimit(2)
                    Spacer(minLength: 8)
                    Button("Undo") { store.jiraUndoChange(c.id) }.font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.accentText).buttonStyle(.plain).frame(minWidth: 44, minHeight: 44)
                }
            }
            if changes.count > 12 { Text("and \(changes.count - 12) more").font(Theme.caption).foregroundStyle(Theme.inkSecondary) }
            if !changes.isEmpty { Button("Email it to me") { push(.jiraSend) }.buttonStyle(SmallButtonStyle(primary: false)) }
        }
    }

    private func answer(_ a: JiraCard.Answer, _ c: JiraCard) {
        switch a {
        case .dates(let d):
            // The rest of a shared day still needs a look only if someone asks for it.
            UndoCenter.shared.together(d.count == 1 ? "1 date for Jira" : "\(d.count) dates for Jira") { store.jiraDates(d); if d.count > 1 { store.jiraSnooze(c.id) } }
        case .pick(let keys): picking = Pick(keys: keys, card: c.id); return
        case .link(let ks, let to): store.jiraLinkAll(ks, to: to, why: "Only Initiative in the project", snooze: c.id)
        case .propose(let p, _, let name):
            UndoCenter.shared.together("Proposed an Initiative") {
                _ = try? store.jiraCreate(project: p, type: "Initiative", summary: name, description: "Groups epics that have no home on the portfolio Plan. Link them after the import.")
                store.jiraSnooze(c.id)
            }
        case .skeleton(let p): UndoCenter.shared.together("Proposed a structure") { store.jiraSkeleton(p); store.jiraSnooze(c.id) }
        case .ask(let q, let p):
            if let name = p.flatMap({ store.pageName(forJira: $0) }) ?? (store.projects.count == 1 ? store.projects.first?.name : nil) {
                UndoCenter.shared.together("Added to \(name) questions") { store.addQuestion(q, toProject: name); store.jiraSnooze(c.id) }
            } else {
                Platform.pasteboardString = q
                store.jiraSnooze(c.id)
                Platform.announce("Question copied")
            }
        case .priority(let k, let p): if let l = fresh?.first(where: { $0.id == k }) { store.decide(l, .sorted, priority: p) }; return
        case .open(let k): push(.jiraItem(k)); return
        }
        TubeDrums.play(.right)
    }
}

/// New dates for a few items at once. Items without one are left as they are.
struct JiraDatesSheet: View {
    let keys: [String]
    let save: ([String: Date]) -> Void
    @EnvironmentObject private var store: MeetingStore
    @Environment(\.dismiss) private var dismiss
    @State private var picked: [String: Date] = [:]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    deskTitle(keys.count == 1 ? "New date" : "New dates", keys.count == 1 ? nil : "Change only the ones you know.")
                    ForEach(keys.compactMap { store.jira.item($0) }) { i in
                        DeskCard {
                            i.keyText.font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                            Text(i.summary).font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
                            if let d = picked[i.key] {
                                HStack {
                                    DatePicker("Date", selection: Binding(get: { d }, set: { picked[i.key] = $0 }), displayedComponents: .date).labelsHidden().tint(Theme.accentText)
                                    Spacer()
                                    if keys.count > 1 { Button("Leave it") { picked[i.key] = nil }.font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.accentText).buttonStyle(.plain).frame(minHeight: 44) }
                                }
                            } else {
                                Button("Change \(i.targetEnd.map(JiraReview.day) ?? "it")") { picked[i.key] = start(i) }.buttonStyle(SmallButtonStyle(primary: false)).accessibilityLabel("Change the date of \(i.summary)")
                            }
                        }
                    }
                }
                .padding(20).frame(maxWidth: 560).frame(maxWidth: .infinity)
            }
            .screenBackground()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { save(picked); dismiss() }.disabled(picked.isEmpty) }
            }
        }
        #if os(macOS)
        .frame(minWidth: 460, minHeight: 460)
        #endif
        .onAppear { if keys.count == 1, let i = store.jira.item(keys[0]) { picked[keys[0]] = start(i) } }
    }

    private func start(_ i: JiraItem) -> Date { store.jiraHeardDates()[i.key] ?? max(i.targetEnd ?? Date(), Date().addingTimeInterval(7 * 86_400)) }
}

/// The end of the review: one email, with the files and the steps that fit what the user may do in Jira.
struct JiraEmailCard: View {
    var skipped = 0
    @EnvironmentObject private var store: MeetingStore
    @AppStorage("jiraAdmin") private var admin = ""
    @State private var mail: OutgoingMail?
    @State private var notice: String?
    @State private var askingEmail = false
    @State private var typed = ""
    @State private var reading = false

    private var isAdmin: Bool { admin == "yes" }

    var body: some View {
        let n = store.jira.changes.count
        DeskCard {
            Image(systemName: n == 0 ? "checkmark.circle" : "checkmark.circle.fill").font(Theme.iconLarge).foregroundStyle(Theme.accentText).accessibilityHidden(true)
            Text(n == 0 ? "Nothing to change" : "\(n) to change" + (skipped > 0 ? ", \(skipped) skipped" : "")).font(Theme.title()).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
            if n == 0 { Text(skipped > 0 ? "\(skipped) skipped. They come back with your next export." : "New suggestions come with your next export or meeting.").font(Theme.callout).foregroundStyle(Theme.inkSecondary) } else {
                Text("Are you a Jira administrator?").font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.ink).padding(.top, 4)
                FlowButtons {
                    ForEach([("yes", "Yes"), ("no", "No"), ("unsure", "Not sure")], id: \.0) { v, t in
                        Button(t) { admin = v }.buttonStyle(SmallButtonStyle(primary: admin == v)).accessibilityAddTraits(admin == v ? .isSelected : [])
                    }
                }
                Text(admin.isEmpty ? "It decides which steps you get." : isAdmin ? "You get files Jira can load, with two items to try first." : "Only an administrator can load changes from a file. You get the changes grouped, to make a few at a time.")
                    .font(Theme.caption).foregroundStyle(Theme.inkSecondary).fixedSize(horizontal: false, vertical: true)
                if let at = store.jira.importedAt, Date().timeIntervalSince(at) > 3 * 86_400, isAdmin {
                    Label("Your export is from \(JiraReview.day(at)). Export and import it again first, so the files don't carry old values.", systemImage: "exclamationmark.triangle").font(Theme.callout).foregroundStyle(Theme.warning).fixedSize(horizontal: false, vertical: true)
                }
                Button { send() } label: { Label("Email it to me", systemImage: "envelope").frame(maxWidth: .infinity) }.buttonStyle(PrimaryButtonStyle()).disabled(admin.isEmpty)
                DisclosureGroup("Read the email first", isExpanded: $reading) {
                    ReadingText(JiraMail.body(store.jira, admin: isAdmin)).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 8)
                }
                .font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.accentText).tint(Theme.accentText)
                if let notice { Text(notice).font(Theme.callout).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true) }
            }
        }
        .mailing($mail, notice: { notice = $0; store.jiraSent() }, outcome: { said in
            if said == "Not sent" || said.hasPrefix("Mail couldn't") { notice = said + "."; return }
            store.jiraSent()
            notice = "\(said). After you load them, export from Jira again and open it here: Jonas tells you which took."
        })
        .alert("Your work email", isPresented: $askingEmail) {
            TextField("you@work.com", text: $typed).emailContent()
            Button("Continue") {
                let e = typed.trimmingCharacters(in: .whitespaces)
                guard e.contains("@") else { notice = "That doesn't look like an email address."; return }
                AppSettings.workEmail = e
                send()
            }
            Button("Cancel", role: .cancel) {}
        } message: { Text("The files and steps go here. It's kept on this \(Platform.deviceWord) only.") }
        .onDisappear { JiraFiles.clear() }
    }

    private func send() {
        guard !AppSettings.workEmail.isEmpty else { askingEmail = true; return }
        let n = store.jira.changes.count
        mail = OutgoingMail(to: [AppSettings.workEmail], subject: "Your Jira changes, \(n)", body: JiraMail.body(store.jira, admin: isAdmin), files: JiraFiles.write(store.jira, admin: isAdmin))
    }
}

/// The files, in a folder of their own that doesn't linger.
enum JiraFiles {
    private static var folder: URL { FileManager.default.temporaryDirectory.appendingPathComponent("jira-mail", isDirectory: true) }

    static func write(_ book: JiraBook, admin: Bool) -> [URL] {
        clear()
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let f = JiraMail.files(book, admin: admin)
        return [(JiraMail.Name.trial, f.trial), (JiraMail.Name.updates, f.updates), (JiraMail.Name.new, f.new), (JiraMail.Name.checklist, f.checklist)].compactMap { name, text in
            guard let text else { return nil }
            let u = folder.appendingPathComponent(name)
            return (try? Data(text.utf8).write(to: u, options: [.atomic, .completeFileProtection])) == nil ? nil : u
        }
    }

    static func clear() { try? FileManager.default.removeItem(at: folder) }
}

/// "19 of 21 are in Jira": what the newest export says about what was emailed.
struct JiraProofCard: View {
    @EnvironmentObject private var store: MeetingStore
    let push: (DeskRoute) -> Void

    var body: some View {
        if let p = store.jira.lastDiff?.proof {
            let left = store.jira.changes.filter { p.missing.contains($0.id) }
            DeskCard {
                Label("\(p.sent - left.count) of \(p.sent) are in Jira", systemImage: left.isEmpty ? "checkmark.circle.fill" : "checkmark.circle").font(Theme.title()).foregroundStyle(Theme.ink)
                if !left.isEmpty {
                    Text(left.count == 1 ? "1 didn't take" : "\(left.count) didn't take").font(Theme.callout).foregroundStyle(Theme.inkSecondary)
                    ForEach(left.prefix(6)) { c in
                        Button { push(.jiraItem(c.key)) } label: {
                            HStack { Text(c.key).font(Theme.callout.weight(.semibold)); Text(c.kind == .create ? "New item" : c.field).font(Theme.callout).foregroundStyle(Theme.inkSecondary); Spacer(); Image(systemName: "chevron.right").font(Theme.caption).foregroundStyle(Theme.inkSecondary).accessibilityHidden(true) }
                                .foregroundStyle(Theme.ink).frame(minHeight: 44).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    if left.count > 6 { Text("and \(left.count - 6) more").font(Theme.caption).foregroundStyle(Theme.inkSecondary) }
                    Button("Try \(left.count == 1 ? "it" : "them") again") { push(.jiraSend) }.buttonStyle(SmallButtonStyle(primary: true))
                }
            }
        }
    }
}

/// How many there are to go through, on the Jira page.
struct JiraReviewRow: View {
    let push: (DeskRoute) -> Void
    @EnvironmentObject private var store: MeetingStore
    @State private var fresh: [TriageLook] = []

    var body: some View {
        let n = store.jiraCards(fresh).count
        Group {
            if n > 0 {
                DeskCard {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(n) to review").font(Theme.title()).foregroundStyle(Theme.ink)
                            Text(JiraReview.time(n)).font(Theme.callout).foregroundStyle(Theme.inkSecondary)
                        }
                        .accessibilityElement(children: .combine)
                        Spacer(minLength: 8)
                        Button("Start") { push(.jiraReview) }.buttonStyle(SmallButtonStyle(primary: true))
                    }
                }
            } else if !store.jira.changes.isEmpty {
                Button { push(.jiraSend) } label: { PlaceRow(title: "Email your Jira changes", detail: "Files to load, with the steps", symbol: "envelope", count: store.jira.changes.count) }.buttonStyle(.plain)
            }
        }
        .task(id: store.triageStamp) { if store.isOn(.triage) { fresh = await store.buildTriage().fresh } }
    }
}

extension MeetingStore {
    func jiraCards(_ fresh: [TriageLook]) -> [JiraCard] { JiraReview.cards(jira, heard: jiraHeardDates(), fresh: fresh) }

    /// New target ends, on the list for Jira.
    func jiraDates(_ dates: [String: Date]) {
        guard !dates.isEmpty else { return }
        changeJira(dates.count == 1 ? "New date for \(dates.first!.key)" : "\(dates.count) new dates for Jira") { b in
            for (k, d) in dates.sorted(by: { $0.key < $1.key }) { Self.jiraSet(&b, k, [JiraBook.targetEnd: JiraBook.dayText(d)], why: "Decided in your review") }
        }
    }

    /// Skipped in a review: it comes back with the next export, like Not now.
    func jiraSkip(_ id: String) { changeJira("Skipped") { b in for s in [id, JiraBook.skip + id] where !b.snoozed.contains(s) { b.snoozed.append(s) } } }

    /// Everything on the list went out in an email, so the next export can be checked against it. Not something to undo.
    func jiraSent(now: Date = Date()) {
        guard jira.changes.contains(where: { $0.sentAt == nil }) else { return }
        markJiraSent(now)
    }
}

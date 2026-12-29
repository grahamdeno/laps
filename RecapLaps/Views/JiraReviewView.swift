import SwiftUI

// Jira, from review to email (0.30, approved 2026-12-27): one card at a time with its answers as buttons, then one email with the files and the steps.

/// Every suggestion about Jira, one at a time.
struct JiraReviewView: View {
    /// In the panel beside the plan, on iPad and Mac.
    var beside = false
    /// The whole page on iPad and Mac: two columns (0.45).
    var wide = false
    let push: (DeskRoute) -> Void
    @EnvironmentObject private var store: MeetingStore
    @ObservedObject private var fixer = JiraFixer.shared
    /// The day and how many worked-out answers it had: five are put forward a day.
    @AppStorage("jiraFixDay") private var fixDay = ""
    @State private var more = false
    @AppStorage("jiraAdmin") private var admin = ""
    /// The export being reviewed and how many of its cards were answered, so "4 of 23" goes on where it was left.
    @AppStorage("jiraReviewed") private var reviewed = ""
    private var stamp: String { "\(Int(store.jira.importedAt?.timeIntervalSince1970 ?? 0))" }
    private var answered: Int { reviewed.hasPrefix(stamp + "|") ? Int(reviewed.dropFirst(stamp.count + 1)) ?? 0 : 0 }
    private func count() { reviewed = "\(stamp)|\(answered + 1)" }
    @State private var pulled: CGFloat = 0
    @State private var fresh: [TriageLook]?
    @State private var picking: Pick?

    struct Pick: Identifiable { let id = UUID(); let keys: [String]; let card: String }

    var body: some View {
        let cards = store.jiraCards(fresh ?? [])
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if fresh == nil { ProgressView().tint(Theme.accentText).frame(maxWidth: .infinity) } else { stage(cards) }
            }
            .padding(.horizontal, beside ? 20 : 18).padding(.top, beside ? 28 : 12).padding(.bottom, 14).frame(maxWidth: wide ? 1140 : 560, alignment: .leading).frame(maxWidth: .infinity)
        }
        .safeAreaInset(edge: .bottom) { email(cards) }
        .background { if beside { Theme.surface.ignoresSafeArea() } }
        .modifier(OwnPage(on: !beside))
        .task(id: store.triageStamp) {
            let now = store.isOn(.triage) ? await store.buildTriage().fresh : []
            guard !Task.isCancelled else { return }
            fresh = now
        }
        .task { if !beside { store.sawJiraFixes(); await fixer.listen(store) } }
        .sheet(item: $picking) { p in
            JiraDatesSheet(keys: p.keys) { store.jiraDates($0); count(); TubeDrums.play(.right) }.environmentObject(store).sheetStyle()
        }
    }

    private struct OwnPage: ViewModifier {
        let on: Bool
        func body(content: Content) -> some View { if on { content.screenBackground().deskPageTitle("Review Jira") } else { content } }
    }

    /// One button: at the end of the review, and beside it on iPad and Mac.
    @ViewBuilder private func email(_ cards: [JiraCard]) -> some View {
        let n = store.jira.changes.count
        if n > 0, beside || cards.isEmpty {
            Group {
                if beside { Button { push(.jiraSend) } label: { Text("Email it to me").font(Theme.Pic.buttonWide).frame(maxWidth: .infinity, minHeight: 56) }.buttonStyle(SmallButtonStyle(primary: false)) }
                else { Button { push(.jiraSend) } label: { Text("Email it to me").font(Theme.Pic.buttonWide).frame(maxWidth: .infinity) }.buttonStyle(PrimaryButtonStyle()).disabled(admin.isEmpty) }
            }
            .accessibilityHint("\(n) \(n == 1 ? "change" : "changes") so far. Shows the files and steps first")
            .frame(maxWidth: 560).padding(.horizontal, beside ? 20 : 18).padding(.top, 8).padding(.bottom, beside ? 22 : 10).frame(maxWidth: .infinity)
            .background(beside ? Theme.surface : Theme.ground)
        }
    }

    @ViewBuilder private func stage(_ cards: [JiraCard]) -> some View {
        if fixer.listening, !beside { Label("Checking what your meetings changed", systemImage: "waveform").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary) }
        if !beside, !more, today >= 5, let c = cards.first, c.gap != nil { enough(cards.count) } else if let c = cards.first {
            let done = answered, all = cards.count + done
            GeometryReader { g in
                RoundedRectangle(cornerRadius: Theme.Radius.box / 2).fill(Theme.track)
                RoundedRectangle(cornerRadius: Theme.Radius.box / 2).fill(Theme.link).frame(width: g.size.width * CGFloat(min(done + 1, all)) / CGFloat(all))
            }
            .frame(height: 8).accessibilityHidden(true)
            if !beside { Spacer().frame(height: 26) }
            VStack(alignment: .leading, spacing: 10) {
                Text("\(min(done + 1, all)) of \(all)").font(Theme.Pic.subStrong).foregroundStyle(Theme.inkSecondary)
                Text(c.from).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
                Text(c.title).font(Theme.Pic.question).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                Text(c.detail).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).fixedSize(horizontal: false, vertical: true)
                ForEach(nowNew(c)) { NowNewView(change: $0) }
                if c.gap != nil {
                    if beside { FlowButtons { Button("Work it out") { push(.jiraReview) }.buttonStyle(SmallButtonStyle(primary: true)); Button("Skip") { skip(c) }.buttonStyle(SmallButtonStyle(primary: false)) } }
                } else { FlowButtons {
                    ForEach(Array(c.choices.enumerated()), id: \.element.id) { n, x in
                        Button(x.label) { answer(x.answer, c) }.buttonStyle(SmallButtonStyle(primary: n == 0))
                    }
                    Button("Skip") { skip(c) }.buttonStyle(SmallButtonStyle(primary: false)).accessibilityHint("It comes back with your next export")
                } }
            }
            .padding(20).frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).fill(Theme.surface))
            .overlay(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 1))
            .offset(x: pulled).opacity(1 - min(0.5, abs(Double(pulled)) / 400))
            .gesture(DragGesture(minimumDistance: 24).onChanged { pulled = $0.translation.width }.onEnded { d in
                let far = d.translation.width
                withAnimation(.snappy(duration: 0.2)) { pulled = 0 }
                if far > 120, c.gap != nil { return }
                if far > 120, let first = c.choices.first { answer(first.answer, c) } else if far < -120 { skip(c) }
            })
            .id(c.id)
            if let g = c.gap, !beside { JiraFixView(gap: g, wide: wide, done: { count(); countFix() }, skip: { skip(c) }).id(g.id) }
            if !beside, c.gap == nil { Text("Swipe or tap").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).frame(maxWidth: .infinity).accessibilityLabel("Swipe right for \(c.choices.first?.label ?? "the first answer"), left to skip") }
        } else { JiraDone(beside: beside, push: push) }
    }

    /// What the first answer would change, beside what Jira has now (0.49).
    private func nowNew(_ c: JiraCard) -> [NowNew] {
        let b = store.jira
        switch c.choices.first?.answer {
        case .dates(let d): return d.sorted { $0.key < $1.key }.prefix(4).map { k, day in
            var n = NowNew.make(JiraBook.targetEnd, from: b.item(k)?.value(JiraBook.targetEnd) ?? "", to: JiraBook.dayText(day))
            if d.count > 1 { n.field = "\(k) ends" }
            return n
        }
        case .priority(let k, let p): return [NowNew.make("Priority", from: b.item(k)?.priority ?? "", to: p.rawValue)]
        case .link(let ks, let to): return ks.count == 1 ? [NowNew.make("Parent Link", from: b.item(ks[0])?.parent ?? "", to: to) { b.item($0)?.summary }] : []
        default: return []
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
        case .priority(let k, let p): if let l = fresh?.first(where: { $0.id == k }) { store.decide(l, .sorted, priority: p); count() }; return
        case .open(let k): push(.jiraItem(k)); return
        }
        count()
        TubeDrums.play(.right)
    }

    private var dayKey: String { JiraBook.dayText(Date()) }
    private var today: Int { fixDay.hasPrefix(dayKey + "|") ? Int(fixDay.dropFirst(dayKey.count + 1)) ?? 0 : 0 }
    private func countFix() { fixDay = "\(dayKey)|\(today + 1)" }

    private func enough(_ left: Int) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("That\u{2019}s five for today").font(Theme.Pic.question).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
            Text("\(left) \(left == 1 ? "is" : "are") left, and none matters more than the ones you did.").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).fixedSize(horizontal: false, vertical: true)
            FlowButtons {
                Button("Keep going") { more = true }.buttonStyle(SmallButtonStyle(primary: store.jira.changes.isEmpty))
                if !store.jira.changes.isEmpty { Button("Email it to me") { push(.jiraSend) }.buttonStyle(SmallButtonStyle(primary: true)) }
            }
        }
        .frame(maxWidth: 560, alignment: .leading).glassCard()
    }

    private func skip(_ c: JiraCard) { store.jiraSkip(c.id); count() }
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
                            Text("\(n) to review").font(Theme.Pic.question).foregroundStyle(Theme.ink)
                            Text(JiraReview.time(n)).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
                        }
                        .accessibilityElement(children: .combine)
                        Spacer(minLength: 8)
                        Button("Start") { push(.jiraReview) }.buttonStyle(SmallButtonStyle(primary: true, compact: true)).fixedSize()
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
    func jiraCards(_ fresh: [TriageLook]) -> [JiraCard] {
        let cards = JiraReview.cards(jira, heard: jiraHeardDates(), fresh: fresh)
        guard isOn(.jirafix) else { return cards }
        let skipped = Set(jira.snoozed), gaps = jiraGaps.filter { !skipped.contains($0.id) }
        // What holds up a date or a top project first, then the quick ones, then the rest.
        return gaps.filter { $0.weight >= 72 }.map { JiraReview.card($0, jira) } + cards.filter { !JiraReview.isReplaced($0.id) } + gaps.filter { $0.weight < 72 }.map { JiraReview.card($0, jira) }
    }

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

import SwiftUI

/// Work (0.12): actions, questions and risks across every project, by person and by area.
struct WorkPlace: View {
    enum Part: String, CaseIterable, Identifiable {
        case actions = "Actions", questions = "Questions", risks = "Risks", jira = "Jira"
        var id: String { rawValue }
    }

    var wide = false
    let push: (DeskRoute) -> Void
    @AppStorage("workPart") private var partRaw = Part.actions.rawValue
    /// The first page: what needs the user (0.63). The lists are behind it.
    @AppStorage("workFront") private var front = true
    @AppStorage("actionsMineOnly") private var mineOnly = false
    @State private var adding = false
    @EnvironmentObject private var store: MeetingStore
    @ObservedObject private var follow = FollowUps.shared
    @ObservedObject private var ask = AskAnywhere.shared

    var body: some View {
        if front {
            WorkFront(wide: wide, push: push) { p, mine in
                if let mine { mineOnly = mine }
                partRaw = p.rawValue
                withAnimation(.easeOut(duration: 0.2)) { front = false }
            }
        } else { lists }
    }

    private var lists: some View {
        VStack(spacing: 0) {
            switch Part(rawValue: partRaw) ?? .actions {
            case .actions: ActionItemsView(top: { filter in AnyView(head(filter)) }, add: { adding = true }, quiet: (follow.items.count, { push(.quiet) }))
            case .questions:
                VStack(spacing: 0) {
                    head(AnyView(newButton("New question"))).padding(.horizontal, wide ? 28 : 18).padding(.top, wide ? 16 : 12)
                    QuestionsHome(beside: wide, bare: true, discuss: { q in
                        let scope: DiscussionScope = q.projects.first.map { .project($0) } ?? q.meetingID.map { .meeting($0) } ?? .all
                        push(.newDiscussion(q.text, scope.raw))
                    })
                }
            case .risks: RisksPlace(wide: wide, push: push, top: { AnyView(head($0)) }, add: { adding = true })
            case .jira:
                JiraWork(wide: wide, push: push, head: AnyView(head(wide && !store.jira.isEmpty && !ask.open ? AnyView(askField) : AnyView(EmptyView()))))
            }
        }
        .background { Button("") { adding = true }.keyboardShortcut("n", modifiers: .command).opacity(0).frame(width: 0, height: 0).accessibilityHidden(true).disabled(partRaw == Part.jira.rawValue) }
        .screenBackground()
        .task(id: store.quietStamp) { await follow.find(store) }
        .sheet(isPresented: $adding) {
            Group {
                switch Part(rawValue: partRaw) ?? .actions {
                case .actions: NewActionView()
                case .risks: NewLineView(risk: true)
                case .questions: NewLineView(risk: false)
                case .jira: EmptyView()
                }
            }
            .environmentObject(store).sheetStyle()
        }
    }
}

extension WorkPlace {
    private func newButton(_ t: String) -> some View { Button("New") { adding = true }.buttonStyle(SmallButtonStyle(primary: false, compact: true)).fixedSize().accessibilityLabel(t) }

    /// Beside "Work" on the Jira page, where the review takes the top right corner.
    private var askField: some View {
        Group {
            if let t = ask.talk { AskPutDown(talk: t) } else { AskField(text: "Ask or find", small: true, gives: AskAbout()) { push(.find) } talk: { ask.start(store, about: AskAbout(), listen: true) } }
        }
        .frame(maxWidth: 230)
    }

    /// "Work", what narrows the list, and the four kinds of it.
    private func head(_ end: AnyView) -> some View {
        VStack(alignment: .leading, spacing: wide ? 16 : 14) {
            Button { withAnimation(.easeOut(duration: 0.2)) { front = true } } label: { Label("What needs you", systemImage: "chevron.left").font(Theme.Pic.button).foregroundStyle(Theme.link).frame(minHeight: 44).contentShape(Rectangle()) }.buttonStyle(.plain).padding(.bottom, -14)
            HStack(alignment: .top, spacing: 12) { BigTitle("Work", wide: wide); end }
            PicSegments(choices: Part.allCases.map(\.rawValue), picked: $partRaw, wide: wide)
            if partRaw != Part.jira.rawValue {
                Button { push(.closeOut) } label: {
                    PicRow(title: "What can we close?", detail: "I\u{2019}ll go through everything open") { Pic(.check, 22) } end: { Image(systemName: "chevron.right").font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.inkSecondary) }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain).glassCard()
            }
        }
    }
}

/// A new risk or question, from the button beside them (0.29).
struct NewLineView: View {
    let risk: Bool
    @EnvironmentObject private var store: MeetingStore
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var project = ""
    @FocusState private var typing: Bool

    private var clean: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            Form {
                Section(risk ? "What might go wrong" : "What you need to know") {
                    TextField(risk ? "The vendor may miss the date" : "Who approves the budget?", text: $text, axis: .vertical).lineLimit(2...5).focused($typing)
                }
                Section {
                    Picker("Project", selection: $project) {
                        if project.isEmpty { Text("Choose one").tag("") }
                        ForEach(store.projects.map(\.name).sorted(), id: \.self) { Text($0).tag($0) }
                    }
                }
                if store.projects.isEmpty { Text("Add a project first.").font(Theme.callout).foregroundStyle(Theme.warning) }
            }
            .scrollContentBackground(.hidden).screenBackground()
            .navigationTitle(risk ? "New risk" : "New question").inlineTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        if risk { store.addRisk(clean, to: project, meetings: []) } else { store.addQuestion(clean, toProject: project) }
                        dismiss()
                    }
                    .disabled(clean.isEmpty || project.isEmpty)
                }
            }
        }
        .onAppear { if store.projects.count == 1 { project = store.projects[0].name }; typing = true }
    }
}

/// Every project's risks together, by who has them. Nobody owns it comes first.
struct RisksPlace: View {
    var wide = false
    let push: (DeskRoute) -> Void
    var top: ((AnyView) -> AnyView)? = nil
    var add: (() -> Void)? = nil
    @EnvironmentObject private var store: MeetingStore
    @State private var only: String?
    @State private var unfollowed = false
    /// By where each one stands, or the board by who has them, which can be dragged (0.40).
    @AppStorage("risksByWho") private var byWho = false
    /// iPad and Mac: the conversation beside the risks (0.17).
    @State private var talking = Demo.isOn && Demo.screen == "risktalk"
    @State private var said: Said?

    struct Said: Identifiable { var id: UUID { item.id }; let item: ProjectStatus.Item; let project: String }
    private struct Card: Identifiable { var id: UUID { item.id }; let item: ProjectStatus.Item; let page: ProjectStatus }

    private static let columns: [(RiskBoard.Column, String)] = [(.notRoamed, "Nobody has it"), (.owned, "Someone has it"), (.mitigated, "Dealt with")]

    private func cards(_ col: RiskBoard.Column) -> [Card] {
        let pages = store.projects.filter { only == nil || $0.name == only }
        // One risk two projects share is one card, with both names on it (0.42).
        let again = store.repeatedRisks(among: pages.map(\.name))
        return pages.flatMap { p in (RiskBoard.cards(p)[col] ?? []).filter { !again.contains($0.id) && (unfollowed || store.follows($0, on: p)) }.map { Card(item: $0, page: p) } }
            .sorted { a, b in
                func weight(_ i: ProjectStatus.Item) -> Int { (i.likelihood ?? 0) * (i.impact ?? 0) }
                return weight(a.item) != weight(b.item) ? weight(a.item) > weight(b.item) : MilestoneOrder.firstHeard(a.item) < MilestoneOrder.firstHeard(b.item)
            }
    }

    var body: some View {
        HStack(spacing: 0) {
            if wide && talking {
                board(stacked: true).frame(width: 380)
                Rectangle().fill(Theme.hairline).frame(width: 0.5)
                DiscussionView(scope: scope, risks: true).id(scope.raw)
            } else {
                board(stacked: !wide)
            }
        }
        .onChange(of: onScreen, initial: true) { _, now in AskAnywhere.shared.shows("risks", now) }
        .onDisappear { AskAnywhere.shared.left("risks") }
        .detail(item: $said) { HeardContextSheet(item: $0.item, project: $0.project).environmentObject(store) }
        .task { if Demo.isOn, Demo.screen == "notrisk", let c = cards(.notRoamed).first(where: { $0.page.name == "ORION" }) { said = Said(item: c.item, project: c.page.name) } }
    }

    private var hidden: Int { store.projects.filter { only == nil || $0.name == only }.reduce(0) { n, p in n + p.open(.risk).filter { $0.outOfPlan != true && !store.follows($0, on: p) }.count } }

    /// The board as the reader sees it, for a question asked here (0.37).
    private var onScreen: String {
        let lines = Self.columns.flatMap { col, words in
            cards(col).prefix(25).map { c in "- \(words): \(c.item.text) | \(c.page.name)\(c.item.roamOwner.map { " | \(TeamName.owner($0))" } ?? "") [id \(c.item.id.uuidString)]" }
        }
        return "On screen\(only.map { ", only \($0)" } ?? ""):\n" + lines.joined(separator: "\n")
    }

    private var scope: DiscussionScope { only.map { .project($0) } ?? .all }

    private func board(stacked: Bool) -> some View {
        // Handled: made smaller, or accepted as it is. The card says which.
        let sets = Self.columns.map { (col: $0.0, words: $0.1, cards: $0.0 == .mitigated ? cards(.mitigated) + cards(.accepted) : cards($0.0)) }
        return ScrollView {
            VStack(alignment: .leading, spacing: wide ? 16 : 14) {
                if let top { top(AnyView(filterMenu)) }
                if !store.projects.contains(where: { !$0.open(.risk).isEmpty }) {
                    Text("No open risks. New ones show up here after your next meeting.").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
                }
                if !byWho {
                    RisksByStep(list: sets.flatMap(\.cards).map { .init(item: $0.item, page: $0.page, trail: store.trail($0.item, on: $0.page)) }) { o in said = Said(item: o.item, project: o.page.name) }
                } else if stacked {
                    ForEach(sets.filter { !$0.cards.isEmpty }, id: \.words) { s in column(s.col, s.words, s.cards) }
                } else {
                    HStack(alignment: .top, spacing: 16) { ForEach(sets, id: \.words) { s in column(s.col, s.words, s.cards) } }
                }
                if store.follow.isOn { NotFollowed(count: unfollowed ? 0 : hidden, open: $unfollowed) }
                VStack(spacing: 0) {
                    if !(wide && talking) || !stacked { word("Change them by talking") { if wide { withAnimation(.easeOut(duration: 0.2)) { talking = true } } else { push(.changeRisks(scope.raw)) } } }
                    if store.isOn(.riskcheck) { word("Find the ones that aren\u{2019}t risks") { push(.cleanRisks) } }
                    if let add { word("New risk", add) }
                }
                .frame(maxWidth: .infinity)
            }
            .padding(.horizontal, wide ? 28 : 18).padding(.top, wide ? 16 : 12).padding(.bottom, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func word(_ t: String, _ go: @escaping () -> Void) -> some View {
        Button(action: go) { Text(t).font(Theme.Pic.button).foregroundStyle(Theme.link).frame(minHeight: 44).padding(.horizontal, 20).contentShape(Rectangle()) }.buttonStyle(.plain)
    }

    private var filterMenu: some View {
        Menu {
            Toggle("Every project", isOn: Binding(get: { only == nil }, set: { _ in only = nil }))
            ForEach(store.projects.filter { !$0.open(.risk).isEmpty }.map(\.name).sorted(), id: \.self) { n in Toggle(n, isOn: Binding(get: { only == n }, set: { only = $0 ? n : nil })) }
            Divider()
            Toggle("By where they stand", isOn: Binding(get: { !byWho }, set: { byWho = !$0 }))
            Toggle("By who has them", isOn: Binding(get: { byWho }, set: { byWho = $0 }))
            if wide, talking { Button("Close the conversation") { withAnimation { talking = false } } }
        } label: { Text(only ?? "Filter") }
        .menuStyle(.button).buttonStyle(SmallButtonStyle(primary: false, compact: true)).fixedSize()
        .accessibilityLabel("Filter: \(only ?? "every project")")
    }

    private func column(_ col: RiskBoard.Column, _ words: String, _ list: [Card]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 10) {
                Rectangle().fill(col.color).frame(height: 5).accessibilityHidden(true)
                Text(words).font(Theme.Pic.buttonWide.weight(.bold)).foregroundStyle(Theme.ink).accessibilityLabel("\(words), \(list.count)")
                Text(col == .mitigated ? "Made smaller, or we\u{2019}re living with it" : col == .owned ? "They\u{2019}re working out what to do" : col.meaning).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).fixedSize(horizontal: false, vertical: true)
            }
            ForEach(list) { c in RiskCard(it: c.item, s: c.page, showProject: true) { said = Said(item: c.item, project: c.page.name) } }
            if list.isEmpty { Text("None").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary) }
        }
        .frame(maxWidth: .infinity, minHeight: 120, alignment: .topLeading)
        .contentShape(Rectangle())
        .dropDestination(for: String.self) { ids, _ in
            for id in ids.compactMap(UUID.init(uuidString:)) {
                if let p = store.projects.first(where: { $0.items.contains { $0.id == id } }) { store.moveRisk(id, to: col, in: p.name) }
            }
            return true
        }
    }
}

/// A new action, and how it goes out: an email, a Teams message or a meeting, or just kept on the list (0.12). Jonas fills in who, when
/// and which project from the words; the app never sends anything.
struct NewActionView: View {
    enum Way: String, CaseIterable, Identifiable {
        case keep = "Just add it", email = "Email", teams = "Teams", meeting = "Meeting"
        var id: String { rawValue }
        var symbol: String {
            switch self { case .keep: return "checklist"; case .email: return "envelope"; case .teams: return "message"; case .meeting: return "calendar.badge.plus" }
        }
    }

    var project: String?
    /// What to start with, who it's for, and what to do once it's added: handing over a risk (0.13).
    var start = ""
    var person: String?
    /// It's being handed to someone, so who is asked, never taken to be the user (0.29).
    var handing = false
    var added: ((String) -> Void)?
    @EnvironmentObject private var store: MeetingStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var text = ""
    @State private var owner = ""
    @State private var due = ""
    @State private var chosen = ""
    /// What the user set by hand isn't replaced by what the words suggest.
    @State private var touched: Set<String> = []
    @State private var way = Way.keep
    @State private var message = ""
    @State private var messageEdited = false
    @State private var mail: OutgoingMail?
    @State private var notice: String?
    @State private var scheduling: Settle.Act?
    @FocusState private var typing: Bool

    private var clean: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
    private static let nobody = "?"
    private var mine: Bool { owner.isEmpty }
    /// Where it's kept: the newest meeting about the project. Nil: by itself (0.33).
    private var home: Meeting? { chosen.isEmpty ? nil : store.projectMeetings(chosen).first { !$0.isOwn } }

    var body: some View {
        NavigationStack {
            Form {
                Section("What needs doing") {
                    TextField("Ask Dana to confirm the date by Friday", text: $text, axis: .vertical).lineLimit(2...5).focused($typing)
                }
                Section {
                    Picker("Who", selection: Binding(get: { owner }, set: { owner = $0; touched.insert("who"); refresh() })) {
                        if owner == Self.nobody { Text("Choose someone").tag(Self.nobody) }
                        Text("Me").tag("")
                        ForEach(names, id: \.self) { Text($0).tag($0) }
                    }
                    Picker("When", selection: Binding(get: { due }, set: { due = $0; touched.insert("when"); refresh() })) {
                        Text("No date").tag("")
                        ForEach(days, id: \.self) { Text($0).tag($0) }
                    }
                    Picker("For", selection: Binding(get: { chosen }, set: { chosen = $0; touched.insert("project") })) {
                        Text("None").tag("")
                        ForEach(store.products.map(\.name).sorted(), id: \.self) { Text($0).tag($0) }
                        if !store.knowHow.areas.isEmpty { Section("A whole team") { ForEach(store.knowHow.areas) { Text($0.name).tag($0.name) } } }
                    }
                }
                Section {
                    ForEach(Way.allCases) { w in
                        Button { way = w; refresh() } label: {
                            HStack(spacing: 12) {
                                Image(systemName: w.symbol).frame(width: 26).foregroundStyle(Theme.accentText)
                                Text(w.rawValue).foregroundStyle(Theme.ink)
                                Spacer()
                                if way == w { Image(systemName: "checkmark").foregroundStyle(Theme.accentText) }
                            }
                            .font(Theme.callout).frame(minHeight: 32).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(way == w ? .isSelected : [])
                    }
                } header: { Text("How it goes out") } footer: {
                    Text(way == .keep ? "It goes on your list." : way == .meeting ? "Next: how long and by when. You pick the time in your own calendar."
                         : "It opens \(way == .email ? "in Mail" : "a Teams chat") for you to read and send. Jonas never sends.")
                }
                if way == .email || way == .teams {
                    Section("Your words") {
                        TextField("Message", text: Binding(get: { message }, set: { message = $0; messageEdited = true }), axis: .vertical).lineLimit(4...14)
                    }
                }
                if let notice { Text(notice).font(Theme.callout).foregroundStyle(Theme.ink) }
            }
            .scrollContentBackground(.hidden)
            .screenBackground()
            .navigationTitle("New action")
            .inlineTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(way == .keep ? "Add" : way == .meeting ? "Next" : way == .email ? "Open Mail" : "Open Teams") { go() }
                        .disabled(clean.isEmpty || owner == Self.nobody)
                }
            }
        }
        .onAppear { if let project { chosen = project; touched.insert("project") }
            if let person { owner = person; touched.insert("who") } else if handing { owner = Self.nobody; touched.insert("who") }
            if text.isEmpty, !start.isEmpty { text = start }
            typing = start.isEmpty
        }
        .onChange(of: text) { _, _ in read() }
        .mailing($mail, notice: { notice = $0 }, outcome: { _ in dismiss() })
        .sheet(item: $scheduling, onDismiss: { dismiss() }) { ScheduleSheet(item: $0.item, meetingID: $0.meetingID).environmentObject(store).sheetStyle() }
    }

    private var names: [String] {
        var out: [String] = []
        let all = store.everyone + (owner.isEmpty || owner == Self.nobody ? [] : [owner])
        for n in all where !out.contains(where: { KnowHow.plain($0) == KnowHow.plain(n) }) { out.append(n) }
        return out.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    private var days: [String] {
        var out = ["Today", "Tomorrow", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Next week"]
        if !due.isEmpty, !out.contains(due) { out.insert(due, at: 0) }
        return out
    }

    /// Who, when and which project, from the words, until the user picks them.
    private func read() {
        let d = NewActionDraft.read(text, people: names, projects: store.projects)
        if !touched.contains("who") { owner = d.owner ?? "" }
        if !touched.contains("when") { due = d.due ?? "" }
        if !touched.contains("project") { chosen = d.project ?? "" }
        refresh()
    }

    private func refresh() {
        guard !messageEdited else { return }
        message = NewActionDraft.message(clean, to: owner.isEmpty || owner == Self.nobody ? nil : owner, due: due.isEmpty ? nil : due)
    }

    private func go() {
        // Opened again after Mail or Teams was closed: it's already on the list.
        if saved == nil { saved = add() }
        guard let (place, item) = saved else { return }
        switch way {
        case .keep: dismiss()
        case .meeting: scheduling = Settle.Act(meetingID: place, item: item)
        case .email:
            mail = OutgoingMail(to: store.knowHow.address(for: owner).map { [$0] } ?? [], subject: String(clean.prefix(80)), body: message)
        case .teams:
            guard let address = store.knowHow.address(for: owner), let url = TeamsLink.chat(to: address, message: message) else {
                Platform.pasteboardString = message
                notice = "It's on your list. Jonas has no work address for \(owner.isEmpty ? "this" : owner), so the message was copied for you to paste into Teams."
                return
            }
            Platform.pasteboardString = message   // in case Teams opens without the words
            openURL(url)
            dismiss()
        }
    }

    @State private var saved: (meetingID: UUID, item: ActionItem)?

    private func add() -> (meetingID: UUID, item: ActionItem)? {
        let before = Set((home?.actions ?? []).map(\.id))
        var place: UUID?, id: UUID?
        UndoCenter.shared.together("Added: \(clean)") {
            if let home {
                store.addAction(clean, to: home.id)
                place = home.id
                id = store.meeting(home.id)?.actions?.first { !before.contains($0.id) }?.id
            } else {
                let made = store.addOwnAction(clean)
                place = made.meetingID
                id = made.actionID
            }
            guard let place, let id else { return }
            store.makeTeamPage(chosen)
            // Said today, whatever day the meeting was, so the date is written out.
            let date = ActionDue.date(from: due, meetingDate: Date()).map { $0.formatted(.dateTime.month(.abbreviated).day()) }
            store.updateAction(meetingID: place, actionID: id, label: "Added") {
                if !mine { $0.owner = owner; $0.mine = false }
                $0.due = date ?? (due.isEmpty ? nil : due)
                if !chosen.isEmpty { $0.project = chosen }
            }
            store.decide([id], label: "Added")
            let me = AppSettings.userName
            added?(mine ? (me.isEmpty ? "Me" : me) : owner)
        }
        guard let place, let id, let item = store.meeting(place)?.actions?.first(where: { $0.id == id }) else { return nil }
        return (place, item)
    }
}

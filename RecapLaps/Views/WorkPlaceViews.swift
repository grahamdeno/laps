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
    @State private var adding = false
    @EnvironmentObject private var store: MeetingStore
    @ObservedObject private var follow = FollowUps.shared

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Picker("Work", selection: $partRaw) { ForEach(Part.allCases) { Text($0.rawValue).tag($0.rawValue) } }
                    .pickerStyle(.segmented)
                if partRaw != Part.jira.rawValue { Button { adding = true } label: {
                    Image(systemName: "plus").font(Theme.iconLarge).foregroundStyle(Theme.accentText).frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .keyboardShortcut("n", modifiers: .command)
                .accessibilityLabel(partRaw == Part.risks.rawValue ? "New risk" : partRaw == Part.questions.rawValue ? "New question" : "New action")
                }
            }
            .frame(maxWidth: wide ? 520 : .infinity)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 16).padding(.top, 6)
            if partRaw == Part.actions.rawValue, store.isOn(.quiet), !follow.items.isEmpty {
                Button { push(.quiet) } label: { PlaceRow(title: "Gone quiet", symbol: "moon.zzz", count: follow.items.count) }.buttonStyle(.plain)
                    .padding(.horizontal, 16).padding(.top, 10)
            }
            switch Part(rawValue: partRaw) ?? .actions {
            case .actions: ActionItemsView()
            case .questions:
                QuestionsHome(beside: wide, discuss: { q in
                    let scope: DiscussionScope = q.projects.first.map { .project($0) } ?? q.meetingID.map { .meeting($0) } ?? .all
                    push(.newDiscussion(q.text, scope.raw))
                })
            case .risks: RisksPlace(wide: wide, push: push)
            case .jira: JiraPlanView(wide: wide, push: push)
            }
        }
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

/// A new risk or question, from the + beside them (0.29).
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
    @EnvironmentObject private var store: MeetingStore
    @State private var only: String?
    /// iPad and Mac: the conversation beside the risks (0.17).
    @State private var talking = Demo.isOn && Demo.screen == "risktalk"
    @State private var said: Said?

    struct Said: Identifiable { var id: UUID { item.id }; let item: ProjectStatus.Item; let project: String }
    private struct Card: Identifiable { var id: UUID { item.id }; let item: ProjectStatus.Item; let page: ProjectStatus }

    private static let columns: [(RiskBoard.Column, String)] = [(.notRoamed, "Nobody owns it"), (.owned, "Owned"), (.mitigated, "Mitigated"), (.accepted, "Accepted")]

    private func cards(_ col: RiskBoard.Column) -> [Card] {
        store.projects.filter { only == nil || $0.name == only }.flatMap { p in (RiskBoard.cards(p)[col] ?? []).map { Card(item: $0, page: p) } }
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
        .sheet(item: $said) { HeardContextSheet(item: $0.item, project: $0.project).environmentObject(store).sheetStyle() }
        .task { if Demo.isOn, Demo.screen == "notrisk", let c = cards(.notRoamed).first(where: { $0.page.name == "ORION" }) { said = Said(item: c.item, project: c.page.name) } }
    }

    private var scope: DiscussionScope { only.map { .project($0) } ?? .all }

    private func board(stacked: Bool) -> some View {
        let sets = Self.columns.map { (col: $0.0, words: $0.1, cards: cards($0.0)) }
        return ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if store.projects.contains(where: { !$0.open(.risk).isEmpty }) {
                    FlowButtons {
                        projectMenu
                        Button {
                            if wide { withAnimation(.easeOut(duration: 0.2)) { talking.toggle() } } else { push(.changeRisks(scope.raw)) }
                        } label: { Label(wide && talking ? "Close the conversation" : "Change by talking", systemImage: "bubble.left.and.text.bubble.right") }
                            .buttonStyle(SmallButtonStyle(primary: false))
                            .accessibilityHint("Merge, assign or change risks by saying so")
                        if store.isOn(.riskcheck) {
                            Button { push(.cleanRisks) } label: { Label("Clean up", systemImage: "checklist") }.buttonStyle(SmallButtonStyle(primary: false))
                                .accessibilityHint("Finds the ones that aren't risks")
                        }
                    }
                } else {
                    Text("No open risks. New ones show up here after your next meeting.").font(Theme.callout).foregroundStyle(Theme.inkSecondary)
                }
                if stacked {
                    ForEach(sets.filter { !$0.cards.isEmpty }, id: \.words) { s in column(s.col, s.words, s.cards) }
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(alignment: .top, spacing: 12) {
                            ForEach(sets, id: \.words) { s in column(s.col, s.words, s.cards).frame(width: 235) }
                        }
                    }
                }
            }
            .padding(wide ? 24 : 16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var projectMenu: some View {
        Menu {
            Button("Every project") { only = nil }
            Divider()
            ForEach(store.projects.filter { !$0.open(.risk).isEmpty }.map(\.name).sorted(), id: \.self) { n in Button(n) { only = n } }
        } label: {
            HStack(spacing: 4) { Text(only ?? "Every project"); Image(systemName: "chevron.down").font(Theme.caption2).accessibilityHidden(true) }
                .font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.ink).padding(.horizontal, 12).frame(minHeight: 44)
                .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(Theme.surfaceRaised))
        }
        .accessibilityLabel("Project: \(only ?? "every project")")
    }

    private func column(_ col: RiskBoard.Column, _ words: String, _ list: [Card]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Circle().fill(col.color).frame(width: 10, height: 10).accessibilityHidden(true)
                Text("\(words.uppercased()) · \(list.count)").sectionLabel()
            }
            ForEach(list) { c in RiskCard(it: c.item, s: c.page, showProject: true) { said = Said(item: c.item, project: c.page.name) } }
            if list.isEmpty { Text("None").font(Theme.caption).foregroundStyle(Theme.inkSecondary).frame(maxWidth: .infinity, minHeight: 60) }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).fill(col.color.opacity(0.12)))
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
    /// Where it's kept: the newest meeting about the project, else the newest one.
    private var home: Meeting? { (chosen.isEmpty ? nil : store.projectMeetings(chosen).first) ?? store.keptMeetings.max { $0.startedAt < $1.startedAt } }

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
                    Picker("Project", selection: Binding(get: { chosen }, set: { chosen = $0; touched.insert("project") })) {
                        Text("None").tag("")
                        ForEach(store.projects.map(\.name).sorted(), id: \.self) { Text($0).tag($0) }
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
                if home == nil { Text("Actions are kept with a meeting, so record one first.").font(Theme.callout).foregroundStyle(Theme.warning) }
            }
            .scrollContentBackground(.hidden)
            .screenBackground()
            .navigationTitle("New action")
            .inlineTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(way == .keep ? "Add" : way == .meeting ? "Next" : way == .email ? "Open Mail" : "Open Teams") { go() }
                        .disabled(clean.isEmpty || home == nil || owner == Self.nobody)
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
        guard let home else { return }
        // Opened again after Mail or Teams was closed: it's already on the list.
        let item = saved ?? add(to: home)
        guard let item else { return }
        saved = item
        switch way {
        case .keep: dismiss()
        case .meeting: scheduling = Settle.Act(meetingID: home.id, item: item)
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

    @State private var saved: ActionItem?

    private func add(to meeting: Meeting) -> ActionItem? {
        let before = Set((meeting.actions ?? []).map(\.id))
        UndoCenter.shared.together("Added: \(clean)") {
            store.addAction(clean, to: meeting.id)
            guard let new = store.meeting(meeting.id)?.actions?.first(where: { !before.contains($0.id) }) else { return }
            // Said today, whatever day the meeting was, so the date is written out.
            let date = ActionDue.date(from: due, meetingDate: Date()).map { $0.formatted(.dateTime.month(.abbreviated).day()) }
            store.updateAction(meetingID: meeting.id, actionID: new.id, label: "Added") {
                if !mine { $0.owner = owner; $0.mine = false }
                $0.due = date ?? (due.isEmpty ? nil : due)
                if !chosen.isEmpty { $0.project = chosen }
            }
            store.decide([new.id], label: "Added")
            let me = AppSettings.userName
            added?(mine ? (me.isEmpty ? "Me" : me) : owner)
        }
        return store.meeting(meeting.id)?.actions?.first { !before.contains($0.id) }
    }
}

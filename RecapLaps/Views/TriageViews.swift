import SwiftUI

// Jira triage and the PI plan (0.23). One item at a time on iPhone; the list and the item side by side on iPad and Mac.

struct TriagePage: View {
    var wide = false
    let push: (DeskRoute) -> Void
    enum Pile: String { case fresh = "New", older = "Older", outside = "Not in the plan" }
    @EnvironmentObject private var store: MeetingStore
    @State private var set: Triage?
    @State private var pile: Pile?
    @State private var picked: String?
    @State private var skipped: Set<String> = []
    /// Older ones go 10 at a time.
    @State private var decided = 0
    @State private var rules = false
    @State private var sorting = false

    static let batch = 10

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                deskTitle("Triage", pile.map { $0.rawValue + " items" })
                if store.jira.isEmpty { Text("Import your Jira export first, on the Jira page.").font(Theme.callout).foregroundStyle(Theme.inkSecondary) }
                else if let set {
                    if wide { DeskColumns(rightWidth: 460) { home(set) } right: { item(set) } }
                    else if pile != nil { item(set) } else { home(set) }
                } else { ProgressView().tint(Theme.accentText) }
            }
            .padding(wide ? 24 : 16).frame(maxWidth: .infinity, alignment: .leading)
        }
        .screenBackground().deskPageTitle("Triage")
        .task(id: store.triageStamp) {
            let now = await store.buildTriage()
            if !Task.isCancelled { set = now; if wide, pile == nil { pile = !now.fresh.isEmpty ? .fresh : .older } }
        }
        .sheet(isPresented: $rules) { TriageRulesView().environmentObject(store).sheetStyle() }
        .sheet(isPresented: $sorting) { if let set { TooManyHigh(high: set.high, room: set.room).environmentObject(store).sheetStyle() } }
    }

    private func list(_ s: Triage, _ p: Pile) -> [TriageLook] { (p == .fresh ? s.fresh : p == .older ? s.older : s.outside).filter { !skipped.contains($0.id) } }

    // MARK: Where it stands

    @ViewBuilder private func home(_ s: Triage) -> some View {
        Text("From your export" + (store.jira.importedAt.map { ", \(ShelfView.day($0))" } ?? "") + ". Jonas never changes Jira itself.").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
        if !s.hasPriority || !s.hasCreated {
            let missing = [s.hasPriority ? nil : "Priority", s.hasCreated ? nil : "Created"].compactMap { $0 }
            Text("Your export has no \(NextStep.list(missing)). Export again with \(missing.count == 1 ? "that column" : "those columns"), so Jonas can show \(s.hasCreated ? "what each item is now" : "how old each item really is").")
                .font(Theme.callout).foregroundStyle(Theme.warning).fixedSize(horizontal: false, vertical: true)
        }
        ForEach([Pile.fresh, .older] + (s.outside.isEmpty ? [] : [.outside]), id: \.self) { p in
            let n = list(s, p).count
            Button { pile = p; picked = nil; decided = 0 } label: {
                PlaceRow(title: p == .outside ? p.rawValue : p.rawValue + " items", detail: p == .fresh ? "Made in the last \(Triage.newDays) days, never triaged" : p == .older ? "\(Self.batch) at a time, worst first" : "Open work that matches no objective",
                         symbol: p == .fresh ? "tray.and.arrow.down" : p == .older ? "clock.arrow.circlepath" : "square.dashed", count: n)
            }
            .buttonStyle(.plain).disabled(n == 0).accessibilityAddTraits(pile == p ? .isSelected : [])
        }
        if wide, let pile {
            let l = Array(list(s, pile).prefix(25))
            if !l.isEmpty {
                VStack(spacing: 0) {
                    ForEach(l) { x in
                        Button { picked = x.id } label: {
                            HStack(spacing: 10) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(x.item.summary).font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(1)
                                    Text(x.item.key + (x.age.map { ", \($0) \($0 == 1 ? "day" : "days")" } ?? "")).font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                                }
                                Spacer(minLength: 8)
                                Text(x.suggested.rawValue).font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.inkSecondary)
                            }
                            .padding(.horizontal, 10).frame(minHeight: 50)
                            .background(RoundedRectangle(cornerRadius: Theme.Radius.small, style: .continuous).fill(x.id == (picked ?? l.first?.id) ? Theme.surfaceRaised : Color.clear))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).accessibilityAddTraits(x.id == (picked ?? l.first?.id) ? .isSelected : [])
                    }
                }
            }
        }
        if s.hasPriority { spread(s) }
        if store.isOn(.piplan) {
            Button { push(.piPlan) } label: { PlaceRow(title: "Your PI plan", detail: store.triage.plan().map(\.words) ?? "Add it, and triage knows what you committed to", symbol: "flag.checkered") }.buttonStyle(.plain)
        }
        Button { rules = true } label: { PlaceRow(title: "What High means", detail: "Someone waits, a date is close, or a commitment is at stake", symbol: "slider.horizontal.3") }.buttonStyle(.plain)
        let n = store.jira.changes.count
        if n > 0 { Button { push(.jiraSend) } label: { PlaceRow(title: "Ready for Jira", detail: "The list to change there, or to import", symbol: "square.and.arrow.up", count: n) }.buttonStyle(.plain) }
    }

    private func spread(_ s: Triage) -> some View {
        let h = s.counts[.high] ?? 0, m = s.counts[.medium] ?? 0, l = s.counts[.low] ?? 0
        return DeskCard(title: "OPEN ITEMS BY PRIORITY") {
            GeometryReader { g in
                let all = CGFloat(max(1, h + m + l))
                HStack(spacing: 2) {
                    ForEach(Array([(h, 1.0), (m, 0.5), (l, 0.2)].enumerated()), id: \.offset) { _, x in
                        if x.0 > 0 { Capsule().fill(Theme.line.opacity(x.1)).frame(width: max(6, g.size.width * CGFloat(x.0) / all - 2)) }
                    }
                }
            }
            .frame(height: 12).accessibilityHidden(true)
            Text("High \(h) · Medium \(m) · Low \(l)" + (s.unset > 0 ? " · Not set \(s.unset)" : "")).font(Theme.caption).foregroundStyle(Theme.inkSecondary)
            if s.tooManyHigh {
                Text("Room for about \(s.room) High. With \(h), High stops meaning anything.").font(Theme.callout).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
                Button("Sort out the \(h)") { sorting = true }.buttonStyle(SmallButtonStyle(primary: true))
            }
        }
    }

    // MARK: One item

    @ViewBuilder private func item(_ s: Triage) -> some View {
        if let pile {
            let l = list(s, pile)
            if pile != .fresh, decided >= Self.batch, !l.isEmpty {
                DeskCard {
                    Text("That's \(Self.batch).").font(Theme.heading()).foregroundStyle(Theme.ink)
                    Text("\(l.count) left. A few at a time, every week, beats all of them once.").font(Theme.callout).foregroundStyle(Theme.ink)
                    FlowButtons {
                        Button("Stop here") { decided = 0; self.pile = wide ? pile : nil; push(.jiraSend) }.buttonStyle(SmallButtonStyle(primary: true))
                        Button("\(Self.batch) more") { decided = 0 }.buttonStyle(SmallButtonStyle(primary: false))
                    }
                }
            } else if let x = l.first(where: { $0.id == picked }) ?? l.first {
                TriageCard(look: x, fresh: pile == .fresh, place: pile == .fresh ? "\(l.count) to go" : "\(min(decided + 1, Self.batch)) of \(min(Self.batch, l.count + decided))",
                           push: push, next: { done in picked = nil; if done { decided += 1 } else { skipped.insert(x.id) } })
                    .id(x.id)
            } else {
                Text(pile == .fresh ? "No new items waiting." : "Nothing left here.").font(Theme.callout).foregroundStyle(Theme.inkSecondary)
            }
            if !wide { Button("Back to where it stands") { self.pile = nil }.font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.accentText).frame(minHeight: 44) }
        }
    }
}

/// On Today: only when new items wait.
struct TriageRow: View {
    let push: (DeskRoute) -> Void
    @EnvironmentObject private var store: MeetingStore
    @State private var waiting = 0
    var body: some View {
        // A stack, so the count is worked out even while there's nothing to show.
        VStack(spacing: 0) {
            if waiting > 0 { Button { push(.triage) } label: { PlaceRow(title: "Jira triage", detail: waiting == 1 ? "1 new item to sort" : "\(waiting) new items to sort", symbol: "arrow.up.arrow.down", count: waiting) }.buttonStyle(.plain) }
        }
        .task(id: store.triageStamp) { let n = await store.buildTriage().fresh.count; if !Task.isCancelled { waiting = n } }
    }
}

/// One item, a suggested priority with its reason, and the answers.
struct TriageCard: View {
    let look: TriageLook
    let fresh: Bool
    let place: String
    let push: (DeskRoute) -> Void
    /// True when it was decided, false when skipped.
    let next: (Bool) -> Void
    @EnvironmentObject private var store: MeetingStore
    @State private var priority: JiraPriority = .medium
    @State private var owner: String?

    var body: some View {
        let l = look
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Button { push(.jiraItem(l.item.key)) } label: { store.jira.keyText(l.item.key).font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.accentText).frame(minHeight: 44) }.buttonStyle(.plain).accessibilityHint("Opens the item")
                Spacer()
                Text(place).font(Theme.caption).foregroundStyle(Theme.inkSecondary)
            }
            Text(l.item.summary).font(Theme.title()).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
            Text(l.ageLine).font(Theme.callout).foregroundStyle(Theme.ink)
            if fresh { ForEach(Array(l.checks.enumerated()), id: \.offset) { _, c in check(c) } }
            else if let o = l.objective { check(.init(ok: true, lead: "In your PI plan.", text: "\u{201C}\(o.title)\u{201D}")) }
            if let o = l.owner, l.item.assignee == nil {
                Button(owner == nil ? "Give it to \(o)" : "\(o) gets it") { owner = owner == nil ? o : nil }.buttonStyle(SmallButtonStyle(primary: owner != nil)).accessibilityAddTraits(owner != nil ? .isSelected : [])
            }
            Text("PRIORITY").sectionLabel()
            FlowButtons {
                ForEach(Array(JiraPriority.allCases.enumerated()), id: \.element) { n, p in
                    Button(p.rawValue) { priority = p }.buttonStyle(SmallButtonStyle(primary: priority == p)).accessibilityAddTraits(priority == p ? .isSelected : [])
                        .keyboardShortcut(KeyEquivalent(Character("\(n + 1)")), modifiers: [])
                }
            }
            Text((l.was.map { $0 == l.suggested ? "" : "\($0.rawValue) in Jira now. " } ?? "") + (priority == l.suggested ? l.why : "I'd say \(l.suggested.rawValue). \(l.why)")).font(Theme.callout).foregroundStyle(Theme.inkSecondary).fixedSize(horizontal: false, vertical: true)
            answers
            if store.isOn(.piplan), let plan = store.triage.plan() {
                Menu {
                    ForEach(plan.objectives) { o in Button(o.title) { store.place(l.item.key, in: o.id) } }
                    Button("Not in the plan") { store.place(l.item.key, in: nil) }
                } label: { Text("Part of a different objective?").font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.accentText).frame(minHeight: 44) }
            }
        }
        .glassCard()
        .onAppear { priority = look.suggested }
        .onChange(of: look.suggested) { _, p in priority = p }
    }

    @ViewBuilder private var answers: some View {
        let l = look
        if fresh {
            FlowButtons {
                if let t = l.twin { button("Same as \(t.key)", .duplicate, primary: true) }
                Button(l.twin == nil ? "Looks right" : "It's different") { answer(.sorted) }.buttonStyle(SmallButtonStyle(primary: l.twin == nil)).keyboardShortcut(.return, modifiers: [])
                skip
            }
        } else {
            Text("WHAT NOW?").sectionLabel()
            FlowButtons {
                if let t = l.twin { button("Same as \(t.key)", .duplicate, primary: l.advice == .duplicate) }
                button("Close it", .close, primary: l.advice == .close)
                button("Keep it", .keep, primary: l.advice == .keep)
                button(store.piPlan == nil ? "Next quarter" : "Next PI", .next, primary: l.advice == .next)
                skip
            }
            Text(l.adviceWhy).font(Theme.caption).foregroundStyle(Theme.inkSecondary).fixedSize(horizontal: false, vertical: true)
        }
    }
    private var skip: some View { Button("Skip") { next(false) }.buttonStyle(SmallButtonStyle(primary: false)).keyboardShortcut("s", modifiers: []) }
    private func button(_ t: String, _ a: TriageMark.Answer, primary: Bool) -> some View { Button(t) { answer(a) }.buttonStyle(SmallButtonStyle(primary: primary)) }
    private func answer(_ a: TriageMark.Answer) { store.decide(look, a, priority: priority, owner: a == .close || a == .duplicate ? nil : owner); next(true) }

    private func check(_ c: TriageLook.Check) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: c.ok ? "checkmark.circle.fill" : "questionmark.circle").foregroundStyle(c.ok ? Theme.live : Theme.warning).accessibilityLabel(c.ok ? "Fine" : "Check")
            (Text(c.lead).font(Theme.callout.weight(.semibold)) + Text(c.text.isEmpty ? "" : " " + c.text).font(Theme.callout)).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Every High item, strongest first, with a line where High should stop.
struct TooManyHigh: View {
    let high: [TriageLook]
    let room: Int
    @EnvironmentObject private var store: MeetingStore
    @Environment(\.dismiss) private var dismiss
    @State private var stays: Set<String> = []

    var body: some View {
        let down = high.filter { !stays.contains($0.id) }.map(\.id)
        NavigationStack {
            List {
                Section { Text("Strongest first: what others wait on, what you committed to, what's due. The top \(room == 1 ? "one stays" : "\(room) stay") High. Change any of them.").font(Theme.callout).foregroundStyle(Theme.ink) }
                    .listRowBackground(Color.clear)
                Section {
                    ForEach(high) { x in
                        Toggle(isOn: Binding(get: { stays.contains(x.id) }, set: { if $0 { stays.insert(x.id) } else { stays.remove(x.id) } })) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(x.item.summary).font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.ink)
                                Text("\(x.item.key). \(x.why)").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                            }
                        }
                        .tint(Theme.switchOn)
                    }
                } header: { Text("STAYS HIGH · \(stays.count) OF \(high.count)").sectionLabel() }
                .listRowBackground(Theme.surface)
            }
            .scrollContentBackground(.hidden).screenBackground()
            .navigationTitle("High items").inlineTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Make \(down.count) Medium") { store.lower(down); dismiss() }.disabled(down.isEmpty) }
            }
        }
        .onAppear { stays = Set(high.prefix(room).map(\.id)) }
        #if os(macOS)
        .frame(minWidth: 620, minHeight: 600)
        #endif
    }
}

struct TriageRulesView: View {
    @EnvironmentObject private var store: MeetingStore
    @Environment(\.dismiss) private var dismiss

    private func bind<V: Equatable>(_ k: WritableKeyPath<TriageRules, V>) -> Binding<V> {
        Binding(get: { store.triage.rules[keyPath: k] }, set: { v in store.changeTriage { b in b.rules[keyPath: k] = v; b.rules.changedAt = Date() } })
    }
    var body: some View {
        NavigationStack {
            Form {
                Section("High") {
                    Toggle("Someone or something waits on it", isOn: bind(\.whenWaiting))
                    Stepper("It's due within \(store.triage.rules.days) days", value: bind(\.days), in: 1...60)
                    if store.isOn(.piplan) { Toggle("It's a fault in something you committed to", isOn: bind(\.whenCommitted)) }
                }
                Section("Medium") { Text(store.piPlan == nil ? "In a sprint, or due within 90 days, and nothing is stopped." : "Part of this PI, committed or not, and nothing is stopped.") }
                Section { Text(store.piPlan == nil ? "Nothing waits on it and it has no date soon." : "Not in this PI, and nothing waits on it.") } header: { Text("Low") } footer: { Text("Being old never raises a priority. It only means it's time to decide.") }
                Section { Stepper("At most 1 in \(store.triage.rules.oneIn) should be High", value: bind(\.oneIn), in: 2...20) } footer: { Text("Jonas says so when there are more. The priority you set always wins; these rules only suggest.") }
            }
            .scrollContentBackground(.hidden).screenBackground().font(Theme.body)
            .navigationTitle("What High means").inlineTitle()
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        #if os(macOS)
        .frame(minWidth: 520, minHeight: 520)
        #endif
    }
}

// MARK: The PI plan

struct PlanPage: View {
    var wide = false
    let push: (DeskRoute) -> Void
    @EnvironmentObject private var store: MeetingStore
    @State private var set: Triage?
    @State private var adding = false
    @State private var editing: PIPlan?
    @State private var note: String?
    @State private var deleting = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let p = store.triage.plan() { plan(p) } else {
                    deskTitle("Your PI plan")
                    Text("What the teams committed to. Triage uses it to tell High from Low, and shows what's in the plan but not in Jira.").font(Theme.callout).foregroundStyle(Theme.ink)
                    Button("Add your plan") { adding = true }.buttonStyle(SmallButtonStyle(primary: true))
                }
            }
            .padding(wide ? 24 : 16).frame(maxWidth: 900, alignment: .leading).frame(maxWidth: .infinity, alignment: .leading)
        }
        .screenBackground().deskPageTitle("PI plan")
        .task(id: store.triageStamp) { let s = await store.buildTriage(); if !Task.isCancelled { set = s } }
        .sheet(isPresented: $adding) { PlanSetup().environmentObject(store).sheetStyle() }
        .sheet(item: $editing) { p in PlanSetup(start: p).environmentObject(store).sheetStyle() }
        .confirmationDialog("Delete this plan?", isPresented: $deleting, titleVisibility: .visible) { Button("Delete", role: .destructive) { if let p = store.triage.plan() { store.deletePlan(p) } } }
    }

    @ViewBuilder private func plan(_ p: PIPlan) -> some View {
        let b = store.jira, byKey = Dictionary(b.items.map { ($0.key, $0) }, uniquingKeysWith: { a, _ in a })
        HStack(alignment: .top) {
            deskTitle("Your PI plan", p.words)
            Spacer(minLength: 8)
            Menu {
                Button("Change it") { editing = p }
                Button("Add the next PI") { adding = true }
                Button("Delete it", role: .destructive) { deleting = true }
            } label: { Image(systemName: "ellipsis.circle").font(Theme.iconLarge).foregroundStyle(Theme.accentText).frame(width: 44, height: 44).contentShape(Rectangle()) }
            .accessibilityLabel("More for the plan")
        }
        if let note { Text(note).font(Theme.callout).foregroundStyle(Theme.ink).glassCard() }
        if let s = set, !s.outside.isEmpty {
            let high = s.outside.filter { $0.was == .high }.count
            DeskCard(title: "NOT IN THE PLAN") {
                Text("\(s.outside.count) open \(s.outside.count == 1 ? "item matches" : "items match") no objective." + (high > 0 ? " \(high) of them \(high == 1 ? "is" : "are") High." : "")).font(Theme.callout).foregroundStyle(Theme.ink)
                Button("Triage them") { push(.triage) }.buttonStyle(SmallButtonStyle(primary: true))
            }
        }
        ForEach([true, false], id: \.self) { committed in
            let list = p.objectives.filter { $0.committed == committed }.sorted { ($0.value ?? 0) > ($1.value ?? 0) }
            if !list.isEmpty {
                Text("\(committed ? "COMMITTED" : "UNCOMMITTED") · \(list.count)").sectionLabel()
                ForEach(list) { o in
                    let items = b.items.filter { !$0.isInitiative && o.matches($0, epic: $0.parent.flatMap { byKey[$0] }) }
                    objective(o, items: items, jira: !b.isEmpty)
                }
            }
        }
    }

    private func objective(_ o: Objective, items: [JiraItem], jira: Bool) -> some View {
        let open = items.filter { !$0.isDone }, nobody = open.filter { $0.isWork && $0.assignee == nil }.count
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(o.title).font(Theme.heading()).foregroundStyle(Theme.ink)
                Spacer(minLength: 8)
                if let v = o.value { Text("Value \(v)").font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.accentText).fixedSize() }
            }
            let line = [o.team, o.iteration].compactMap { $0 }.joined(separator: ", ")
            if !line.isEmpty { Text(line).font(Theme.caption).foregroundStyle(Theme.inkSecondary) }
            if jira {
                if items.isEmpty {
                    Text("In the plan. Nothing in Jira.").font(Theme.callout).foregroundStyle(Theme.warning)
                    Button("Propose it") { note = store.propose(o) }.buttonStyle(SmallButtonStyle(primary: true))
                } else {
                    DisclosureGroup {
                        ForEach(items) { i in
                            Button { push(.jiraItem(i.key)) } label: {
                                HStack { store.jira.keyText(i.key).font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.accentText); Text(i.summary).font(Theme.callout).foregroundStyle(Theme.ink).lineLimit(1); Spacer(minLength: 0) }.frame(minHeight: 44).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .contextMenu { Button("Not part of this") { store.place(i.key, in: nil) } }
                            .accessibilityAction(named: "Not part of this") { store.place(i.key, in: nil) }
                        }
                    } label: { Text("\(items.count) in Jira, \(items.count - open.count) done" + (nobody > 0 ? ", \(nobody) with no owner" : "")).font(Theme.callout).foregroundStyle(Theme.ink).frame(minHeight: 44) }
                    .tint(Theme.accentText)
                }
            }
        }
        .glassCard()
    }
}

/// Bringing the plan in, and checking what was read. Pictures stay beside the list on iPad and Mac, and are gone once it's saved.
struct PlanSetup: View {
    var start: PIPlan?
    @EnvironmentObject private var store: MeetingStore
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var files: [BriefImage] = []
    @State private var draft: PIPlan?
    @State private var working = false
    @State private var problem: String?
    @State private var editing: Objective?
    @State private var shown = 0

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) { if draft != nil { check } else { form } }
                    .padding(20).frame(maxWidth: 1000, alignment: .leading).frame(maxWidth: .infinity)
            }
            .screenBackground()
            .navigationTitle(draft == nil ? "Your PI plan" : "Is this right?").inlineTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { if draft == nil || start != nil { Button("Cancel") { dismiss() } } else { Button("Back") { draft = nil } } }
                if draft != nil { ToolbarItem(placement: .confirmationAction) { Button("Looks right") { save() }.disabled(draft?.objectives.isEmpty ?? true) } }
            }
            .sheet(item: $editing) { o in
                ObjectiveEditor(objective: o) { new in
                    guard var d = draft else { return }
                    if let i = d.objectives.firstIndex(where: { $0.id == o.id }) { if let new { d.objectives[i] = new } else { d.objectives.remove(at: i) } } else if let new { d.objectives.append(new) }
                    draft = d
                }
                .environmentObject(store).sheetStyle()
            }
        }
        .onAppear { if draft == nil { draft = start } }
        #if os(macOS)
        .frame(minWidth: 760, minHeight: 620)
        #endif
    }

    @ViewBuilder private var form: some View {
        deskTitle("What did the teams commit to?")
        DeskCard(title: "PICTURES OR A FILE") {
            Text("A wall, a whiteboard, a screenshot or a PDF. More than one is fine.").font(Theme.callout).foregroundStyle(Theme.ink)
            AddButton(addPhoto: addPhoto, addFile: addFile, waiting: files.count, words: "Add a picture or file")
            ForEach(files.indices, id: \.self) { i in
                HStack { Text(files[i].label).font(Theme.callout).foregroundStyle(Theme.ink); Spacer(); Button("Remove") { files.remove(at: i) }.font(Theme.callout).foregroundStyle(Theme.accentText).frame(minHeight: 44) }
            }
        }
        DeskCard(title: "OR PASTE IT") {
            TextEditor(text: $text).font(Theme.callout).frame(minHeight: 120).scrollContentBackground(.hidden).padding(8)
                .background(RoundedRectangle(cornerRadius: Theme.Radius.control).fill(Theme.surfaceRaised)).accessibilityLabel("The plan in words")
        }
        Button { Task { await read() } } label: {
            HStack(spacing: 8) { if working { ProgressView().tint(Theme.onAccent) }; Text(working ? "Reading it…" : "Read it") }.frame(maxWidth: .infinity)
        }
        .buttonStyle(PrimaryButtonStyle()).disabled(working || (files.isEmpty && text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty))
        Button("Type it instead") { draft = PIPlan(name: "This PI"); editing = Objective(title: "") }.font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.accentText).frame(minHeight: 44)
        Text("What you add, and your project names, go to the AI once to be read. Pictures and files aren't kept. Only add a plan you may share this way; if you're not sure, type a cleaned-up one.")
            .font(Theme.caption).foregroundStyle(Theme.inkSecondary)
        if let problem { Text(problem).font(Theme.callout).foregroundStyle(Theme.warning) }
    }

    @ViewBuilder private var check: some View {
        let pictures = files.filter { $0.mediaType == "image/jpeg" }
        if pictures.isEmpty { list } else { DeskColumns(rightWidth: 420) { picture(pictures) } right: { list } }
    }

    @ViewBuilder private func picture(_ all: [BriefImage]) -> some View {
        let i = min(shown, all.count - 1)
        if let img = PlatformPicture.image(all[i].jpeg) {
            img.resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous)).accessibilityLabel(all[i].label)
        }
        if all.count > 1 { FlowButtons { ForEach(all.indices, id: \.self) { n in Button(all[n].label) { shown = n }.buttonStyle(SmallButtonStyle(primary: n == i)) } } }
    }

    @ViewBuilder private var list: some View {
        if let d = draft {
            DeskCard(title: "THE PI") {
                TextField("Name", text: Binding(get: { d.name }, set: { draft?.name = $0 })).font(Theme.callout).padding(12)
                    .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(Theme.surfaceRaised))
                DatePicker("Starts", selection: Binding(get: { d.start ?? Date() }, set: { draft?.start = $0 }), displayedComponents: .date).font(Theme.callout)
                DatePicker("Ends", selection: Binding(get: { d.end ?? Date().addingTimeInterval(70 * 86_400) }, set: { draft?.end = $0 }), displayedComponents: .date).font(Theme.callout)
                if d.start == nil || d.end == nil { Text("The dates weren't in the plan. Set them, so Jonas knows when it's this PI.").font(Theme.caption).foregroundStyle(Theme.warning) }
            }
            ForEach([true, false], id: \.self) { c in
                let l = d.objectives.filter { $0.committed == c }
                if !l.isEmpty {
                    Text("\(c ? "COMMITTED" : "UNCOMMITTED") · \(l.count)").sectionLabel()
                    ForEach(l) { o in
                        Button { editing = o } label: {
                            HStack(alignment: .firstTextBaseline) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(o.title).font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.ink)
                                    Text([o.team, o.value.map { "Value \($0)" }, o.iteration].compactMap { $0 }.joined(separator: ". ")).font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                                    if let u = o.unsure { Label("Check: \(u)", systemImage: "questionmark.circle").font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.warning) }
                                }
                                .multilineTextAlignment(.leading)
                                Spacer(minLength: 8)
                                Text("Change").font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.accentText)
                            }
                            .glassCard()
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            Button("Add an objective") { editing = Objective(title: "") }.buttonStyle(SmallButtonStyle(primary: false))
            Text("Nothing is used until you say it's right.").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
        }
    }

    private func save() {
        guard var d = draft else { return }
        d.name = d.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "This PI" : d.name
        if d.start == nil, d.end != nil || start == nil { d.start = Calendar.current.startOfDay(for: Date()) }
        if d.end == nil { d.end = (d.start ?? Date()).addingTimeInterval(70 * 86_400) }
        for i in d.objectives.indices { d.objectives[i].unsure = nil }
        store.savePlan(d)
        store.used(Feature.piplan.rawValue)
        dismiss()
    }

    private func addPhoto(_ data: Data) -> Bool {
        guard let jpeg = PhotoStore.scaledJPEG(data) else { return false }
        files.append(BriefImage(label: "Picture \(files.count + 1)", jpeg: jpeg))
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
            let reply = try await client.send(PlanPrompt.request(text: text, files: files, projects: store.products.map(\.name)))
            store.used(Feature.piplan.rawValue, calls: 1, count: 0)
            if let p = PlanPrompt.parse(reply) { draft = p } else { problem = "No objectives could be read from that. Try a closer picture, or paste the words." }
        } catch { problem = ClaudeClient.message(for: error) }
    }
}

private struct ObjectiveEditor: View {
    let objective: Objective
    /// Nil removes it.
    let done: (Objective?) -> Void
    @EnvironmentObject private var store: MeetingStore
    @Environment(\.dismiss) private var dismiss
    @State private var o = Objective(title: "")

    var body: some View {
        NavigationStack {
            Form {
                Section("Objective") { TextField("What the team commits to", text: $o.title, axis: .vertical).lineLimit(1...4) }
                if let u = objective.unsure { Section { Label("Check: \(u)", systemImage: "questionmark.circle").foregroundStyle(Theme.warning) } }
                Section {
                    Toggle("Committed", isOn: $o.committed)
                    Stepper("Business value: \(o.value.map(String.init) ?? "not set")", value: Binding(get: { o.value ?? 0 }, set: { o.value = $0 == 0 ? nil : $0 }), in: 0...100)
                    TextField("Iteration", text: Binding(get: { o.iteration ?? "" }, set: { o.iteration = $0.isEmpty ? nil : $0 }))
                    TextField("Project or team", text: Binding(get: { o.team ?? "" }, set: { o.team = $0.isEmpty ? nil : $0 }))
                    let names = store.products.map(\.name).sorted()
                    if !names.isEmpty { Menu("Use one of your projects") { ForEach(names, id: \.self) { n in Button(n) { o.team = n } } }.foregroundStyle(Theme.accentText) }
                }
                if !objective.title.isEmpty { Section { Button("Remove it", role: .destructive) { done(nil); dismiss() } } }
            }
            .scrollContentBackground(.hidden).screenBackground().font(Theme.body)
            .navigationTitle("Objective").inlineTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Done") { var x = o; x.unsure = nil; done(x); dismiss() }.disabled(o.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) }
            }
        }
        .onAppear { o = objective }
        #if os(macOS)
        .frame(minWidth: 480, minHeight: 420)
        #endif
    }
}

enum PlatformPicture {
    static func image(_ d: Data) -> Image? {
        #if os(iOS)
        return UIImage(data: d).map(Image.init(uiImage:))
        #else
        return NSImage(data: d).map(Image.init(nsImage:))
        #endif
    }
}

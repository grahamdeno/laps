import SwiftUI
import UniformTypeIdentifiers

// The Jira screens on the iPad and Mac desk (0.9). No Jira of its own to maintain: a project view with health and
// milestones, item pages, a short list of advice on Today, Talk it through beside everything, and two files back.

extension MeetingStore {
    /// The status page that goes with a Jira project, by the project's name or key.
    func pageName(forJira project: String) -> String? {
        let names = Set(jira.items.filter { $0.project == project }.compactMap(\.projectName).map(MeetingLibrary.key) + [MeetingLibrary.key(project)])
        return projects.first { p in names.contains(MeetingLibrary.key(p.name)) || p.aliases.contains { names.contains(MeetingLibrary.key($0)) } }?.name
    }

    /// The Jira project that goes with a status page.
    func jiraProject(forPage name: String) -> String? {
        let page = project(named: name)
        let names = Set(([name] + (page?.aliases ?? [])).map(MeetingLibrary.key))
        return jira.projects.first { p in
            names.contains(MeetingLibrary.key(p)) || jira.items.contains { $0.project == p && names.contains(MeetingLibrary.key($0.projectName ?? "")) }
        }
    }
}

extension MeetingStore {
    /// Dates said in meetings for Jira items the status pages link to.
    func jiraHeardDates() -> [String: Date] {
        var out: [String: Date] = [:]
        for page in projects {
            // Only this page's own Jira project (Fable review: a match across projects gave false "meeting said").
            let cands = JiraMilestones.dated(jiraItems(forPage: page.name))
            guard !cands.isEmpty else { continue }
            for r in MilestoneOrder.rows(page.open(.milestone)) {
                guard let due = r.due, r.item.reportUses != "jira", let l = JiraMilestones.link(r.item, among: cands) else { continue }
                out[l.item.key] = due
            }
        }
        return out
    }

    /// The date problems as a file to work through in Jira; nil when it can't be written.
    func jiraFixList(_ project: String) -> URL? {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("jira-fix", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let u = dir.appendingPathComponent("Jira date fixes \(project).csv")
        let csv = JiraMilestones.fixListCSV(jira.items.filter { $0.project == project }, heard: jiraHeardDates())
        return (try? Data(csv.utf8).write(to: u, options: [.atomic, .completeFileProtection])) != nil ? u : nil
    }

    /// Brings in a Jira export and says what changed.
    func importJira(from result: Result<URL, Error>) -> String? {
        guard case .success(let url) = result else { return nil }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            let items = try JiraImport.parse(try Data(contentsOf: url))
            let d = importJira(items, source: url.lastPathComponent)
            return "Imported \(items.count) items." + (d.isEmpty ? "" : " Since last time: \(d.added.count) new, \(d.closed.count) closed, \(d.moved.count) moved, \(d.slipped.count) slipped.")
                + (d.landed.isEmpty ? "" : " \(d.landed.count) proposed items are now in Jira.")
        } catch let e as JiraImportError {
            return e.message
        } catch {
            return "Couldn't read that file."
        }
    }
}

/// Runs an advice action. Shared by Today and the Jira screen.
@MainActor
enum JiraActions {
    static func run(_ a: JiraAdvice, _ action: JiraAdvice.Action, store: MeetingStore, chat: JiraChat, push: (DeskRoute) -> Void) {
        switch action {
        case .open(let k):
            push(.jiraItem(k))
        case .linkAll(let keys, let to):
            store.jiraLinkAll(keys, to: to, why: "Only Initiative in the project", snooze: a.id)
            Platform.announce("\(keys.count) changes added")
        case .question(let q, let project):
            if let p = project, let page = store.pageName(forJira: p) {
                store.addQuestion(q, toProject: page)
                Platform.announce("Added to \(page) questions")
            } else {
                Platform.pasteboardString = q
                Platform.announce("Question copied")
            }
            store.jiraSnooze(a.id)
        case .proposeInitiative(let project, _, let name):
            _ = try? store.jiraCreate(project: project, type: "Initiative", summary: name,
                                      description: "Groups epics that have no home on the portfolio Plan. Link them after the import.")
            store.jiraSnooze(a.id)
            Platform.announce("Initiative proposed")
        case .skeleton(let project):
            store.jiraSkeleton(project)
            store.jiraSnooze(a.id)
            Platform.announce("Starting structure proposed")
        case .talk(let prompt, let key):
            if let key { push(.jiraItem(key)) }
            chat.focus = key
            chat.visible = true
            chat.send(prompt, store: store)
        }
    }
}

// MARK: Advice card (Today)

struct JiraAdviceCard: View {
    let push: (DeskRoute) -> Void
    /// Nil when it's already on the Jira page.
    let openJira: (() -> Void)?
    @EnvironmentObject private var store: MeetingStore
    @EnvironmentObject private var chat: JiraChat

    var body: some View {
        let all = JiraAdvisor.advice(store.jira)
        let shown = Array(all.prefix(6))
        DeskCard(title: "JIRA ADVICE · \(shown.count) OF \(all.count)", trailing: openJira.map { go in AnyView(
            Button("Jira ›", action: go).font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.accentText).frame(minHeight: 44)) }) {
            if all.isEmpty {
                Text("Nothing to advise. New advice comes with your next export or meeting.").font(Theme.callout).foregroundStyle(Theme.inkSecondary)
            }
            ForEach(Array(shown.enumerated()), id: \.element.id) { n, a in
                HStack(alignment: .top, spacing: 10) {
                    Text("\(n + 1)").font(Theme.heading()).foregroundStyle(Theme.accentText).frame(minWidth: 22, alignment: .leading)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(a.title).font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.ink)
                        ForEach(a.reasons, id: \.self) { r in
                            Text("• " + r).font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                        }
                        FlowButtons {
                            ForEach(Array(a.actions.enumerated()), id: \.offset) { i, act in
                                Button(act.label) { JiraActions.run(a, act.action, store: store, chat: chat, push: push) }
                                    .buttonStyle(SmallButtonStyle(primary: i == 0))
                            }
                            Button("Not now") { store.jiraSnooze(a.id) }.buttonStyle(SmallButtonStyle(primary: false))
                                .accessibilityHint("Hides this until your next import")
                        }
                    }
                }
                .padding(.vertical, 4)
            }
            if all.count > shown.count { Text("\(all.count - shown.count) more come up as you clear these.").font(Theme.caption).foregroundStyle(Theme.inkSecondary) }
        }
    }
}

/// A 44 pt button for cards.
struct SmallButtonStyle: ButtonStyle {
    var primary: Bool
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.caption.weight(.semibold))
            .foregroundStyle(primary ? Theme.onAccent : Theme.ink)
            .padding(.horizontal, 12)
            .frame(minHeight: 44)
            .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(primary ? Theme.accent : Theme.surfaceRaised))
            .opacity(!isEnabled ? 0.4 : configuration.isPressed ? 0.7 : 1)
    }
}

// MARK: Jira overview

struct DeskJiraView: View {
    let push: (DeskRoute) -> Void
    var initialProject: String = ""
    @EnvironmentObject private var store: MeetingStore
    @EnvironmentObject private var chat: JiraChat
    @State private var project = ""
    @State private var importing = false
    @State private var importNote: String?
    @State private var addingProject = false
    @State private var newProject = ""

    var body: some View {
        let b = store.jira
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .bottom, spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Jira").font(Theme.title()).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
                        Text(b.importedAt.map { "\(b.items.filter { !$0.proposed }.count) items · imported \($0.formatted(.relative(presentation: .named)))\(b.source.map { " from \($0)" } ?? "")" }
                             ?? "Bring in a Jira export to get advice.")
                            .font(Theme.callout).foregroundStyle(Theme.inkSecondary)
                    }
                    Spacer()
                    Button { importing = true } label: { Label("Import export", systemImage: "square.and.arrow.down") }
                        .buttonStyle(SmallButtonStyle(primary: b.isEmpty))
                    Button { push(.jiraSend) } label: { Text("Send to Jira · \(b.changes.count)") }
                        .buttonStyle(SmallButtonStyle(primary: !b.changes.isEmpty)).disabled(b.changes.isEmpty)
                    Button { chat.focus = nil; chat.visible = true } label: { Label("Talk it through", systemImage: "bubble.left.and.bubble.right") }
                        .buttonStyle(SmallButtonStyle(primary: false))
                }
                if let note = importNote { Text(note).font(Theme.callout).foregroundStyle(Theme.ink).glassCard() }
                if b.isEmpty { emptyState } else { content(b) }
            }
            .padding(24)
        }
        .screenBackground()
        .navigationTitle("Jira")
        .inlineTitle()
        .onAppear {
            chat.focus = nil
            if project.isEmpty { project = initialProject.isEmpty ? (b.projects.first ?? "") : initialProject }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.html, .commaSeparatedText, .plainText, .data]) { result in
            if let note = store.importJira(from: result) { importNote = note }
            if project.isEmpty { project = store.jira.projects.first ?? "" }
        }
        .alert("Project with no items yet", isPresented: $addingProject) {
            TextField("Jira project key", text: $newProject)
            Button("Add") { store.jiraSetEmptyProjects(store.jira.emptyProjects + [newProject]); newProject = "" }
            Button("Cancel", role: .cancel) { newProject = "" }
        } message: { Text("The app suggests a starting structure for it.") }
    }

    private var emptyState: some View {
        DeskCard(title: "HOW TO EXPORT") {
            Text("In Jira, search with this query, then Export › Word or Export › CSV (All fields).").font(Theme.callout).foregroundStyle(Theme.ink)
            Text(JiraExport.jql([])).font(Theme.caption).foregroundStyle(Theme.inkSecondary).textSelection(.enabled)
            Text("Put your project keys in place of KEY1, KEY2. Nothing is sent anywhere by importing.").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
            Button { addingProject = true } label: { Label("A project with no items yet", systemImage: "plus") }
                .buttonStyle(SmallButtonStyle(primary: false))
        }
    }

    @ViewBuilder private func content(_ b: JiraBook) -> some View {
        JiraSinceLast(book: b)
        FlowButtons {
            ForEach(b.projects, id: \.self) { p in
                Button(p) { project = p }.buttonStyle(SmallButtonStyle(primary: p == project))
            }
            Button { addingProject = true } label: { Label("Project", systemImage: "plus") }.buttonStyle(SmallButtonStyle(primary: false))
        }
        DeskColumns(rightWidth: 360) {
            JiraInitiatives(project: project, push: push)
            DeskCard(title: "HEALTH · \(project)") { JiraHealth(book: b, project: project) }
        } right: {
            milestones(b)
            DeskCard(title: "EXPORT QUERY") {
                Text(JiraExport.jql(b.projects)).font(Theme.caption).foregroundStyle(Theme.inkSecondary).textSelection(.enabled)
                Button("Copy") { Platform.pasteboardString = JiraExport.jql(b.projects); Platform.announce("Copied") }
                    .buttonStyle(SmallButtonStyle(primary: false))
            }
        }
    }

    private func milestones(_ b: JiraBook) -> some View {
        JiraMilestonesCard(project: project, push: push)
    }
}

struct JiraSinceLast: View {
    let book: JiraBook
    var body: some View {
        if let d = book.lastDiff, !d.isEmpty {
            DeskCard(title: "SINCE THE IMPORT BEFORE") {
                diffLine("New", d.added); diffLine("Closed", d.closed); diffLine("Moved to another parent", d.moved)
                diffLine("Target date later", d.slipped); diffLine("No longer in the export", d.gone)
            }
        }
    }

    private func diffLine(_ label: String, _ keys: [String]) -> some View {
        Group {
            if !keys.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(label) · \(keys.count)").font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.ink)
                    Text(keys.prefix(12).joined(separator: ", ") + (keys.count > 12 ? "…" : "")).font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                }
            }
        }
    }
}

/// Every initiative with how far along it is, and epics that have none.
struct JiraInitiatives: View {
    let project: String
    let push: (DeskRoute) -> Void
    @EnvironmentObject private var store: MeetingStore

    var body: some View {
        let b = store.jira
        let inis = b.items.filter { $0.project == project && $0.isInitiative }
        let started = inis.filter { b.rollup($0.key).total > 0 }
        let notStarted = inis.filter { b.rollup($0.key).total == 0 }
        let loose = b.items.filter { $0.project == project && $0.isEpic && $0.parent == nil && !$0.isDone }
        return DeskCard(title: "INITIATIVES") {
            if inis.isEmpty && loose.isEmpty {
                Text("No items in \(project) yet. Today has a proposed starting structure.").font(Theme.callout).foregroundStyle(Theme.inkSecondary)
            }
            ForEach(started) { i in
                let r = b.rollup(i.key)
                Button { push(.jiraItem(i.key)) } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack { Text(i.summary).font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.ink); i.keyText.font(Theme.caption).foregroundStyle(Theme.inkSecondary); Spacer() }
                        ProgressView(value: Double(r.done), total: Double(max(r.total, 1))).tint(Theme.line)
                        Text("\(r.done) of \(r.total) done").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                    }
                    .frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(i.summary), \(r.done) of \(r.total) done")
            }
            if !notStarted.isEmpty { keyRow("\(notStarted.count) not broken down yet", notStarted.map(\.key), warn: false) }
            if !loose.isEmpty { keyRow("\(loose.count) epic\(loose.count == 1 ? "" : "s") with no Initiative", loose.map(\.key), warn: true) }
        }
    }

    private func keyRow(_ title: String, _ keys: [String], warn: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(Theme.caption.weight(.bold)).foregroundStyle(warn ? Theme.warning : Theme.inkSecondary)
            FlowButtons {
                ForEach(keys.prefix(16), id: \.self) { k in
                    Button { push(.jiraItem(k)) } label: { store.jira.keyText(k) }.buttonStyle(SmallButtonStyle(primary: false))
                }
            }
        }
    }
}

struct JiraHealth: View {
    let book: JiraBook
    let project: String
    var body: some View {
        let its = book.items.filter { $0.project == project && !$0.proposed }
        let epics = its.filter(\.isEpic), work = its.filter(\.isWork)
        let sprint = work.filter { $0.sprint != nil }
        VStack(alignment: .leading, spacing: 6) {
            line("Epics under an Initiative", epics.filter { $0.parent != nil }.count, epics.count)
            line("Stories under an epic", work.filter { $0.parent != nil }.count, work.count)
            line("Sprint stories with ACs", sprint.filter { !$0.acceptance.isEmpty }.count, sprint.count)
            line("Items with an owner", its.filter { $0.assignee != nil }.count, its.count)
        }
    }
    private func line(_ t: String, _ a: Int, _ b: Int) -> some View {
        HStack {
            Text(t).font(Theme.callout).foregroundStyle(Theme.ink)
            Spacer()
            Text(b == 0 ? "none" : "\(a) of \(b) · \(Int((100 * Double(a) / Double(b)).rounded()))%")
                .font(Theme.caption.weight(.bold)).foregroundStyle(b > 0 && Double(a) / Double(b) < 0.5 ? Theme.warning : Theme.inkSecondary)
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: Item

struct JiraItemView: View {
    let key: String
    let push: (DeskRoute) -> Void
    @EnvironmentObject private var store: MeetingStore
    @EnvironmentObject private var chat: JiraChat
    @State private var drafts: [String: String] = [:]
    @State private var drafting = false
    @State private var draftError: String?

    var body: some View {
        let b = store.jira
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let it = b.item(key) {
                    header(it, b)
                    if it.isEpic { stories(it, b) }
                    if it.isInitiative { epics(it, b) }
                    if !it.proposed { JiraHeardCard(item: it, open: { push(.meeting($0)) }) }
                } else {
                    Text("\(key) isn't in the export any more.").foregroundStyle(Theme.inkSecondary)
                }
            }
            .padding(24)
            .frame(maxWidth: 820, alignment: .leading)
        }
        .screenBackground()
        .navigationTitle(key)
        .inlineTitle()
        .onAppear { chat.focus = key }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { chat.focus = key; chat.visible = true } label: { Label("Talk it through", systemImage: "bubble.left.and.bubble.right") }
            }
        }
    }

    private func header(_ it: JiraItem, _ b: JiraBook) -> some View {
        DeskCard(title: "\(it.type.uppercased()) · \(it.status.uppercased())\(it.sprint.map { " · " + $0.uppercased() } ?? "")",
                 trailing: AnyView(it.keyText.font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.ink))) {
            Text(it.summary).font(Theme.title()).foregroundStyle(Theme.ink).textSelection(.enabled)
            FlowButtons {
                Text(it.components.isEmpty ? "No component" : it.components.joined(separator: ", ")).font(Theme.caption.weight(.bold))
                    .foregroundStyle(it.components.isEmpty ? Theme.warning : Theme.inkSecondary)
                Text(it.assignee ?? "No owner").font(Theme.caption.weight(.bold)).foregroundStyle(it.assignee == nil ? Theme.warning : Theme.inkSecondary)
                if it.proposed { Text("Proposed").font(Theme.caption.weight(.bold)).foregroundStyle(Theme.accentText) }
            }
            if let p = it.parent, let parent = b.item(p) {
                Button { push(.jiraItem(p)) } label: { Text("Under \(p) · \(parent.summary)").font(Theme.callout).foregroundStyle(Theme.accentText).multilineTextAlignment(.leading) }
                    .buttonStyle(.plain).frame(minHeight: 44)
            } else if !it.isInitiative {
                Text("No parent").font(Theme.callout).foregroundStyle(Theme.warning)
            }
            Text(it.description.isEmpty ? "No description." : it.description).font(Theme.callout)
                .foregroundStyle(it.description.isEmpty ? Theme.inkSecondary : Theme.ink).textSelection(.enabled)
            if !it.links.isEmpty {
                FlowButtons {
                    ForEach(Array(it.links.enumerated()), id: \.offset) { _, l in
                        Button { push(.jiraItem(l.key)) } label: { Text("\(l.relation) ") + b.keyText(l.key) }.buttonStyle(SmallButtonStyle(primary: false))
                    }
                }
            }
            if it.isWork {
                Text("ACCEPTANCE CRITERIA").sectionLabel()
                if it.acceptance.isEmpty {
                    Text("None yet.").font(Theme.callout).foregroundStyle(Theme.inkSecondary)
                } else {
                    ForEach(Array(it.acceptanceLines.enumerated()), id: \.offset) { _, l in
                        Text("• " + l).font(Theme.callout).foregroundStyle(Theme.ink)
                    }
                    if it.acceptanceReadsAsTasks {
                        Text("These read as tasks. Acceptance criteria usually say what is true when it's done.").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                    }
                }
            }
            if it.proposed, let c = b.changes.first(where: { $0.kind == .create && $0.key == it.key }) {
                Button("Take back this proposal") { store.jiraUndoChange(c.id) }.buttonStyle(SmallButtonStyle(primary: false))
            }
        }
    }

    private func stories(_ epic: JiraItem, _ b: JiraBook) -> some View {
        let kids = b.children(of: epic.key)
        let noAc = kids.filter { $0.isWork && $0.acceptance.isEmpty }
        return DeskCard(title: "STORIES · \(kids.count)\(noAc.isEmpty ? "" : " · \(noAc.count) WITHOUT ACS")") {
            if kids.isEmpty {
                Text("No stories yet. Ask the team for a first story rather than writing it for them.").font(Theme.callout).foregroundStyle(Theme.inkSecondary)
                FlowButtons {
                    Button("Suggest one in Talk it through") {
                        chat.focus = epic.key; chat.visible = true
                        chat.send("Suggest a first story for \(epic.key), generic, for the team to detail.", store: store)
                    }.buttonStyle(SmallButtonStyle(primary: false))
                }
            }
            if !noAc.isEmpty {
                FlowButtons {
                    Button(drafting ? "Drafting…" : "Draft ACs for \(noAc.count)") { draft(epic, noAc, b) }
                        .buttonStyle(SmallButtonStyle(primary: true)).disabled(drafting)
                    if !drafts.isEmpty {
                        Button("Add all reviewed") {
                            for (k, v) in drafts { try? store.jiraUpdate(k, ["Acceptance Criteria": v], why: "Drafted ACs") }
                            drafts = [:]
                            Platform.announce("All added to the change list")
                        }.buttonStyle(SmallButtonStyle(primary: false))
                    }
                }
            }
            if let e = draftError { Text(e).font(Theme.caption).foregroundStyle(Theme.warning) }
            ForEach(kids) { k in
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Button { push(.jiraItem(k.key)) } label: { k.keyText }.font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.accentText).frame(minHeight: 44)
                        Text(k.summary).font(Theme.callout).foregroundStyle(Theme.ink)
                        Spacer(minLength: 4)
                        if let c = k.components.first, c != epic.components.first { Text(c).font(Theme.caption.weight(.bold)).foregroundStyle(Theme.accentText) }
                        Text(k.acceptance.isEmpty ? "No ACs" : "Has ACs").font(Theme.caption.weight(.bold))
                            .foregroundStyle(k.acceptance.isEmpty ? Theme.warning : Theme.inkSecondary)
                    }
                    if let d = drafts[k.key] {
                        Text("PROPOSED · OUTCOME ONLY, THE TEAM ADDS THE TECHNICAL DETAIL").sectionLabel()
                        TextEditor(text: Binding(get: { drafts[k.key] ?? d }, set: { drafts[k.key] = $0 }))
                            .font(Theme.callout).frame(minHeight: 100).scrollContentBackground(.hidden)
                            .padding(8).background(RoundedRectangle(cornerRadius: Theme.Radius.control).fill(Theme.surfaceRaised))
                            .accessibilityLabel("Proposed acceptance criteria for \(k.key)")
                        FlowButtons {
                            Button("Add to the change list") {
                                try? store.jiraUpdate(k.key, ["Acceptance Criteria": drafts[k.key] ?? d], why: "Drafted ACs")
                                drafts[k.key] = nil
                            }.buttonStyle(SmallButtonStyle(primary: true))
                            Button("Not now") { drafts[k.key] = nil }.buttonStyle(SmallButtonStyle(primary: false))
                        }
                    }
                }
            }
            Text("\u{201C}The team checked it and recorded how\u{201D} belongs once in the team's Definition of Done, not in each story.")
                .font(Theme.caption).foregroundStyle(Theme.inkSecondary)
        }
    }

    private func epics(_ ini: JiraItem, _ b: JiraBook) -> some View {
        let kids = b.children(of: ini.key)
        return DeskCard(title: "EPICS · \(kids.count)") {
            ForEach(kids) { e in
                Button { push(.jiraItem(e.key)) } label: {
                    HStack {
                        e.keyText.font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.accentText)
                        Text(e.summary).font(Theme.callout).foregroundStyle(Theme.ink).multilineTextAlignment(.leading)
                        Spacer()
                        Text("\(b.children(of: e.key).count) items").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                    }
                    .frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            FlowButtons {
                Button("Suggest missing epics in Talk it through") {
                    chat.focus = ini.key; chat.visible = true
                    chat.send("Which epics is \(ini.key) missing, based on its description? Keep them generic.", store: store)
                }.buttonStyle(SmallButtonStyle(primary: false))
            }
        }
    }

    private func draft(_ epic: JiraItem, _ stories: [JiraItem], _ b: JiraBook) {
        guard let client = ClaudeClient.current() else { draftError = ClaudeError.noKey.userMessage; return }
        let style = b.items.filter { !$0.acceptance.isEmpty }.flatMap(\.acceptanceLines)
        let request = JiraPrompt.draftACs(epic: epic, stories: stories, style: style)
        drafting = true
        draftError = nil
        Task {
            do {
                let found = JiraPrompt.parseDrafts(try await client.send(request))
                for (k, lines) in found where stories.contains(where: { $0.key == k }) {
                    drafts[k] = lines.map { "[ ] " + $0 }.joined(separator: "\n")
                }
                if found.isEmpty { draftError = "Claude's reply couldn't be read. Try again." }
            } catch {
                draftError = ClaudeClient.message(for: error)
            }
            drafting = false
        }
    }
}

// MARK: Send to Jira

struct JiraSendView: View {
    let push: (DeskRoute) -> Void
    @EnvironmentObject private var store: MeetingStore
    @State private var createURL: URL?
    @State private var changeURL: URL?

    var body: some View {
        let b = store.jira
        let creates = b.changes.filter { $0.kind == .create }.compactMap { b.item($0.key) }
        let others = b.changes.filter { $0.kind != .create }
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Send to Jira").font(Theme.title()).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
                    Text("Import creates new items. Changes to existing items are a checklist, or a Bulk Change in Jira. Nothing reaches Jira until you import or change it there.")
                        .font(Theme.callout).foregroundStyle(Theme.inkSecondary)
                }
                DeskColumns(rightWidth: 380) {
                    DeskCard(title: "NEW ITEMS · \(creates.count) · IMPORT FILE") {
                        if creates.isEmpty { Text("None yet.").font(Theme.callout).foregroundStyle(Theme.inkSecondary) }
                        ForEach(creates) { c in
                            HStack(alignment: .top) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("\(c.type) · \(c.project)").font(Theme.caption.weight(.bold)).foregroundStyle(Theme.accentText)
                                    Button(c.summary) { push(.jiraItem(c.key)) }.font(Theme.callout).foregroundStyle(Theme.ink).multilineTextAlignment(.leading)
                                    Text([c.components.first, c.parent.map { "under " + $0 }].compactMap { $0 }.joined(separator: " · ")).font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                                }
                                Spacer()
                                if let ch = b.changes.first(where: { $0.kind == .create && $0.key == c.key }) {
                                    Button("Remove") { store.jiraUndoChange(ch.id) }.buttonStyle(SmallButtonStyle(primary: false))
                                }
                            }
                        }
                        if let u = createURL, !creates.isEmpty {
                            ShareLink(item: u) { Label("Import file", systemImage: "square.and.arrow.up") }.buttonStyle(SmallButtonStyle(primary: true))
                            Text("Initiatives first, then Epics, then Stories. A new Initiative can't be a Parent Link until it exists in Jira: import once, then link its epics.")
                                .font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                        }
                    }
                } right: {
                    DeskCard(title: "CHANGES TO EXISTING ITEMS · \(others.count) · CHECKLIST") {
                        if others.isEmpty { Text("None yet.").font(Theme.callout).foregroundStyle(Theme.inkSecondary) }
                        ForEach(others) { c in
                            HStack(alignment: .top) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Button { push(.jiraItem(c.key)) } label: { b.keyText(c.key) + Text(" · \(c.field)") }.font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.accentText)
                                    Text(String(c.to.prefix(160))).font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                                }
                                Spacer()
                                Button("Undo") { store.jiraUndoChange(c.id) }.buttonStyle(SmallButtonStyle(primary: false))
                            }
                        }
                        if let u = changeURL, !others.isEmpty {
                            ShareLink(item: u) { Label("Checklist", systemImage: "square.and.arrow.up") }.buttonStyle(SmallButtonStyle(primary: true))
                        }
                    }
                }
            }
            .padding(24)
        }
        .screenBackground()
        .navigationTitle("Send to Jira")
        .inlineTitle()
        .onAppear(perform: write)
        .onChange(of: store.jira) { _, _ in write() }
        .onDisappear {
            // Jira text doesn't linger in the temporary folder.
            for u in [createURL, changeURL].compactMap({ $0 }) { try? FileManager.default.removeItem(at: u) }
        }
    }

    /// The two files, written fresh to a temporary folder for sharing.
    private func write() {
        let dir = FileManager.default.temporaryDirectory
        let c = dir.appendingPathComponent("laps-jira-import.csv")
        let k = dir.appendingPathComponent("laps-jira-changes.csv")
        try? Data(JiraExport.createCSV(store.jira).utf8).write(to: c, options: [.atomic, .completeFileProtection])
        try? Data(JiraExport.changeCSV(store.jira).utf8).write(to: k, options: [.atomic, .completeFileProtection])
        createURL = c
        changeURL = k
    }
}

// MARK: Talk it through

struct JiraChatPanel: View {
    @EnvironmentObject private var store: MeetingStore
    @EnvironmentObject private var chat: JiraChat
    @State private var text = ""

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Talk it through").font(Theme.heading()).foregroundStyle(Theme.ink)
                    Text(chat.focus.map { "About \($0)" } ?? "About what's on screen").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                }
                Spacer()
                Button("New") { chat.reset() }.buttonStyle(SmallButtonStyle(primary: false)).disabled(chat.busy)
            }
            .padding(12)
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        if chat.lines.isEmpty {
                            Text("Ask about anything on screen. I recommend with reasons, and every change waits for your tap. Nothing reaches Jira until you import.")
                                .font(Theme.callout).foregroundStyle(Theme.inkSecondary)
                        }
                        ForEach(chat.lines) { l in
                            Text(l.text)
                                .font(isReceipt(l) ? Theme.caption.weight(.semibold) : Theme.callout)
                                .foregroundStyle(tint(l))
                                .textSelection(.enabled)
                                .padding(isReceipt(l) ? 0 : 10)
                                .background(RoundedRectangle(cornerRadius: Theme.Radius.control).fill(l.role == .user ? Theme.accent : l.role == .claude ? Theme.surfaceRaised : Color.clear))
                                .frame(maxWidth: .infinity, alignment: l.role == .user ? .trailing : .leading)
                                .id(l.id)
                        }
                        if let w = chat.waiting { waitingCard(w).id("waiting") }
                        else if chat.busy { ProgressView().tint(Theme.accentText).id("busy") }
                    }
                    .padding(12)
                }
                .onChange(of: chat.lines.count) { _, _ in
                    if let id = chat.lines.last?.id { withAnimation { proxy.scrollTo(id, anchor: .bottom) } }
                }
                .onChange(of: chat.waiting) { _, w in if w != nil { withAnimation { proxy.scrollTo("waiting", anchor: .bottom) } } }
            }
            chips
            HStack(spacing: 8) {
                TextField("Ask, or say what to change", text: $text, axis: .vertical)
                    .lineLimit(1...5)
                    .padding(10)
                    .background(RoundedRectangle(cornerRadius: Theme.Radius.control).fill(Theme.surfaceRaised))
                    .onSubmit(send)
                Button(action: send) {
                    Image(systemName: "arrow.up").font(Theme.iconLarge).foregroundStyle(Theme.onAccent)
                        .frame(width: 44, height: 44).background(Circle().fill(Theme.accent))
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.return, modifiers: .command)
                .disabled((chat.busy && chat.waiting == nil) || text.trimmingCharacters(in: .whitespaces).isEmpty)
                .accessibilityLabel("Send")
            }
            .padding(12)
            Text("Your messages and the Jira items involved go to the AI.").font(Theme.caption2).foregroundStyle(Theme.inkFaint).padding(.bottom, 8)
        }
        .background(Theme.surface)
    }

    private func isReceipt(_ l: JiraChat.Line) -> Bool { l.role == .done || l.role == .notSaved }

    private func tint(_ l: JiraChat.Line) -> Color {
        switch l.role {
        case .user: return Theme.onAccent
        case .claude: return Theme.ink
        case .done: return Theme.live
        case .notSaved: return Theme.warning
        }
    }

    /// The change, exactly as it will be made, waiting for a tap (0.9.6).
    private func waitingCard(_ w: JiraChat.Waiting) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 4) {
                Text(w.title).font(Theme.heading()).foregroundStyle(Theme.ink)
                ForEach(Array(w.lines.enumerated()), id: \.offset) { _, l in
                    Text(l).font(Theme.callout).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
                }
            }
            .accessibilityElement(children: .combine)
            FlowButtons {
                Button(w.button) { chat.decide(true) }.buttonStyle(PrimaryButtonStyle())
                Button("No") { chat.decide(false) }.buttonStyle(SecondaryButtonStyle())
            }
            Text("Tap to confirm. Typing a message leaves it unchanged.").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(Theme.surfaceRaised))
    }

    private var chips: some View {
        let k = chat.focus
        let list = k.map { ["Is \($0) set up right?", "Should \($0) have a different component?", "Draft ACs for \($0)"] }
            ?? ["What should I fix first?", "Which epics need an Initiative?"]
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(list, id: \.self) { c in
                    Button(c) { chat.send(c, store: store) }.buttonStyle(SmallButtonStyle(primary: false)).disabled(chat.busy)
                }
            }
            .padding(.horizontal, 12)
        }
    }

    private func send() {
        let t = text
        text = ""
        chat.send(t, store: store)
    }
}

// MARK: Meeting against Jira

/// On a meeting's page: what was said that has no home in Jira, sorted into work, decisions and actions.
struct JiraMeetingCheck: View {
    let meeting: Meeting
    @EnvironmentObject private var store: MeetingStore
    @State private var gaps: [JiraPrompt.Gap]?
    @State private var working = false
    @State private var error: String?
    @State private var done: Set<UUID> = []

    var body: some View {
        if !store.jira.isEmpty, meeting.summary != nil {
            VStack(alignment: .leading, spacing: 8) {
                Text("JIRA").sectionLabel()
                // Items this meeting talked about, matched on the device (0.9.5).
                let heard = JiraMentions.items(in: meeting, book: store.jira, pageFor: { store.pageName(forJira: $0) })
                if !heard.isEmpty {
                    ForEach(heard) { h in
                        ((h.item.keyText + Text(" ")).font(Theme.callout.weight(.semibold)).foregroundColor(Theme.accentText)
                            + Text(h.item.summary).font(Theme.callout).foregroundColor(Theme.ink)
                            + Text(h.exact ? "" : " · likely").font(Theme.caption).foregroundColor(Theme.inkSecondary))
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    Text("Talked about here, matched on this \(Platform.deviceWord).").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                }
                if let gaps {
                    if gaps.isEmpty { Text("Everything said here has a home in Jira.").font(Theme.callout).foregroundStyle(Theme.inkSecondary) }
                    ForEach(gaps) { g in row(g) }
                } else {
                    Button(working ? "Checking…" : "Check this meeting against Jira") { check() }
                        .buttonStyle(SmallButtonStyle(primary: false)).disabled(working)
                    Text("The summary and your Jira Initiatives and Epics go to the AI.").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                }
                if let error { Text(error).font(Theme.caption).foregroundStyle(Theme.warning) }
            }
            .glassCard()
        }
    }

    private func row(_ g: JiraPrompt.Gap) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("\(g.kind.rawValue.uppercased())\(g.kind == .work ? " · \(g.type)\(g.project.map { " in " + $0 } ?? "")" : "")").sectionLabel()
            Text(g.text).font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.ink)
            if !g.why.isEmpty { Text(g.why).font(Theme.caption).foregroundStyle(Theme.inkSecondary) }
            if done.contains(g.id) {
                Text("Added").font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.live)
            } else {
                FlowButtons {
                    switch g.kind {
                    case .work:
                        Button("Add to Jira export") { addWork(g) }.buttonStyle(SmallButtonStyle(primary: true))
                    case .decision:
                        Button("Add to my questions") { addQuestion(g) }.buttonStyle(SmallButtonStyle(primary: true))
                    case .action:
                        Button("Add to my actions") { store.addAction(g.text, to: meeting.id); done.insert(g.id) }.buttonStyle(SmallButtonStyle(primary: true))
                    }
                    Button("Not now") { gaps?.removeAll { $0.id == g.id } }.buttonStyle(SmallButtonStyle(primary: false))
                }
            }
        }
        .padding(.vertical, 4)
    }

    private func addWork(_ g: JiraPrompt.Gap) {
        let project = g.project.flatMap { p in store.jira.projects.first { $0 == p } } ?? store.jira.projects.first ?? "NEW"
        let parent = g.parent.flatMap { store.jira.item($0)?.key }
        let type = ["Initiative", "Epic", "Story", "Task", "Milestone"].first { $0.lowercased() == g.type.lowercased() } ?? "Story"
        _ = try? store.jiraCreate(project: project, type: type, summary: g.text, description: "From \(meeting.title).", parent: parent)
        done.insert(g.id)
    }

    private func addQuestion(_ g: JiraPrompt.Gap) {
        if let page = MeetingLibrary.projects(of: meeting).first, store.project(named: page) != nil {
            store.addQuestion(g.text, toProject: page)
        } else {
            Platform.pasteboardString = g.text
        }
        done.insert(g.id)
    }

    private func check() {
        guard let client = ClaudeClient.current() else { error = ClaudeError.noKey.userMessage; return }
        guard let request = JiraPrompt.checkMeeting(meeting, book: store.jira) else { error = "This meeting has no summary yet."; return }
        working = true
        error = nil
        Task {
            do { gaps = JiraPrompt.parseGaps(try await client.send(request)) } catch { self.error = ClaudeClient.message(for: error) }
            working = false
        }
    }
}

/// Jira's milestones grouped by when (Late, Next 2 weeks, Next 3 months, Later), with date problems flagged and a
/// fix list to clean up Jira in one pass, or as a roadmap by initiative (0.9.3).
struct JiraMilestonesCard: View {
    let project: String
    let push: (DeskRoute) -> Void
    /// Only the dates, soonest first (0.15): the roadmap and the fix list have their own places.
    var listOnly = false
    @EnvironmentObject private var store: MeetingStore
    @State private var roadmap = false
    @State private var showAll: Set<String> = []
    @State private var fixURL: URL?

    var body: some View {
        let all = store.jira.items
        let mine = all.filter { $0.project == project }
        let ms = JiraMilestones.dated(mine)
        let heard = store.jiraHeardDates()
        let problems: Int = ms.reduce(0) { total, m in total + JiraMilestones.problems(m, among: mine, heard: heard[m.key]).count }
        let late = ms.filter { JiraMilestones.group($0) == .late }.count
        let heading: String = "MILESTONES · \(late) LATE" + (problems > 0 ? " · \(problems) DATE PROBLEMS" : "")
        DeskCard(title: heading) {
            if !listOnly { HStack(spacing: 6) {
                Picker("View", selection: $roadmap) {
                    Text("List").tag(false)
                    Text("Roadmap").tag(true)
                }
                .pickerStyle(.segmented)
                .fixedSize()
                Spacer()
                if problems > 0 {
                    if let u = fixURL {
                        ShareLink(item: u) { Label("Fix list (\(problems))", systemImage: "square.and.arrow.up") }
                            .buttonStyle(SmallButtonStyle(primary: true))
                    } else {
                        Button("Make fix list") { fixURL = store.jiraFixList(project) }.buttonStyle(SmallButtonStyle(primary: false))
                    }
                }
            } }
            if ms.isEmpty { Text("No dated milestones, epics or initiatives.").font(Theme.callout).foregroundStyle(Theme.inkSecondary) }
            if roadmap, !listOnly {
                JiraRoadmap(items: ms, all: all, push: push)
            } else {
                ForEach(JiraMilestones.Group.allCases.filter { $0 != .done }) { g in
                    let items = ms.filter { JiraMilestones.group($0) == g }.sorted { $0.targetEnd! < $1.targetEnd! }
                    if !items.isEmpty { group(g, items, all: mine, heard: heard) }
                }
            }
        }
        .onChange(of: store.jira.items) { _, _ in fixURL = nil }
    }

    @ViewBuilder private func group(_ g: JiraMilestones.Group, _ items: [JiraItem], all: [JiraItem], heard: [String: Date]) -> some View {
        let open = showAll.contains(g.rawValue)
        let shown = open || items.count <= 6 ? items : Array(items.prefix(5))
        let cluster = Dictionary(grouping: items, by: { Calendar.current.startOfDay(for: $0.targetEnd!) }).values.map(\.count).max() ?? 0
        HStack(spacing: 8) {
            Text("\(g.rawValue.uppercased()) · \(items.count)").font(Theme.caption.weight(.bold))
                .foregroundStyle(g == .late ? Theme.warning : Theme.inkSecondary)
            if g == .late, items.allSatisfy(JiraMilestones.notStarted) { Text("all not started").font(Theme.caption).foregroundStyle(Theme.inkSecondary) }
            if cluster >= 4 { flag("\(cluster) share one date: placeholder?") }
        }
        .padding(.top, 6)
        ForEach(shown) { m in
            Button { push(.jiraItem(m.key)) } label: {
                HStack(alignment: .top, spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(m.summary).font(Theme.callout).foregroundStyle(Theme.ink).multilineTextAlignment(.leading)
                        (m.keyText + Text(" · " + [m.status, m.assignee ?? "No owner"].joined(separator: " · ")))
                            .font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                        let ps = JiraMilestones.problems(m, among: all, heard: heard[m.key]).filter {
                            if case .cluster = $0 { return false } else { return true }
                        }
                        if !ps.isEmpty { HStack(spacing: 4) { ForEach(ps.indices, id: \.self) { flag(ps[$0].words) } } }
                    }
                    Spacer(minLength: 6)
                    let isLate = g == .late
                    Text((isLate ? "Late · " : "") + m.targetEnd!.formatted(.dateTime.month(.abbreviated).day()))
                        .font(Theme.caption.weight(.bold)).foregroundStyle(isLate ? Theme.warning : Theme.inkSecondary)
                }
                .frame(minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        if items.count > shown.count || open {
            Button(open ? "Show fewer" : "Show all \(items.count)") {
                if open { showAll.remove(g.rawValue) } else { showAll.insert(g.rawValue) }
            }
            .buttonStyle(SmallButtonStyle(primary: false))
        }
    }

    private func flag(_ t: String) -> some View {
        Text(t).font(Theme.caption2.weight(.bold)).foregroundStyle(Theme.ink)
            .padding(.horizontal, 7).padding(.vertical, 2)
            .background(Capsule().fill(Theme.riskYellow.opacity(0.3)))
    }
}

/// Months across, one row per initiative, each epic or milestone at its target end: solid when committed, outlined
/// when not, red when late, a yellow ring when its date has a problem. Tap one for the item.
struct JiraRoadmap: View {
    let items: [JiraItem]
    let all: [JiraItem]
    let push: (DeskRoute) -> Void

    var body: some View {
        let now = Date()
        let cal = Calendar.current
        // From a month back at most, so one old item doesn't push the window into the past (Fable review).
        let earliest = min(items.compactMap(\.targetEnd).min() ?? now, now)
        let floor = cal.date(byAdding: .month, value: -1, to: now)!
        let start = cal.date(from: cal.dateComponents([.year, .month], from: max(earliest, floor)))!
        let end = cal.date(byAdding: .month, value: 5, to: start)!
        let span = end.timeIntervalSince(start)
        let lanes = Dictionary(grouping: items.filter { ($0.targetEnd ?? .distantFuture) < end }) { it in
            it.parent.flatMap { p in all.first { $0.key == p }?.summary } ?? (it.isInitiative ? it.summary : "No initiative")
        }.sorted { $0.key < $1.key }
        VStack(alignment: .leading, spacing: 0) {
            GeometryReader { geo in
                let w = geo.size.width - 170
                ZStack(alignment: .topLeading) {
                    ForEach(0..<5, id: \.self) { m in
                        let d = cal.date(byAdding: .month, value: m, to: start)!
                        Text(d.formatted(.dateTime.month(.abbreviated))).font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.ink)
                            .offset(x: 170 + w * CGFloat(d.timeIntervalSince(start) / span))
                    }
                    Rectangle().fill(Theme.line).frame(width: 2, height: 22)
                        .offset(x: 170 + w * CGFloat(now.timeIntervalSince(start) / span))
                }
            }
            .frame(height: 24)
            ForEach(lanes, id: \.key) { lane in
                GeometryReader { geo in
                    let w = geo.size.width - 170
                    ZStack(alignment: .leading) {
                        Text(lane.key).font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(2)
                            .frame(width: 160, alignment: .leading)
                        ForEach(lane.value) { it in
                            let x = 170 + w * CGFloat(max(0, it.targetEnd!.timeIntervalSince(start)) / span)
                            let late = !it.isDone && it.targetEnd! < now
                            let c = (it.commitment ?? "").lowercased()
                            let committed = c.contains("commit") && !c.contains("uncommit") && !c.contains("not commit")
                            let problem = !JiraMilestones.problems(it, among: all.filter { $0.project == it.project }).isEmpty
                            Button { push(.jiraItem(it.key)) } label: {
                                JiraIcon.key(it.key, type: it.type, tinted: !(late || committed)).font(Theme.caption2.weight(.bold))
                                    .foregroundStyle(late || committed ? Theme.onAccent : Theme.accentText)
                                    .padding(.horizontal, 6).padding(.vertical, 3)
                                    .background(RoundedRectangle(cornerRadius: Theme.Radius.small, style: .continuous)
                                        .fill(late ? Theme.riskRed : committed ? Theme.accent : Theme.surface))
                                    .overlay(RoundedRectangle(cornerRadius: Theme.Radius.small, style: .continuous)
                                        .strokeBorder(problem ? Theme.riskYellow : Theme.line, lineWidth: problem ? 2.5 : 1))
                            }
                            .buttonStyle(.plain)
                            .offset(x: min(x, geo.size.width - 70))
                            .accessibilityLabel("\(it.type) \(it.key), \(it.summary), \(it.targetEnd!.formatted(date: .abbreviated, time: .omitted))\(late ? ", late" : "")")
                        }
                    }
                }
                .frame(height: 44)
                .overlay(alignment: .top) { Rectangle().fill(Theme.hairline).frame(height: 0.5) }
            }
            // Dated items past the window, so a short roadmap never reads as the whole one (0.9.5).
            let beyond = items.filter { ($0.targetEnd ?? .distantPast) >= end }.count
            if beyond > 0 {
                Text("+\(beyond) later than \(cal.date(byAdding: .day, value: -1, to: end)!.formatted(.dateTime.month(.wide)))")
                    .font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.inkSecondary).padding(.top, 6)
            }
            HStack(spacing: 12) {
                legend(Theme.accent, "Committed"); legend(Theme.surface, "Not committed"); legend(Theme.riskRed, "Late")
                legend(Theme.riskYellow, "Date problem")
            }
            .padding(.top, 8)
        }
    }

    private func legend(_ c: Color, _ t: String) -> some View {
        HStack(spacing: 4) {
            RoundedRectangle(cornerRadius: Theme.Radius.small).fill(c).frame(width: 16, height: 10)
                .overlay(RoundedRectangle(cornerRadius: Theme.Radius.small).strokeBorder(Theme.line, lineWidth: 0.5))
            Text(t).font(Theme.caption2).foregroundStyle(Theme.inkSecondary)
        }
    }
}

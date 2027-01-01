import Foundation

/// Works out the answer to a gap in Jira (0.45): once when the user opens it, and after a meeting for what it changed. The answers are kept in jira.json.
@MainActor
final class JiraFixer: ObservableObject {
    static let shared = JiraFixer()
    /// The gap being worked on.
    @Published private(set) var working: String?
    @Published private(set) var problem: [String: String] = [:]
    /// Meetings being set against Jira.
    @Published private(set) var listening = false

    /// `words`: what the user wants different.
    func work(_ g: JiraGap, store: MeetingStore, words: String = "") async {
        guard working != g.id else { return }
        guard let client = ClaudeClient.current(deep: true) else { problem[g.id] = ClaudeError.noKey.userMessage; return }
        working = g.id
        problem[g.id] = nil
        defer { if working == g.id { working = nil } }
        let was = store.jiraFix(g)
        let names = store.fullNames
        var ask = "Work it out now."
        if !words.isEmpty { ask = "The reader wants it changed: \u{201C}\(words)\u{201D}. Work it out again with that. Their words win over the records." }
        var text = store.fixText(g)
        if !words.isEmpty, let was, !was.options.isEmpty {
            var before: [String] = []
            for o in was.options {
                let edits: [String] = o.edits.map { e in
                    let done: String = e.criteria.joined(separator: " / ")
                    return [e.act, e.key, e.field, e.to, e.summary, done].filter { !$0.isEmpty }.joined(separator: " ")
                }
                before.append("- " + o.label + ": " + o.why + " " + edits.joined(separator: "; "))
            }
            text += "\nWHAT YOU SAID BEFORE:\n" + before.joined(separator: "\n")
        }
        let request = BriefRequest(instructions: JiraFixPrompt.rules + "\n" + JiraFixPrompt.task(g.kind) + "\n" + JiraFixPrompt.shape, background: store.fixBackground(g), meetingSoFar: text, ask: ask, maxTokens: 5000, mustBeComplete: true)
        do {
            let reply = try await client.send(request)
            store.used("jiraFix", calls: 1)
            guard let f = JiraFixPrompt.read(reply, gap: g, book: store.jira, full: { names.whole($0) }) else { problem[g.id] = "The answer didn\u{2019}t come back right. Try again."; return }
            store.keepFixes([f])
            Platform.announce(f.state == "fine" ? "Nothing to fix" : "The answer is ready")
        } catch { problem[g.id] = ClaudeClient.message(for: error) }
    }

    /// Sets meetings not looked at yet against Jira, in one call. After a meeting, and when the review opens.
    func listen(_ store: MeetingStore) async {
        guard !listening, store.isOn(.jirafix), !store.jira.isEmpty, store.jiraChangeable, let client = ClaudeClient.current(deep: true) else { return }
        let list = store.meetingsForJira
        guard !list.isEmpty else { return }
        listening = true
        defer { listening = false }
        let names = store.fullNames
        let request = BriefRequest(instructions: JiraFixPrompt.rules + "\n" + JiraFixPrompt.heardTask + "\n" + JiraFixPrompt.shape, background: store.fixBackground(nil), meetingSoFar: store.heardText(list),
                                   ask: "Compare them now.", maxTokens: 6000, mustBeComplete: true)
        guard let reply = try? await client.send(request) else { return }
        store.used("jiraFix", calls: 1)
        guard let found = JiraFixPrompt.readHeard(reply, meeting: list[0].title, book: store.jira, full: { names.whole($0) }) else { return }
        store.keepFixes(found, looked: list.map(\.id))
    }
}

/// Short names, as the AI has them, back to whole ones.
struct WholeNames {
    var pairs: [(short: String, whole: String)]
    init(_ names: [String]) {
        let by = Dictionary(grouping: names.map { (short: TeamName.short($0), whole: PersonName.clean($0)) }.filter { $0.short.hasSuffix(".") && GoesBy.called($0.whole) == nil && $0.short != $0.whole }, by: \.short)
        // Two people with one short name stay short.
        pairs = by.compactMap { k, v in Set(v.map(\.whole)).count == 1 ? (k, v[0].whole) : nil }.sorted { $0.short.count > $1.short.count }
    }
    /// What someone goes by stays in a sentence; alone, it's whose name it is (0.78).
    func whole(_ t: String) -> String { GoesBy.whole(t) ?? pairs.reduce(t) { $0.replacingOccurrences(of: $1.short, with: $1.whole) } }
}

@MainActor
extension MeetingStore {
    var fullNames: WholeNames { WholeNames(everyone + jira.items.compactMap(\.assignee)) }

    /// The user's place for each Jira project.
    var jiraRank: [String: Int] {
        var out: [String: Int] = [:]
        for p in jira.projects { if let page = pageName(forJira: p), let n = place(of: page) { out[p] = n } }
        return out
    }

    /// Everything worth fixing, with what's answered left out.
    var jiraGaps: [JiraGap] {
        guard isOn(.jirafix), !jira.isEmpty else { return [] }
        if Demo.isOn, Demo.screen.hasPrefix("p-jirafix"), let g = Demo.fixGap(self) { return g }
        return once("jiraGaps") {
            let recent = Date().addingTimeInterval(-120 * 86_400)
            let said = keptMeetings.filter { $0.startedAt > recent }.reduce(into: Set<String>()) { $0.formUnion(JiraMentions.keys(in: [$1.title, $1.summary ?? "", $1.allTranscript].joined(separator: " "))) }
            var risks: [(id: String, project: String, text: String)] = []
            for p in productsInOrder where jiraProject(forPage: p.name) != nil {
                for r in p.open(.risk) where r.outOfPlan != true && (r.likelihood ?? 0) * (r.impact ?? 0) >= ChangeLines.serious && r.column != .accepted && !r.story.contains(where: { $0.what == .ticket }) {
                    risks.append((r.id.uuidString, p.name, r.text))
                }
            }
            // Found in a meeting, or answered in part: those stay as they were written.
            let heard = jira.fixes.filter { f in (!f.meeting.isEmpty || f.options.contains(where: \.used)) && f.state == "ready" && f.basis == JiraFix.basis(f.keys, jira) }
                .compactMap { f in f.known.map { JiraGap(kind: $0, keys: f.keys, title: f.title, detail: f.detail, weight: 95) } }
            let ids = Set(heard.map(\.id))
            // A group already looked at isn't looked at again because it got smaller.
            let groups = jira.fixes.filter { f in [JiraGap.Kind.initiatives.rawValue, JiraGap.Kind.old.rawValue].contains(f.kind) && f.basis == JiraFix.basis(f.keys, jira) && (f.state != "ready" || ids.contains(f.id)) }
            let found = JiraGaps.find(jira, rank: jiraRank, said: said, risks: risks).filter { g in
                !ids.contains(g.id) && !groups.contains { $0.kind == g.kind.rawValue && Set(g.keys).isSubset(of: $0.keys) }
            }
            return (heard + found).filter { g in
                guard let f = jira.fixes.first(where: { $0.id == g.id }), f.basis == JiraFix.basis(g.keys, jira) else { return true }
                return f.state == "ready"
            }
        }
    }

    /// The kept answer, unless the items changed since.
    func jiraFix(_ g: JiraGap) -> JiraFix? { jira.fixes.first { $0.id == g.id && $0.basis == JiraFix.basis(g.keys, jira) } }

    /// Kept quietly: working something out isn't a change to undo.
    func keepFixes(_ list: [JiraFix], looked: [UUID] = []) {
        guard jiraChangeable, !(list.isEmpty && looked.isEmpty) else { return }
        for f in list {
            // One the user already answered isn't brought back by a meeting saying it again.
            if !f.meeting.isEmpty, let had = jira.fixes.first(where: { $0.id == f.id }), had.state != "ready", had.basis == f.basis { continue }
            jira.fixes.removeAll { $0.id == f.id }
            jira.fixes.append(f)
        }
        jira.fixes = Array(jira.fixes.suffix(300))
        jira.heardFrom = Array((jira.heardFrom + looked.filter { !jira.heardFrom.contains($0) }).suffix(400))
        jira.updatedAt = Date()
        writeJira()
    }

    private func editFix(_ id: String, _ change: (inout JiraFix) -> Void) {
        guard let i = jira.fixes.firstIndex(where: { $0.id == id }) else { return }
        change(&jira.fixes[i])
    }

    /// Makes one option's edits, on the list for Jira. `off`: the ones the user unticked, by place; `lines`: the criteria they kept. One Undo.
    func useFix(_ f: JiraFix, _ option: JiraFix.Option, off: Set<Int> = [], lines: [String]? = nil) {
        guard jiraChangeable else { return }
        UndoCenter.shared.together(option.label.isEmpty ? "Changed Jira" : option.label) {
            var made: [String: String] = [:]
            let why = option.why.isEmpty ? f.detail : option.why
            let todo = option.edits.enumerated().filter { !off.contains($0.offset) }.map(\.element)
            // New ones first, the ones others sit under before those.
            let new = todo.filter { $0.act == "create" }
            var left = new
            while !left.isEmpty {
                let ready = left.filter { e in e.parent.isEmpty || !left.contains { $0.key == e.parent } }
                let now = ready.isEmpty ? left : ready
                for e in now {
                    if let k = try? jiraCreate(project: e.project, type: e.type, summary: e.summary, description: e.description, component: e.component.isEmpty ? nil : e.component,
                                               parent: e.parent.isEmpty ? nil : made[e.parent] ?? e.parent, acceptance: e.criteria.map { "[ ] " + $0 }.joined(separator: "\n")) { made[e.key] = k }
                }
                left.removeAll { e in now.contains { $0.key == e.key } }
            }
            for k in Array(Set(todo.filter { $0.act == "set" }.map(\.key))).sorted() {
                var fields: [String: String] = [:]
                for e in todo where e.act == "set" && e.key == k {
                    fields[e.field] = e.field == "Acceptance Criteria" && lines != nil ? lines!.map { "[ ] " + $0 }.joined(separator: "\n") : made[e.to] ?? e.to
                }
                try? jiraUpdate(k, fields, why: String(why.prefix(200)))
            }
            for e in todo where e.act == "link" { try? jiraLink(made[e.key] ?? e.key, e.field, made[e.to] ?? e.to) }
            let basis = JiraFix.basis(f.keys, jira)
            changeJira("Answered") { b in
                guard let i = b.fixes.firstIndex(where: { $0.id == f.id }) else { return }
                if let o = b.fixes[i].options.firstIndex(where: { $0.id == option.id }) { b.fixes[i].options[o].used = true }
                if f.pickOne || b.fixes[i].options.allSatisfy(\.used) { b.fixes[i].state = "done" }
                b.fixes[i].basis = basis
            }
        }
    }

    /// "It's fine as it is": not raised again until the items change.
    func jiraFine(_ g: JiraGap) {
        changeJira("Left as it is") { b in
            var f = b.fixes.first { $0.id == g.id } ?? JiraFix(id: g.id, kind: g.kind.rawValue, keys: g.keys, title: g.title)
            f.state = "fine"
            f.basis = JiraFix.basis(g.keys, b)
            b.fixes.removeAll { $0.id == g.id }
            b.fixes.append(f)
        }
    }

    func askedAbout(_ id: String, _ questions: [String]) {
        editFix(id) { f in for i in f.questions.indices where questions.contains(f.questions[i].text) { f.questions[i].asked = Date() } }
        writeJira()
    }

    /// Found in a meeting and not shown yet, for Today.
    var newJiraFixes: [JiraFix] { isOn(.jirafix) ? jira.fixes.filter { !$0.meeting.isEmpty && $0.state == "ready" && !$0.seen && $0.basis == JiraFix.basis($0.keys, jira) } : [] }
    func sawJiraFixes() {
        guard jira.fixes.contains(where: { !$0.seen && !$0.meeting.isEmpty }) else { return }
        for i in jira.fixes.indices { jira.fixes[i].seen = true }
        writeJira()
    }

    // MARK: What goes with the question

    /// Meetings about a project in Jira, not looked at yet, newest first: the last three weeks, at most 6.
    var meetingsForJira: [Meeting] {
        let since = Date().addingTimeInterval(-21 * 86_400), had = Set(jira.heardFrom), book = jira
        let pages = Set(book.projects.compactMap { pageName(forJira: $0) }.map(MeetingLibrary.key))
        return Array(keptMeetings.filter { m in
            m.startedAt > since && m.summary != nil && !m.isOwn && !had.contains(m.id)
                && (MeetingLibrary.projects(of: m).contains { pages.contains(MeetingLibrary.key($0)) } || !JiraMentions.keys(in: m.allTranscript).isDisjoint(with: Set(book.items.map { $0.key.lowercased() })))
        }.sorted { $0.startedAt > $1.startedAt }.prefix(6))
    }

    private func day(_ d: Date) -> String { d.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()) }

    func fixBackground(_ g: JiraGap?) -> String {
        let b = jira
        var s = "TODAY: \(Date().formatted(.dateTime.weekday(.wide).month(.wide).day().year()))\nJIRA AS OF: \(b.importedAt.map(day) ?? "not known")\n"
        s += "JIRA PROJECTS: \(b.projects.joined(separator: ", "))\nTEAMS IN JIRA (Component/s): \(b.components.joined(separator: ", "))\nSTATUSES: \(JiraFixContext.statuses(b).joined(separator: ", "))\n"
        s += "LINK TYPES: \(JiraFixContext.relations(b).isEmpty ? "none seen in the export" : JiraFixContext.relations(b).joined(separator: ", "))\n"
        s += "SPRINTS: \(JiraFixContext.sprints(b).prefix(30).joined(separator: ", "))\n"
        s += projectOrderText + knowHow.orgText
        if !people.isEmpty { s += "PEOPLE: " + people.prefix(60).map { $0.role.isEmpty ? TeamName.short($0.name) : "\(TeamName.short($0.name)) (\($0.role))" }.joined(separator: "; ") + "\n" }
        return s + standingText(about: g?.title ?? "Jira", projects: (g?.keys ?? []).compactMap { b.item($0)?.project }.compactMap { pageName(forJira: $0) })
    }

    /// The items, the backlog around them, their project's dates and what meetings said.
    func fixText(_ g: JiraGap) -> String {
        let b = jira, items = g.keys.compactMap(b.item)
        var s = "THE ITEMS:\n" + items.map(JiraFixContext.whole).joined(separator: "\n") + "\n"
        var pages = Set(items.compactMap { pageName(forJira: $0.project) })
        if g.kind == .risk, let id = UUID(uuidString: g.about.replacingOccurrences(of: "risk-", with: "")), let p = projects.first(where: { $0.items.contains { $0.id == id } }), let r = p.items.first(where: { $0.id == id }) {
            pages.insert(p.name)
            s = "THE RISK, on \(p.name): \(r.text) (\(r.holder.map { TeamName.owner($0) + " has it" } ?? "nobody has it"))\n"
            let own = jiraItems(forPage: p.name).filter { !$0.isDone }
            s += "THAT PROJECT\u{2019}S OPEN TICKETS:\n" + own.prefix(80).map(JiraFixContext.line).joined(separator: "\n") + "\n"
        }
        let near = JiraFixContext.around(g, b)
        if !near.isEmpty { s += "\nAROUND THEM:\n" + near.map(JiraFixContext.line).joined(separator: "\n") + "\n" }
        for n in pages.sorted() {
            guard let p = project(named: n) else { continue }
            let dates = MilestoneOrder.rows(p.open(.milestone)).prefix(12).map { r in "- \(r.item.text)\(r.due.map { " [\(JiraReview.day($0))]" } ?? "")" }
            let decided = p.items.filter { $0.kind == .decision && !$0.closed }.sorted { $0.updatedAt > $1.updatedAt }.prefix(8).map { "- \($0.text)" }
            if !dates.isEmpty { s += "\n\(p.name), DATES AHEAD:\n" + dates.joined(separator: "\n") + "\n" }
            if !decided.isEmpty { s += "\(p.name), DECIDED:\n" + decided.joined(separator: "\n") + "\n" }
            s += p.answersText
        }
        if g.kind == .dates || g.kind == .sprint {
            let who = Set(items.compactMap(\.assignee).map(PersonName.key))
            let busy = keptMeetings.flatMap { $0.actions ?? [] }.filter { a in !a.done && !a.isDismissed && a.owner.map { who.contains(PersonName.key($0)) } == true }.prefix(12)
            if !busy.isEmpty { s += "\nTHEIR OTHER OPEN ACTIONS:\n" + busy.map { "- \(TeamName.owner($0.owner ?? "")): \($0.text)\($0.due.map { ", due \($0)" } ?? "")" }.joined(separator: "\n") + "\n" }
        }
        return s + "\n" + saidAbout(items, pages: pages)
    }

    /// What meetings said about these items: their records, and the words around each mention.
    private func saidAbout(_ items: [JiraItem], pages: Set<String>) -> String {
        var hits: [UUID: Meeting] = [:]
        for i in items.prefix(12) { for h in JiraMentions.meetings(for: i, in: keptMeetings, page: pageName(forJira: i.project), limit: 4) { hits[h.meeting.id] = h.meeting } }
        // With nothing said about the items themselves, the project's last few.
        if hits.count < 2 { for m in keptMeetings.filter({ m in m.summary != nil && pages.contains { MeetingFocus.isAbout(m, project: $0) } }).sorted(by: { $0.startedAt > $1.startedAt }).prefix(3) { hits[m.id] = m } }
        guard !hits.isEmpty else { return "MEETINGS: nothing was said about these.\n" }
        let words = items.reduce(into: Set<String>()) { $0.formUnion(JiraMilestones.words($1.summary)); $0.insert($1.key.lowercased()) }
        var s = "WHAT MEETINGS SAID (newest first):\n"
        for m in hits.values.sorted(by: { $0.startedAt > $1.startedAt }).prefix(6) {
            s += "## \(m.title), \(day(m.startedAt))\n\(m.summary ?? "")\n" + Self.around(m, words)
        }
        return String(s.prefix(24_000))
    }

    /// The laps that share the most words, cut to what fits.
    private static func around(_ m: Meeting, _ words: Set<String>) -> String {
        let laps = m.laps.map { l in (text: VoiceLabel.text(l), n: JiraMilestones.words(l.transcript).intersection(words).count + (JiraMentions.keys(in: l.transcript).isDisjoint(with: words) ? 0 : 5)) }
        let best = laps.filter { $0.n >= 2 }.sorted { $0.n > $1.n }.prefix(2)
        return best.map { "Said: " + $0.text.prefix(1200) }.joined(separator: "\n") + (best.isEmpty ? "" : "\n")
    }

    func heardText(_ list: [Meeting]) -> String {
        let b = jira
        var s = "THE MEETINGS (newest first):\n", keys = Set<String>(), projects = Set<String>()
        for m in list {
            s += "## \(m.title), \(day(m.startedAt))\n\(m.summary ?? "")\n"
            if let r = m.record {
                if !r.decisions.isEmpty { s += "Decided: " + r.decisions.joined(separator: "; ") + "\n" }
                if !r.openQuestions.isEmpty { s += "Still open: " + r.openQuestions.joined(separator: "; ") + "\n" }
            }
            let acts = (m.actions ?? []).filter { !$0.isDismissed }.map { "\($0.owner.map(TeamName.owner) ?? "nobody"): \($0.text)\($0.done ? " (done)" : "")" }
            if !acts.isEmpty { s += "Actions: " + acts.joined(separator: "; ") + "\n" }
            let said = JiraMentions.keys(in: m.allTranscript)
            keys.formUnion(said)
            s += Self.around(m, said)
            for p in MeetingLibrary.projects(of: m) { if let j = jiraProject(forPage: p) { projects.insert(j) } }
        }
        let open = b.items.filter { !$0.isDone && !$0.proposed && !$0.isInitiative && (projects.contains($0.project) || keys.contains($0.key.lowercased())) }
        // The ones said by key first, then those in a sprint or with a date.
        let listed = open.sorted { a, c in
            func n(_ i: JiraItem) -> Int { (keys.contains(i.key.lowercased()) ? 4 : 0) + (i.sprint != nil ? 2 : 0) + (i.targetEnd != nil ? 1 : 0) }
            return (n(a), c.key) > (n(c), a.key)
        }.prefix(160)
        s = String(s.prefix(30_000)) + "\nJIRA NOW:\n" + listed.map(JiraFixContext.line).joined(separator: "\n") + "\n"
        let asked = b.fixes.filter { $0.state == "ready" || $0.state == "done" }.flatMap { f in f.questions.map { "- \(f.keys.first ?? ""): \($0.text)" } }.suffix(30)
        if !asked.isEmpty { s += "\nQUESTIONS STILL OPEN:\n" + asked.joined(separator: "\n") + "\n" }
        return s
    }
}

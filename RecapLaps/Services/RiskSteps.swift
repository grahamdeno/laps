import Foundation

/// Finds what already belongs to a risk and writes its smallest next step (0.40), on the user's tap.
enum RiskStepPrompt {
    static let ask = """
        This is one risk on the reader's project. Two things.
        1. "links": which of the listed actions (A), decisions (D), meetings (M) and Jira items are really about this risk: raised because of it, or what gets rid of it. Sharing a word or a system isn't enough. When unsure, leave it out.
        2. "next": the smallest step that moves it now, as one item. A "message" when one person can answer or take it. A "ticket" when it's clear what work has to be done. A "meeting" only when people have to decide \
        something together. Leave "next" out when something listed is already open and moving it, or when all there is to do is wait.
        Reply with one JSON object and nothing else: {"links": ["A2", "ORION-12"], "next": {"kind": "message", ...}}.
        """

    struct Reply: Decodable { let links: [String]?; let next: StartPrompt.Wire? }
    static func read(_ s: String) -> Reply? {
        guard let a = s.firstIndex(of: "{"), let b = s.lastIndex(of: "}"), a < b, let d = String(s[a...b]).data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(Reply.self, from: d)
    }
}

@MainActor
final class RiskSteps: ObservableObject {
    static let shared = RiskSteps()
    @Published private(set) var working: Set<UUID> = []
    @Published var said: [UUID: String] = [:]

    func work(_ id: UUID, in project: String, store: MeetingStore) async {
        guard !working.contains(id), let page = store.project(named: project), let r = page.items.first(where: { $0.id == id }) else { return }
        guard let client = ClaudeClient.current(deep: true) else { said[id] = ClaudeError.noKey.userMessage; return }
        working.insert(id)
        said[id] = nil
        defer { working.remove(id) }
        func day(_ d: Date) -> String { d.formatted(.dateTime.month(.abbreviated).day()) }
        let off = Set((r.links ?? []).filter { $0.wrong == true }.map(\.id))
        var handles: [String: RiskLink] = [:], text = "TODAY: \(day(Date()))\nPROJECT: \(page.name)\nTHE RISK: \(r.text)\n\(r.roamOwner.map { TeamName.owner($0) + " has it" } ?? "Nobody has it")\n"
        for s in r.sources.suffix(5) { text += "Heard \(day(s.date)) in \(s.meetingTitle)\(s.heard.map { ": \u{201C}\($0.prefix(200))\u{201D}" } ?? "")\n" }
        func add(_ h: String, _ l: RiskLink, _ line: String) { guard !off.contains(l.id) else { return }; handles[h] = l; text += "\(h) \(line)\n" }
        text += "\nACTIONS:\n"
        var n = 0
        for (m, a) in store.riskActions(page.name).prefix(50) {
            n += 1
            add("A\(n)", RiskLink(.action, a.id.uuidString, text: a.text, at: m.startedAt, meetingID: m.id), "\(StartPrompt.who(a)): \(a.text)\(a.done ? " (done)" : "") | \(m.title), \(day(m.startedAt))")
        }
        text += "\nDECISIONS:\n"
        for (i, d) in page.items.filter({ $0.kind == .decision }).suffix(30).enumerated() {
            add("D\(i + 1)", RiskLink(.decision, d.id.uuidString, text: d.text, at: d.sources.map(\.date).min() ?? d.updatedAt, meetingID: d.sources.first?.meetingID), d.text)
        }
        text += "\nMEETINGS:\n"
        for (i, m) in store.projectMeetings(page.name).filter({ !$0.isOwn }).prefix(12).enumerated() {
            add("M\(i + 1)", RiskLink(.meeting, m.id.uuidString, at: m.startedAt, meetingID: m.id), "\(m.title), \(day(m.startedAt)): \((m.summary ?? "").prefix(300).replacingOccurrences(of: "\n", with: " "))")
        }
        let ask = store.knowHow.area(for: r.text, tagged: r.area).map { store.knowHow.whoToAsk($0, projects: [page.name]) } ?? []
        if !ask.isEmpty { text += "\nWHO COVERS THIS: " + ask.map { "\(TeamName.short($0.name)), \($0.why)" }.joined(separator: "; ") + "\n" }
        text += "\n" + StartPrompt.jira(store.jira, near: JiraFit.near(r.text, in: store.jira, most: 15))
        let request = BriefRequest(instructions: StartPrompt.rules + RiskStepPrompt.ask + "\nThe item in \"next\" is one of these:\n" + StartPrompt.shapes,
                                   background: store.standingText(about: r.text, projects: [page.name], action: nil, area: r.area), meetingSoFar: text, ask: "Work it out now.", maxTokens: 3000, mustBeComplete: true)
        do {
            let reply = try await client.send(request)
            store.used("risksteps", calls: 1)
            guard let found = RiskStepPrompt.read(reply) else { said[id] = "That didn\u{2019}t come back right. Try again."; return }
            let links = (found.links ?? []).prefix(12).compactMap { h -> RiskLink? in
                let k = h.uppercased().trimmingCharacters(in: .whitespaces)
                if let l = handles[k] { return l }
                return store.jira.item(k).map { RiskLink(.ticket, $0.key, text: $0.summary, at: Date()) }
            }.filter { !off.contains($0.id) }
            store.linkRisk(id, links, in: page.name)
            if let w = found.next, var s = StartPrompt.checked(w, book: store.jira, name: store.fullName) {
                if s.kind == .there { if let k = s.key { store.linkRisk(id, [RiskLink(.ticket, k, text: s.title, at: Date())], in: page.name) } }
                else if !store.work.started.contains(where: { $0.riskID == id && $0.state == .waiting && $0.kind == s.kind }) {
                    s.riskID = id
                    s.project = page.name
                    store.changeWork { $0.started.append(s) }
                }
            } else if links.isEmpty { said[id] = "Nothing in your records is about this yet, and I have no next step to suggest." }
        } catch { said[id] = ClaudeClient.message(for: error) }
    }
}

extension MeetingStore {
    /// The project's actions, open ones and those done lately, newest meeting first.
    func riskActions(_ project: String) -> [(meeting: Meeting, item: ActionItem)] {
        keptMeetings.sorted { $0.startedAt > $1.startedAt }.flatMap { m in (m.actions ?? []).filter { !$0.isDismissed && $0.counts(toward: project, in: m) }.map { (m, $0) } }
    }

    /// Links found by the AI: quiet, like a line heard. A page that isn't there or a risk that's gone is left alone.
    func linkRisk(_ id: UUID, _ links: [RiskLink], in project: String, byUser: Bool = false) {
        let spots = [(project, id)] + twins(id).map { ($0.project, $0.item.id) }
        UndoCenter.shared.together("Added to the risk\u{2019}s story") { for (page, risk) in spots { linkOne(risk, links, in: page, byUser: byUser) } }
    }

    private func linkOne(_ id: UUID, _ links: [RiskLink], in project: String, byUser: Bool) {
        guard !links.isEmpty, let was = self.project(named: project)?.items.first(where: { $0.id == id }) else { return }
        var now = was
        now.link(links.map { var l = $0; if byUser { l.byUser = true }; return l })
        guard now.links != was.links else { return }
        if byUser {
            editProject(project, label: "Added to the risk\u{2019}s story") { p in if let i = p.items.firstIndex(where: { $0.id == id }) { p.items[i].links = now.links } }
        } else if var p = self.project(named: project), let i = p.items.firstIndex(where: { $0.id == id }) {
            // Nobody tapped for this, so no Undo notice pops up in the middle of something; each link has its own "Not part of this risk".
            p.items[i].links = now.links
            saveProject(p)
        }
    }

    func unlinkRisk(_ id: UUID, _ link: String, in project: String) {
        let spots = [(project, id)] + twins(id).map { ($0.project, $0.item.id) }
        UndoCenter.shared.together("Not part of this risk") {
            for (page, risk) in spots { editProject(page, label: "Not part of this risk") { p in if let i = p.items.firstIndex(where: { $0.id == risk }) { p.items[i].unlink(link) } } }
        }
    }

    /// Something just handed over for a risk is part of its story.
    func linkHanded(_ risk: ProjectStatus.Item, in project: String) {
        let k = MeetingLibrary.key(risk.text)
        guard let made = keptMeetings.sorted(by: { $0.startedAt > $1.startedAt }).lazy.compactMap({ m in (m.actions ?? []).last { !$0.done && MeetingLibrary.key($0.text).hasSuffix(k) }.map { (m, $0) } }).first else { return }
        linkRisk(risk.id, [RiskLink(.action, made.1.id.uuidString, text: made.1.text, at: Date(), meetingID: made.0.id)], in: project, byUser: true)
    }

    func trail(_ r: ProjectStatus.Item, on page: ProjectStatus) -> RiskTrail {
        let want = Set(r.story.filter { $0.what == .action }.compactMap { UUID(uuidString: $0.ref) })
        var acts: [UUID: RiskTrail.Act] = [:], titles: [UUID: String] = [:]
        if !r.story.isEmpty {
            for m in keptMeetings {
                titles[m.id] = m.title
                guard !want.isEmpty else { continue }
                for a in m.actions ?? [] where want.contains(a.id) && !a.isDismissed {
                    acts[a.id] = .init(text: a.text, owner: a.mine == true ? "You" : a.owner, due: ActionDue.date(from: a.due, meetingDate: m.startedAt), done: a.done)
                }
            }
        }
        let decisions = Dictionary(page.items.filter { $0.kind == .decision }.map { ($0.id, $0.text) }, uniquingKeysWith: { a, _ in a })
        return RiskTrail.make(r, acts: acts, meetings: titles, decisions: decisions, book: jira, started: work.started.filter { s in s.riskID.map { id in id == r.id || twins(r.id).contains { $0.item.id == id } } ?? false })
    }
}

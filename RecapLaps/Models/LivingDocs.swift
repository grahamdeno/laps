import CryptoKit
import Foundation

/// The documents Jonas keeps current in the user's Drive (0.9.9), so Claude, outside the app, works from what's true now
/// and not only from what each meeting said: one page per project, everything still open, and who and what the team
/// means. Written on the device; `GoogleDrive` saves them, and only when their words change.
struct LivingDoc: Equatable, Identifiable {
    /// "open", "team" or "project-<hash>": the private tag the Doc is found by. Short, whatever the project is called.
    var id: String
    var name: String
    var body: String

    /// Changes only when the words do, so a Doc isn't saved again for a new "last updated".
    var fingerprint: String { Self.fingerprint(name + body) }

    func html(now: Date = Date()) -> String {
        "<html><body><h1>\(MeetingDoc.esc(name))</h1><p><b>Kept current by Jonas.</b> Last updated "
            + MeetingDoc.esc(now.formatted(date: .complete, time: .shortened))
            + ". Where this differs from an older meeting document, this is right.</p>" + body + "</body></html>"
    }

    static func fingerprint(_ s: String) -> String {
        SHA256.hash(data: Data(s.utf8)).prefix(12).map { String(format: "%02x", $0) }.joined()
    }
}

enum LivingDocs {
    static let projectPrefix = "project-"

    static func projectID(_ name: String) -> String { projectPrefix + LivingDoc.fingerprint(ProjectStatus.key(name)) }

    static func all(projects: [ProjectStatus], meetings: [Meeting], people: [Person], glossary: [GlossaryTerm],
                    signals: (ProjectStatus) -> [String] = { _ in [] }) -> [LivingDoc] {
        projects.map { project($0, meetings: meetings, signals: signals($0)) }
            + [openNow(projects: projects, meetings: meetings), team(people: people, glossary: glossary)]
    }

    /// Documents whose words changed since they were last saved from this device, and projects saved before that are gone
    /// (merged or deleted), whose Docs must stop reading as current.
    static func changes(_ docs: [LivingDoc], saved: [String: String]) -> (save: [LivingDoc], retire: [LivingDoc]) {
        let now = Set(docs.map(\.id))
        let gone = saved.keys.filter { $0.hasPrefix(projectPrefix) && !now.contains($0) }.sorted().map(retired)
        return (docs.filter { saved[$0.id] != $0.fingerprint }, gone.filter { saved[$0.id] != $0.fingerprint })
    }

    static func retired(_ id: String) -> LivingDoc {
        LivingDoc(id: id, name: "Jonas project page · no longer used",
                  body: "<p>This project was merged into another or removed in Jonas. Don't use this page.</p>")
    }

    // MARK: One project

    static func project(_ s: ProjectStatus, meetings: [Meeting], signals: [String] = []) -> LivingDoc {
        var out = ""
        if !s.aliases.isEmpty { out += p("Also called: " + s.aliases.joined(separator: ", ")) }
        out += h("Status")
        out += p(s.level.words + (s.level == .unknown ? "" : s.levelSetByUser == true ? " (set by the reader)" : " (the AI's reading of the meetings)"))
        if let why = StatusReport.reason(s, signals: signals) { out += p("Why: " + why) }
        if !s.note.isEmpty { out += p(s.note) }
        if let t = s.lastMeetingTitle, let d = s.lastMeetingDate { out += p("Last meeting: \(t), \(day(d))") }

        out += list("The reader's position (this wins over anything heard in meetings)", s.position.map { "\($0.text) (\(day($0.addedAt)))" })
        out += list("Milestones", MilestoneOrder.rows(s.open(.milestone)).map { line($0.item) })
        let risks = s.open(.risk)
        out += list("Open risks", risks.filter { $0.outOfPlan != true }.map(risk))
        out += list("Heard as risks, but outside this plan", risks.filter { $0.outOfPlan == true }.map(\.text))
        out += list("Help needed from outside the team", s.open(.ask).map(line))
        out += list("Decided", s.open(.decision).sorted { MilestoneOrder.firstHeard($0) > MilestoneOrder.firstHeard($1) }
            .map { "\(line($0)) (\(day(MilestoneOrder.firstHeard($0))))" })
        out += list("Open actions", open(meetings).filter { belongs($0, to: s) && !$0.item.isMaybe }.map { action($0, owner: true) })
        out += list("Not known yet", s.openGaps)
        out += list("Questions answered", s.gapStates.filter { $0.state == .answered }.suffix(20)
            .compactMap { g in g.answer.flatMap { $0.isEmpty ? nil : "\(g.text) \($0)" } })
        let done = s.items.filter { $0.closed && $0.kind != .decision }.sorted { $0.updatedAt > $1.updatedAt }.prefix(15)
        out += list("Finished or no longer true", done.map { "\($0.text) (\(day($0.updatedAt)))" })
        return LivingDoc(id: projectID(s.name), name: "Jonas project page · \(s.name)", body: out)
    }

    // MARK: Everything open

    static func openNow(projects: [ProjectStatus], meetings: [Meeting]) -> LivingDoc {
        let all = open(meetings)
        let real = all.filter { !$0.item.isMaybe }
        let mine = real.filter { $0.item.mine == true }
        let rest = real.filter { $0.item.mine != true }
        var out = p("An action that isn't here is finished or was put aside.")
        out += list("The reader's own actions", mine.map { action($0, owner: false) })
        out += list("Other people's actions", rest.filter { owner($0.item) != nil }.map { action($0, owner: true) })
        out += list("Actions with nobody named", rest.filter { owner($0.item) == nil }.map { action($0, owner: false) })
        out += list("Questions still to ask", projects.flatMap { s in s.openGaps.map { "\(s.name): \($0)" } })
        out += list("Ideas nobody took on", all.filter(\.item.isMaybe).map { action($0, owner: false) })
        return LivingDoc(id: "open", name: "Jonas · open now", body: out)
    }

    // MARK: People and terms

    static func team(people: [Person], glossary: [GlossaryTerm]) -> LivingDoc {
        let names = people.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        let terms = glossary.sorted { $0.term.localizedCaseInsensitiveCompare($1.term) == .orderedAscending }
        let body = list("People", names.map { $0.role.isEmpty ? $0.name : "\($0.name): \($0.role)" })
            + list("What the team's words mean", terms.map { "\($0.term): \($0.meaning)" + ($0.isConfirmed ? "" : " (the AI's understanding, not confirmed)") })
        return LivingDoc(id: "team", name: "Jonas · team reference", body: body)
    }

    // MARK: Pieces

    typealias Open = (item: ActionItem, meeting: Meeting)

    /// Every action not done and not put aside, soonest due first, then newest meeting.
    private static func open(_ meetings: [Meeting]) -> [Open] {
        meetings.filter { !$0.isDeleted }.flatMap { m in
            (m.actions ?? []).filter { !$0.done && !$0.isDismissed }.map { (item: $0, meeting: m) }
        }
        .map { (open: $0, due: ActionDue.date(from: $0.item.due, meetingDate: $0.meeting.startedAt) ?? .distantFuture) }
        .sorted { a, b in
            if a.due != b.due { return a.due < b.due }
            if a.open.meeting.startedAt != b.open.meeting.startedAt { return a.open.meeting.startedAt > b.open.meeting.startedAt }
            return a.open.item.text < b.open.item.text
        }
        .map(\.open)
    }

    private static func belongs(_ o: Open, to s: ProjectStatus) -> Bool {
        o.item.counts(toward: s.name, in: o.meeting) || o.item.projects(in: o.meeting).contains { s.matches($0) }
    }

    private static func owner(_ a: ActionItem) -> String? {
        let o = (a.owner ?? "").trimmingCharacters(in: .whitespaces)
        return ["", "unknown", "none"].contains(o.lowercased()) ? nil : o
    }

    private static func action(_ o: Open, owner named: Bool) -> String {
        var t = o.item.text
        if named { t = (o.item.mine == true ? "The reader" : owner(o.item) ?? "Nobody named") + ": " + t }
        if let d = o.item.due, !d.isEmpty {
            // "Friday" means nothing a week later, so the real date goes too.
            t += " (due \(d)" + (ActionDue.date(from: d, meetingDate: o.meeting.startedAt).map { ", " + day($0) } ?? "") + ")"
        }
        return t + " [\(o.meeting.title), \(day(o.meeting.startedAt))]"
    }

    /// A status line, saying so when only one meeting backs it.
    private static func line(_ i: ProjectStatus.Item) -> String { i.text + (i.isFirm ? "" : " (heard, not confirmed)") }

    private static func risk(_ i: ProjectStatus.Item) -> String {
        let words = ["low", "medium", "high"]
        func level(_ n: Int?) -> String? { n.flatMap { (1...3).contains($0) ? words[$0 - 1] : nil } }
        let parts = [RiskBoard.Column(stored: i.roam).words, i.roamOwner.map { "owner \($0)" },
                     level(i.likelihood).map { "likelihood \($0)" }, level(i.impact).map { "impact \($0)" }].compactMap { $0 }
        return "\(line(i)): " + parts.joined(separator: ", ")
    }

    private static func day(_ d: Date) -> String { d.formatted(.dateTime.month(.abbreviated).day().year()) }
    private static func h(_ s: String) -> String { "<h2>\(MeetingDoc.esc(s))</h2>" }
    private static func p(_ s: String) -> String { "<p>\(MeetingDoc.esc(s))</p>" }
    private static func list(_ title: String, _ items: [String]) -> String {
        items.isEmpty ? "" : h(title) + "<ul>" + items.map { "<li>\(MeetingDoc.esc($0))</li>" }.joined() + "</ul>"
    }
}

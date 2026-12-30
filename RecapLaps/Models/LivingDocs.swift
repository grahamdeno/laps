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
    /// False for a page that only says it's no longer used.
    var isCurrent = true

    /// Changes only when the words do, so a Doc isn't saved again for a new "last updated".
    var fingerprint: String { Self.fingerprint(name + body) }

    /// `reader`: the user's name if they set one; Claude, outside the app, doesn't know whose documents these are.
    func html(now: Date = Date(), reader: String = "") -> String {
        guard isCurrent else { return "<html><body><h1>\(MeetingDoc.esc(name))</h1>\(body)</body></html>" }
        return "<html><body><h1>\(MeetingDoc.esc(name))</h1><p><b>Kept current by Jonas.</b> Last updated "
            + MeetingDoc.esc(now.formatted(date: .complete, time: .shortened))
            + ". Where this differs from an older meeting document, this is right. \"The reader\" is "
            + MeetingDoc.esc(reader.isEmpty ? "the owner of this Drive" : reader) + ".</p>" + body + "</body></html>"
    }

    static func fingerprint(_ s: String) -> String {
        SHA256.hash(data: Data(s.utf8)).prefix(12).map { String(format: "%02x", $0) }.joined()
    }
}

enum LivingDocs {
    static let projectPrefix = "project-"

    static func projectID(_ name: String) -> String { projectPrefix + LivingDoc.fingerprint(ProjectStatus.key(name)) }

    static let teamID = "team"
    static let howID = "how"

    /// What's open now goes first: it matters most if time runs out.
    static func all(projects: [ProjectStatus], meetings: [Meeting], people: [Person], glossary: [GlossaryTerm],
                    examples: [String] = ActionLearning.examples, signals: (ProjectStatus) -> [String] = { _ in [] },
                    knowHow: KnowHow = KnowHow()) -> [LivingDoc] {
        let how = howWeWork(knowHow, meetings: meetings)
        var shared = [openNow(projects: projects, meetings: meetings, examples: examples), team(people: people, glossary: glossary)]
        if let how { shared.append(how) }
        return shared
            + projects.map { project($0, meetings: meetings, examples: examples, signals: signals($0)) }
    }

    // MARK: The plan, what Jonas made, and maps (0.23)

    static let planID = "plan", madeID = "made", mapsID = "maps"

    /// For someone who works from Drive or shares its folder: the PI plan, finished jobs and stories, and maps. What's about the user alone
    /// (ratings, practice, how often a feature is used, whom they never follow up with) never goes. An empty one is only written over a
    /// Doc that was there before, so an old plan never reads as the current one.
    static func more(plan: PIPlan?, runs: [JobRun], stories: [Story], maps: [WorkMap], before: Set<String>) -> [LivingDoc] {
        var plans = ""
        if let plan {
            plans += p(plan.words)
            func words(_ o: Objective) -> String { o.title + ([o.team, o.value.map { "business value \($0)" }, o.iteration].compactMap { $0 }).map { ", " + $0 }.joined() }
            plans += list("Committed", plan.objectives.filter(\.committed).map(words)) + list("Uncommitted", plan.objectives.filter { !$0.committed }.map(words))
        }
        var made = ""
        for r in runs.sorted(by: { $0.madeAt > $1.madeAt }).prefix(30) { made += h(r.title) + p("Made \(day(r.madeAt)) from the reader's records. A snapshot of that day.") + lines(r.text) }
        for s in stories.sorted(by: { $0.madeAt > $1.madeAt }).prefix(20) { made += h("How \(s.project) got here") + p("Written \(day(s.madeAt)).") + lines(s.text) }
        var drawn = ""
        for m in maps.sorted(by: { $0.title < $1.title }) where !m.boxes.isEmpty { drawn += h(m.title) + p("The map in Mermaid:") + lines(m.mermaid) }
        return [(planID, "Jonas · PI plan", plans, "There's no PI plan in Jonas now."), (madeID, "Jonas · jobs and stories", made, "Nothing here now."), (mapsID, "Jonas · maps", drawn, "There are no maps now.")]
            .filter { !$0.2.isEmpty || before.contains($0.0) }
            .map { LivingDoc(id: $0.0, name: $0.1, body: $0.2.isEmpty ? p($0.3) : $0.2) }
    }
    private static func lines(_ t: String) -> String { t.components(separatedBy: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.map(p).joined() }

    struct Plan: Equatable {
        var save: [LivingDoc]
        var retire: [LivingDoc]
        /// Projects saved before that aren't here, and since when.
        var missing: [String: Date]
    }

    static let aDay: TimeInterval = 86_400

    /// What to save: documents whose words changed, and any not saved for a day. A project saved before that is gone
    /// (merged or deleted) has its Doc marked, but only once it has been gone a day, and never when no project is left:
    /// it can also be missing because pages are being built again or this device is behind.
    static func plan(_ docs: [LivingDoc], saved: [String: String], checked: [String: Date], missing: [String: Date],
                     now: Date = Date()) -> Plan {
        let save = docs.filter { saved[$0.id] != $0.fingerprint || now.timeIntervalSince(checked[$0.id] ?? .distantPast) > aDay }
        let here = Set(docs.map(\.id))
        guard here.contains(where: { $0.hasPrefix(projectPrefix) }) else { return Plan(save: save, retire: [], missing: missing) }
        var gone: [String: Date] = [:]
        for id in saved.keys where id.hasPrefix(projectPrefix) && !here.contains(id) && saved[id] != retired(id).fingerprint {
            gone[id] = missing[id] ?? now
        }
        let retire = gone.filter { now.timeIntervalSince($0.value) >= aDay }.keys.sorted().map(retired)
        return Plan(save: save, retire: retire, missing: gone)
    }

    /// The second of two Docs made for the same thing by two devices at once. Its tag means no search finds it again.
    static let spare = LivingDoc(id: "spare", name: "Jonas · extra copy, no longer used",
                                 body: "<p>This is an extra copy. Don't use it; the current one has the same kind of name in this folder.</p>", isCurrent: false)

    static func retired(_ id: String) -> LivingDoc {
        LivingDoc(id: id, name: "Jonas project page · no longer used",
                  body: "<p>This project was merged into another or removed in Jonas. Don't use this page.</p>", isCurrent: false)
    }

    // MARK: One project

    static func project(_ s: ProjectStatus, meetings: [Meeting], examples: [String] = [], signals: [String] = []) -> LivingDoc {
        var out = ""
        if !s.aliases.isEmpty { out += p("Also called: " + s.aliases.joined(separator: ", ")) }
        if let l = s.lead, !l.isEmpty { out += p("Led by: " + l) }
        out += h("Status")
        out += p(s.level.words + (s.level == .unknown ? "" : s.levelSetByUser == true ? " (set by the reader)" : " (the AI's reading of the meetings)"))
        if let why = StatusReport.reason(s, signals: signals) { out += p("Why: " + why) }
        if !s.note.isEmpty, s.note != s.levelReason { out += p(s.note) }
        if let t = s.lastMeetingTitle, let d = s.lastMeetingDate { out += p("Last meeting: \(t), \(day(d))") }

        out += list("The reader's position (this wins over anything heard in meetings)", s.position.map { "\($0.text) (\(day($0.addedAt)))" })
        out += list("Milestones", MilestoneOrder.rows(s.open(.milestone)).map { line($0.item) })
        let named = Dictionary(s.items.map { (WorkStep.ref($0.id), $0) }, uniquingKeysWith: { a, _ in a })
        out += list("What waits on what", s.needs.filter { $0.state == .yes }.compactMap { n in
            guard let a = named[n.from], let b = named[n.to], !a.closed, !b.closed else { return nil }
            return "\(b.text)\(b.area.map { " (\($0))" } ?? "") waits on \(a.text)\(a.area.map { " (\($0))" } ?? "")"
        })
        out += list("How dates, owners and decisions changed", s.items.filter { !$0.closed }.compactMap { ItemHistory.line($0, day: day) })
        let risks = s.open(.risk)
        out += list("Open risks", risks.filter { $0.outOfPlan != true }.map(risk))
        out += list("Heard as risks, but outside this plan", risks.filter { $0.outOfPlan == true }.map(\.text))
        out += list("Help needed from outside the team", s.open(.ask).map(line))
        out += list("Decided", s.open(.decision).sorted { MilestoneOrder.firstHeard($0) > MilestoneOrder.firstHeard($1) }
            .map { "\(line($0)) (\(day(MilestoneOrder.firstHeard($0))))" })
        out += list("Open actions", open(meetings).filter { belongs($0, to: s) && !ActionLearning.showsAsMaybe($0.item, examples: examples) }.map { action($0, owner: true) })
        out += list("Not known yet", s.openGaps)
        out += list("Questions answered", s.gapStates.filter { $0.state == .answered }.suffix(20)
            .compactMap { g in g.answer.flatMap { $0.isEmpty ? nil : "\(g.text) \($0)" } })
        let done = s.items.filter { $0.closed && $0.asideAt == nil && $0.kind != .decision }.sorted { $0.updatedAt > $1.updatedAt }.prefix(15)
        out += list("Finished or no longer true", done.map { "\($0.text) (\(day($0.updatedAt)))" })
        return LivingDoc(id: projectID(s.name), name: "Jonas project page · \(s.name)", body: out)
    }

    // MARK: Everything open

    static func openNow(projects: [ProjectStatus], meetings: [Meeting], examples: [String] = []) -> LivingDoc {
        // The same split as the app's action list, with what the user taught it.
        let all = open(meetings).map { (open: $0, maybe: ActionLearning.showsAsMaybe($0.item, examples: examples)) }
        let real = all.filter { !$0.maybe }.map(\.open)
        let mine = real.filter { $0.item.mine == true }
        let rest = real.filter { $0.item.mine != true }
        var out = p("An action that isn't here is finished or was put aside.")
        out += list("The reader's own actions", mine.map { action($0, owner: false) })
        out += list("Other people's actions", rest.filter { owner($0.item) != nil }.map { action($0, owner: true) })
        out += list("Actions with nobody named", rest.filter { owner($0.item) == nil }.map { action($0, owner: false) })
        out += list("Questions still to ask", projects.flatMap { s in s.openGaps.map { "\(s.name): \($0)" } })
        out += list("Ideas nobody took on", all.filter(\.maybe).map { action($0.open, owner: false) })
        return LivingDoc(id: "open", name: "Jonas · open now", body: out)
    }

    // MARK: People and terms

    static func team(people: [Person], glossary: [GlossaryTerm]) -> LivingDoc {
        let names = people.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        let terms = glossary.sorted { $0.term.localizedCaseInsensitiveCompare($1.term) == .orderedAscending }
        let body = list("People", names.map { $0.role.isEmpty ? $0.name : "\($0.name): \($0.role)" })
            + list("What the team's words mean", terms.map { "\($0.term): \($0.meaning)" + ($0.isConfirmed ? "" : " (the AI's understanding, not confirmed)") })
        return LivingDoc(id: teamID, name: "Jonas · team reference", body: body)
    }

    /// How the team works, area by area (0.10): what the reader wrote down, who does it, and what happened, in order.
    /// Written so a process can be drawn from it: the rule and what people did are kept apart. No addresses.
    static func howWeWork(_ k: KnowHow, meetings: [Meeting]) -> LivingDoc? {
        let notes = k.notes.filter { $0.scope != .action }
        guard !notes.isEmpty || !k.areas.isEmpty else { return nil }
        func dated(_ n: StandingNote) -> String { "\(n.text) (written \(day(n.updatedAt)))" }
        var body = p("\u{201C}How it should go\u{201D} is what the reader wrote down. \u{201C}What happened\u{201D} is what meetings recorded, oldest first. Where they differ, say so; don't mix them.")
        body += list("For everything", notes.filter { $0.scope == .everything }.map(dated))
        for (name, own) in Dictionary(grouping: notes.filter { $0.scope == .project }, by: { $0.about ?? "" }).sorted(by: { $0.key < $1.key }) {
            body += list("Project: \(name)", own.map(dated))
        }
        let kept = meetings.filter { !$0.isDeleted }.sorted { $0.startedAt < $1.startedAt }
        /// Decisions and actions that belong, in the order they happened.
        func happened(_ decision: (String) -> Bool, _ action: (ActionItem) -> Bool) -> [String] {
            var out: [String] = []
            for m in kept {
                for d in m.standingDecisions where decision(d) { out.append("\(day(m.startedAt)): decided: \(d) [\(m.title)]") }
                for a in m.actions ?? [] where !a.isDismissed && !a.isMaybe && action(a) {
                    let who: String = a.mine == true ? "The reader" : (owner(a) ?? "Nobody named")
                    let state = a.done ? "done" : "open"
                    out.append("\(day(m.startedAt)): \(who): \(a.text) (\(state)) [\(m.title)]")
                }
            }
            return Array(out.suffix(40))
        }
        for a in k.areas {
            body += h("Team: \(a.name)")
            body += part("How it should go", notes.filter { $0.scope == .area && Subject.key($0.about ?? "") == a.id }.map(dated))
            var who = a.lead.map { ["\($0) leads"] } ?? []
            who += a.members
            who += k.covers.filter { $0.yes && Subject.key($0.area) == a.id }.map { "\($0.person) covers \($0.project ?? "every project")" }
            body += part("Who does it", who.isEmpty ? ["No one listed"] : who)
            body += part("What happened", happened({ Subject.names(a.name, in: $0) }, { k.area(for: $0.text, tagged: $0.area)?.id == a.id }))
        }
        for (name, own) in Dictionary(grouping: notes.filter { $0.scope == .topic }, by: { $0.about ?? "" }).sorted(by: { $0.key < $1.key }) {
            body += h("Subject: \(name)")
            body += part("How it should go", own.map(dated))
            body += part("What happened", happened({ Subject.names(name, in: $0) }, { Subject.names(name, in: $0.text) }))
        }
        return LivingDoc(id: howID, name: "Jonas · how we work", body: body)
    }

    private static func part(_ title: String, _ items: [String]) -> String {
        items.isEmpty ? "" : "<h3>\(MeetingDoc.esc(title))</h3><ul>" + items.map { "<li>\(MeetingDoc.esc($0))</li>" }.joined() + "</ul>"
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
        // "Voice 3" is nobody anyone can ask (0.61).
        return ["", "unknown", "none"].contains(o.lowercased()) || !VoiceLabel.isNamed(o) ? nil : o
    }

    private static func action(_ o: Open, owner named: Bool) -> String {
        var t = o.item.text
        if named { t = (o.item.mine == true ? "The reader" : owner(o.item) ?? "Nobody named") + ": " + t }
        // Shared work says who else has it (0.61).
        let also = o.item.mine == true ? SharedOwner.others(AppSettings.userName, o.item.owner) : []
        if !also.isEmpty { t += " (with \(also.joined(separator: " and ")))" }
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
        let parts = [i.column.words, i.roamOwner.map { "owner \($0)" },
                     level(i.likelihood).map { "likelihood \($0)" }, level(i.impact).map { "impact \($0)" }].compactMap { $0 }
        return "\(line(i)): " + parts.joined(separator: ", ") + (i.roamSuggested == true ? " (suggested by the AI, not confirmed)" : "")
    }

    private static func day(_ d: Date) -> String { d.formatted(.dateTime.month(.abbreviated).day().year()) }
    private static func h(_ s: String) -> String { "<h2>\(MeetingDoc.esc(s))</h2>" }
    private static func p(_ s: String) -> String { "<p>\(MeetingDoc.esc(s))</p>" }
    private static func list(_ title: String, _ items: [String]) -> String {
        items.isEmpty ? "" : h(title) + "<ul>" + items.map { "<li>\(MeetingDoc.esc($0))</li>" }.joined() + "</ul>"
    }
}

import Foundation

/// What the last Jira export says about a ticket, one line each (0.83). What it doesn't say is left out, except who has it and when it's due, which are worth knowing are missing.
struct TicketFact: Equatable, Identifiable {
    var name: String
    var words: String
    var warn = false
    var id: String { name }

    /// What the last import changed about it, in words. Empty: nothing. `was`: the due date it had, when that's known.
    static func moved(_ key: String, in d: JiraDiff?, due: Date?, was: Date?) -> [String] {
        guard let d else { return [] }
        func day(_ x: Date) -> String { x.formatted(.dateTime.month(.abbreviated).day()) }
        var out: [String] = []
        if d.added.contains(key) { out.append("New in Jira") }
        if d.closed.contains(key) { out.append("Finished") }
        if d.slipped.contains(key) { out.append("Due date moved later" + (was.flatMap { w in due.map { ", from \(day(w)) to \(day($0))" } } ?? "")) }
        else if let w = was, let n = due, !Calendar.current.isDate(w, inSameDayAs: n) { out.append("Due date changed, from \(day(w)) to \(day(n))") }
        if d.moved.contains(key) { out.append("Moved under something else") }
        if d.gone.contains(key) { out.append("Not in the last export") }
        return out
    }

    /// Worked out for it and not decided yet.
    static func suggested(_ key: String, in b: JiraBook) -> [JiraFix] { b.fixes.filter { $0.state == "ready" && $0.keys.contains(key) && !b.snoozed.contains($0.id) } }

    /// "Sent Dec 30. Not in an import yet." A change Jira has leaves the list by itself.
    static func sent(_ c: JiraChange, in b: JiraBook) -> String {
        guard let at = c.sentAt else { return "" }
        let day = "Sent \(at.formatted(.dateTime.month(.abbreviated).day()))."
        if b.lastDiff?.proof?.missing.contains(c.id) == true { return day + " The last import doesn\u{2019}t have it." }
        return day + " The next import will say if Jira has it."
    }

    /// Ties to another ticket worth seeing first: what it holds up, and what holds it up.
    static func holds(_ l: JiraLink) -> Bool { let r = l.relation.lowercased(); return r.contains("block") || r.contains("depend") }

    private static func day(_ d: Date) -> String { Calendar.current.isDate(d, equalTo: Date(), toGranularity: .year) ? d.formatted(.dateTime.month(.abbreviated).day()) : d.formatted(.dateTime.month(.abbreviated).day().year()) }
    private static func has(_ s: String?) -> String? { s.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.flatMap { $0.isEmpty ? nil : $0 } }

    /// What's checked most, by Jira's own names. Something missing that shouldn't be moves up here and says so.
    static func top(_ i: JiraItem, now: Date, calendar: Calendar = .current) -> [TicketFact] {
        let open = !i.isDone, late = open && i.targetEnd.map { $0 < calendar.startOfDay(for: now) } ?? false
        var out = [TicketFact(name: "Status", words: i.status.isEmpty ? "Unknown" : i.status),
                   TicketFact(name: "Assignee", words: has(i.assignee) ?? "Nobody yet", warn: has(i.assignee) == nil && open),
                   TicketFact(name: "Target end", words: i.targetEnd.map { day($0) + (late ? ", late" : "") } ?? "No date", warn: late || i.targetEnd == nil && open)]
        if i.isWork || has(i.sprint) != nil { out.append(TicketFact(name: "Sprint", words: has(i.sprint) ?? "None")) }
        if i.isWork, i.parent == nil, open { out.append(TicketFact(name: "Epic Link", words: "None", warn: true)) }
        return out
    }

    /// Everything else the export says, left out where it's blank.
    static func rest(_ i: JiraItem) -> [TicketFact] {
        var out: [TicketFact] = []
        func add(_ n: String, _ w: String?) { if let w = has(w) { out.append(.init(name: n, words: w)) } }
        add("Priority", i.priority); add("Story Points", i.points)
        out.append(.init(name: "Component/s", words: i.components.isEmpty ? "None" : i.components.joined(separator: ", ")))
        add("PI", i.pi); add("Commitment", i.commitment); add("Labels", i.labels.joined(separator: ", "))
        add("Target start", i.targetStart.map(day)); add("Created", i.created.map(day))
        return out
    }

    /// The whole ticket as plain words, to share or copy.
    static func words(_ i: JiraItem) -> String {
        var out = ["\(i.type) \(i.key): \(i.summary)", list(i, now: Date()).map { "\($0.name): \($0.words)" }.joined(separator: "\n")]
        if !i.description.isEmpty { out.append("Description\n" + i.description) }
        if !i.acceptance.isEmpty { out.append("Acceptance Criteria\n" + i.acceptanceLines.map { "- " + $0 }.joined(separator: "\n")) }
        if !i.links.isEmpty { out.append(i.links.map { "\($0.relation) \($0.key)" }.joined(separator: "\n")) }
        return out.joined(separator: "\n\n")
    }

    /// All of it, for a question about the ticket.
    static func list(_ i: JiraItem, now: Date) -> [TicketFact] { top(i, now: now) + rest(i) }
}

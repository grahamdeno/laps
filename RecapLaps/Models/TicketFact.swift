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

    static func list(_ i: JiraItem, now: Date, calendar: Calendar = .current) -> [TicketFact] {
        func day(_ d: Date) -> String { d.formatted(.dateTime.month(.abbreviated).day().year()) }
        func has(_ s: String?) -> String? { s.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.flatMap { $0.isEmpty ? nil : $0 } }
        let late = !i.isDone && i.targetEnd.map { $0 < calendar.startOfDay(for: now) } ?? false
        var out = [TicketFact(name: "Status", words: i.status), TicketFact(name: "With", words: has(i.assignee) ?? "Nobody yet", warn: has(i.assignee) == nil && !i.isDone)]
        out.append(TicketFact(name: "Due", words: i.targetEnd.map { day($0) + (late ? ", late" : "") } ?? "No date", warn: late || i.targetEnd == nil && !i.isDone))
        if let d = i.targetStart { out.append(.init(name: "Starts", words: day(d))) }
        if let s = has(i.sprint) { out.append(.init(name: "Sprint", words: s)) }
        if let s = has(i.pi) { out.append(.init(name: "PI", words: s)) }
        if let s = has(i.commitment) { out.append(.init(name: "Commitment", words: s)) }
        if let s = has(i.priority) { out.append(.init(name: "Priority", words: s)) }
        if let s = has(i.points) { out.append(.init(name: "Points", words: s)) }
        out.append(.init(name: "Component", words: i.components.isEmpty ? "None" : i.components.joined(separator: ", "), warn: i.components.isEmpty && !i.isDone))
        if !i.labels.isEmpty { out.append(.init(name: "Labels", words: i.labels.joined(separator: ", "))) }
        if let d = i.created { out.append(.init(name: "Made", words: day(d))) }
        return out
    }
}

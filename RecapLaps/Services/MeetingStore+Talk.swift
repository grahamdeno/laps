import Foundation

// A thing as a page with its own conversation (0.83, drawings 104 to 107). Worked out from what's kept; nothing new is saved.
extension MeetingStore {
    /// What an id or key in an answer names. Nil: nothing the app has.
    func thing(_ id: String) -> ThingRef? {
        if let u = UUID(uuidString: id) {
            for r in [ThingRef.action(u), ThingRef.line(u)] where thingName(r) != nil { return r }
            return nil
        }
        return jira.item(id.uppercased()).map { ThingRef.jira($0.key) }
    }

    func top(_ r: ThingRef) -> PageTop? {
        guard let n = thingName(r) else { return nil }
        let p = n.project ?? ""
        if r.isJira {
            let on = jiraPage(r.id), i = jira.item(r.id)
            return PageTop(kind: .ticket, name: [i?.type ?? "", r.id].filter { !$0.isEmpty }.joined(separator: " "), project: on, symbol: i.map { JiraIcon.symbol($0.type) }, under: on.isEmpty ? "" : "in \(on)")
        }
        if let l = line(r) { return PageTop(kind: ThingKind(l.item.kind), name: TalkItem.short(n.title), project: p) }
        if r.kind == "question" { return PageTop(kind: .question, name: TalkItem.short(n.title), project: p) }
        return PageTop(kind: .action, name: TalkItem.short(n.title), project: p)
    }

    /// The project a ticket is kept under, by its page's name.
    private func jiraPage(_ key: String) -> String {
        guard let i = jira.item(key) else { return "" }
        return projects.first { jiraProject(forPage: $0.name) == i.project }?.name ?? ""
    }

    func subject(_ r: ThingRef) -> OneTalk.Subject? { top(r).map { .init(key: r.name, title: $0.name) } }

    /// Under its name on a card: "Orion. Ravi has it, still open".
    func thingLine(_ r: ThingRef) -> String {
        guard let n = thingName(r) else { return "" }
        let who: String
        if let o = n.owner, !o.isEmpty { who = isMe(o) ? "You have it" : "\(MeetingBrief.first(o)) has it" } else { who = "Nobody has it yet" }
        let state = line(r)?.item.kind == .decision ? "" : ", " + (isOpen(r) ? "still open" : "done")
        return [top(r).map { $0.words } ?? "", line(r)?.item.kind == .decision ? "" : who + state].filter { !$0.isEmpty }.joined(separator: ". ")
    }

    /// What the AI is told is on screen: everything the page shows about it.
    func thingWords(_ r: ThingRef) -> String {
        guard let n = thingName(r) else { return "" }
        var out = "the page of one \(top(r)?.kind.word.lowercased() ?? "thing"): \u{201C}\(n.title)\u{201D}"
        out += r.isJira ? " (Jira \(r.id))" : " [id \(r.id)]"
        if let p = n.project { out += ", on \(p)" }
        let holder: String = n.owner.map { o in isMe(o) ? "The reader has it" : "\(TeamName.owner(o)) has it" } ?? "Nobody has it"
        out += ". " + holder + (isOpen(r) ? ", open." : ", done.")
        if let a = action(r) {
            if let d = a.action.due, !d.isEmpty { out += " Due: \(d)." }
            out += " From the meeting \u{201C}\(a.meeting.title)\u{201D}."
        }
        if let i = r.isJira ? jira.item(r.id) : nil {
            out += " " + TicketFact.list(i, now: Date()).map { "\($0.name): \($0.words)" }.joined(separator: ". ") + "."
            let moved = TicketFact.moved(i.key, in: jira.lastDiff, due: i.targetEnd, was: nil)
            if !moved.isEmpty { out += " Changed in the last import: \(moved.joined(separator: "; "))." }
            let mine = jira.changes.filter { $0.key == i.key && $0.kind != .create }
            if !mine.isEmpty { out += " Changed here by the reader, not in Jira yet: " + mine.prefix(8).map { "\($0.field.isEmpty ? "Link" : $0.field): \($0.to.prefix(200)) (\($0.sentAt == nil ? "not sent yet" : TicketFact.sent($0, in: jira)))" }.joined(separator: "; ") + "." }
            let ideas = TicketFact.suggested(i.key, in: jira)
            if !ideas.isEmpty { out += " Suggested by the app, not decided: \(ideas.prefix(5).map(\.title).joined(separator: "; "))." }
            if !i.description.isEmpty { out += " Description: \(String(i.description.prefix(1500)))" }
            if !i.acceptance.isEmpty { out += " Acceptance criteria: \(i.acceptanceLines.prefix(12).joined(separator: "; "))" }
        }
        let before = waitsOn(r).compactMap { thingName($0)?.title }, after = waiting(for: r).compactMap { thingName($0)?.title }
        if !before.isEmpty { out += " Waits on: \(before.prefix(4).joined(separator: "; "))." }
        if !after.isEmpty { out += " Waiting on it: \(after.prefix(4).joined(separator: "; "))." }
        return out
    }
}

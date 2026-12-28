import Foundation

/// Something Jonas wrote before it was asked for (0.38, drawing approved 2026-12-28): after a meeting, for an action the user wants in Jira, or as the next step
/// for something stuck. It waits until the user sends it, keeps it or drops it. Jonas sends nothing and never changes Jira. Kept in jobs.json.
struct Started: Codable, Equatable, Identifiable {
    enum Kind: String, Codable {
        /// A new ticket, better words for one that's there, one that already covers it, a message, a meeting.
        case ticket, better, there, message, meeting
    }
    enum State: String, Codable { case waiting, done, dropped }

    var id = UUID()
    var kind: Kind
    var title: String
    var why: String
    var project: String?
    var meetingID: UUID?
    var actionID: UUID?
    /// The risk it moves (0.40).
    var riskID: UUID?
    var madeAt = Date()
    var changedAt = Date()
    var state: State = .waiting
    /// "Emailed to you", "Sent": what the user did with it.
    var outcome: String?

    // A ticket.
    /// The Jira item it's about, when there is one.
    var key: String?
    var jiraProject: String?
    var type: String?
    var parent: String?
    var component: String?
    var story: String = ""
    var doneWhen: [String] = []
    /// What the better words change, in a sentence.
    var changes: String?

    /// A message or a meeting's details.
    var draft: MailDraft?

    var isTicket: Bool { kind == .ticket || kind == .better || kind == .there }

    init(kind: Kind, title: String, why: String) { self.kind = kind; self.title = title; self.why = why }

    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        kind = try c.decode(Kind.self, forKey: .kind)
        title = try c.decode(String.self, forKey: .title)
        id = (try? c.decodeIfPresent(UUID.self, forKey: .id)) ?? UUID()
        why = (try? c.decodeIfPresent(String.self, forKey: .why)) ?? ""
        project = try? c.decodeIfPresent(String.self, forKey: .project)
        meetingID = try? c.decodeIfPresent(UUID.self, forKey: .meetingID)
        actionID = try? c.decodeIfPresent(UUID.self, forKey: .actionID)
        riskID = try? c.decodeIfPresent(UUID.self, forKey: .riskID)
        madeAt = (try? c.decodeIfPresent(Date.self, forKey: .madeAt)) ?? .distantPast
        changedAt = (try? c.decodeIfPresent(Date.self, forKey: .changedAt)) ?? madeAt
        // A state from a later version isn't waiting for an answer here.
        state = (try? c.decodeIfPresent(State.self, forKey: .state)) ?? .done
        outcome = try? c.decodeIfPresent(String.self, forKey: .outcome)
        key = try? c.decodeIfPresent(String.self, forKey: .key)
        jiraProject = try? c.decodeIfPresent(String.self, forKey: .jiraProject)
        type = try? c.decodeIfPresent(String.self, forKey: .type)
        parent = try? c.decodeIfPresent(String.self, forKey: .parent)
        component = try? c.decodeIfPresent(String.self, forKey: .component)
        story = (try? c.decodeIfPresent(String.self, forKey: .story)) ?? ""
        doneWhen = (try? c.decodeIfPresent([String].self, forKey: .doneWhen)) ?? []
        changes = try? c.decodeIfPresent(String.self, forKey: .changes)
        draft = try? c.decodeIfPresent(MailDraft.self, forKey: .draft)
    }

    // MARK: Its words

    var pill: String {
        switch kind {
        case .ticket: return "New Jira ticket"
        case .better: return "Better words for \(key ?? "a ticket")"
        case .there: return "Already in Jira"
        case .message: return "Message"
        case .meeting: return "Meeting"
        }
    }

    /// The line under it in a list.
    var short: String {
        if let outcome, state == .done { return "\(pill). \(outcome)" }
        switch kind {
        case .message: return draft.map { $0.to.isEmpty ? "The words are ready" : "To \(NextStep.list($0.to.map(Tell.first)))" } ?? pill
        case .meeting: return [draft?.length, draft.map { $0.to.isEmpty ? "" : "with \(NextStep.list($0.to.map(Tell.first)))" }].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " ")
        default: return key.map { "\(pill == "Already in Jira" ? "\(pill), \($0)" : pill)" } ?? pill
        }
    }

    /// "Story in ORION-12, Observability".
    var place: String {
        let t = type ?? "Story"
        return (parent.map { "\(t) in \($0)" } ?? jiraProject.map { "\(t) in \($0)" } ?? t) + (component.map { ", \($0)" } ?? "")
    }

    /// What Jira's own export says about it, which only the app may claim.
    static func proof(_ kind: Kind, exported: Date?) -> String {
        guard let exported else { return "There\u{2019}s no Jira export here, so I couldn\u{2019}t check for one like it." }
        let day = exported.formatted(.dateTime.month(.abbreviated).day())
        switch kind {
        case .ticket: return "I found nothing like it in your Jira export from \(day)."
        case .better, .there: return "From your Jira export of \(day)."
        default: return ""
        }
    }

    /// The email the user gets: everything to paste into the ticket, and never what wrote it.
    var ticketMail: (subject: String, body: String) {
        var out = kind == .better ? "Change \(key ?? "the ticket")\n" + (changes.map { "What changes: \($0)\n" } ?? "") + "\n" : ""
        out += "Summary: \(title)\n"
        if kind == .ticket {
            if let jiraProject { out += "Project: \(jiraProject)\n" }
            out += "Type: \(type ?? "Story")\n"
            if let parent { out += "\((type ?? "").lowercased() == "epic" ? "Parent" : "Epic"): \(parent)\n" }
        }
        if let component { out += "Component: \(component)\n" }
        if !story.isEmpty { out += "\nDescription:\n\(story)\n" }
        if !doneWhen.isEmpty { out += "\nAcceptance criteria:\n" + doneWhen.map { "- \($0)" }.joined(separator: "\n") + "\n" }
        return (kind == .better ? "Jira, change \(key ?? ""): \(title)" : "New Jira ticket: \(title)", out)
    }
}

/// Jira items that could already hold a piece of work: the ones with the most of its words, on the device.
enum JiraFit {
    static func near(_ text: String, in book: JiraBook, most: Int) -> [JiraItem] {
        let w = GapMatch.words(text)
        guard !w.isEmpty else { return [] }
        return book.items.compactMap { i -> (Int, JiraItem)? in
            let n = GapMatch.words(i.summary).intersection(w).count * 2 + GapMatch.words(String(i.description.prefix(600))).intersection(w).count
            return n > 1 ? (n, i) : nil
        }
        .sorted { $0.0 != $1.0 ? $0.0 > $1.0 : $0.1.key < $1.1.key }.prefix(most).map(\.1)
    }

    static func line(_ i: JiraItem, full: Bool) -> String {
        var s = "\(i.key) [\(i.type), \(i.status)\(i.components.first.map { ", " + $0 } ?? "")\(i.parent.map { ", in \($0)" } ?? "")] \(i.summary)"
        if full {
            if !i.description.isEmpty { s += "\n    \(i.description.prefix(500).replacingOccurrences(of: "\n", with: " "))" }
            if !i.acceptance.isEmpty { s += "\n    Acceptance criteria: \(i.acceptanceLines.prefix(6).joined(separator: "; "))" }
        }
        return s
    }
}

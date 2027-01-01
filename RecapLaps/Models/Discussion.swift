import Foundation

/// A discussion with your meetings: a question, Claude's answer, and follow-ups that carry the earlier turns.
/// Kept in discussions.json beside the glossary (synced the same way). From 0.8.5.
struct Discussion: Codable, Identifiable, Equatable {
    struct Turn: Codable, Identifiable, Equatable {
        var id: UUID
        var askedAt: Date
        var question: String
        var answer: String?
        var error: String?
        /// Up to three questions Claude suggests asking next.
        var followUps: [String]?
        /// Something the answer shows the reader should do, in one line, when there is one.
        var action: String?
        /// What the turn looked at, in words ("All meetings", "a project", "a meeting, Dec 22").
        var scopeWords: String?
        /// An email draft or a meeting's details written in an action chat (0.9.1).
        var draft: MailDraft?
        /// The rest of them, when several were asked for at once (0.75).
        var moreDrafts: [MailDraft]? = nil
        var allDrafts: [MailDraft] { (draft.map { [$0] } ?? []) + (moreDrafts ?? []) }
        /// Changes to the user's records this turn proposed, and what became of each (0.9.6).
        var changes: [ChatChange]? = nil
        /// What it was about and the device it was said on (0.75): the page it was asked on, so one conversation can be read a subject at a time.
        var aboutKey: String? = nil
        var aboutTitle: String? = nil
        var aboutScope: String? = nil
        var device: String? = nil
        /// Photos and files sent with it (0.78). Optional; older files load.
        var attached: [TurnAttachment]? = nil

        /// The day's line in what goes back to the AI: "(about ORION) ".
        var aboutWords: String { (aboutTitle ?? "").isEmpty ? "" : "(about \(aboutTitle ?? "")) " }
    }

    var id: UUID
    var createdAt: Date
    var updatedAt: Date
    /// "all", "project:<name>" or "meeting:<uuid>".
    var scope: String
    var turns: [Turn]
    /// Set when this is a chat about one action item (0.9.1); the scope is then that action's meeting.
    var actionID: UUID?

    init(id: UUID = UUID(), scope: DiscussionScope = .all, now: Date = Date()) {
        self.id = id
        createdAt = now
        updatedAt = now
        self.scope = scope.raw
        turns = []
    }

    var title: String { turns.first.map { AskQuote.read($0.question).question } ?? "New discussion" }
    var scopeValue: DiscussionScope { DiscussionScope(raw: scope) }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        createdAt = (try? c.decodeIfPresent(Date.self, forKey: .createdAt)) ?? Date()
        updatedAt = (try? c.decodeIfPresent(Date.self, forKey: .updatedAt)) ?? createdAt
        scope = (try? c.decodeIfPresent(String.self, forKey: .scope)) ?? "all"
        turns = ((try? c.decodeIfPresent([Lossy<Turn>].self, forKey: .turns)) ?? []).compactMap(\.value)
        actionID = try? c.decodeIfPresent(UUID.self, forKey: .actionID)
    }
}

/// What a discussion reads: every kept meeting, one project's meetings, or one meeting.
enum DiscussionScope: Equatable, Hashable {
    case all
    case project(String)
    case meeting(UUID)

    init(raw: String) {
        if raw.hasPrefix("project:") { self = .project(String(raw.dropFirst(8))) }
        else if raw.hasPrefix("meeting:"), let id = UUID(uuidString: String(raw.dropFirst(8))) { self = .meeting(id) }
        else { self = .all }
    }

    var raw: String {
        switch self {
        case .all: return "all"
        case .project(let p): return "project:\(p)"
        case .meeting(let id): return "meeting:\(id.uuidString)"
        }
    }

    /// The meetings in scope, from the kept meetings.
    func meetings(_ all: [Meeting]) -> [Meeting] {
        switch self {
        case .all: return all.filter { !$0.isOwn }
        case .project(let p):
            // projects(of:) already folds merged names into the page's name.
            let k = MeetingLibrary.key(MeetingLibrary.aliases[MeetingLibrary.key(p)] ?? p)
            return all.filter { m in MeetingLibrary.projects(of: m).contains { MeetingLibrary.key($0) == k } }
        case .meeting(let id): return all.filter { $0.id == id }
        }
    }

    func words(_ all: [Meeting]) -> String {
        switch self {
        case .all: return "All meetings"
        case .project(let p): return p
        case .meeting(let id):
            guard let m = all.first(where: { $0.id == id }) else { return "One meeting" }
            return "\(m.title), \(m.startedAt.formatted(.dateTime.month(.abbreviated).day()))"
        }
    }

    /// "About COMET: …" from a project shelf starts a discussion scoped to that project.
    static func from(question: String, projects: [String]) -> (scope: DiscussionScope, question: String) {
        guard question.hasPrefix("About "), let r = question.range(of: ": ") else { return (.all, question) }
        let name = String(question[question.index(question.startIndex, offsetBy: 6)..<r.lowerBound])
        guard let p = projects.first(where: { MeetingLibrary.key($0) == MeetingLibrary.key(name) }) else { return (.all, question) }
        return (.project(p), String(question[r.upperBound...]))
    }
}

/// Reading Claude's reply to a discussion turn: the answer, then FOLLOW-UPS and ACTION when present.
enum DiscussionReply {
    static func parse(_ reply: String) -> (answer: String, followUps: [String], action: String?) {
        var answerLines: [String] = []
        var followUps: [String] = []
        var action: String?
        var inFollowUps = false
        for raw in reply.components(separatedBy: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            let upper = line.uppercased()
            if upper.hasPrefix("FOLLOW-UPS:") || upper.hasPrefix("FOLLOW UPS:") || upper.hasPrefix("**FOLLOW-UPS:**") {
                inFollowUps = true
                continue
            }
            if upper.hasPrefix("ACTION:") || upper.hasPrefix("**ACTION:**") {
                let t = line.replacingOccurrences(of: "**", with: "")
                let v = t.dropFirst("ACTION:".count).trimmingCharacters(in: .whitespaces)
                if !v.isEmpty, v.lowercased() != "none" { action = v }
                inFollowUps = false
                continue
            }
            if inFollowUps {
                if line.isEmpty { continue }
                // Only the leading marker goes ("- ", "• ", "2. "), so "due Dec 22" keeps its number (Fable, 0.8.5).
                let q = line.replacingOccurrences(of: "^([-•*]|\\d+[.)])\\s*", with: "", options: .regularExpression)
                    .trimmingCharacters(in: .whitespaces)
                if !q.isEmpty, followUps.count < 3 { followUps.append(q) }
                continue
            }
            answerLines.append(raw)
        }
        let answer = answerLines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        return (answer.isEmpty ? reply.trimmingCharacters(in: .whitespacesAndNewlines) : answer, followUps, action)
    }

    /// The earlier turns that go with a follow-up: the last 10 in full, and the questions before them in a line.
    static func earlier(_ turns: [Discussion.Turn], keep: Int = 10) -> String {
        let answered = turns.filter { $0.answer != nil }
        guard !answered.isEmpty else { return "" }
        let recent = answered.suffix(keep)
        let older = answered.dropLast(recent.count)
        var out = "EARLIER IN THIS DISCUSSION (oldest first):\n"
        if !older.isEmpty {
            out += "Earlier questions, answers not repeated: " + older.suffix(40).map(\.question).joined(separator: " | ") + "\n"
        }
        for t in recent {
            let with = (t.attached ?? []).map(\.words).joined(separator: ", ")
            out += "\nQ: \(t.aboutWords)\(t.question)\(with.isEmpty ? "" : " (sent with \(with))")\nA: \(t.answer ?? "")\n"
            for d in t.allDrafts where d.kind == .email { out += "(Your draft then, to \(d.to.map(TeamName.short).joined(separator: ", ")): \(String(d.body.prefix(1500))))\n" }
            for c in t.changes ?? [] { out += c.forTheAI + "\n" }
            // An answer from before 0.27 could point at a card that never came, and the next one believed it.
            if (t.changes ?? []).isEmpty, ChatProposal.saysTap(t.answer ?? "") { out += "(No change came with this answer. The reader had nothing to tap, and nothing is waiting.)\n" }
        }
        return out + "\n"
    }
}

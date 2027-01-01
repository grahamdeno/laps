import Foundation

// Today as a loop (0.76, drawing 90, approved 2026-12-31): Jonas prepares something, the user takes it outside the app, and Jonas listens for what became of it. Kept in jobs.json; never sent to Google Drive.

/// One finished piece of work the user took to do something with outside the app.
struct Handed: Codable, Equatable, Identifiable {
    /// A ticket for Jira, a change request, a message, a meeting to set up, or something else.
    enum Kind: String { case ticket, request, message, meeting, other }

    var id = UUID()
    /// What the user has to do with it: "Put the change request in".
    var title: String
    var kind: String
    var who: String?
    var project = ""
    /// What was written, so it can be changed and given again.
    var words = ""
    /// The action it's for, and that action's meeting.
    var action: UUID?
    var meeting: UUID?
    /// What it was on Today.
    var matter: String?
    /// The Jira item it changes, or the title a new one will have. "*" is the whole list of Jira changes.
    var jira: String?
    var at = Date()
    /// "", "did" or "dropped".
    var state = ""
    var doneAt: Date?
    /// How it's known: "You said so", "Heard in Vendor sync", "In your Jira export".
    var how: String?
    var quote: String?
    var heardIn: UUID?
    /// Not before then: the user said tomorrow.
    var after: Date?
    /// Why it wasn't done, in the user's words.
    var why: String?
    var changedAt = Date()

    init(title: String, kind: Kind, who: String? = nil, project: String = "", words: String = "") {
        self.title = title; self.kind = kind.rawValue; self.who = who; self.project = project; self.words = String(words.prefix(6000))
    }

    var known: Kind { Kind(rawValue: kind) ?? .other }
    var isOpen: Bool { state.isEmpty }
    /// The user said another day, and it isn't that day yet.
    func waits(_ now: Date) -> Bool { (after ?? .distantPast) > now }

    /// Where it goes.
    var place: String {
        switch known {
        case .ticket: return "Jira"
        case .request: return "Change request"
        case .message: return "Message"
        case .meeting: return "Your calendar"
        case .other: return "Yours"
        }
    }
    /// "Jira. Sent to you Thursday".
    func under(_ now: Date) -> String {
        let when = Calendar.current.isDate(at, inSameDayAs: now) ? "at \(at.clock)" : TodayTalk.near(at, now)
        let base = "\(place). \(known == .message ? "Opened" : "Sent to you") \(when)"
        guard let after, after > now else { return base }
        return base + ". You said \(TodayTalk.near(after, now))"
    }
    /// Two days and nothing heard.
    func isOld(_ now: Date) -> Bool { now.timeIntervalSince(at) > 2 * 86_400 }

    /// The evening's question.
    var question: String { known == .message ? "I opened this for you: \(Tell.lower(title)). Did you send it?" : "I gave you this: \(Tell.lower(title)). Did you do it?" }
    /// What a meeting is listened to for.
    var listenFor: String { "Did this happen: \(title)" }

    /// What an email to the user is for, from its own words: a change request by what it's called, anything else by its subject.
    static func toMe(subject: String, body: String) -> Handed {
        let s = subject.trimmingCharacters(in: .whitespacesAndNewlines), all = (s + "\n" + body).lowercased()
        let request = all.contains("change request") || all.contains("/label ~") || all.range(of: #"(?m)^#{0,4} ?\**change details"#, options: .regularExpression) != nil
        let ticket = !request && (s.lowercased().contains("ticket") || all.contains("acceptance criteria"))
        return Handed(title: request ? "Put in the change request" + (s.isEmpty ? "" : ": \(s)") : ticket ? "Put the ticket in Jira" + (s.isEmpty ? "" : ": \(s)") : s.isEmpty ? "Use what I sent you" : "Use this: \(s)", kind: request ? .request : ticket ? .ticket : .other, words: body)
    }

    /// The same thing given again takes the older one's place.
    func replaces(_ o: Handed) -> Bool {
        guard o.isOpen, o.id != id else { return false }
        if let action, action == o.action { return o.known == known }
        if let jira, jira == o.jira { return true }
        return o.known == known && KnowHow.plain(o.who ?? "") == KnowHow.plain(who ?? "") && GapMatch.similar(o.title, title)
    }

    /// Two devices: an answer beats none, then the later.
    static func both(_ a: Handed, _ b: Handed) -> Handed { a.changedAt >= b.changedAt ? a : b }

    /// What Jira's export shows by itself: the item is there under that title, or the change is in it.
    static func inJira(_ h: Handed, _ book: JiraBook) -> Bool {
        guard h.isOpen, let j = h.jira, let at = book.importedAt, at > h.at else { return false }
        if j == "*" { return !book.changes.contains { ($0.sentAt ?? .distantFuture) <= h.at.addingTimeInterval(60) } }
        if let i = book.item(j) { return !i.proposed && MeetingLibrary.key(i.summary) == MeetingLibrary.key(Self.bare(h.title)) }
        return book.items.contains { !$0.proposed && MeetingLibrary.key($0.summary) == MeetingLibrary.key(j) }
    }
    /// A title without what to do with it: "Change KEY-1 in Jira: Better boards" is "Better boards".
    static func bare(_ t: String) -> String { t.range(of: ": ").map { String(t[$0.upperBound...]) } ?? t }
}

extension Handed {
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        func maybe<T: Decodable>(_ k: CodingKeys) -> T? { (try? c.decodeIfPresent(T.self, forKey: k)) ?? nil }
        self.init(title: try c.decode(String.self, forKey: .title), kind: .other)
        id = maybe(.id) ?? UUID()
        kind = maybe(.kind) ?? Kind.other.rawValue
        who = maybe(.who); project = maybe(.project) ?? ""; words = maybe(.words) ?? ""
        action = maybe(.action); meeting = maybe(.meeting); jira = maybe(.jira); matter = maybe(.matter)
        at = maybe(.at) ?? .distantPast
        // A state from a later version isn't waiting for an answer here.
        state = maybe(.state) ?? ""
        doneAt = maybe(.doneAt); how = maybe(.how); quote = maybe(.quote); heardIn = maybe(.heardIn)
        after = maybe(.after); why = maybe(.why)
        changedAt = maybe(.changedAt) ?? at
    }
}

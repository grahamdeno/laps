import Foundation

/// The one thing an answer is about (0.83, drawing 105, approved by the product owner 2027-01-01): the AI names it on a line of its own, which the app reads and never shows. ITEM: it's surely that one, so the
/// conversation's title follows. MAYBE: it could be one of these, so the user is asked before anything is answered.
enum TalkItem {
    static let prompt = """

        WHICH THING IT'S ABOUT: when your answer is about exactly one action, page line or Jira ticket you looked up, end with a \
        line "ITEM: " and its id or Jira key, exactly as given to you. When the question is about several, or about a project, \
        person or meeting as a whole, leave the line out. When the reader clearly means one thing they already have but their \
        words don't say which ("that login thing"), look for it first. If one or two things fit and you can't be sure, don't \
        answer yet: write only "MAYBE: " and their ids or keys, at most three, separated by commas. Don't do that when the \
        conversation already says which one they mean, or when they just told you. These lines are only for the app: never \
        mention them, and never write an id anywhere else.
        """

    struct Found: Equatable { var text: String; var item: String?; var maybe: [String] = [] }

    /// The reply without those lines, and what they said.
    static func read(_ reply: String) -> Found {
        var out = Found(text: reply), kept: [String] = []
        for line in reply.components(separatedBy: "\n") {
            guard let (kind, ids) = ids(in: line) else { kept.append(line); continue }
            if kind == "ITEM" { if ids.count == 1 { out.item = ids[0] } } else { out.maybe = Array(ids.prefix(3)) }
        }
        out.text = kept.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        return out
    }

    static func isLine(_ line: String) -> Bool { ids(in: line) != nil }

    private static func ids(in line: String) -> (String, [String])? {
        let t = line.trimmingCharacters(in: CharacterSet(charactersIn: " \t\r*`#-•"))
        guard let r = t.range(of: #"^(ITEM|MAYBE):"#, options: .regularExpression) else { return nil }
        let form = #"[0-9A-Fa-f]{8}(-[0-9A-Fa-f]{4}){3}-[0-9A-Fa-f]{12}|\b[A-Z][A-Z0-9]{1,9}-\d+\b"#
        var rest = Substring(t[r.upperBound...]), found: [String] = []
        while let m = rest.range(of: form, options: .regularExpression) {
            found.append(String(rest[m]))
            rest = rest[m.upperBound...]
        }
        return (String(t[..<r.upperBound].dropLast()), found)
    }

    /// A name that fits at the top of a page: "Work with Tom W. to flesh out the tickets" is "Work with Tom W.". The whole words are on the page.
    static func short(_ text: String, most: Int = 30) -> String {
        let t = text.trimmingCharacters(in: CharacterSet(charactersIn: " \n."))
        guard t.count > most else { return t }
        var out = ""
        for w in t.split(separator: " ") {
            if out.count + w.count + 1 > most { break }
            out += (out.isEmpty ? "" : " ") + w
        }
        // Where a new part begins, if enough came before it.
        for cut in [" to ", ", ", " so ", " because ", " before ", " for ", " by "] {
            if let r = (out + " ").range(of: cut), out.distance(from: out.startIndex, to: r.lowerBound) >= 12 { out = String(out[..<r.lowerBound]) }
        }
        let loose: Set<String> = ["to", "the", "a", "an", "for", "of", "and", "or", "with", "by", "in", "on", "at", "from", "is", "its"]
        var w = out.split(separator: " ").map(String.init)
        while w.count > 2, let l = w.last, loose.contains(l.lowercased()) { w.removeLast() }
        let s = w.joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: ",;:"))
        return s.isEmpty ? String(t.prefix(most)) : s
    }
}

extension OneTalk.Subject {
    /// The one thing it is, when it's that: an action, a line on a project's page, or a ticket.
    var thing: ThingRef? { Self.thing(key) }
    /// "m-action-5F…", as Today marks what was on top, is "action:5F…". A question goes by its words there, so it has none.
    static func fromToday(_ key: String) -> String? {
        for (was, now) in [("m-action-", "action:"), ("m-date-", "line:"), ("m-risk-", "line:"), ("m-ask-", "line:"), ("m-ticket-", "jira:")] where key.hasPrefix(was) { return now + key.dropFirst(was.count) }
        return nil
    }
    static func thing(_ key: String) -> ThingRef? {
        for k in ["action", "line", "jira"] where key.hasPrefix(k + ":") { return ThingRef(kind: k, id: String(key.dropFirst(k.count + 1))) }
        return nil
    }
}

extension Matter.Ref {
    /// The same thing, as its own page knows it.
    var thing: ThingRef? {
        switch kind {
        case "action": return ThingRef(kind: "action", id: id)
        case "date", "risk", "ask": return ThingRef(kind: "line", id: id)
        case "ticket": return .jira(id)
        case "question": return .question(id, project: project)
        default: return nil
        }
    }
}

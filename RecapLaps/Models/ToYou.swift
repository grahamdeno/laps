import Foundation

/// The user's own name in a sentence, said to them (0.73, his ask): "Graham has the plan" is "You have the plan". Jonas works for them; they're never one more name on the team.
/// Only for words shown to them, never for words they'll send.
enum ToYou {
    /// Said about them alone; with "he" or "her" after it, the sentence is left as it was, since only half of it could be turned.
    private static let others = Set(["he", "him", "his", "she", "her", "hers", "himself", "herself"])
    private static let verbs = ["has": "have", "is": "are", "was": "were", "does": "do", "isn't": "aren't", "isn\u{2019}t": "aren\u{2019}t", "wasn't": "weren't", "wasn\u{2019}t": "weren\u{2019}t", "hasn't": "haven't", "hasn\u{2019}t": "haven\u{2019}t",
                                "doesn't": "don't", "doesn\u{2019}t": "don\u{2019}t", "goes": "go"]
    private static let notVerbs = Set(["as", "this", "his", "yes", "always", "perhaps", "across", "its", "thus", "plus", "versus", "besides", "afterwards", "towards"])

    /// "owns" is "own", "tries" is "try", "pushes" is "push". Nil when it isn't a verb said of one person.
    static func plain(_ verb: String) -> String? {
        if let v = verbs[verb] { return v }
        guard verb.count > 3, verb == verb.lowercased(), verb.hasSuffix("s"), !verb.hasSuffix("ss"), !verb.hasSuffix("us"), !notVerbs.contains(verb), verb.allSatisfy(\.isLetter) else { return nil }
        if verb.hasSuffix("ies") { return verb.dropLast(3) + "y" }
        for e in ["shes", "ches", "sses", "xes", "zes"] where verb.hasSuffix(e) { return String(verb.dropLast(2)) }
        return String(verb.dropLast())
    }

    /// `names`: the user's name as it may be written, the longest first.
    static func say(_ text: String, names: [String]) -> String {
        let names = names.filter { $0.count > 1 }.sorted { $0.count > $1.count }
        guard !names.isEmpty, names.contains(where: { text.range(of: $0, options: .caseInsensitive) != nil }) else { return text }
        let any = names.map(NSRegularExpression.escapedPattern).joined(separator: "|")
        guard let p = try? NSRegularExpression(pattern: "(?i)(?<![\\w@./\u{2019}'-])(?:\(any))(?![\\w@/-])(['\u{2019}]s(?!\\w))?(?: ([A-Za-z'\u{2019}]+))?") else { return text }
        let whole = NSRange(text.startIndex..., in: text), hits = p.matches(in: text, range: whole)
        guard !hits.isEmpty else { return text }
        // Quoted speech stays as it was said.
        let quoted = (try? NSRegularExpression(pattern: "\u{201C}[^\u{201D}]*\u{201D}"))?.matches(in: text, range: whole).map(\.range) ?? []
        var out = text
        for h in hits.reversed() {
            guard let r = Range(h.range, in: text), !quoted.contains(where: { NSLocationInRange(h.range.location, $0) }) else { continue }
            let end = text[r.upperBound...].firstIndex { ".!?\n".contains($0) } ?? text.endIndex
            let rest = Set(text[r.upperBound..<end].lowercased().split { !$0.isLetter }.map(String.init))
            // "Alex runs the test and sends the list": a second verb would be left behind.
            if let more = text[r.upperBound..<end].range(of: #"\b(and|then) [a-z]+s (the|it|a|an|them|to|with|for)\b"#, options: .regularExpression), let w = text[more].split(separator: " ").dropFirst().first, plain(String(w)) != nil { continue }
            let next = Range(h.range(at: 2), in: text).map { String(text[$0]) }
            guard rest.isDisjoint(with: others), !others.contains((next ?? "").lowercased()) else { continue }
            let before = text[..<r.lowerBound].reversed().first { $0 != " " }, starts = before == nil || ".!?:\n\u{2022}".contains(before!)
            var said = h.range(at: 1).location != NSNotFound ? "your" : "you"
            if starts { said = said.prefix(1).uppercased() + said.dropFirst() }
            if let next {
                // Before a verb he's the one doing it: "asked Graham twice" isn't.
                said += " " + (h.range(at: 1).location == NSNotFound ? plain(next) ?? next : next)
            }
            if let o = Range(h.range, in: out) { out.replaceSubrange(o, with: said) }
        }
        return out
    }

    /// The other way round, for words the user says about themselves (0.76): "You sent the list" is "I sent the list", "Ravi asked you to call" is "Ravi asked me to call". Quoted speech stays.
    static func asMe(_ text: String) -> String {
        let parts = text.split(separator: "\u{201C}", omittingEmptySubsequences: false).map(String.init)
        return parts.enumerated().map { n, p in
            guard n > 0, let end = p.firstIndex(of: "\u{201D}") else { return turn(p) }
            return "\u{201C}" + p[...end] + turn(String(p[p.index(after: end)...]))
        }.joined()
    }
    private static func turn(_ s: String) -> String {
        var t = s
        for (from, to) in [(#"\b[Yy]ou(['\u2019])re\b"#, "I$1m"), (#"\b[Yy]ou are\b"#, "I am"), (#"\b[Yy]ou were\b"#, "I was"), (#"\bYour\b"#, "My"), (#"\byour\b"#, "my"), (#"\byours\b"#, "mine"), (#"\bYou\b"#, "I"),
                           // Done to them: at the end, after "to" or "with", or before what they're asked.
                           (#"\b(to|for|with|from|by|at|about|on|behind|than) you\b"#, "$1 me"), (#"\byou(?=\s*([.,;:!?)]|$)|\s(to|the|a|an|for|about|when|if|whether|on|in|by|with|and|yet|today|tomorrow)\b)"#, "me"), (#"\byou\b"#, "I")] {
            t = t.replacingOccurrences(of: from, with: to, options: .regularExpression)
        }
        return t
    }
}

import Foundation

/// What people go by (0.78, drawing 98, approved 2027-01-01): "MAJ Ellis" for Rowan Ellis, shown, written and said everywhere. Someone without one is shown as a first name and last initial. The full name stays
/// in the people list, so invites still match. Worked out from the people list; nothing else is kept.
enum GoesBy {
    private struct Book {
        var called: [String: String] = [:]
        var whole: [String: String] = [:]
        var sharedFirst = Set<String>()
        var swaps: [String: String] = [:]
        var pattern: NSRegularExpression?
        var isEmpty: Bool { called.isEmpty && sharedFirst.isEmpty && swaps.isEmpty }
    }
    private static let lock = NSLock()
    nonisolated(unsafe) private static var book = Book()
    private static func now() -> Book { lock.lock(); defer { lock.unlock() }; return book }

    /// Ranks in front of a last name: how they're said, and never a first name.
    static let ranks: [String: String] = ["PVT": "Private", "PFC": "Private First Class", "SPC": "Specialist", "CPL": "Corporal", "SGT": "Sergeant", "SSG": "Staff Sergeant", "SFC": "Sergeant First Class", "MSG": "Master Sergeant",
                                          "1SG": "First Sergeant", "SGM": "Sergeant Major", "CSM": "Command Sergeant Major", "WO1": "Warrant Officer One", "CW2": "Chief", "CW3": "Chief", "CW4": "Chief", "CW5": "Chief", "2LT": "Second Lieutenant",
                                          "1LT": "First Lieutenant", "LT": "Lieutenant", "CPT": "Captain", "MAJ": "Major", "LTC": "Lieutenant Colonel", "COL": "Colonel", "BG": "Brigadier General", "MG": "Major General", "LTG": "Lieutenant General", "GEN": "General"]

    /// `names`: everyone else who's known, so a first name two people share isn't taken for one of them.
    static func set(_ people: [Person], names: [String] = []) {
        var b = Book(), firsts: [String: Set<String>] = [:], shorts: [String: Set<String>] = [:]
        func key(_ n: String) -> String { PersonName.key(n) }
        func first(_ n: String) -> String { key(n).split(separator: " ").first.map(String.init) ?? "" }
        let everyone = people.map(\.name) + names
        // One person under two names isn't two people.
        var same: [String: String] = [:]
        for p in people { for o in p.others where o.contains(" ") { same[key(o)] = key(p.name) } }
        for n in everyone where n.contains(" ") { let k = same[key(n)] ?? key(n); firsts[first(n), default: []].insert(k); shorts[TeamName.plain(n).lowercased(), default: []].insert(k) }
        b.sharedFirst = Set(firsts.filter { $0.value.count > 1 }.keys)
        for p in people {
            guard let c = p.called?.trimmingCharacters(in: .whitespacesAndNewlines), !c.isEmpty else { continue }
            b.called[key(p.name)] = c
            for o in p.others where o.contains(" ") { b.called[key(o)] = b.called[key(o)] ?? c }
            b.called[key(c)] = c
            b.whole[c.lowercased()] = p.name
            b.swaps[c] = c
            for o in [p.name] + (p.also ?? []) where o.contains(" ") { b.swaps[o] = c; b.swaps[PersonName.clean(o)] = c }
            let s = TeamName.plain(p.name)
            if s != p.name, shorts[s.lowercased()]?.count == 1 { b.called[key(s)] = c; b.swaps[s] = c }
        }
        // Everyone else, short when only one person is.
        for n in everyone where n.contains(" ") && b.swaps[n] == nil && b.called[key(n)] == nil {
            let s = TeamName.plain(n)
            if s.hasSuffix("."), shorts[s.lowercased()]?.count == 1 { b.swaps[n] = s }
        }
        // A first name alone, for someone who goes by something else and is the only one with it.
        var alone: [String] = []
        for p in people where b.called[key(p.name)] != nil && p.name.contains(" ") {
            guard let f = p.name.split(separator: " ").first.map(String.init), let c = b.called[key(p.name)], f.count > 1, firsts[first(p.name)]?.count == 1, !NameMarks.words.contains(f.lowercased()),
                  // "Kevin" stays "Kevin" beside someone just called Kevin, and "Tom" isn't made longer where "Tom R." is what they go by.
                  !c.lowercased().hasPrefix(f.lowercased()), b.swaps[f] == nil else { continue }
            b.swaps[f] = c
            alone.append(f)
        }
        if !b.swaps.isEmpty {
            func esc(_ s: String) -> String { NSRegularExpression.escapedPattern(for: s) }
            let long: [String] = b.swaps.keys.filter { !alone.contains($0) }.sorted { a, c in a.count != c.count ? a.count > c.count : a > c }
            let whole: [String] = long.map(esc), one: [String] = alone.sorted { $0.count > $1.count }.map(esc)
            var parts: [String] = []
            let end = "(?![\\p{L}\\p{N}])"
            if !whole.isEmpty { parts.append("(?:" + whole.joined(separator: "|") + ")" + end) }
            // A first name with another last name after it is somebody else.
            if !one.isEmpty { parts.append("(?:" + one.joined(separator: "|") + ")(?![\\p{L}\\p{N}]|\\s+\\p{Lu}\\p{Ll})") }
            let all = parts.joined(separator: "|")
            b.pattern = try? NSRegularExpression(pattern: "(?<![\\p{L}\\p{N}@.])(?:" + all + ")")
        }
        lock.lock(); book = b; lock.unlock()
    }

    /// What the user calls them, or nil.
    static func called(_ name: String) -> String? {
        let b = now()
        return b.called.isEmpty ? nil : b.called[PersonName.key(name)]
    }
    /// The full name for what someone goes by.
    static func whole(_ called: String) -> String? { now().whole[called.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()] }
    static var all: [String] { Array(Set(now().whole.values.compactMap { called($0) })) }
    static func isShared(_ name: String) -> Bool {
        let b = now()
        return !b.sharedFirst.isEmpty && PersonName.key(name).split(separator: " ").first.map { b.sharedFirst.contains(String($0)) } ?? false
    }

    /// How someone is shown: what they go by, else "Dana R.", else the whole name when two people would read the same.
    static func shown(_ name: String) -> String {
        if let c = called(name) { return c }
        return now().swaps[name] ?? now().swaps[PersonName.clean(name)] ?? name
    }

    /// A sentence with people as they're shown.
    static func say(_ text: String) -> String {
        let b = now()
        guard let p = b.pattern, !text.isEmpty else { return text }
        let found = p.matches(in: text, range: NSRange(text.startIndex..., in: text))
        guard !found.isEmpty else { return text }
        var out = "", at = text.startIndex
        for m in found {
            guard let r = Range(m.range, in: text) else { continue }
            out += text[at..<r.lowerBound]
            let put = b.swaps[String(text[r])] ?? String(text[r])
            out += put
            at = r.upperBound
            // "…with Dana Reyes." ends with one full stop, not two.
            if put.hasSuffix("."), at < text.endIndex, text[at] == ".", text.index(after: at) == text.endIndex || text[text.index(after: at)] != "." { at = text.index(after: at) }
        }
        return out + text[at...]
    }

    /// Out loud: "MAJ Ellis" is Major Ellis.
    static func aloud(_ text: String) -> String {
        guard let p = rankPattern else { return text }
        var out = text
        for m in p.matches(in: text, range: NSRange(text.startIndex..., in: text)).reversed() {
            guard let r = Range(m.range(at: 1), in: out), let w = ranks[String(out[r])] else { continue }
            out.replaceSubrange(r, with: w)
        }
        return out
    }
    private static let rankPattern: NSRegularExpression? = {
        let list = ranks.keys.sorted { $0.count > $1.count }.joined(separator: "|")
        return try? NSRegularExpression(pattern: "(?<![\\p{L}\\p{N}-])(" + list + ")\\.?(?= \\p{Lu}\\p{Ll})")
    }()

    // MARK: A list the user pastes

    struct Line: Identifiable, Equatable { var name: String; var goesBy: String; var also: [String] = []; var id: String { PersonName.key(name) } }

    /// "Ray, R. Vega" typed with commas.
    static func parts(_ s: String) -> [String] { s.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty } }

    /// "Rowan Ellis = MAJ Ellis", one on each line; after a semicolon, other ways they're called. Nothing after it, or "?", is someone whose name isn't known yet.
    static func read(_ text: String) -> [Line] {
        var out: [Line] = []
        for raw in text.split(whereSeparator: \.isNewline) {
            let s = raw.trimmingCharacters(in: CharacterSet(charactersIn: " \t-\u{2022}*"))
            guard let cut = s.range(of: #"\s*(=|:|\t|\bgoes by\b)\s*"#, options: [.regularExpression, .caseInsensitive]) else { continue }
            let name = PersonName.clean(String(s[..<cut.lowerBound])), rest = s[cut.upperBound...].split(separator: ";").map { $0.trimmingCharacters(in: CharacterSet(charactersIn: " \"\u{201C}\u{201D},")) }
            guard name.contains(" "), !out.contains(where: { $0.id == PersonName.key(name) }) else { continue }
            let by = rest.first ?? ""
            out.append(.init(name: name, goesBy: by == "?" ? "" : String(by.prefix(40)), also: rest.dropFirst().flatMap { $0.split(separator: ",") }.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }))
        }
        return out
    }
}

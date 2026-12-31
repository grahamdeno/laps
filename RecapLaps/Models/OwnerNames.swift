import Foundation

// Whose work something is, read from the words an action's owner was written with (0.15, approved 2026-12-25): one person, several, or a
// team. Speech is spelled the way it sounds, so one person can end up under two names; the user is asked, and nothing is joined by a guess.

enum OwnerNames {
    struct Who: Equatable {
        var people: [String] = []
        /// "Infrastructure team", "Everyone": work given to a group, not to a person.
        var group: String?
        var isNobody: Bool { people.isEmpty && group == nil }
    }

    private static let groupWords: Set<String> = ["team", "teams", "group", "everyone", "everybody", "all", "both", "staff", "office", "board", "department", "crew", "leads"]
    private static let nobody: Set<String> = ["unknown", "nobody", "no one", "someone", "tbd", "unassigned", "none", "n/a", "other speaker"]

    /// The names in an owner's words. `me`: what the user's own work goes under.
    static func read(_ raw: String?, knowHow: KnowHow = KnowHow(), me: String = "") -> Who {
        let t = (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, !nobody.contains(t.lowercased()) else { return Who() }
        // "facilitator (tagged Dana, possibly you)" is what somebody did, not who.
        if t.contains("("), !t.replacingOccurrences(of: #"\([^)]*\)?"#, with: "", options: .regularExpression).contains(where: \.isUppercase), !t.lowercased().hasPrefix("you") { return Who() }
        var out = Who()
        for part in parts(t) {
            let words = part.lowercased().split { !$0.isLetter && $0 != "'" && $0 != "\u{2019}" }.map(String.init)
            guard let first = words.first, !nobody.contains(part.lowercased()) else { continue }
            if first == "you", !me.isEmpty { add(me, &out) }
            else if isTeam(part, knowHow) || (!part.contains("(") && !groupWords.isDisjoint(with: words)) { if out.group == nil { out.group = part } }
            else { add(part, &out) }
        }
        return out
    }

    /// A team's name, or enough of it: "Cyber" for Cyber Security.
    private static func isTeam(_ s: String, _ k: KnowHow) -> Bool {
        let key = Subject.key(s)
        return k.areas.contains { $0.id == key || (key.count >= 4 && $0.id.hasPrefix(key)) }
    }

    private static func add(_ n: String, _ out: inout Who) {
        if !out.people.contains(where: { key($0) == key(n) }) { out.people.append(n) }
    }

    /// "Ana Diaz and Bo Park", "Ana & Bo", "Ana / Security". "Diaz, Ana" is one person. Nothing inside brackets splits.
    static func parts(_ raw: String) -> [String] {
        var out = [""], depth = 0
        var rest = Substring(raw)
        while let c = rest.first {
            if c == "(" { depth += 1 } else if c == ")" { depth = max(0, depth - 1) }
            if depth == 0, let mark = [" and ", " & ", " / ", "/", "; ", " with "].first(where: { rest.hasPrefix($0) }) {
                out.append("")
                rest = rest.dropFirst(mark.count)
                continue
            }
            out[out.count - 1].append(c)
            rest = rest.dropFirst()
        }
        out = out.flatMap { p -> [String] in
            let c = p.components(separatedBy: ", ")
            return c.count > 1 && !p.contains("(") && c.allSatisfy { $0.split(separator: " ").count > 1 } ? c : [p]
        }
        return out.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }

    /// Two names are the same only when they're written the same, whatever the case. What's in brackets counts: "Tom (support)" may not be Tom.
    static func key(_ n: String) -> String {
        let plain = KnowHow.plain(n)
        guard let open = n.firstIndex(of: "(") else { return plain }
        return plain + "|" + n[open...].lowercased().filter(\.isLetter)
    }

    /// An owner's words with one person's name changed.
    static func renamed(_ raw: String, from: String, to: String) -> String {
        guard parts(raw).contains(where: { key($0) == key(from) }) else { return raw }
        guard parts(raw).count > 1 else { return to }
        var seen = Set<String>()
        return parts(raw).map { key($0) == key(from) ? to : $0 }.filter { seen.insert(key($0)).inserted }.joined(separator: " and ")
    }

    // MARK: Names to check

    struct Check: Identifiable, Equatable {
        enum Kind: Equatable {
            /// Two spellings of what may be one person.
            case spelling(String, String)
            /// Part of a name, and everyone it could be.
            case short(String, [String])
            /// Someone in no team, and the team most of their work is in.
            case team(String, String)
        }
        var kind: Kind
        var count: Int
        var id: String {
            switch kind {
            case .spelling(let a, let b): return [key(a), key(b)].sorted().joined(separator: "=")
            case .short(let n, _): return key(n) + "="
            case .team(let n, _): return key(n) + "@"
            }
        }
    }

    /// `work`: each open action's people and its team. `known`: the people list. `settled`: answers the user already gave.
    static func checks(_ work: [(people: [String], team: String?)], known: [String], teams: [FunctionalArea], me: String = "", settled: Set<String> = []) -> [Check] {
        var count: [String: Int] = [:], spelled: [String: String] = [:]
        for w in work { for n in w.people { count[key(n), default: 0] += 1; if spelled[key(n)] == nil { spelled[key(n)] = n } } }
        let mine = key(me)
        for n in known + teams.flatMap(\.everyone) where spelled[key(n)] == nil { spelled[key(n)] = n }
        let names = spelled.values.filter { key($0) != mine }.sorted()
        func words(_ n: String) -> [String] { KnowHow.plain(n).split(separator: " ").map(String.init) }
        let full = names.filter { words($0).count > 1 && !$0.contains("(") }
        var out: [Check] = [], asked = Set<String>()

        for (i, a) in full.enumerated() {
            for b in full[(i + 1)...] where count[key(a)] != nil || count[key(b)] != nil {
                guard let a1 = words(a).first, let b1 = words(b).first, let a2 = words(a).last, let b2 = words(b).last, close(a1, b1), close(a2, b2) else { continue }
                // The people list's spelling, or the one used most, comes first.
                let aKnown = known.contains { key($0) == key(a) }, bKnown = known.contains { key($0) == key(b) }
                let aFirst = aKnown != bKnown ? aKnown : (count[key(a)] ?? 0) >= (count[key(b)] ?? 0)
                let c = Check(kind: aFirst ? .spelling(a, b) : .spelling(b, a), count: (count[key(a)] ?? 0) + (count[key(b)] ?? 0))
                if !settled.contains(c.id) { out.append(c); asked.insert(key(a)); asked.insert(key(b)) }
            }
        }
        for n in names where count[key(n)] != nil && (words(n).count == 1 || n.contains("(")) && !known.contains(where: { key($0) == key(n) }) {
            guard let first = words(n).first else { continue }
            let could = full.filter { f in words(f).first.map { $0 == first || (first.count > 2 && $0.hasPrefix(first)) } == true }
            guard !could.isEmpty else { continue }
            let c = Check(kind: .short(n, could.sorted { (count[key($0)] ?? 0) > (count[key($1)] ?? 0) }.prefix(4).map { $0 }), count: count[key(n)] ?? 0)
            if !settled.contains(c.id) { out.append(c); asked.insert(key(n)) }
        }
        if !teams.isEmpty {
            // Asked once their name is settled: a team for the wrong spelling is no use.
            for n in names where !asked.contains(key(n)) && !teams.contains(where: { $0.everyone.contains { key($0) == key(n) } }) {
                let there = work.filter { $0.people.contains { key($0) == key(n) } }.compactMap(\.team).filter { t in teams.contains { $0.id == Subject.key(t) } }
                guard let most = Dictionary(grouping: there, by: { $0 }).max(by: { $0.value.count != $1.value.count ? $0.value.count < $1.value.count : $0.key > $1.key }) else { continue }
                let c = Check(kind: .team(n, most.key), count: most.value.count)
                if !settled.contains(c.id) { out.append(c) }
            }
        }
        return out.sorted { $0.count != $1.count ? $0.count > $1.count : $0.id < $1.id }
    }

    /// The same, or at most two letters apart in a word long enough for that to mean a spelling and not another name.
    static func close(_ a: String, _ b: String) -> Bool {
        if a == b { return true }
        let short = min(a.count, b.count)
        guard short >= 4, a.first == b.first else { return false }
        return apart(a, b) <= (short >= 6 ? 2 : 1)
    }

    static func apart(_ a: String, _ b: String) -> Int {
        let x = Array(a), y = Array(b)
        var row = Array(0...y.count)
        for i in 0..<x.count {
            var last = row[0]
            row[0] = i + 1
            for j in 0..<y.count {
                let was = row[j + 1]
                row[j + 1] = min(row[j + 1] + 1, row[j] + 1, last + (x[i] == y[j] ? 0 : 1))
                last = was
            }
        }
        return row[y.count]
    }
}

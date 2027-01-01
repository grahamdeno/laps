import Foundation

/// A name in any sentence opens the person, and a team's name the team (0.76, drawing 85, approved 2026-12-31). The words carry where they lead; nothing is stored.
enum NameLinks {
    enum To: Hashable, Identifiable {
        case person(String), team(String)
        var id: String { switch self { case .person(let n): return "p|" + KnowHow.plain(n); case .team(let n): return "t|" + Subject.key(n) } }
    }
    static let scheme = "jonas-name"

    static func url(_ to: To) -> URL? {
        var c = URLComponents()
        c.scheme = scheme
        switch to {
        case .person(let n): c.host = "person"; c.queryItems = [URLQueryItem(name: "n", value: n)]
        case .team(let n): c.host = "team"; c.queryItems = [URLQueryItem(name: "n", value: n)]
        }
        return c.url
    }

    static func to(_ url: URL) -> To? {
        guard url.scheme == scheme, let n = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "n" })?.value, !n.isEmpty else { return nil }
        return url.host == "team" ? .team(n) : url.host == "person" ? .person(n) : nil
    }

    /// Whose name this is, by how it can be written: in full, "Dana R.", or a first name only one person has. Two people it could be: nobody.
    static func book(_ people: [String]) -> [String: String] {
        var out: [String: String] = [:], shared = Set<String>()
        func add(_ written: String, _ who: String) {
            let k = written.lowercased()
            guard !k.isEmpty, !shared.contains(k) else { return }
            if let had = out[k], KnowHow.plain(had) != KnowHow.plain(who) { out[k] = nil; shared.insert(k) } else { out[k] = who }
        }
        for p in people { add(p, p); if let c = GoesBy.called(p) { add(c, p) } }
        // A full name always wins over somebody else's short one.
        let full = out
        for p in people where p.contains(" ") { let s = TeamName.plain(p); add(s, p); add(String(s.dropLast()), p); add(String(p.split(separator: " ")[0]), p) }
        return out.merging(full) { $1 }
    }

    static func person(_ written: String, _ book: [String: String]) -> String? { book[written.lowercased()] }
}

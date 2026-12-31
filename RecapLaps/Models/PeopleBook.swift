import Foundation

// The people the user works with, once each, with a clean name and an address (0.16, approved 2026-12-26). Worked out on the device from the
// people list, the teams, who was at recent meetings and the user's own invites. Addresses never go to the AI, Drive or a log.

/// A name as a person would write it, whatever a directory put around it.
enum PersonName {
    private static let cleaned = Cache(), keyed = Cache()
    private static let after: Set<String> = ["jr", "sr", "ii", "iii", "iv", "phd", "md", "pmp", "esq", "mba", "cpa"]
    /// Parts of an address that say what someone is, not who.
    private static let roles: Set<String> = ["ctr", "civ", "mil", "ext", "contractor", "adm", "admin"]

    /// "Reyes, Dana M CTR ORG HQ (USA)", "Dana Reyes <dana@example.com>" and "dana.m.reyes.ctr@example.com" are all Dana Reyes.
    static func clean(_ raw: String) -> String { cleaned.value(raw) { work(raw) } }

    /// The same for one person however their name is written. A middle initial doesn't make someone else.
    static func key(_ raw: String) -> String {
        keyed.value(raw) {
            let c = clean(raw)
            if c.contains("(") { return c.lowercased() }
            let w = KnowHow.plain(c).split(separator: " ").map(String.init)
            guard w.count > 2, let first = w.first, let last = w.last else { return w.joined(separator: " ") }
            return ([first] + w.dropFirst().dropLast().filter { $0.count > 1 } + [last]).joined(separator: " ")
        }
    }

    private static func work(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        var s = trimmed.replacingOccurrences(of: "\\([^)]*\\)|<[^>]*>", with: " ", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: " \"'\u{201C}\u{201D};,"))
        // "Tom (support)" may not be Tom.
        if trimmed.contains("("), !trimmed.contains(","), !s.contains(" "), !s.isEmpty, !s.contains("@") { return trimmed }
        if s.isEmpty { s = trimmed.trimmingCharacters(in: CharacterSet(charactersIn: "<> ")) }
        if let at = s.firstIndex(of: "@"), !s.contains(" ") { return fromAddress(String(s[..<at])) ?? s }
        // The front of an address with nothing after it: "dana.m.reyes.ctr" (0.36).
        if !s.contains(" "), s == s.lowercased(), s.contains("."), let name = fromAddress(s) { return name }
        if let comma = s.firstIndex(of: ",") {
            let before = words(String(s[..<comma])), rest = words(String(s[s.index(after: comma)...]))
            // "Dana Reyes, PMP": what's after the comma is a title.
            if before.count > 1, let t = rest.first, after.contains(bare(t)) || (isCode(t) && !before.allSatisfy(isCode)) { return tidy(before) }
            guard var first = rest.first else { return tidy(before) }
            // "Reyes, D Marcus (Marc) CTR" goes by the middle name; the initial alone would be anyone (0.75).
            if bare(first).count == 1, rest.count > 1, bare(rest[1]).count > 1, !isCode(rest[1]), !after.contains(bare(rest[1])) { first = rest[1] }
            return tidy([first] + before.filter { !after.contains(bare($0)) })
        }
        return tidy(words(s))
    }

    /// Letters in capitals at the end are an office, unless the whole name is in capitals.
    private static func tidy(_ list: [String]) -> String {
        var w = list
        if w.contains(where: { $0.count > 1 && !isCode($0) }) { while w.count > 2, let l = w.last, isCode(l) { w.removeLast() } }
        guard w.count > 1, w.allSatisfy({ isCode($0) || $0.count == 1 }) else { return w.joined(separator: " ") }
        return w.map { String($0.prefix(1)) + $0.dropFirst().lowercased() }.joined(separator: " ")
    }

    private static func words(_ s: String) -> [String] { s.split(whereSeparator: \.isWhitespace).map(String.init) }
    private static func bare(_ s: String) -> String { s.lowercased().filter(\.isLetter) }
    /// "CTR", "HQ", "G3-5-7".
    private static func isCode(_ s: String) -> Bool { s.count > 1 && !s.contains(where: \.isLowercase) && s.contains(where: \.isLetter) }

    /// "dana.m.reyes.ctr" is Dana Reyes; "dreyes" can't be read.
    private static func fromAddress(_ local: String) -> String? {
        let parts = local.split { ".-_".contains($0) }.map { $0.lowercased().filter(\.isLetter) }.filter { $0.count > 1 && !roles.contains($0) }
        guard parts.count > 1 else { return nil }
        return parts.map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: " ")
    }

    private final class Cache: @unchecked Sendable {
        private let c = NSCache<NSString, NSString>()
        func value(_ raw: String, _ make: () -> String) -> String {
            if let had = c.object(forKey: raw as NSString) { return had as String }
            let made = make()
            c.setObject(made as NSString, forKey: raw as NSString)
            return made
        }
    }
}

struct PersonEntry: Identifiable, Equatable {
    var name: String
    /// Their role or teams, as the user has them.
    var detail: String
    /// The main one first. More than one, with none the main one, waits for the user to pick.
    var emails: [String]
    var hasMain = false
    /// On the user's list, in a team, or at a meeting lately. Others are only on invites.
    var known: Bool
    var listed = false
    /// The teams they're in; nil where it isn't looked up.
    var teams: [String]? = nil
    var id: String { PersonName.key(name) }
    var email: String? { emails.count == 1 || hasMain ? emails.first : nil }
    /// The user: nobody needs their address to write to them.
    var mine = false
    var needs: Bool { known && email == nil && !mine }
}

struct PeopleBook {
    private(set) var entries: [PersonEntry] = []
    private var at: [String: Int] = [:]

    init(people: [Person] = [], teams: [FunctionalArea] = [], met: [String] = [], contacts: [Contact] = [], gone: Set<String> = [], me: String = "") {
        let mine = PersonName.key(me)
        func add(_ raw: String, _ detail: String, known: Bool, listed: Bool = false) {
            let name = PersonName.clean(raw), k = PersonName.key(raw)
            guard !k.isEmpty, k != mine else { return }
            if let i = at[k] {
                if entries[i].detail.isEmpty { entries[i].detail = detail }
                return
            }
            at[k] = entries.count
            entries.append(PersonEntry(name: name, detail: detail, emails: [], known: known, listed: listed))
        }
        // Someone listed again under a name that another person also goes by is that person (0.75): shown once, both kept on file.
        let twice = Self.twice(people)
        for p in people where twice[PersonName.key(p.name)] == nil { add(p.name, p.role, known: true, listed: true) }
        for p in people {
            if let k = twice[PersonName.key(p.name)], let i = at[k], entries[i].detail.isEmpty { entries[i].detail = p.role }
        }
        // The official name on an invite is the same person (0.63.3).
        for (a, k) in Self.otherNames(people) where at[a] == nil { if let i = at[k] { at[a] = i } }
        for t in teams { for n in t.everyone { add(n, "", known: true) } }
        // A first name alone, or "Sam K.", isn't somebody new.
        for n in met where PersonName.key(n).split(separator: " ").last.map({ $0.count > 1 }) == true && PersonName.key(n).contains(" ") && !gone.contains(PersonName.key(n)) { add(n, "", known: true) }
        for c in contacts { add(c.name, "", known: c.byUser) }
        for i in entries.indices { entries[i].teams = [] }
        for t in teams { for n in t.everyone { if let i = at[PersonName.key(n)], entries[i].teams?.contains(t.name) == false { entries[i].teams?.append(t.name) } } }
        // "Dana" in Settings is "Dana Reyes" on the list.
        if let p = MeetingFocus.matchPerson(me, people: people), let i = at[PersonName.key(p.name)] { entries[i].mine = true }
        var typed = Set<Int>()
        for c in contacts.filter({ $0.byUser && $0.main == true }) + contacts.filter({ $0.byUser && $0.main != true }) + contacts.filter({ !$0.byUser && $0.main == true }) + contacts.filter({ !$0.byUser && $0.main != true }) {
            guard let i = at[PersonName.key(c.name)] else { continue }
            // One the user typed or picked settles it.
            if typed.contains(i), !c.byUser { continue }
            if c.byUser { typed.insert(i) }
            if c.main == true { entries[i].hasMain = true }
            if !entries[i].emails.contains(where: { $0.lowercased() == c.id }) { entries[i].emails.append(c.email) }
        }
    }

    /// Every other full name people go by, to the person it's for. "D Marcus Reyes" was read from invites as "D Reyes"
    /// until 0.75, so that is Marcus, whoever else begins with a D. A name two people share is nobody's.
    static func otherNames(_ people: [Person]) -> [String: String] {
        var out: [String: String] = [:], sure: [String: String] = [:], both = Set<String>()
        for p in people {
            let me = PersonName.key(p.name)
            for a in p.also ?? [] where a.contains(" ") {
                let k = PersonName.key(a), w = k.split(separator: " ")
                if k == me { continue }
                if let was = out[k], was != me { both.insert(k) } else { out[k] = me }
                if w.count > 2, w[0].count == 1, let last = w.last { sure["\(w[0]) \(last)"] = me }
            }
        }
        for k in both { out[k] = nil }
        return out.merging(sure) { $1 }
    }

    /// People listed twice: the name to leave out, and who it is. Someone with other names of their own stays.
    static func twice(_ people: [Person]) -> [String: String] {
        let names = Set(people.map { PersonName.key($0.name) }), plain = Set(people.filter { ($0.also ?? []).isEmpty && $0.called == nil }.map { PersonName.key($0.name) })
        return otherNames(people).filter { plain.contains($0.key) && names.contains($0.value) && !plain.contains($0.value) }
    }

    func person(_ name: String) -> PersonEntry? { at[PersonName.key(name)].map { entries[$0] } }

    var toFix: [PersonEntry] { entries.filter(\.needs).sorted { $0.name < $1.name } }

    /// Everyone known by name; with something typed, everyone whose name, role or address has it.
    func list(_ typed: String = "") -> [PersonEntry] {
        let q = typed.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return entries.filter(\.known).sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending } }
        func has(_ e: PersonEntry) -> Bool {
            e.name.lowercased().contains(q) || e.detail.lowercased().contains(q) || e.emails.contains { $0.lowercased().contains(q) }
        }
        return entries.filter(has).sorted { a, b in a.known != b.known ? a.known : a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending }
    }
}

/// People in text copied from Outlook's To line, or typed one to a line ("Dana Reyes: security lead").
enum PastedPeople {
    struct One: Equatable, Identifiable {
        var name: String
        var email: String?
        var role = ""
        var id: String { email?.lowercased() ?? PersonName.key(name) }
    }

    static func read(_ text: String) -> [One] {
        var out: [One] = []
        for line in text.split(whereSeparator: { $0 == ";" || $0.isNewline }) {
            // Commas part people only between addresses; inside a name they're "Reyes, Dana".
            let s = String(line).replacingOccurrences(of: ">\\s*,", with: ">\n", options: .regularExpression)
            for piece in s.split(whereSeparator: \.isNewline).flatMap({ bareAddresses(String($0)) }) {
                guard let one = one(piece), !out.contains(where: { $0.id == one.id }) else { continue }
                out.append(one)
            }
        }
        return out
    }

    /// "a@x.com, b@x.com" is two people.
    private static func bareAddresses(_ s: String) -> [String] {
        let parts = s.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        return parts.count > 1 && parts.allSatisfy { $0.contains("@") } ? parts : [s]
    }

    private static func one(_ raw: String) -> One? {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard s.contains(where: \.isLetter) else { return nil }
        if let r = s.range(of: "[^\\s<>,:;\"()]+@[^\\s<>,:;\"()]+\\.[A-Za-z]+", options: .regularExpression) {
            let email = String(s[r])
            let before = s[..<r.lowerBound].trimmingCharacters(in: CharacterSet(charactersIn: " <\"'(:,\t"))
            let name = PersonName.clean(before.isEmpty ? email : before)
            return One(name: name.contains("@") ? "" : name, email: email)
        }
        guard !s.contains("@") else { return nil }
        if let colon = s.firstIndex(of: ":") {
            let name = PersonName.clean(String(s[..<colon]))
            return name.isEmpty ? nil : One(name: name, role: s[s.index(after: colon)...].trimmingCharacters(in: .whitespaces))
        }
        return One(name: PersonName.clean(s))
    }
}

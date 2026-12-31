import Foundation

/// Who has an action when its owner line names more than one person, or names the user in full (0.61). The words stay as heard; only whose list it's on is read from them.
enum SharedOwner {
    /// "Dana Reyes and Ravi Shah", "Dana, Ravi", "Dana / Ravi" as separate names.
    static func names(_ raw: String?) -> [String] {
        var list = [(raw ?? "")]
        for mark in [" and ", " & ", " / ", "/", " with ", "; ", ", "] { list = list.flatMap { $0.components(separatedBy: mark) } }
        return list.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    /// The user is the owner, or one of them. A first name alone counts only when the people list is there and nobody else on it has it.
    static func includes(_ me: String, in raw: String?, people: [Person]) -> Bool {
        let full = KnowHow.plain(me)
        guard !full.isEmpty, let raw, !raw.isEmpty else { return false }
        if KnowHow.plain(raw) == full { return true }
        let first = full.split(separator: " ").first.map(String.init) ?? full
        let shared = people.isEmpty || people.contains { let p = KnowHow.plain($0.name); return p != full && p.split(separator: " ").first.map(String.init) == first }
        return names(raw).contains { let n = KnowHow.plain($0); return n == full || (n == first && !shared) || isSame(me, $0, people: people) }
    }

    /// Two ways of writing the user: "Dana", "Dana R." and "Dana Reyes" (0.68). A first name or an initial counts only when nobody else on the people list could be meant.
    static func isSame(_ me: String, _ name: String, people: [Person]) -> Bool {
        let m = KnowHow.plain(me), n = KnowHow.plain(name)
        guard !m.isEmpty, !n.isEmpty else { return false }
        if m == n { return true }
        // The other ways the list says the user is written.
        if people.contains(where: { p in let all = ([p.name] + p.others).filter { $0.contains(" ") }.map(KnowHow.plain); return all.contains(m) && all.contains(n) }) { return true }
        let a = m.split(separator: " "), b = n.split(separator: " ")
        guard a[0] == b[0] else { return false }
        if a.count > 1, b.count > 1 {
            guard let x = a.last, let y = b.last else { return false }
            if x == y { return true }
            guard x.count == 1 && y.hasPrefix(x) || y.count == 1 && x.hasPrefix(y) else { return false }
        }
        let whole = m.count >= n.count ? m : n
        return !people.isEmpty && !people.contains { p in
            let k = KnowHow.plain(p.name).split(separator: " ")
            guard k.first == a[0], k.joined(separator: " ") != whole, k.count > 1 else { return false }
            // Someone else with that first name; with an initial, only one whose last name starts with it.
            let short = [a, b].compactMap { $0.count > 1 && $0.last!.count == 1 ? $0.last : nil }.first
            return short.map { k.last!.hasPrefix($0) } ?? true
        }
    }

    /// The owner line without the user, for "Not mine". Nil when nobody is left.
    static func without(_ me: String, _ raw: String?, people: [Person]) -> String? {
        guard includes(me, in: raw, people: people) else { return raw }
        guard KnowHow.plain(raw ?? "") != KnowHow.plain(me) else { return nil }
        let left = names(raw).filter { !includes(me, in: $0, people: people) }
        return left.isEmpty ? nil : left.joined(separator: " and ")
    }

    /// The other people who have it too.
    static func others(_ me: String, _ raw: String?) -> [String] {
        let full = KnowHow.plain(me), first = full.split(separator: " ").first.map(String.init) ?? full
        guard !full.isEmpty, KnowHow.plain(raw ?? "") != full else { return [] }
        return names(raw).filter { let n = KnowHow.plain($0); return n != full && n != first && !["you", "me"].contains(n) && VoiceLabel.isNamed($0) }
    }
}

extension Meeting {
    /// Actions that name the user, on their list. Read each time a meeting is opened from its file; the file changes only when the meeting is next saved.
    func readingOwners(me: String, people: [Person]) -> Meeting {
        guard let list = actions, !me.isEmpty, list.contains(where: { $0.mine != true && SharedOwner.includes(me, in: $0.owner, people: people) }) else { return self }
        var m = self
        for i in list.indices where list[i].mine != true && SharedOwner.includes(me, in: list[i].owner, people: people) { m.actions?[i].mine = true }
        return m
    }
}

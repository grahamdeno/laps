import Foundation

// Jira, with the answer already worked out (0.45, approved 2026-12-28). A gap is found on the device from the export; the fix for it is worked out by the AI when the user opens it, from
// the item, the backlog around it and what meetings said. Every edit is checked against the export here before it's shown, and nothing changes until the user taps.

/// Something about the user's Jira worth fixing.
struct JiraGap: Equatable, Identifiable {
    enum Kind: String, CaseIterable, Codable {
        case criteria, dates, otherTeam = "other_team", initiatives
        case status, decision, blocker, sprint
        case twice, split, old, priority, finished, risk
        /// Only a meeting can show these.
        var isHeard: Bool { self == .status || self == .decision || self == .blocker }
    }
    var kind: Kind
    var keys: [String]
    var title: String
    var detail: String
    var weight: Int
    /// For a risk: the line on its project's page.
    var about = ""
    var id: String { "fix-\(kind.rawValue)-" + (about.isEmpty ? keys.sorted().joined(separator: ",") : about) }
}

/// The worked-out answer to one gap, kept in jira.json so it isn't written twice.
struct JiraFix: Codable, Equatable, Identifiable {
    struct Edit: Codable, Equatable {
        /// "set", "create" or "link".
        var act: String
        /// The item changed or linked from. For a new one, its handle in this fix ("T1").
        var key: String
        var field = ""
        /// The new value, or for a link the item at the other end.
        var to = ""
        /// Why this one, in a few words.
        var why = ""
        var project = "", type = "", summary = "", description = "", component = "", parent = ""
        var criteria: [String] = []
    }
    struct Option: Codable, Equatable, Identifiable {
        var id = UUID()
        var label: String
        var why = ""
        /// What it costs: what else moves, or who has to agree.
        var cost = ""
        var edits: [Edit]
        var best = false
        var used = false
    }
    struct Question: Codable, Equatable { var text: String; var who = ""; var why = ""; var asked: Date? }

    var id: String
    var kind: String
    var keys: [String]
    var title: String
    var detail = ""
    /// True when the user picks one; false when each stands by itself (epics into initiatives, tickets a decision touches).
    var pickOne = true
    var options: [Option] = []
    var questions: [Question] = []
    var evidence: [String] = []
    /// "ready", "done" or "fine" (it's fine as it is).
    var state = "ready"
    /// The items as they were, so it's worked out again when they change.
    var basis = ""
    var madeAt = Date()
    /// Found in a meeting: its title, for Today.
    var meeting = ""
    /// Shown on Today once.
    var seen = false

    init(id: String, kind: String, keys: [String], title: String) { self.id = id; self.kind = kind; self.keys = keys; self.title = title }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        kind = (try? c.decodeIfPresent(String.self, forKey: .kind)) ?? ""
        keys = (try? c.decodeIfPresent([String].self, forKey: .keys)) ?? []
        title = (try? c.decodeIfPresent(String.self, forKey: .title)) ?? ""
        detail = (try? c.decodeIfPresent(String.self, forKey: .detail)) ?? ""
        pickOne = (try? c.decodeIfPresent(Bool.self, forKey: .pickOne)) ?? true
        options = ((try? c.decodeIfPresent([Lossy<Option>].self, forKey: .options)) ?? []).compactMap(\.value)
        questions = ((try? c.decodeIfPresent([Lossy<Question>].self, forKey: .questions)) ?? []).compactMap(\.value)
        evidence = (try? c.decodeIfPresent([String].self, forKey: .evidence)) ?? []
        state = (try? c.decodeIfPresent(String.self, forKey: .state)) ?? "ready"
        basis = (try? c.decodeIfPresent(String.self, forKey: .basis)) ?? ""
        madeAt = (try? c.decodeIfPresent(Date.self, forKey: .madeAt)) ?? .distantPast
        meeting = (try? c.decodeIfPresent(String.self, forKey: .meeting)) ?? ""
        seen = (try? c.decodeIfPresent(Bool.self, forKey: .seen)) ?? false
    }

    var known: JiraGap.Kind? { JiraGap.Kind(rawValue: kind) }

    /// The start and end an option sets, for its corner.
    static func dates(_ o: Option) -> (start: Date?, end: Date?) {
        func at(_ f: String) -> Date? { o.edits.first { $0.act == "set" && $0.field == f }.flatMap { JiraBook.day($0.to) } }
        return (at(JiraBook.targetStart), at(JiraBook.targetEnd))
    }

    /// What the items say now, short. An answer rests on this, so it's asked again only when it changes.
    static func basis(_ keys: [String], _ book: JiraBook) -> String {
        var h: UInt64 = 14_695_981_039_346_656_037
        for k in keys.sorted() {
            let i = book.item(k)
            var parts: [String] = [k]
            if let i {
                parts += [i.status, i.summary, i.description, i.acceptance]
                parts += [i.parent ?? "", i.sprint ?? "", JiraBook.dayText(i.targetEnd)]
                parts.append(i.components.joined(separator: ","))
                let links: [String] = i.links.map { $0.relation + $0.key }
                parts.append(links.sorted().joined(separator: ","))
            }
            for b in parts.joined(separator: "|").utf8 { h = (h ^ UInt64(b)) &* 1_099_511_628_211 }
        }
        return String(h, radix: 16)
    }
}

// MARK: Finding them

enum JiraGaps {
    /// `rank`: the user's place for a Jira project, 1 first. `said`: keys meetings talked about. `risks`: serious open risks with no ticket.
    static func find(_ book: JiraBook, rank: [String: Int] = [:], said: Set<String> = [], risks: [(id: String, project: String, text: String)] = [], now: Date = Date()) -> [JiraGap] {
        let open = book.items.filter { !$0.isDone && !$0.proposed }
        guard !open.isEmpty else { return [] }
        var out: [JiraGap] = []
        let soon = now.addingTimeInterval(45 * 86_400)
        // Higher for the user's top projects and for what's due soonest.
        func w(_ base: Int, _ i: JiraItem?) -> Int {
            guard let i else { return base }
            let order = rank[i.project].map { max(0, 12 - $0 * 3) } ?? 0
            let near = i.targetEnd.map { $0 < soon ? 6 : 0 } ?? 0
            return base + order + near
        }
        func add(_ k: JiraGap.Kind, _ keys: [String], _ title: String, _ detail: String, _ weight: Int, about: String = "") { out.append(.init(kind: k, keys: keys, title: title, detail: detail, weight: weight, about: about)) }
        func top(_ list: [JiraItem], _ n: Int) -> [JiraItem] { Array(list.sorted { (w(0, $0), $1.key) > (w(0, $1), $0.key) }.prefix(n)) }

        // What waits on what, in one direction: the key waits on the values.
        var waits: [String: Set<String>] = [:]
        for i in open { for l in i.links { if isWaiting(l.relation) { waits[i.key, default: []].insert(l.key) } else if isBlocking(l.relation) { waits[l.key, default: []].insert(i.key) } } }
        let openKeys = Set(open.map(\.key))
        var waitedOn = Set<String>()
        for (k, v) in waits where openKeys.contains(k) { waitedOn.formUnion(v) }
        func dueSoon(_ i: JiraItem) -> Bool { i.targetEnd.map { $0 < soon } ?? false }

        let bare = open.filter { (i: JiraItem) -> Bool in
            guard i.isWork, i.acceptanceLines.isEmpty else { return false }
            return i.sprint != nil || i.commitment != nil || dueSoon(i)
        }
        for i in top(bare, 12) { add(.criteria, [i.key], i.summary, "It has no acceptance criteria.", w(80, i)) }

        let undated = open.filter { (i: JiraItem) -> Bool in
            if i.targetEnd != nil { return false }
            if i.isMilestone { return true }
            if i.isEpic { return !book.children(of: i.key).allSatisfy(\.isDone) }
            return i.isWork && (waitedOn.contains(i.key) || i.commitment != nil)
        }
        for i in top(undated, 10) { add(.dates, [i.key], i.summary, waitedOn.contains(i.key) ? "It has no dates, and other work waits on it." : "It has no dates.", w(waitedOn.contains(i.key) ? 82 : 66, i)) }

        let comps = book.components
        var mixed: [(JiraItem, String)] = []
        for i in open where (i.isWork || i.isEpic) && !i.components.isEmpty {
            let parts: [String] = [i.summary, i.description, i.acceptance, i.labels.joined(separator: " ")]
            let text = parts.joined(separator: " ").lowercased()
            if let c = comps.first(where: { !i.components.contains($0) && JiraAdvisor.mentions(text, component: $0) }) { mixed.append((i, c)) }
        }
        for (i, c) in mixed.sorted(by: { w(0, $0.0) > w(0, $1.0) }).prefix(8) { add(.otherTeam, [i.key], i.summary, "It\u{2019}s marked \(i.components.joined(separator: ", ")), and it talks about \(c).", w(70, i)) }

        let loose = open.filter { $0.isEpic && ($0.parent == nil || book.item($0.parent!) == nil) }
        if !loose.isEmpty { add(.initiatives, top(loose, 25).map(\.key), loose.count == 1 ? "1 epic has no initiative" : "\(min(loose.count, 25)) epics have no initiative", "I\u{2019}ll look at them together.", 68) }

        // Too much on one person in one sprint, or something that waits on a later date.
        var bySprint: [String: [JiraItem]] = [:]
        for i in open where i.isWork { if let s = i.sprint, let a = i.assignee { bySprint[a + "|" + s, default: []].append(i) } }
        let full: [(String, [JiraItem])] = bySprint.filter { $0.value.count >= 5 }.map { ($0.key, $0.value) }
        for (k, list) in full.sorted(by: { ($0.1.count, $1.0) > ($1.1.count, $0.0) }).prefix(4) {
            let p = k.components(separatedBy: "|")
            add(.sprint, top(list, 15).map(\.key), "\(PersonName.clean(p[0])) has \(list.count) tickets in \(p[1])", "That may be more than one person can finish.", 74, about: "load-" + k)
        }
        for i in open {
            guard let end = i.targetEnd, let late = (waits[i.key] ?? []).sorted().compactMap({ book.item($0) }).first(where: { !$0.isDone && ($0.targetEnd ?? .distantPast) > end }) else { continue }
            add(.sprint, [i.key, late.key], "\(i.key) is due before what it waits on", "\(late.key) ends \(JiraReview.day(late.targetEnd!)), and \(i.key) ends \(JiraReview.day(end)).", w(78, i))
        }

        for t in twins(open).prefix(6) { add(.twice, t.map(\.key), "Is this the same work twice?", t.map { "\($0.key): \($0.summary)" }.joined(separator: "\n"), w(44, t.first)) }
        let big = open.filter { $0.isWork && ((Double($0.points ?? "") ?? 0) >= 13 || $0.acceptanceLines.count >= 9) }
        for i in top(big, 6) { add(.split, [i.key], i.summary, "It looks too big for one sprint.", w(48, i)) }
        let quiet = open.filter { (i: JiraItem) -> Bool in
            guard i.isWork, i.sprint == nil, i.targetEnd == nil, let made = i.created else { return false }
            guard now.timeIntervalSince(made) > 120 * 86_400, !said.contains(i.key.lowercased()) else { return false }
            return JiraMilestones.notStarted(i)
        }
        if quiet.count >= 2 { let l = Array(quiet.sorted { ($0.created ?? now) < ($1.created ?? now) }.prefix(12)); add(.old, l.map(\.key), "\(l.count) old tickets nobody mentions", "More than 4 months old, never planned, and not in any meeting.", 24) }

        let month = now.addingTimeInterval(30 * 86_400)
        for i in open where JiraPriority(jira: i.priority).map({ $0 != .high }) ?? false {
            guard let holds = open.first(where: { (h: JiraItem) -> Bool in
                guard waits[h.key]?.contains(i.key) == true else { return false }
                return (rank[h.project] ?? 99) <= 2 || (h.targetEnd.map { $0 < month } ?? false)
            }) else { continue }
            add(.priority, [i.key, holds.key], i.summary, "It\u{2019}s marked \(i.priority ?? ""), and \(holds.key) waits on it.", w(60, holds))
            if out.filter({ $0.kind == .priority }).count >= 6 { break }
        }
        for e in top(open.filter(\.isEpic), 200) {
            let kids = book.children(of: e.key).filter { !$0.proposed }
            if !kids.isEmpty, kids.allSatisfy(\.isDone) { add(.finished, [e.key], e.summary, "All \(kids.count) of its stories are done, and it\u{2019}s still open.", w(50, e)) }
            else if kids.isEmpty, let d = e.targetEnd, d < soon { add(.finished, [e.key], e.summary, "It\u{2019}s due \(JiraReview.day(d)) and has no stories.", w(62, e)) }
        }
        for r in risks.prefix(6) { add(.risk, [], r.text, "A serious risk on \(r.project), with no ticket for it.", 58, about: "risk-" + r.id) }
        return out.sorted { ($0.weight, $1.id) > ($1.weight, $0.id) }
    }

    static func isWaiting(_ r: String) -> Bool { let t = r.lowercased(); return t.contains("depends on") && !t.contains("depended") || t.contains("blocked by") || t == "blocks (inward)" || t == "blocker (inward)" }
    static func isBlocking(_ r: String) -> Bool { let t = r.lowercased(); return t == "blocks" || t == "blocker" || t.contains("depended on by") }

    /// Open items that say the same thing: the same long description, or nearly the same title.
    static func twins(_ open: [JiraItem]) -> [[JiraItem]] {
        var out: [[JiraItem]] = [], used = Set<String>()
        let same = Dictionary(grouping: open.filter { $0.description.count >= 120 }) { $0.description.lowercased().trimmingCharacters(in: .whitespacesAndNewlines) }
        for g in same.values.filter({ (2...5).contains($0.count) }).sorted(by: { $0[0].key < $1[0].key }) { out.append(g); used.formUnion(g.map(\.key)) }
        // Only items that share a word are compared, by their least common ones.
        let words = open.filter { !$0.isInitiative }.map { (item: $0, words: JiraMilestones.words($0.summary)) }.filter { $0.words.count >= 3 }
        var count: [String: Int] = [:]
        for x in words { for t in x.words { count[t, default: 0] += 1 } }
        var bucket: [String: [Int]] = [:]
        for (n, x) in words.enumerated() { for t in x.words.sorted(by: { (count[$0] ?? 0, $0) < (count[$1] ?? 0, $1) }).prefix(3) { bucket[t, default: []].append(n) } }
        for list in bucket.values.filter({ (2...40).contains($0.count) }) {
            for (a, i) in list.enumerated() { for j in list[(a + 1)...] {
                let x = words[i], y = words[j]
                guard x.item.type == y.item.type, !used.contains(x.item.key), !used.contains(y.item.key), x.item.parent != y.item.key, y.item.parent != x.item.key else { continue }
                let shared = Double(x.words.intersection(y.words).count) / Double(x.words.union(y.words).count)
                // "Part 1" and "Part 2" are steps, not the same work.
                guard shared >= 0.75, numbers(x.item.summary) == numbers(y.item.summary) else { continue }
                out.append([x.item, y.item].sorted { $0.key < $1.key }); used.formUnion([x.item.key, y.item.key])
            } }
        }
        return out.sorted { $0[0].key < $1[0].key }
    }
    private static func numbers(_ s: String) -> [String] { s.split { !$0.isNumber }.map(String.init) }
}

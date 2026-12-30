import Foundation

// Jira triage and the PI plan (0.23). The user decides; Jonas suggests a priority with a reason, on the device, from the export, the meetings and
// the plan. Kept in triage.json, synced and merged like the others; never sent to Google Drive. Jira itself is never touched: decisions go on
// the change list the app already makes.

enum JiraPriority: String, Codable, CaseIterable, Hashable {
    case high = "High", medium = "Medium", low = "Low"

    /// From whatever a Jira calls it; nil when it isn't one we know.
    init?(jira: String?) {
        switch (jira ?? "").lowercased().trimmingCharacters(in: .whitespaces) {
        case "highest", "high", "critical", "blocker", "urgent", "p0", "p1", "1", "1 - high": self = .high
        case "medium", "major", "normal", "moderate", "p2", "2", "2 - medium": self = .medium
        case "low", "lowest", "minor", "trivial", "p3", "p4", "3", "3 - low": self = .low
        default: return nil
        }
    }
}

/// One objective in a PI plan.
struct Objective: Codable, Equatable, Identifiable {
    var id = UUID()
    var title: String
    /// The project or team as the plan says it.
    var team: String?
    var committed = true
    var value: Int?
    var iteration: String?
    /// What was hard to read, until the user checks it.
    var unsure: String?
    /// Jira items the user said belong to it, and ones they said don't.
    var keys: [String] = []
    var not: [String] = []
}

struct PIPlan: Codable, Equatable, Identifiable {
    var id = UUID()
    var name: String
    var start: Date?
    var end: Date?
    var objectives: [Objective] = []
    var changedAt = Date()

    /// "PI 7, Jan 6 to Mar 14".
    var words: String {
        func d(_ x: Date) -> String { x.formatted(.dateTime.month(.abbreviated).day()) }
        return name + (start.flatMap { a in end.map { ", \(d(a)) to \(d($0))" } } ?? "")
    }
}

/// What the user decided about one item.
struct TriageMark: Codable, Equatable, Identifiable {
    enum Answer: String, Codable { case sorted, close, keep, next, duplicate
        init(from d: Decoder) throws { self = Answer(rawValue: (try? d.singleValueContainer().decode(String.self)) ?? "") ?? .keep }
    }
    var key: String
    var answer: Answer
    var priority: JiraPriority?
    var at = Date()
    var id: String { key }
}

/// What High takes, set by the user.
struct TriageRules: Codable, Equatable {
    /// A date this close makes it High.
    var days = 14
    /// At most one in this many open items should be High.
    var oneIn = 5
    var whenWaiting = true
    var whenCommitted = true
    var changedAt: Date = .distantPast
}

struct TriageBook: Codable, Equatable {
    var marks: [TriageMark] = []
    var plans: [PIPlan] = []
    var rules = TriageRules()
    var updatedAt: Date = .distantPast
    var isEmpty: Bool { marks.isEmpty && plans.isEmpty && rules == TriageRules() }

    init() {}
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        marks = ((try? c.decodeIfPresent([Lossy<TriageMark>].self, forKey: .marks)) ?? []).compactMap(\.value)
        plans = ((try? c.decodeIfPresent([Lossy<PIPlan>].self, forKey: .plans)) ?? []).compactMap(\.value)
        rules = (try? c.decodeIfPresent(TriageRules.self, forKey: .rules)) ?? TriageRules()
        updatedAt = (try? c.decodeIfPresent(Date.self, forKey: .updatedAt)) ?? .distantPast
    }

    static func merge(mine: TriageBook, theirs: TriageBook, base: TriageBook?) -> TriageBook {
        let p = mine.updatedAt >= theirs.updatedAt
        var out = TriageBook()
        out.marks = SyncMerge.list(mine.marks, theirs.marks, base?.marks, preferMine: p, key: { $0.key }, both: { m, t, _ in m.at >= t.at ? m : t })
        out.plans = SyncMerge.list(mine.plans, theirs.plans, base?.plans, preferMine: p, key: { $0.id }, both: { m, t, _ in m.changedAt >= t.changedAt ? m : t })
        out.rules = mine.rules.changedAt >= theirs.rules.changedAt ? mine.rules : theirs.rules
        out.updatedAt = max(mine.updatedAt, theirs.updatedAt)
        return out.trimmed()
    }

    func trimmed() -> TriageBook {
        var b = self
        b.marks = Array(b.marks.sorted { $0.at < $1.at }.suffix(3000))
        b.plans = Array(b.plans.sorted { $0.changedAt < $1.changedAt }.suffix(8))
        return b
    }

    /// The plan for now: the one whose dates hold today, else the next one, else the newest.
    func plan(_ now: Date = Date()) -> PIPlan? {
        plans.first { p in p.start.map { $0 <= now } ?? false && p.end.map { $0.addingTimeInterval(86_400) > now } ?? false }
            ?? plans.filter { ($0.start ?? .distantPast) > now }.min { ($0.start ?? .distantFuture) < ($1.start ?? .distantFuture) }
            ?? plans.max { $0.changedAt < $1.changedAt }
    }
    func mark(_ key: String) -> TriageMark? { marks.first { $0.key == key } }
}

extension Objective {
    /// An item belongs when the user said so, its words match the objective's, or it sits under an epic that does.
    func matches(_ i: JiraItem, epic: JiraItem?) -> Bool {
        if not.contains(i.key) { return false }
        if keys.contains(i.key) || (epic.map { keys.contains($0.key) } ?? false) { return true }
        return Self.alike(title, i.summary) || (epic.map { !not.contains($0.key) && Self.alike(title, $0.summary) } ?? false)
    }
    /// At least two words, and two thirds of the shorter one: one shared word is no match.
    static func alike(_ a: String, _ b: String) -> Bool {
        let x = GapMatch.words(a), y = GapMatch.words(b), both = x.intersection(y).count
        return both >= 2 && Double(both) / Double(max(1, min(x.count, y.count))) >= 0.66
    }
}

/// One item with everything that bears on the decision.
struct TriageLook: Equatable, Identifiable {
    struct Check: Equatable { var ok: Bool; var lead: String; var text: String }
    var item: JiraItem
    /// Days since it was made in Jira: its true age, not since the last edit. Nil when the export doesn't say.
    var age: Int?
    var lastHeard: Date?
    var objective: Objective?
    /// Open items that can't move until this one does.
    var waiting: [String] = []
    var twin: JiraItem?
    /// A line on its project's page a meeting said is finished.
    var saidDone: String?
    var owner: String?
    var was: JiraPriority?
    var suggested: JiraPriority = .low
    var why = ""
    var advice: TriageMark.Answer = .keep
    var adviceWhy = ""
    var checks: [Check] = []
    /// Orders the High ones, and the older ones worst first.
    var weight = 0.0
    var worry = 0.0
    var id: String { item.key }

    /// "214 days old. No meeting has mentioned it. Nobody has it."
    var ageLine: String {
        var out = [age.map { $0 == 1 ? "1 day old." : "\($0) days old." } ?? "Your export doesn't say how old it is."]
        out.append(lastHeard.map { "Last mentioned \($0.formatted(.dateTime.month(.abbreviated).day()))." } ?? "No meeting has mentioned it.")
        if item.assignee == nil { out.append("Nobody has it.") }
        return out.joined(separator: " ")
    }
}

struct Triage: Equatable {
    var fresh: [TriageLook] = []
    var older: [TriageLook] = []
    /// Every open work item with its priority now: the user's, else Jira's.
    var high: [TriageLook] = []
    var counts: [JiraPriority: Int] = [:]
    var unset = 0
    var open = 0
    /// Open items that match no objective, when there's a plan.
    var outside: [TriageLook] = []
    /// The export carries these columns.
    var hasPriority = false, hasCreated = false

    static let newDays = 14
    /// An item kept comes round again after this many days, or when a new plan starts.
    static let again = 90.0

    var room: Int { max(1, open / max(1, rulesOneIn)) }
    var rulesOneIn = 5
    var tooManyHigh: Bool { high.count > room && high.count >= 4 }

    static func build(_ book: JiraBook, _ t: TriageBook, plan: PIPlan?, meetings: [Meeting], pages: [ProjectStatus], pageFor: [String: String], areas: [FunctionalArea], now: Date = Date()) -> Triage {
        var out = Triage()
        out.rulesOneIn = t.rules.oneIn
        let byKey = Dictionary(book.items.map { ($0.key, $0) }, uniquingKeysWith: { a, _ in a })
        let open = book.items.filter { $0.isWork && !$0.isDone && !$0.proposed }
        out.open = open.count
        out.hasPriority = open.contains { $0.priority != nil }
        out.hasCreated = open.contains { $0.created != nil }
        // Who waits on whom, from either side of a link.
        var waits: [String: Set<String>] = [:]
        for i in book.items where !i.isDone {
            for l in i.links {
                switch l.relation.lowercased() {
                case "depends on", "is blocked by": waits[l.key, default: []].insert(i.key)
                case "is depended on by", "blocks": if byKey[l.key].map({ !$0.isDone }) ?? false { waits[i.key, default: []].insert(l.key) }
                default: break
                }
            }
        }
        let heard = meetings.filter { !$0.isDeleted }.sorted { $0.startedAt > $1.startedAt }.prefix(150).map { ($0, JiraMentions.Heard($0)) }
        var about: [String: Bool] = [:]
        let marks = Dictionary(t.marks.map { ($0.key, $0) }, uniquingKeysWith: { _, b in b })
        let added = Set(book.lastDiff?.added ?? [])

        for i in open {
            var l = TriageLook(item: i)
            let mark = marks[i.key]
            let epic = i.parent.flatMap { byKey[$0] }
            l.age = i.created.map { max(0, Int(now.timeIntervalSince($0) / 86_400)) }
            l.was = JiraPriority(jira: i.priority)
            l.waiting = (waits[i.key] ?? []).sorted()
            l.objective = plan?.objectives.filter { $0.matches(i, epic: epic) }.max { ($0.committed ? 1 : 0, $0.value ?? 0) < ($1.committed ? 1 : 0, $1.value ?? 0) }
            let page = pageFor[i.project]
            for (m, h) in heard {
                guard let exact = h.match(i) else { continue }
                if !exact {
                    guard let page else { continue }
                    let k = m.id.uuidString + page
                    if about[k] == nil { about[k] = MeetingFocus.isAbout(m, project: page) }
                    guard about[k] == true else { continue }
                }
                l.lastHeard = m.startedAt
                break
            }
            if let page, let p = pages.first(where: { $0.matches(page) }) { l.saidDone = p.items.first { $0.closed && $0.asideAt == nil && $0.kind == .milestone && Objective.alike($0.text, i.summary) }?.text }
            l.twin = book.items.first { o in o.key != i.key && !o.isDone && !o.proposed && o.type == i.type && o.project == i.project && Objective.alike(o.summary, i.summary) && Self.first(o, before: i) }
            if i.assignee == nil { l.owner = areas.first { a in i.components.contains { Subject.key($0) == a.id } }.flatMap { $0.lead ?? $0.members.first } }
            judge(&l, rules: t.rules, hasPlan: plan != nil, now: now)

            // The user's own answer wins over Jira's until Jira has it; the item already carries it then.
            if let p = mark?.priority ?? l.was { out.counts[p, default: 0] += 1; if p == .high { out.high.append(l) } } else { out.unset += 1 }
            if plan != nil, l.objective == nil { out.outside.append(l) }
            let due: Bool = {
                guard let mark else { return true }
                if let s = plan?.start, s > mark.at, s <= now { return true }
                return now.timeIntervalSince(mark.at) > again * 86_400
            }()
            guard due else { continue }
            let isNew = mark == nil && (l.age.map { $0 <= newDays } ?? added.contains(i.key))
            if isNew { out.fresh.append(l) } else { out.older.append(l) }
        }
        out.fresh.sort { ($0.age ?? 0, $0.item.key) > ($1.age ?? 0, $1.item.key) }
        out.older.sort { $0.worry != $1.worry ? $0.worry > $1.worry : $0.item.key < $1.item.key }
        out.high.sort { $0.weight != $1.weight ? $0.weight > $1.weight : $0.item.key < $1.item.key }
        out.outside.sort { ($0.was == .high ? 1 : 0, $0.worry) > ($1.was == .high ? 1 : 0, $1.worry) }
        return out
    }

    /// The older of two alike items is the one to keep.
    private static func first(_ a: JiraItem, before b: JiraItem) -> Bool {
        if let x = a.created, let y = b.created, x != y { return x < y }
        return a.key.count != b.key.count ? a.key.count < b.key.count : a.key < b.key
    }

    /// The priority, the advice and the checks. Age never raises a priority: it only says it's time to decide.
    static func judge(_ l: inout TriageLook, rules: TriageRules, hasPlan: Bool, now: Date) {
        let i = l.item
        let days = i.targetEnd.map { Int(($0.timeIntervalSince(now) / 86_400).rounded(.up)) }
        let committed = l.objective?.committed == true
        let quoted = l.objective.map { "\u{201C}\($0.title)\u{201D}" } ?? ""
        if rules.whenWaiting, let first = l.waiting.first {
            l.suggested = .high
            l.why = l.waiting.count == 1 ? "\(first) can't move until it's done." : "\(l.waiting.count) items can't move until it's done."
        } else if let d = days, d <= rules.days {
            l.suggested = .high
            l.why = d < 0 ? "It was due \(-d) \(d == -1 ? "day" : "days") ago." : d == 0 ? "It's due today." : "It's due in \(d) \(d == 1 ? "day" : "days")."
        } else if rules.whenCommitted, committed, i.type.lowercased() == "bug" {
            l.suggested = .high
            l.why = "It's a fault in something you committed to: \(quoted)."
        } else if l.objective != nil {
            l.suggested = .medium
            l.why = "Part of \(quoted)\(committed ? ", committed" : ""), and nothing is stopped."
        } else if !hasPlan, i.sprint != nil || (days ?? 999) <= 90 {
            l.suggested = .medium
            l.why = i.sprint != nil ? "It's in a sprint, and nothing is stopped." : "It has a date this quarter, and nothing is stopped."
        } else {
            l.suggested = .low
            l.why = hasPlan ? "It isn't in the PI plan, and nothing waits on it." : "Nothing waits on it and it has no date soon."
        }
        // In steps: one long sum is too much for the compiler.
        var weight: Double = l.suggested == .high ? 100 : l.suggested == .medium ? 50 : 0
        weight += Double(l.waiting.count * 10)
        weight += Double(l.objective?.value ?? 0)
        if committed { weight += 10 }
        if let d = days { weight += max(0, 14 - Double(d)) }
        l.weight = weight

        // What to do with an older one.
        let age = l.age ?? 0
        if let t = l.twin { l.advice = .duplicate; l.adviceWhy = "\(t.key) looks like the same work." }
        else if let s = l.saidDone { l.advice = .close; l.adviceWhy = "A meeting said \u{201C}\(s)\u{201D} is finished." }
        else if l.suggested != .low { l.advice = .keep; l.adviceWhy = l.why }
        else if age > 180, l.lastHeard == nil { l.advice = .close; l.adviceWhy = "Half a year old, and nobody talks about it. If it matters, someone will ask again." }
        else { l.advice = .next; l.adviceWhy = hasPlan ? "Not this PI. Decide again when you plan the next one." : "Nothing needs it now. Decide again when you plan." }
        var worry: Double = Double(min(age, 400)) / 4
        if l.lastHeard == nil { worry += 30 }
        if i.assignee == nil { worry += 10 }
        if l.twin != nil { worry += 60 }
        if l.saidDone != nil { worry += 80 }
        if l.was == .high, l.suggested == .low { worry += 50 }
        if let d = days, d < 0 { worry += 40 }
        l.worry = worry

        l.checks = [
            i.description.isEmpty && i.acceptance.isEmpty ? .init(ok: false, lead: "Not clear yet.", text: "No description or acceptance criteria") : .init(ok: true, lead: "Clear enough to start.", text: ""),
            l.twin.map { .init(ok: false, lead: "Looks like \($0.key).", text: $0.summary) } ?? .init(ok: true, lead: "Nothing like it in Jira.", text: ""),
            l.objective.map { .init(ok: true, lead: "In your PI plan.", text: "\u{201C}\($0.title)\u{201D}\($0.committed ? ", committed" : "")") }
                ?? (hasPlan ? .init(ok: false, lead: "Not in your PI plan.", text: i.parent.map { "Under \($0)" } ?? "And not under an epic")
                    : i.parent.map { .init(ok: true, lead: "Under \($0).", text: "") } ?? .init(ok: false, lead: "Not under an epic.", text: "")),
            i.assignee.map { .init(ok: true, lead: "\($0) has it.", text: "") } ?? .init(ok: false, lead: "Nobody has it.", text: l.owner.map { "\($0) covers \(i.components.first ?? "it")" } ?? "")]
    }
}

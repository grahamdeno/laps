import Foundation

/// How big an action is: Claude's estimate from the summary (0.8.4), or a guess on the device from its words for
/// items written before 0.8.4.
enum ActionSize: String, CaseIterable {
    case quick, half, days

    var words: String {
        switch self {
        case .quick: return "Quick"
        case .half: return "Half a day"
        case .days: return "Days"
        }
    }

    /// Effort weight for the WSJF-style order: cost of delay over size.
    var weight: Double {
        switch self {
        case .quick: return 1
        case .half: return 2
        case .days: return 3
        }
    }

    /// Claude's words ("quick", "half day", "days", "1 hour") to a size; anything else nil.
    init?(words: String?) {
        guard let w = words?.lowercased().trimmingCharacters(in: .whitespaces), !w.isEmpty else { return nil }
        if w.contains("quick") || w.contains("hour") || w.contains("minute") || w.contains("small") { self = .quick }
        else if w.contains("half") || w.contains("medium") || w.contains("afternoon") || w.contains("morning") { self = .half }
        else if w.contains("day") || w.contains("week") || w.contains("large") || w.contains("big") { self = .days }
        else { return nil }
    }

    /// A guess from the action's words, for items Claude didn't size.
    private static let guessed = Kept<String, ActionSize>()
    static func guess(_ text: String) -> ActionSize { guessed.value(text) { workOut(text) } }
    private static func workOut(_ text: String) -> ActionSize {
        let t = " " + text.lowercased() + " "
        let quick = [" send ", " email ", " ping ", " ask ", " share ", " forward ", " schedule ", " book ", " invite ",
                     " reply ", " confirm ", " check ", " add ", " post ", " remind ", " call ", " message "]
        let days = [" build ", " implement ", " migrate ", " develop ", " set up ", " stand up ", " deploy ", " design ",
                    " integrate ", " automate ", " rewrite ", " move ", " onboard ", " overhaul "]
        if days.contains(where: { t.contains($0) }) { return .days }
        if quick.contains(where: { t.contains($0) }) { return .quick }
        return .half
    }
}

/// The PICK quadrants. Possible top-left, Implement top-right, Kill/Keep bottom-left, Challenge bottom-right.
enum PickQuadrant: String, CaseIterable {
    case possible, implement, kill, challenge

    var words: String {
        switch self {
        case .possible: return "Possible"
        case .implement: return "Implement"
        case .kill: return "Kill/Keep"
        case .challenge: return "Challenge"
        }
    }

    var detail: String {
        switch self {
        case .possible: return "Small payoff, little effort"
        case .implement: return "Big payoff, little effort"
        case .kill: return "Small payoff, big effort"
        case .challenge: return "Big payoff, big effort"
        }
    }
}

/// Where every open action sits on the PICK chart (0.9.9): the actions split in half by payoff, then each half splits in
/// half by effort. So something is always in Implement, and with four or more every quadrant has something. With an odd
/// number the extra goes to the bigger payoff, or the lesser effort. Effort is compared only within a half.
struct PickPlaces: Equatable {
    struct Place: Equatable {
        let quadrant: PickQuadrant
        /// The place by effort among its half, 0 the least, and how many are in that half.
        let effort: Int, half: Int
        /// Where it sits, 0 to 1 from the left and from the top.
        let x: Double, y: Double
    }

    let payoff: [UUID]
    let effort: [UUID]
    private let places: [UUID: Place]

    /// Both orders hold the same actions: payoff highest first, effort least first.
    init(payoff: [UUID], effort: [UUID]) {
        self.payoff = payoff
        self.effort = effort
        let big = Self.firstHalf(payoff.count)
        let payoffAt = Dictionary(payoff.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
        var places: [UUID: Place] = [:]
        for isBig in [true, false] {
            let half = effort.filter { id in payoffAt[id].map { ($0 < big) == isBig } ?? false }
            let easy = Self.firstHalf(half.count)
            for (i, id) in half.enumerated() {
                let p = payoffAt[id] ?? 0
                let x = isBig ? 1 - Self.along(p, of: big) / 2 : 0.5 - Self.along(p - big, of: payoff.count - big) / 2
                // The halves sit a little apart in height, so neighbours across the middle line don't cover each other.
                let lean = isBig ? 0.35 : 0.65
                let y = i < easy ? Self.along(i, of: easy, lean: lean) / 2 : 0.5 + Self.along(i - easy, of: half.count - easy, lean: lean) / 2
                places[id] = Place(quadrant: i < easy ? (isBig ? .implement : .possible) : (isBig ? .challenge : .kill),
                                   effort: i, half: half.count, x: x, y: y)
            }
        }
        self.places = places
    }

    subscript(id: UUID) -> Place? { places[id] }

    static func firstHalf(_ n: Int) -> Int { (n + 1) / 2 }
    private static func along(_ i: Int, of n: Int, lean: Double = 0.5) -> Double { (Double(i) + lean) / Double(max(n, 1)) }

    /// The slot a drop at `v` (0 to 1) lands in, when `n` slots split in half at the middle line.
    private static func slot(_ v: Double, of n: Int) -> Int {
        let first = firstHalf(n), v = min(max(v, 0), 1)
        guard v >= 0.5, n > first else { return min(Int(v * 2 * Double(first)), max(first - 1, 0)) }
        return first + min(Int((v - 0.5) * 2 * Double(n - first)), n - first - 1)
    }

    /// The orders after an action is dropped at a spot. It lands in the quadrant it was dropped in; since each half always
    /// holds half, the action nearest the line may cross to make room.
    func dropping(_ id: UUID, x: Double, y: Double) -> PickPlaces {
        guard places[id] != nil else { return self }
        let next = PickPlaces(payoff: ActionRank.move(id, to: Self.slot(1 - x, of: payoff.count), in: payoff), effort: effort)
        guard let there = next[id] else { return self }
        return next.settingEffort(id, to: Self.slot(y, of: there.half))
    }

    /// One step more or less payoff, by every action's payoff.
    func steppingPayoff(_ id: UUID, by step: Int) -> PickPlaces {
        guard let at = payoff.firstIndex(of: id), payoff.indices.contains(at + step) else { return self }
        return PickPlaces(payoff: ActionRank.move(id, to: at + step, in: payoff), effort: effort)
    }

    /// One step more or less effort, among its own half.
    func steppingEffort(_ id: UUID, by step: Int) -> PickPlaces {
        guard let p = places[id], (0..<p.half).contains(p.effort + step) else { return self }
        return settingEffort(id, to: p.effort + step)
    }

    /// Puts an action at a place by effort among its half; everything else keeps its order.
    private func settingEffort(_ id: UUID, to slot: Int) -> PickPlaces {
        guard let p = places[id], slot != p.effort else { return self }
        let isBig = p.quadrant == .implement || p.quadrant == .challenge
        let half = effort.filter { places[$0].map { ($0.quadrant == .implement || $0.quadrant == .challenge) == isBig } ?? false }
        let order = ActionRank.reorderSubset(full: effort, newOrder: ActionRank.move(id, to: slot, in: half))
        return PickPlaces(payoff: payoff, effort: order)
    }
}

/// The user's orders, kept in ranking.json beside the glossary (synced the same way). An empty list means the
/// app's order; a list is written only once the user picks or drags on that axis. From 0.8.4.
struct RankFile: Codable, Equatable {
    /// The order to do things in (This or that, drag in the list).
    var list: [UUID] = []
    /// Payoff, highest first (Rank payoff, or a dot moved left or right).
    var payoff: [UUID] = []
    /// Effort, least first (Rank effort, or a dot moved up or down).
    var effort: [UUID] = []
    /// Inbox items the user has decided on: actions, Maybe items and terms (0.8.5).
    var decided: [UUID] = []
    /// The user's projects, most important first, by name (0.35). Empty: they haven't set an order.
    var projects: [String] = []
    var projectsAt: Date?
    /// The portfolio's order, beside the user's own (0.41, approved 2026-12-28): what leadership put first, who said so and when, and the gaps the user said are right.
    var portfolio: [String] = []
    var portfolioAt: Date?
    var portfolioBy: String?
    var portfolioFine: [String] = []
    /// What a meeting said about that order, waiting for the user's answer (0.35).
    var heard: [Heard] = []
    var updatedAt: Date = .distantPast
    /// When each order last changed, so two devices' orders merge one by one (0.9.5). Nil in older files.
    var listAt: Date?
    var payoffAt: Date?
    var effortAt: Date?

    struct Heard: Codable, Equatable, Identifiable {
        var id: UUID
        var project: String
        var place: Int
        var said: String
        var meetingID: UUID
        var at: Date
        var answered = false
    }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        list = (try? c.decodeIfPresent([UUID].self, forKey: .list)) ?? []
        payoff = (try? c.decodeIfPresent([UUID].self, forKey: .payoff)) ?? []
        effort = (try? c.decodeIfPresent([UUID].self, forKey: .effort)) ?? []
        decided = (try? c.decodeIfPresent([UUID].self, forKey: .decided)) ?? []
        projects = (try? c.decodeIfPresent([String].self, forKey: .projects)) ?? []
        projectsAt = (try? c.decodeIfPresent(Date.self, forKey: .projectsAt)) ?? nil
        portfolio = (try? c.decodeIfPresent([String].self, forKey: .portfolio)) ?? []
        portfolioAt = (try? c.decodeIfPresent(Date.self, forKey: .portfolioAt)) ?? nil
        portfolioBy = (try? c.decodeIfPresent(String.self, forKey: .portfolioBy)) ?? nil
        portfolioFine = (try? c.decodeIfPresent([String].self, forKey: .portfolioFine)) ?? []
        heard = (try? c.decodeIfPresent([Heard].self, forKey: .heard)) ?? []
        updatedAt = (try? c.decodeIfPresent(Date.self, forKey: .updatedAt)) ?? .distantPast
        listAt = (try? c.decodeIfPresent(Date.self, forKey: .listAt)) ?? nil
        payoffAt = (try? c.decodeIfPresent(Date.self, forKey: .payoffAt)) ?? nil
        effortAt = (try? c.decodeIfPresent(Date.self, forKey: .effortAt)) ?? nil
    }
}

/// One open action with everything the ranking reads. Built on the device from the meetings, the people list and
/// the status pages; nothing is sent anywhere.
struct RankInput: Identifiable, Equatable {
    var id: UUID
    var text: String
    var due: Date?
    var size: ActionSize
    var meetingDate: Date
    /// Someone named in the item who is likely waiting on it ("send Dana the list").
    var waitingOn: String?
    /// "an open question" or "a risk" from its own meeting that it would clear.
    var clears: String?
    /// The worst-off project it belongs to, when that project is At risk or Off track.
    var atRiskProject: String?
    var offTrack: Bool = false
    /// How many meetings an item like it came up in (1 when only its own).
    var heardIn: Int = 1
    /// Its one project's place in the user's order, and how many are in it (0.35).
    var place: Int?
    var placeOf = 0
    var project: String?
}

enum ActionRank {
    // MARK: Scores

    /// Cost of delay: how soon it's due, who's waiting, what it clears, its project, and repeats.
    static func payoffScore(_ i: RankInput, now: Date = Date(), calendar: Calendar = .current) -> Double {
        var s: Double
        switch ActionDue.bucket(i.due, now: now, calendar: calendar) {
        case .overdue: s = 10
        case .today: s = 8
        case .tomorrow: s = 6
        case .thisWeek: s = 4
        case .later: s = 2
        case .none: s = 1
        }
        if i.waitingOn != nil { s += 3 }
        if i.clears != nil { s += 2 }
        if i.atRiskProject != nil { s += i.offTrack ? 4 : 3 }
        if i.heardIn > 1 { s += 2 }
        if let p = i.place { s += ProjectOrder.bonus(place: p, of: i.placeOf) }
        return s
    }

    /// The app's payoff order, highest first. Never tied: earlier due, then older meeting, then the words, then id.
    static func autoPayoff(_ items: [RankInput], now: Date = Date()) -> [UUID] {
        // Each score once, not at every comparison (0.34).
        items.map { (item: $0, score: payoffScore($0, now: now)) }.sorted { a, b in
            if a.score != b.score { return a.score > b.score }
            return tiebreak(a.item, b.item)
        }.map(\.item.id)
    }

    /// The app's effort order, least first. Never tied: size, then shorter wording, then the payoff tiebreak.
    static func autoEffort(_ items: [RankInput]) -> [UUID] {
        items.sorted { a, b in
            if a.size.weight != b.size.weight { return a.size.weight < b.size.weight }
            if a.text.count != b.text.count { return a.text.count < b.text.count }
            return tiebreak(a, b)
        }.map(\.id)
    }

    private static func tiebreak(_ a: RankInput, _ b: RankInput) -> Bool {
        switch (a.due, b.due) {
        case let (x?, y?) where x != y: return x < y
        case (_?, nil): return true
        case (nil, _?): return false
        default: break
        }
        if a.meetingDate != b.meetingDate { return a.meetingDate < b.meetingDate }
        if a.text != b.text { return a.text < b.text }
        return a.id.uuidString < b.id.uuidString
    }

    /// The app's order to do things in: what's in Implement first (0.9.9), then payoff over effort, both read as ranks,
    /// so a quick unblocking item rises. Never tied: payoff rank breaks it.
    static func autoList(payoff: [UUID], effort: [UUID]) -> [UUID] {
        let n = payoff.count
        guard n > 1 else { return payoff }
        let p = Dictionary(payoff.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
        let e = Dictionary(effort.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
        func value(_ id: UUID) -> Double {
            let pr = Double(p[id] ?? n - 1), er = Double(e[id] ?? n - 1)
            let costOfDelay = Double(n) - pr                     // n for the top payoff, 1 for the last
            let size = 1 + 2 * er / Double(max(n - 1, 1))         // 1 for the least effort, 3 for the most
            return costOfDelay / size
        }
        let places = PickPlaces(payoff: payoff, effort: effort)
        return payoff.sorted { a, b in
            let ia = places[a]?.quadrant == .implement, ib = places[b]?.quadrant == .implement
            if ia != ib { return ia }
            let va = value(a), vb = value(b)
            if va != vb { return va > vb }
            return (p[a] ?? 0) < (p[b] ?? 0)
        }
    }

    // MARK: The user's orders win

    /// The user's order for the items that are still open, with each new item placed where it disagrees least with
    /// the app's order (fewest items before it that the app ranks lower, plus after it that the app ranks higher;
    /// ties go later), so moving one item far from the app's place never drags new items with it (Fable #7). An
    /// empty stored list is the app's order.
    static func merge(stored: [UUID], auto: [UUID]) -> [UUID] {
        guard !stored.isEmpty else { return auto }
        let present = Set(auto)
        var seen = Set<UUID>()
        var out = stored.filter { present.contains($0) && seen.insert($0).inserted }
        let autoRank = Dictionary(auto.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
        for id in auto where !seen.contains(id) {
            let r = autoRank[id]!
            var best = out.count, bestCost = Int.max
            // Walks the list once, keeping count of what would be on the wrong side (0.34: it counted both sides again for every place).
            var before = 0, after = out.reduce(0) { $0 + ((autoRank[$1] ?? .max) < r ? 1 : 0) }
            for at in 0...out.count {
                if before + after <= bestCost { bestCost = before + after; best = at }
                guard at < out.count else { break }
                let there = autoRank[out[at]] ?? .max
                if there > r { before += 1 } else if there < r { after -= 1 }
            }
            out.insert(id, at: best)
            seen.insert(id)
        }
        return out
    }

    /// Moves one item to a new place (0 is the top). Used by drag, by moving a dot and by VoiceOver.
    static func move(_ id: UUID, to index: Int, in order: [UUID]) -> [UUID] {
        guard let from = order.firstIndex(of: id) else { return order }
        var out = order
        out.remove(at: from)
        out.insert(id, at: min(max(index, 0), out.count))
        return out
    }

    /// Puts a new order for some of the items back into the full order, in the places those items held, so ranking
    /// only your items (or a filtered set) leaves everyone else's places alone.
    static func reorderSubset(full: [UUID], newOrder: [UUID]) -> [UUID] {
        let subset = Set(newOrder)
        var rest = newOrder.makeIterator()
        var out = full.map { subset.contains($0) ? (rest.next() ?? $0) : $0 }
        // Items in the new order that the full order didn't have yet go at the end.
        let have = Set(out)
        out += newOrder.filter { !have.contains($0) }
        return out
    }

    // MARK: Reasons

    /// One line saying why it ranks where it does, built only from what the app knows. Words, never a score.
    static func reason(_ i: RankInput, now: Date = Date()) -> String {
        var parts: [String] = []
        if let w = i.waitingOn { parts.append("For \(w)") }
        switch ActionDue.bucket(i.due, now: now) {
        case .overdue: parts.append("overdue")
        case .today: parts.append("due today")
        case .tomorrow: parts.append("due tomorrow")
        default: break
        }
        let top = ProjectOrder.isTop(i.place) ? i.place : nil
        if let p = i.atRiskProject { parts.append("\(p)\(top != nil && p == i.project ? ", your #\(top!)," : "") is \(i.offTrack ? "off track" : "at risk")") }
        else if let top, let p = i.project { parts.append("\(p) is your #\(top)") }
        if let c = i.clears { parts.append("clears \(c)") }
        if i.heardIn > 1 { parts.append("heard in \(i.heardIn) meetings") }
        if parts.isEmpty {
            parts.append(i.size == .quick ? "quick to clear" : i.due == nil ? "no date yet" : "on your list")
        }
        let line = parts.prefix(3).joined(separator: " · ")
        return line.prefix(1).uppercased() + line.dropFirst()
    }

    // MARK: Reading the signals

    /// Who the item is for: a person it goes to ("send Dana the list", "the list for Dana"). Being named isn't enough:
    /// "with Dana's review" or "sync with Ravi" is nobody waiting (0.9.8). A name the app doesn't know counts only right
    /// after a word like "send", so "the request to Acme" isn't a person.
    static func waitingOn(_ text: String, people: [String], me: String, owner: String? = nil,
                          notNames: Set<String> = []) -> String? {
        let mine = me.split(separator: " ").first.map { $0.lowercased() } ?? ""
        let ownerFirst = owner?.split(separator: " ").first.map { $0.lowercased() } ?? ""
        let words = text.split(whereSeparator: { !$0.isLetter && $0 != "'" }).map(String.init)
        let lower = words.map { $0.lowercased() }
        // "Share the dates with Priya" goes to Priya; any other "with" is working together (0.20).
        let before = goesTo.union(lower.first == "share" ? ["to", "for", "with"] : ["to", "for"])
        for p in people {
            let (first, f) = firstNames.value(p) { let n = p.split(separator: " ").first.map(String.init) ?? p; return (n, n.lowercased()) }
            if first.count > 2, f != mine, f != ownerFirst,
               lower.indices.contains(where: { $0 > 0 && lower[$0] == f && before.contains(lower[$0 - 1]) }) { return first }
        }
        for (k, w) in words.enumerated() where k > 0 && goesTo.contains(lower[k - 1]) {
            let l = w.lowercased()
            if let c = w.first, c.isUppercase, w.count > 2, l != mine, l != ownerFirst,
               !stopWords.contains(l), !notNames.contains(l), w != w.uppercased() {
                return w
            }
        }
        return nil
    }

    private static let firstNames = Kept<String, (String, String)>(most: 5_000)
    /// Words right before the person something goes to.
    private static let goesTo: Set<String> = ["send", "give", "show", "tell", "email", "update"]

    /// Capitalised words that aren't people.
    static let stopWords: Set<String> = ["the", "this", "that", "these", "those", "jira", "teams", "slack", "outlook",
        "confluence", "gitlab", "github", "grafana", "monday", "tuesday", "wednesday", "thursday", "friday",
        "saturday", "sunday", "january", "february", "march", "april", "may", "june", "july", "august", "september",
        "october", "november", "december", "jan", "feb", "mar", "apr", "jun", "jul", "aug", "sep", "sept", "oct",
        "nov", "dec", "today", "tomorrow", "next", "everyone", "all", "leadership", "customer", "client"]

    /// Whether the item would clear an open question or risk from its own meeting.
    static func clears(_ text: String, record: MeetingRecord?) -> String? {
        guard let r = record else { return nil }
        if r.openQuestions.contains(where: { ActionLearning.similarity($0, text) >= 0.3 }) { return "an open question" }
        if r.risks.contains(where: { ActionLearning.similarity($0, text) >= 0.3 }) { return "a risk" }
        return nil
    }

    /// The meetings with an item at least half the same as this one, by words.
    static func alikeIn(_ sets: [(meeting: UUID, words: Set<String>)], holding: [String: [Int]], _ k: Int) -> Set<UUID> {
        let mine = sets[k].words
        var shared: [Int: Int] = [:]
        for w in mine { for i in holding[w] ?? [] { shared[i, default: 0] += 1 } }
        // Half the same: twice what's shared is at least everything the two hold between them.
        return Set(shared.filter { i, n in 2 * n >= mine.count + sets[i].words.count - n }.map { sets[$0.key].meeting })
    }

    /// Builds the inputs for every open action shown as an action (not Maybe, not dismissed, not done).
    @MainActor
    static func inputs(store: MeetingStore, mineOnly: Bool) -> [(input: RankInput, meeting: Meeting, item: ActionItem)] {
        let learned = ActionLearning.examples
        let people = store.people.map(\.name)
        let me = AppSettings.userName
        var notNames = Set<String>()
        for p in store.projects { notNames.insert(p.name.lowercased()); for a in p.aliases { notNames.insert(a.lowercased()) } }
        for t in store.glossary { notNames.insert(t.term.lowercased()) }
        let placed = store.placedProjects.count
        var seenIDs = Set<UUID>()
        let open = store.keptMeetings.flatMap { m in (m.actions ?? []).map { (meeting: m, item: $0) } }
            .filter { !$0.item.done && !$0.item.isDismissed && !ActionLearning.showsAsMaybe($0.item, examples: learned) }
            .filter { !mineOnly || $0.item.mine == true }
            .filter { seenIDs.insert($0.item.id).inserted } // a duplicated meeting file must not crash (Fable #11)
        // Word sets built once, for "heard in N meetings" (Fable #15, #16).
        let sets = open.map { (meeting: $0.meeting.id, words: ActionLearning.longWords($0.item.text)) }
        // Which items hold a word, so an item is compared only with the ones it shares a word with (0.33): every pair took over half a second with a few months of meetings.
        var holding: [String: [Int]] = [:]
        for (i, s) in sets.enumerated() { for w in s.words { holding[w, default: []].append(i) } }
        return open.enumerated().map { k, p -> (input: RankInput, meeting: Meeting, item: ActionItem) in
            var worst: ProjectStatus?
            let on = p.item.projects(in: p.meeting)
            // From a combined meeting and on no project yet: no place, rather than the best of them.
            let own = on.count == 1 ? store.project(named: on[0]) : nil
            for name in on {
                guard let page = store.project(named: name), page.level == .atRisk || page.level == .offTrack else { continue }
                if worst == nil || page.level == .offTrack { worst = page }
            }
            let meetings = alikeIn(sets, holding: holding, k)
            let input = RankInput(
                id: p.item.id, text: p.item.text,
                due: ActionDue.date(from: p.item.due, meetingDate: p.meeting.startedAt),
                size: ActionSize(words: p.item.size) ?? ActionSize.guess(p.item.text),
                meetingDate: p.meeting.startedAt,
                waitingOn: waitingOn(p.item.text, people: people, me: me, owner: p.item.owner, notNames: notNames),
                clears: clears(p.item.text, record: p.meeting.record),
                atRiskProject: worst?.name, offTrack: worst?.level == .offTrack,
                heardIn: max(meetings.count, 1),
                place: own.flatMap { store.place(of: $0.name) }, placeOf: placed, project: own?.name)
            return (input, p.meeting, p.item)
        }
    }
}

/// "This or that": the user's order built from two-at-a-time picks. Starts from the current order and walks each
/// item up past the ones the user says matter less, so a good order takes about one pick per item. Never makes a
/// tie: "About the same" asks again in other words; Skip keeps the current order for that pair. From 0.8.4.
struct PairwiseSort: Equatable {
    private(set) var order: [UUID]
    /// The item being placed and the one it's being compared with (just above it).
    private(set) var index: Int
    private(set) var position: Int
    private(set) var picks = 0
    /// After "About the same", the same pair is asked again in other words.
    private(set) var askingAgain = false
    private var history: [PairwiseSort] = []

    init(order: [UUID]) {
        self.order = order
        index = 1
        position = 1
    }

    var isDone: Bool { index >= order.count }

    /// The pair to show: the item being placed, and the one just above where it sits now.
    var pair: (upper: UUID, lower: UUID)? {
        guard !isDone, position > 0 else { return nil }
        return (order[position - 1], order[position])
    }

    /// About one pick per item when the order is already close.
    var estimate: Int { max(order.count - 1, 1) }

    private mutating func remember() {
        var copy = self
        copy.history = []
        history.append(copy)
    }

    /// The user picked the item that matters more.
    mutating func pick(_ winner: UUID) {
        guard let p = pair else { return }
        remember()
        picks += 1
        askingAgain = false
        if winner == p.lower {
            order.swapAt(position - 1, position)
            position -= 1
            if position == 0 { advance() }
        } else {
            advance()
        }
    }

    /// "About the same": no tie is ever kept, so the same pair comes back with a sharper question.
    mutating func aboutTheSame() {
        remember()
        askingAgain = true
    }

    /// Skip: keep the current order for this pair and move to the next item.
    mutating func skip() {
        remember()
        askingAgain = false
        advance()
    }

    mutating func undoLast() {
        guard let last = history.popLast() else { return }
        let rest = history
        self = last
        history = rest
    }

    var canUndo: Bool { !history.isEmpty }

    private mutating func advance() {
        index += 1
        position = index
    }
}

/// What's under "From Standup, December 22" (0.75): who it's for and the words about when, never the date or project again.
enum ActionOrigin {
    private static let said = ["overdue", "due today", "due tomorrow", "no date yet", "on your list"]
    static func words(reason: String?, due: String?) -> String {
        var out = (reason ?? "").components(separatedBy: " \u{00B7} ").filter { !$0.isEmpty && !said.contains($0.lowercased()) }.map { $0.prefix(1).uppercased() + $0.dropFirst() }
        let d = (due ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !d.isEmpty, !["none", "no date", "unknown"].contains(d.lowercased()) { out.append("They said: \u{201C}\(d)\u{201D}") }
        return out.joined(separator: ". ")
    }
}

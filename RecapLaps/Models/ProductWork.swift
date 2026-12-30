import Foundation

// A product, its functional areas, and the work in each (0.13, approved 2026-12-25). Product, then functional area (the same
// thing as a Component in Jira), then the work; people have an area and help in others, on any product. Worked out on the
// device from the project's page, its actions, Jira's export and the user's own organization. Only what waits on what is
// stored (`ProjectStatus.needs`), once a meeting suggests it or the user says so.

extension ProjectStatus {
    /// One milestone can't be finished until another is (0.13). `from` comes first, `to` waits for it.
    struct Need: Codable, Identifiable, Equatable {
        enum State: String, Codable { case suggested, yes, no, other
            init(from decoder: Decoder) throws {
                self = State(rawValue: (try? decoder.singleValueContainer().decode(String.self)) ?? "") ?? .other
            }
        }
        /// "item:<a line's id>" or "jira:<key>".
        var from: String
        var to: String
        var state: State
        /// The words heard, and the meeting they came from, when a meeting suggested it.
        var heard: String? = nil
        var meetingID: UUID? = nil
        /// Whether whoever does the first part said yes to it. Nil: nobody said.
        var agreed: Bool? = nil
        var at: Date
        var id: String { from + ">" + to }
        /// For the AI: the later one waits on the one that comes first (it was written the other way round until 0.55).
        func words(from first: String, to then: String) -> String { "\u{201C}\(then)\u{201D} waits on \u{201C}\(first)\u{201D}" }
    }

    /// Joins two pages' waits: the user's answer beats a suggestion, then the later one.
    static func joined(_ a: [Need], _ b: [Need]) -> [Need] {
        var out = a
        for n in b {
            guard let i = out.firstIndex(where: { $0.id == n.id }) else { out.append(n); continue }
            let mine = out[i].state != .suggested, theirs = n.state != .suggested
            if theirs && !mine || (theirs == mine && n.at > out[i].at) { out[i] = n }
        }
        return out
    }
}

/// One step of a product's work: a milestone from its page, or a dated epic or milestone from Jira.
struct WorkStep: Identifiable, Equatable {
    enum State: Equatable { case done, late, ahead }
    var id: String
    /// Every name it goes by: its line, and the Jira item that line is about.
    var refs: Set<String>
    var title: String
    var date: Date?
    var state: State
    /// The functional area's name; nil when it isn't clearly one.
    var area: String?
    var who: String?
    var itemID: UUID?
    var key: String?

    static func ref(_ id: UUID) -> String { "item:" + id.uuidString }
    static func ref(key: String) -> String { "jira:" + key }
    var areaID: String { area.map(Subject.key) ?? "" }
}

/// One step waiting on another.
struct Wait: Identifiable, Equatable {
    enum Source: Equatable { case jira, meeting, user }
    var from: String
    var to: String
    /// The user said it's right. Until then it's only shown as something to check.
    var confirmed: Bool
    var source: Source
    var heard: String?
    var agreed: Bool?
    var id: String { from + ">" + to }
}

struct ProductWork {
    struct Act: Identifiable {
        var meeting: Meeting
        var item: ActionItem
        var id: UUID { item.id }
    }
    struct Worker: Identifiable, Equatable {
        var name: String
        /// They belong to another area and work in this one here.
        var helping: Bool
        var id: String { KnowHow.plain(name) }
    }
    struct Area: Identifiable {
        /// "" for work that isn't clearly any area's.
        var id: String
        var name: String
        var steps: [WorkStep] = []
        var actions: [Act] = []
        var risks: [ProjectStatus.Item] = []
        var people: [Worker] = []
        /// Work not finished: steps, actions and risks.
        var open: Int { steps.filter { $0.state != .done }.count + actions.count + risks.count }
    }

    var project: String
    var areas: [Area] = []
    var waits: [Wait] = []

    var steps: [WorkStep] { areas.flatMap(\.steps) }
    /// Every step, also the ones a track has no room for: a list and a count leave none out (0.64: "14 late" stood above a list of 10).
    var every: [WorkStep] = []
    var whole: [WorkStep] { every.isEmpty ? steps : every }
    func step(_ id: String) -> WorkStep? { whole.first { $0.id == id } }
    var toCheck: [Wait] { waits.filter { !$0.confirmed } }

    static let unplaced = "Not in a team yet"

    // MARK: Building

    /// The area something belongs to: the one it was put in, else its Jira component, else one its own words name. A
    /// component nobody listed as an area still counts as one.
    static func areaName(_ text: String, tagged: String?, components: [String], knowHow: KnowHow) -> String? {
        if let a = knowHow.area(named: tagged) { return a.name }
        for c in components { if let a = knowHow.area(named: c) { return a.name } }
        if let a = knowHow.area(for: text, tagged: nil) { return a.name }
        return components.first { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
    }

    /// Each Jira item's components: its own, else the one most of the items under it have.
    static func components(_ jira: [JiraItem]) -> [String: [String]] {
        var under: [String: [String: Int]] = [:]
        for j in jira { if let p = j.parent, let c = j.components.first { under[p, default: [:]][c, default: 0] += 1 } }
        var out: [String: [String]] = [:]
        for j in jira {
            if !j.components.isEmpty { out[j.key] = j.components }
            else if let most = under[j.key]?.max(by: { $0.value != $1.value ? $0.value < $1.value : $0.key > $1.key }) { out[j.key] = [most.key] }
        }
        return out
    }

    static func build(project: String, page: ProjectStatus?, actions: [Act], jira: [JiraItem], knowHow: KnowHow, people: [Person] = [],
                      me: String = "", now: Date = Date(), calendar: Calendar = .current) -> ProductWork {
        let today = calendar.startOfDay(for: now)
        let recent = today.addingTimeInterval(-45 * 86_400)
        let comps = components(jira)
        func full(_ raw: String) -> String {
            if let p = MeetingFocus.matchPerson(raw, people: people) { return p.name }
            // Jira writes "Reyes, Dana".
            let parts = raw.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
            return parts.count == 2 ? "\(parts[1]) \(parts[0])" : raw.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        var steps: [WorkStep] = []
        var taken = Set<String>()
        let lines = (page?.items ?? []).filter { $0.kind == .milestone && $0.outOfPlan != true && $0.asideAt == nil }
        for r in MilestoneOrder.rows(lines, calendar: calendar) {
            let it = r.item
            if it.closed, it.updatedAt < recent { continue }
            var link = JiraMilestones.link(it, among: jira)?.item
            if let k = link?.key, !taken.insert(k).inserted { link = nil }
            let day = r.due ?? (it.closed ? it.updatedAt : link?.targetEnd)
            var refs: Set<String> = [WorkStep.ref(it.id)]
            if let k = link?.key { refs.insert(WorkStep.ref(key: k)) }
            steps.append(WorkStep(id: WorkStep.ref(it.id), refs: refs, title: ProjectLine.title(it.text), date: day,
                                  state: it.closed ? .done : (day.map { calendar.startOfDay(for: $0) < today } ?? false) ? .late : .ahead,
                                  area: areaName(it.text, tagged: it.area, components: link.flatMap { comps[$0.key] } ?? [], knowHow: knowHow),
                                  who: it.roamOwner.map(full) ?? link?.assignee.map(full), itemID: it.id, key: link?.key))
        }
        for j in jira where (j.isEpic || j.isMilestone) && !j.proposed && !taken.contains(j.key) {
            guard let end = j.targetEnd, !j.isDone || end >= recent else { continue }
            steps.append(WorkStep(id: WorkStep.ref(key: j.key), refs: [WorkStep.ref(key: j.key)], title: j.summary, date: end,
                                  state: j.isDone ? .done : calendar.startOfDay(for: end) < today ? .late : .ahead,
                                  area: areaName(j.summary, tagged: nil, components: comps[j.key] ?? [], knowHow: knowHow),
                                  who: j.assignee.map(full), itemID: nil, key: j.key))
        }
        var out = ProductWork(project: project)
        out.waits = waits(steps, page: page, jira: jira)

        var byID: [String: Area] = [:]
        func at(_ name: String?, _ change: (inout Area) -> Void) {
            let id = name.map(Subject.key) ?? ""
            var a = byID[id] ?? Area(id: id, name: name ?? unplaced)
            change(&a)
            byID[id] = a
        }
        for s in steps { at(s.area) { $0.steps.append(s) } }
        out.every = steps
        let reader = KnowHow.plain(me)
        for a in actions {
            let mine = a.item.mine == true
            let owner = mine ? me : full(a.item.owner ?? "")
            var name = areaName(a.item.text, tagged: a.item.area, components: [], knowHow: knowHow)
            // What someone took on is their own area's work, unless it says otherwise and only when they have just one.
            if name == nil, !owner.isEmpty {
                let home = knowHow.area(of: owner)
                if home.count == 1 { name = home[0].name }
            }
            at(name) { $0.actions.append(a) }
        }
        for r in (page?.open(.risk) ?? []) where r.outOfPlan != true {
            at(areaName(r.text, tagged: r.area, components: [], knowHow: knowHow)) { $0.risks.append(r) }
        }

        let waiting = Set(out.waits.flatMap { [$0.from, $0.to] })
        for id in byID.keys {
            guard var a = byID[id] else { continue }
            a.steps = trimmed(a.steps, keeping: waiting)
            var names: [String] = []
            for s in a.steps where s.state != .done { if let w = s.who { names.append(w) } }
            for x in a.actions { names.append(x.item.mine == true ? me : full(x.item.owner ?? "")) }
            for r in a.risks { if let o = r.roamOwner { names.append(full(o)) } }
            for s in a.steps where s.state == .done { if let w = s.who { names.append(w) } }
            let area = knowHow.area(named: a.name)
            // Whoever covers the area on this product is on it, whether or not they own anything yet.
            names += knowHow.covers.filter { c in
                c.yes && Subject.key(c.area) == id && c.project.map { p in page?.matches(p) ?? (ProjectStatus.key(p) == ProjectStatus.key(project)) } == true
            }.map(\.person)
            var seen = Set<String>()
            for n in names {
                let plain = KnowHow.plain(n)
                guard !plain.isEmpty, !["unknown", "team", "everyone", "other speaker", "you", "none"].contains(plain) || plain == reader && !reader.isEmpty,
                      seen.insert(plain).inserted else { continue }
                let homes = knowHow.area(of: n)
                a.people.append(Worker(name: n, helping: area != nil && !homes.isEmpty && !homes.contains { $0.id == id }))
            }
            byID[id] = a
        }
        // The user's own order, then areas only Jira names, then what isn't placed.
        let order = knowHow.areas.map(\.id)
        out.areas = byID.values.filter { !$0.steps.isEmpty || $0.open > 0 || !$0.people.isEmpty }.sorted { x, y in
            func rank(_ a: Area) -> Int { a.id.isEmpty ? Int.max : order.firstIndex(of: a.id) ?? order.count }
            return rank(x) != rank(y) ? rank(x) < rank(y) : x.name < y.name
        }
        return out
    }

    /// What fits on a track: the last two done, the three newest late ones and the next four, plus anything something waits on.
    static func trimmed(_ steps: [WorkStep], keeping: Set<String>) -> [WorkStep] {
        let all = steps.sorted(by: inOrder)
        let done = all.filter { $0.state == .done }, late = all.filter { $0.state == .late }, ahead = all.filter { $0.state == .ahead }
        let keep = Set((done.suffix(2) + late.suffix(3) + ahead.prefix(4)).map(\.id))
        return all.filter { keep.contains($0.id) || (keeping.contains($0.id) && $0.state != .done) }
    }

    /// Done and late before what's ahead; by date; undated last.
    static func inOrder(_ a: WorkStep, _ b: WorkStep) -> Bool {
        let x = a.state == .ahead, y = b.state == .ahead
        if x != y { return !x }
        let d = a.date ?? .distantFuture, e = b.date ?? .distantFuture
        return d != e ? d < e : a.id < b.id
    }

    // MARK: What waits on what

    /// Which side of a Jira link comes first. True: the item that has the link. Nil: the link says nothing about order.
    static func comesFirst(_ relation: String) -> Bool? {
        let r = relation.lowercased()
        if r.contains("blocked by") || r == "blocks (inward)" || r.hasPrefix("depends on") || r.hasPrefix("requires") { return false }
        if r.hasPrefix("blocks") || r.hasPrefix("is depended on by") || r.hasPrefix("is required by") { return true }
        return nil
    }

    static func waits(_ steps: [WorkStep], page: ProjectStatus?, jira: [JiraItem]) -> [Wait] {
        var at: [String: WorkStep] = [:]
        for s in steps { for r in s.refs { at[r] = s } }
        let items = Dictionary(jira.map { ($0.key, $0) }, uniquingKeysWith: { a, _ in a })
        /// The step a Jira item is, or is under: a story's link counts for its epic.
        func step(_ key: String) -> WorkStep? {
            var k: String? = key
            for _ in 0..<5 {
                guard let now = k else { return nil }
                if let s = at[WorkStep.ref(key: now)] { return s }
                k = items[now]?.parent
            }
            return nil
        }
        var out: [Wait] = []
        func add(_ w: Wait) { if w.from != w.to, !out.contains(where: { $0.id == w.id }) { out.append(w) } }
        for it in jira {
            for l in it.links {
                guard let first = comesFirst(l.relation) else { continue }
                let before = first ? it.key : l.key, after = first ? l.key : it.key
                guard items[before]?.isDone != true, let a = step(before), let b = step(after), a.state != .done, b.state != .done else { continue }
                add(Wait(from: a.id, to: b.id, confirmed: false, source: .jira, heard: nil, agreed: nil))
            }
        }
        for n in page?.needs ?? [] {
            guard let a = at[n.from], let b = at[n.to], a.id != b.id else { continue }
            let id = a.id + ">" + b.id
            let jiraToo = out.contains { $0.id == id }
            switch n.state {
            case .other: continue
            case .no: out.removeAll { $0.id == id }
            case .yes, .suggested:
                if n.state == .suggested, a.state == .done || b.state == .done { continue }
                out.removeAll { $0.id == id }
                add(Wait(from: a.id, to: b.id, confirmed: n.state == .yes, source: n.meetingID != nil ? .meeting : jiraToo ? .jira : .user,
                         heard: n.heard, agreed: n.agreed))
            }
        }
        return out
    }

    /// Unfinished steps this one waits for. Only ones the user confirmed count.
    func before(_ id: String) -> [WorkStep] { waits.filter { $0.confirmed && $0.to == id }.compactMap { step($0.from) }.filter { $0.state != .done } }
    func after(_ id: String) -> [WorkStep] { waits.filter { $0.confirmed && $0.from == id }.compactMap { step($0.to) }.filter { $0.state != .done } }

    /// Everything held up by a step, nearest first.
    func heldUp(by id: String) -> [WorkStep] {
        var out: [WorkStep] = [], seen: Set<String> = [id], next = [id]
        while !next.isEmpty {
            let found = next.flatMap(after).filter { seen.insert($0.id).inserted }
            out += found
            next = found.map(\.id)
        }
        return out
    }

    /// Whether making `to` wait on `from` would have something wait on itself.
    func goesInCircles(from: String, to: String) -> Bool { from == to || heldUp(by: to).contains { $0.id == from } }

    /// The step the most waits on, a late one first.
    var holding: (step: WorkStep, held: [WorkStep])? {
        steps.filter { $0.state != .done }.map { (step: $0, held: heldUp(by: $0.id)) }.filter { !$0.held.isEmpty }
            .max { a, b in
                let x = a.step.state == .late, y = b.step.state == .late
                if x != y { return !x }
                return a.held.count != b.held.count ? a.held.count < b.held.count : Self.inOrder(b.step, a.step)
            }
    }

    /// "Copy test is late. It holds up Infrastructure, then Operations."
    var headline: String? {
        guard let h = holding else { return nil }
        var areas: [String] = []
        for s in h.held { let n = s.area ?? s.title; if n != h.step.area, !areas.contains(n) { areas.append(n) } }
        let who = areas.isEmpty ? NextStep.list(h.held.prefix(3).map(\.title)) : areas.prefix(4).joined(separator: ", then ")
        return h.step.state == .late ? "\(h.step.title) is late. It holds up \(who)." : "\(who) \(areas.count + (areas.isEmpty ? h.held.count : 0) == 1 ? "waits" : "wait") on \(h.step.title)."
    }

    /// Steps due before something they wait on is.
    func clashes(calendar: Calendar = .current) -> [(step: WorkStep, needs: WorkStep)] {
        waits.filter(\.confirmed).compactMap { w in
            guard let a = step(w.from), let b = step(w.to), a.state != .done, b.state != .done, let x = a.date, let y = b.date,
                  calendar.startOfDay(for: x) > calendar.startOfDay(for: y) else { return nil }
            return (b, a)
        }
    }

    /// One line on how an area stands here, and whether it needs a look.
    func line(_ a: Area, now: Date = Date(), calendar: Calendar = .current) -> (text: String, warn: Bool) {
        func day(_ d: Date) -> String { d.formatted(.dateTime.month(.abbreviated).day()) }
        if let s = a.steps.last(where: { $0.state == .late }) {
            let n = s.date.map { calendar.dateComponents([.day], from: calendar.startOfDay(for: $0), to: calendar.startOfDay(for: now)).day ?? 0 } ?? 0
            return ("\(s.title), \(n == 1 ? "1 day" : "\(n) days") late", true)
        }
        let ahead = a.steps.filter { $0.state == .ahead }
        for s in ahead { if let b = before(s.id).first(where: { $0.areaID != a.id && $0.state == .late }) { return ("Waiting on \(b.title)", true) } }
        if let s = ahead.first {
            if let b = before(s.id).first(where: { $0.areaID != a.id }) { return ("\(s.title) waits on \(b.title)", false) }
            return ("Next: \(s.title)" + (s.date.map { ", \(day($0))" } ?? ""), false)
        }
        if !a.actions.isEmpty { return (a.actions.count == 1 ? "1 open action" : "\(a.actions.count) open actions", false) }
        if !a.risks.isEmpty { return (a.risks.count == 1 ? "1 open risk" : "\(a.risks.count) open risks", false) }
        return (a.steps.isEmpty ? "Nothing open" : "Done for now", false)
    }
}

/// Where each step sits on the tracks: a column each, in time order on every track, with today between two columns.
struct TrackLayout: Equatable {
    var column: [String: Int] = [:]
    /// The first column after today.
    var now = 0
    var count = 0

    /// What's ahead stands in the column of its week, so a new date moves its box (0.29). Long empty stretches close up to `most` columns.
    static let most = 2

    static func make(_ steps: [WorkStep], waits: [Wait], today: Date = Date(), calendar: Calendar = .current) -> TrackLayout {
        var out = TrackLayout()
        func week(_ d: Date) -> Int {
            let a = calendar.dateInterval(of: .weekOfYear, for: today)?.start ?? today
            return max(0, Int((calendar.startOfDay(for: d).timeIntervalSince(a) / (7 * 86_400)).rounded(.down)))
        }
        var place: [Int: Int] = [:], column = 0, before: Int?
        for w in Set(steps.filter { $0.state == .ahead }.compactMap { $0.date.map(week) }).sorted() {
            column += before.map { min(w - $0, most) } ?? min(w, 1)
            place[w] = column
            before = w
        }
        var last: [String: Int] = [:]
        var floor = 0
        func put(_ s: WorkStep, from start: Int) {
            let after = waits.filter { $0.to == s.id }.compactMap { out.column[$0.from] }.max() ?? -1
            // Never left of an earlier date on any track, or of what it waits on.
            let c = max(start, s.date == nil ? 0 : floor, (last[s.areaID] ?? -1) + 1, after + 1)
            out.column[s.id] = c
            last[s.areaID] = c
            if s.date != nil { floor = max(floor, c) }
        }
        let all = steps.sorted(by: ProductWork.inOrder)
        for s in all where s.state != .ahead { put(s, from: 0) }
        out.now = (out.column.values.max() ?? -1) + 1
        for s in all where s.state == .ahead { put(s, from: out.now + (s.date.flatMap { place[week($0)] } ?? 0)) }
        out.count = (out.column.values.max() ?? -1) + 1
        return out
    }
}

/// Someone wanted in several areas at once.
struct Stretched: Equatable {
    var areas: [String]
    var from: Date
    var to: Date

    /// Three or more areas want them in the next two weeks, by the dates on their open actions.
    static func find(_ work: [(area: String, due: Date?)], now: Date = Date(), calendar: Calendar = .current) -> Stretched? {
        let today = calendar.startOfDay(for: now), end = today.addingTimeInterval(14 * 86_400)
        let soon = work.compactMap { w in w.due.flatMap { d in d >= today && d <= end ? (w.area, d) : nil } }
        var areas: [String] = []
        for s in soon where !areas.contains(where: { Subject.key($0) == Subject.key(s.0) }) { areas.append(s.0) }
        guard areas.count >= 3, let a = soon.map(\.1).min(), let b = soon.map(\.1).max() else { return nil }
        return Stretched(areas: areas, from: a, to: b)
    }
}

/// A team that was listed as a project (0.13): its work goes to the products it's for, marked as that team's area.
enum TeamMove {
    enum Goal: Hashable { case project(String), team }

    struct Line: Identifiable, Equatable {
        var id: UUID
        var text: String
        var kind: String
        var goal: Goal
        /// Why it's suggested there; empty when nothing pointed anywhere else.
        var why: String
        /// Set for an action: the meeting it's kept with.
        var meetingID: UUID?
    }

    /// What's open on the team's page, each with the product its own words name, else the main one.
    static func lines(_ page: ProjectStatus, actions: [ProductWork.Act], main: String, others: [ProjectStatus]) -> [Line] {
        let targets = others.filter { $0.id != page.id }
        func goal(_ text: String, meeting: Meeting?) -> (Goal, String) {
            let words = Subject.Words(text)
            let named = targets.filter { p in ([p.name] + p.aliases).contains { words.name(Subject.key($0)) } }
            if named.count == 1 { return (.project(named[0].name), "Names \(named[0].name)") }
            if let m = meeting {
                let there = MeetingLibrary.projects(of: m).filter { n in !page.matches(n) && targets.contains { $0.matches(n) } }
                if there.count == 1 { return (.project(there[0]), "From a meeting about \(there[0])") }
            }
            return (.project(main), "")
        }
        var out: [Line] = []
        for it in page.items where !it.closed {
            let g = goal(it.text, meeting: nil)
            out.append(Line(id: it.id, text: it.text, kind: it.kind.single.capitalized, goal: g.0, why: g.1, meetingID: nil))
        }
        for a in actions {
            let g = goal(a.item.text, meeting: a.meeting)
            out.append(Line(id: a.item.id, text: a.item.text, kind: "Action", goal: g.0, why: g.1, meetingID: a.meeting.id))
        }
        return out
    }

    /// The pages after the move. Lines and what they waited for go along with their history; the team's page goes, unless something
    /// stays with the team: then it's kept under the area's name, which is how the app knows it isn't a product.
    static func pages(_ all: [ProjectStatus], moving team: ProjectStatus, lines: [Line], main: String, area: String, now: Date) -> [ProjectStatus] {
        var pages = all.filter { $0.id != team.id }
        let goals = Dictionary(lines.map { ($0.id, $0.goal) }, uniquingKeysWith: { a, _ in a })
        guard pages.contains(where: { $0.matches(main) }) else { return all }
        var staying: [ProjectStatus.Item] = []
        for var it in team.items {
            if it.area == nil { it.area = area }
            // What's closed is the main product's history.
            guard case .project(let name) = goals[it.id] ?? .project(main) else { staying.append(it); continue }
            guard let i = pages.firstIndex(where: { $0.matches(name) }) ?? pages.firstIndex(where: { $0.matches(main) }) else { continue }
            if let j = pages[i].items.firstIndex(where: { $0.kind == it.kind && $0.closed == it.closed && ProjectStatus.key($0.text) == ProjectStatus.key(it.text) }) {
                pages[i].items[j].sources += it.sources.filter { !pages[i].items[j].sources.contains($0) }
                if pages[i].items[j].area == nil { pages[i].items[j].area = it.area }
            } else {
                pages[i].items.append(it)
                pages[i].proposals += team.proposals.filter { $0.itemID == it.id }
            }
            pages[i].movedAway.removeAll { $0.id == it.id }
            pages[i].needs = ProjectStatus.joined(pages[i].needs, team.needs.filter { $0.from == WorkStep.ref(it.id) || $0.to == WorkStep.ref(it.id) })
        }
        guard let m = pages.firstIndex(where: { $0.matches(main) }) else { return all }
        let gaps = team.gaps.filter { g in !pages[m].gaps.contains { ProjectStatus.key($0) == ProjectStatus.key(g) } }
        pages[m].gaps += gaps
        for g in gaps where pages[m].gapAreas[ProjectStatus.key(g)] == nil { pages[m].gapAreas[ProjectStatus.key(g)] = area }
        pages[m].gapStates += team.gapStates.filter { g in !pages[m].gapStates.contains { $0.key == g.key } }
        pages[m].position += team.position.filter { n in !pages[m].position.contains { $0.id == n.id } }

        let names = [team.name] + team.aliases
        let stays = !staying.isEmpty || goals.values.contains(.team)
        if stays {
            var t = pages.first { Subject.key($0.name) == Subject.key(area) } ?? {
                var fresh = ProjectStatus(name: area, updatedAt: now)
                fresh.level = team.level; fresh.note = ""
                return fresh
            }()
            t.items += staying
            t.proposals += team.proposals.filter { p in p.itemID.map { id in staying.contains { $0.id == id } } ?? false }
            t.needs = ProjectStatus.joined(t.needs, team.needs)
            t.meetingIDs += team.meetingIDs.filter { !t.meetingIDs.contains($0) }
            t.lastMeetingID = team.lastMeetingID; t.lastMeetingTitle = team.lastMeetingTitle; t.lastMeetingDate = team.lastMeetingDate
            t.aliases += names.filter { n in !t.matches(n) }
            t.updatedAt = now
            pages.removeAll { $0.id == t.id }
            pages.append(t)
        } else {
            // Later meetings that still use the team's name land on the main product.
            pages[m].aliases += names.filter { n in !pages[m].matches(n) }
            pages[m].meetingIDs += team.meetingIDs.filter { !pages[m].meetingIDs.contains($0) }
        }
        for i in pages.indices where !all.contains(pages[i]) { pages[i].updatedAt = max(now, pages[i].updatedAt) }
        return pages
    }
}

extension KnowHow {
    /// Whether a page is one of the user's functional areas, not a product.
    func isTeam(_ page: ProjectStatus) -> Bool { area(named: page.name) != nil }

    /// Jira components that aren't one of the user's areas yet.
    func missing(components: [String]) -> [String] {
        var seen = Set<String>()
        return components.filter { c in
            let k = Subject.key(c)
            return k.count > 1 && area(named: c) == nil && seen.insert(k).inserted
        }
    }

    /// With the organization, for a summary: areas are teams inside a product, not projects.
    static let teamRule = """
        A functional area above is a team, never a project: under PROJECTS name the product its work is for. Name the area \
        itself there only when the meeting was about that team alone and no product.

        """
}

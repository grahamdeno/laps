import CoreGraphics
import Foundation

// Maps (0.15, approved 2026-12-25): the user's organization and how a piece of work runs, drawn as they talk it through. The AI asks one
// question at a time and changes the map from the answers; anything nobody confirmed is drawn dashed. Kept in maps.json beside the
// glossary, synced and merged like Jira's. The app draws it; Mermaid is only a way to hand one to another tool.

struct WorkMap: Codable, Identifiable, Equatable {
    enum Kind: String, Codable {
        case organization, process
        init(from decoder: Decoder) throws {
            self = Kind(rawValue: (try? decoder.singleValueContainer().decode(String.self)) ?? "") ?? .process
        }
    }

    /// A person (organization) or a step (process).
    struct Box: Codable, Identifiable, Equatable {
        var id: String
        var title: String
        /// Their job, or a few words about the step.
        var detail: String? = nil
        /// The functional area it belongs to: the row it's drawn on.
        var area: String? = nil
        /// A step that asks something and goes more than one way.
        var asks = false
        /// The user said so. Until then it's dashed.
        var sure = true
    }

    /// Organization: `to` works for `from`. Process: `to` comes after `from`.
    struct Link: Codable, Identifiable, Equatable {
        var from: String
        var to: String
        /// "Yes", "No", or what decides it.
        var label: String? = nil
        var sure = true
        var id: String { from + ">" + to }
    }

    struct Turn: Codable, Identifiable, Equatable {
        var id = UUID()
        var mine: Bool
        var text: String
    }

    var id = UUID()
    var kind: Kind
    var title: String
    var boxes: [Box] = []
    var links: [Link] = []
    /// The talk so far, newest last; the last 40.
    var turns: [Turn] = []
    /// Answers offered for the last question.
    var choices: [String] = []
    var updatedAt = Date()

    init(kind: Kind, title: String) { self.kind = kind; self.title = title }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        kind = (try? c.decode(Kind.self, forKey: .kind)) ?? .process
        title = (try? c.decode(String.self, forKey: .title)) ?? "Map"
        boxes = ((try? c.decodeIfPresent([Lossy<Box>].self, forKey: .boxes)) ?? []).compactMap(\.value)
        links = ((try? c.decodeIfPresent([Lossy<Link>].self, forKey: .links)) ?? []).compactMap(\.value)
        turns = ((try? c.decodeIfPresent([Lossy<Turn>].self, forKey: .turns)) ?? []).compactMap(\.value)
        choices = (try? c.decodeIfPresent([String].self, forKey: .choices)) ?? []
        updatedAt = (try? c.decodeIfPresent(Date.self, forKey: .updatedAt)) ?? .distantPast
    }

    func box(_ id: String) -> Box? { boxes.first { $0.id == id } }
    func after(_ id: String) -> [Link] { links.filter { $0.from == id } }
    func before(_ id: String) -> [Link] { links.filter { $0.to == id } }
    var toConfirm: Int { boxes.filter { !$0.sure }.count + links.filter { !$0.sure }.count }

    static func newID() -> String { String(UUID().uuidString.prefix(8)).lowercased() }

    /// Whether `b` can be reached from `a`, following the links.
    func reaches(_ a: String, _ b: String) -> Bool {
        var seen = Set<String>(), next = [a]
        while let n = next.popLast() {
            if n == b { return true }
            if seen.insert(n).inserted { next += after(n).map(\.to) }
        }
        return false
    }

    // MARK: Changing it

    /// Someone works for one person, so a new answer replaces the old one; and never for someone under them.
    mutating func link(_ from: String, _ to: String, label: String? = nil, sure: Bool) {
        guard from != to, box(from) != nil, box(to) != nil else { return }
        if kind == .organization {
            guard !reaches(to, from) else { return }
            links.removeAll { $0.to == to && $0.from != from }
        }
        if let i = links.firstIndex(where: { $0.from == from && $0.to == to }) {
            if let label { links[i].label = label }
            links[i].sure = links[i].sure || sure
        } else { links.append(Link(from: from, to: to, label: label, sure: sure)) }
    }

    /// Takes a box out. In a process with one step on each side, those two join up.
    /// Two names, one person (0.35): the one that stays takes over the other's place and who works for them. A box that stays keeps its own boss.
    mutating func join(_ from: String, into to: String) {
        guard let i = boxes.firstIndex(where: { OwnerNames.key($0.title) == OwnerNames.key(from) }) else { return }
        guard let j = boxes.firstIndex(where: { OwnerNames.key($0.title) == OwnerNames.key(to) }), i != j else { boxes[i].title = to; return }
        let gone = boxes[i], stay = boxes[j].id
        if (boxes[j].detail ?? "").isEmpty { boxes[j].detail = gone.detail }
        if (boxes[j].area ?? "").isEmpty { boxes[j].area = gone.area }
        for l in links where l.from == gone.id && l.to != stay && !reaches(l.to, stay) { link(stay, l.to, label: l.label, sure: l.sure) }
        if before(stay).isEmpty, let up = links.first(where: { $0.to == gone.id }), up.from != stay, !reaches(stay, up.from) { link(up.from, stay, label: up.label, sure: up.sure) }
        remove(gone.id)
    }

    mutating func remove(_ id: String) {
        let into = before(id), out = after(id)
        boxes.removeAll { $0.id == id }
        links.removeAll { $0.from == id || $0.to == id }
        if kind == .process, into.count == 1, out.count == 1 { link(into[0].from, out[0].to, label: into[0].label, sure: into[0].sure && out[0].sure) }
    }

    mutating func confirm(_ id: String) {
        guard let i = boxes.firstIndex(where: { $0.id == id }) else { return }
        boxes[i].sure = true
        for l in links.indices where links[l].to == id { links[l].sure = true }
    }

    /// Links whose ends are gone, and a second person to work for, which two devices' changes can leave behind.
    mutating func tidy() {
        let ids = Set(boxes.map(\.id))
        let org = kind == .organization
        var led = Set<String>()
        links.removeAll { l in !ids.contains(l.from) || !ids.contains(l.to) || l.from == l.to || (org && !led.insert(l.to).inserted) }
        guard org else { return }
        // Two devices can each put one under the other: the later link goes.
        var kept: [Link] = []
        for l in links {
            var probe = self
            probe.links = kept
            if !probe.reaches(l.to, l.from) { kept.append(l) }
        }
        links = kept
    }

    /// Two copies, box by box. With `base`, what only one side changed wins; Undo uses it to take out just its own change.
    static func merge(mine: WorkMap, theirs: WorkMap, base: WorkMap?, preferMine: Bool? = nil) -> WorkMap {
        let mineFirst = preferMine ?? (mine.updatedAt >= theirs.updatedAt)
        func pick<T: Equatable>(_ get: (WorkMap) -> T) -> T { SyncMerge.pick(mine, theirs, base, preferMine: mineFirst, get) }
        var out = mineFirst ? mine : theirs
        out.title = pick(\.title)
        out.choices = pick(\.choices)
        out.boxes = SyncMerge.list(mine.boxes, theirs.boxes, base?.boxes, preferMine: mineFirst, key: { $0.id },
                                   both: { m, t, b in SyncMerge.pick(m, t, b, preferMine: mineFirst) { $0 } })
        out.links = SyncMerge.list(mine.links, theirs.links, base?.links, preferMine: mineFirst, key: { $0.id },
                                   both: { m, t, b in SyncMerge.pick(m, t, b, preferMine: mineFirst) { $0 } })
        out.turns = Array(SyncMerge.list(mine.turns, theirs.turns, base?.turns, preferMine: mineFirst, key: { $0.id }, both: { m, _, _ in m }).suffix(40))
        out.updatedAt = max(mine.updatedAt, theirs.updatedAt)
        out.tidy()
        return out
    }

    /// A first drawing of the organization from the areas the user already gave: each lead with their people, dashed, because
    /// being in an area isn't the same as working for its lead.
    static func organization(_ areas: [FunctionalArea], people: [Person]) -> WorkMap {
        var m = WorkMap(kind: .organization, title: "Your organization")
        func add(_ name: String, _ area: String) -> String {
            if let b = m.boxes.first(where: { KnowHow.plain($0.title) == KnowHow.plain(name) }) { return b.id }
            let role = people.first { KnowHow.plain($0.name) == KnowHow.plain(name) }?.role ?? ""
            let b = Box(id: newID(), title: name, detail: role.isEmpty || role == area ? nil : role, area: area)
            m.boxes.append(b)
            return b.id
        }
        for a in areas {
            let lead = a.lead.map { add($0, a.name) }
            for n in a.members {
                let b = add(n, a.name)
                if let lead, m.before(b).isEmpty { m.link(lead, b, sure: false) }
            }
        }
        return m
    }

    // MARK: Handing it to another tool

    /// The map as Mermaid text, which Confluence, GitHub and many others draw.
    var mermaid: String {
        func q(_ s: String) -> String {
            s.replacingOccurrences(of: "&", with: "#amp;").replacingOccurrences(of: "\"", with: "#quot;").replacingOccurrences(of: "<", with: "#lt;")
                .replacingOccurrences(of: ">", with: "#gt;").replacingOccurrences(of: "\n", with: " ")
        }
        var name: [String: String] = [:]
        for (i, b) in boxes.enumerated() { name[b.id] = "b\(i + 1)" }
        func node(_ b: Box) -> String {
            let under = kind == .organization ? b.detail ?? b.area : b.detail
            let words = "\"" + q(b.title) + (under.map { "<br/>" + q($0) } ?? "") + "\""
            return (name[b.id] ?? "") + (b.asks ? "{\(words)}" : "[\(words)]")
        }
        var out = [kind == .organization ? "flowchart TD" : "flowchart LR"]
        if kind == .organization {
            out += boxes.map { "    " + node($0) }
        } else {
            for (i, l) in MapLayout.lanes(self).enumerated() {
                out.append("    subgraph a\(i + 1)[\"\(q(l.name))\"]")
                out += l.boxes.map { "        " + node($0) }
                out.append("    end")
            }
        }
        for l in links {
            guard let a = name[l.from], let b = name[l.to] else { continue }
            let label = l.label.map { "|\"\(q($0))\"|" } ?? ""
            out.append("    \(a) \(l.sure ? "-->" : "-.->")\(label) \(b)")
        }
        let open = boxes.filter { !$0.sure }.compactMap { name[$0.id] }
        if !open.isEmpty { out.append("    classDef open stroke-dasharray: 5 5"); out.append("    class \(open.joined(separator: ",")) open") }
        return out.joined(separator: "\n") + "\n"
    }
}

/// maps.json.
struct MapBook: Codable, Equatable {
    var maps: [WorkMap] = []
    var updatedAt: Date = .distantPast

    init() {}
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        maps = ((try? c.decodeIfPresent([Lossy<WorkMap>].self, forKey: .maps)) ?? []).compactMap(\.value)
        updatedAt = (try? c.decodeIfPresent(Date.self, forKey: .updatedAt)) ?? .distantPast
    }

    static func merge(mine: MapBook, theirs: MapBook, base: MapBook?) -> MapBook {
        var out = MapBook()
        out.maps = SyncMerge.list(mine.maps, theirs.maps, base?.maps, preferMine: mine.updatedAt >= theirs.updatedAt, key: { $0.id },
                                  both: { m, t, b in WorkMap.merge(mine: m, theirs: t, base: b) })
        out.updatedAt = max(mine.updatedAt, theirs.updatedAt)
        return out
    }
}

/// Where everything goes. Worked out from the map alone, so it can be tested.
struct MapLayout: Equatable {
    var spots: [String: CGRect] = [:]
    /// Rows, for a process: the area and the band it takes up.
    var rows: [Row] = []
    var size: CGSize = .zero

    struct Row: Equatable { var name: String; var top: CGFloat; var height: CGFloat }
    struct Lane: Equatable { var name: String; var boxes: [WorkMap.Box] }

    static let box = CGSize(width: 156, height: 66)
    static let gap = CGSize(width: 26, height: 44)
    static let nobody = "Nobody yet"
    static let indent: CGFloat = 22

    static func build(_ m: WorkMap) -> MapLayout { m.kind == .organization ? tree(m) : swim(m) }

    // MARK: Organization

    /// Whoever nobody leads on top, their people under them. Four or more with nobody under them stack, so a big team stays narrow.
    /// People not joined to anyone sit in rows underneath.
    static func tree(_ m: WorkMap) -> MapLayout {
        var out = MapLayout()
        var seen = Set<String>()
        let step = box.height + 12
        func kids(_ id: String) -> [String] { m.boxes.map(\.id).filter { b in m.after(id).contains { $0.to == b } } }

        /// Places `id` with everyone under it from `x`, and returns the width used.
        func place(_ id: String, _ x: CGFloat, _ y: CGFloat) -> CGFloat {
            guard seen.insert(id).inserted else { return 0 }
            let under = kids(id).filter { !seen.contains($0) }
            guard !under.isEmpty else { out.spots[id] = CGRect(origin: CGPoint(x: x, y: y), size: box); return box.width }
            let below = y + box.height + gap.height
            if under.count > 3, under.allSatisfy({ kids($0).isEmpty }) {
                out.spots[id] = CGRect(origin: CGPoint(x: x, y: y), size: box)
                for (i, k) in under.enumerated() {
                    seen.insert(k)
                    out.spots[k] = CGRect(origin: CGPoint(x: x + indent, y: y + box.height + 16 + CGFloat(i) * step), size: box)
                }
                return box.width + indent
            }
            var at = x
            for k in under {
                let w = place(k, at, below)
                if w > 0 { at += w + gap.width }
            }
            let used = max(at - gap.width - x, box.width)
            let first = out.spots[under[0]]?.midX ?? x + box.width / 2, last = under.last.flatMap { out.spots[$0]?.midX } ?? first
            out.spots[id] = CGRect(x: max(x, (first + last) / 2 - box.width / 2), y: y, width: box.width, height: box.height)
            return used
        }

        let roots = m.boxes.map(\.id).filter { m.before($0).isEmpty }
        let leads = roots.filter { !m.after($0).isEmpty }, alone = roots.filter { m.after($0).isEmpty }
        var x: CGFloat = 0
        for r in leads { let w = place(r, x, 0); if w > 0 { x += w + gap.width * 1.6 } }
        var y = out.spots.values.map(\.maxY).max().map { $0 + 36 } ?? 0
        let across = max(3, Int((x + gap.width) / (box.width + gap.width)))
        for (i, a) in (alone + m.boxes.map(\.id).filter { !seen.contains($0) && !alone.contains($0) }).enumerated() {
            if i > 0, i % across == 0 { y += box.height + 14 }
            out.spots[a] = CGRect(x: CGFloat(i % across) * (box.width + gap.width), y: y, width: box.width, height: box.height)
        }
        out.size = CGSize(width: out.spots.values.map(\.maxX).max() ?? 0, height: out.spots.values.map(\.maxY).max() ?? 0)
        return out
    }

    // MARK: Process

    /// Which links go back to an earlier step, found by walking from the first step in the order they were added.
    static func backward(_ m: WorkMap) -> Set<String> {
        var state: [String: Int] = [:], back = Set<String>()
        func walk(_ id: String) {
            state[id] = 1
            for l in m.after(id) {
                if state[l.to] == 1 { back.insert(l.id) } else if state[l.to] == nil { walk(l.to) }
            }
            state[id] = 2
        }
        for b in m.boxes where m.before(b.id).isEmpty && state[b.id] == nil { walk(b.id) }
        for b in m.boxes where state[b.id] == nil { walk(b.id) }
        return back
    }

    /// How many steps come before each one, by the longest way there.
    static func ranks(_ m: WorkMap) -> [String: Int] {
        let back = backward(m)
        var out: [String: Int] = [:]
        func rank(_ id: String) -> Int {
            if let r = out[id] { return r }
            let r = m.before(id).filter { !back.contains($0.id) }.map { rank($0.from) + 1 }.max() ?? 0
            out[id] = r
            return r
        }
        for b in m.boxes { _ = rank(b.id) }
        return out
    }

    /// The steps from first to last.
    static func inOrder(_ m: WorkMap) -> [WorkMap.Box] {
        let r = ranks(m)
        return m.boxes.enumerated().sorted { a, b in
            let x = r[a.element.id] ?? 0, y = r[b.element.id] ?? 0
            return x != y ? x < y : a.offset < b.offset
        }.map(\.element)
    }

    /// One row per area, in the order the work first reaches it; steps nobody has come last.
    static func lanes(_ m: WorkMap) -> [Lane] {
        var out: [Lane] = [], none: [WorkMap.Box] = []
        for b in inOrder(m) {
            guard let a = b.area, !a.trimmingCharacters(in: .whitespaces).isEmpty else { none.append(b); continue }
            if let i = out.firstIndex(where: { Subject.key($0.name) == Subject.key(a) }) { out[i].boxes.append(b) } else { out.append(Lane(name: a, boxes: [b])) }
        }
        return none.isEmpty ? out : out + [Lane(name: nobody, boxes: none)]
    }

    static let across: CGFloat = 60
    static let names: CGFloat = 124
    /// Free space at the top of each row, where long arrows run.
    static let corridor: CGFloat = 18

    static func swim(_ m: WorkMap) -> MapLayout {
        var out = MapLayout()
        let r = ranks(m)
        var y: CGFloat = 0
        for lane in lanes(m) {
            var used: [Int: Int] = [:]
            for b in lane.boxes {
                let col = r[b.id] ?? 0, n = used[col] ?? 0
                used[col] = n + 1
                out.spots[b.id] = CGRect(x: names + CGFloat(col) * (box.width + across), y: y + corridor + CGFloat(n) * (box.height + 12), width: box.width, height: box.height)
            }
            let tall = used.values.max() ?? 1
            let h = corridor + CGFloat(tall) * (box.height + 12)
            out.rows.append(Row(name: lane.name, top: y, height: h))
            y += h + 8
        }
        out.size = CGSize(width: (out.spots.values.map(\.maxX).max() ?? 0) + across / 2, height: max(0, y - 8))
        return out
    }

    // MARK: Arrows

    /// The corners a link passes through.
    func route(_ l: WorkMap.Link, _ kind: WorkMap.Kind) -> [CGPoint] {
        guard let a = spots[l.from], let b = spots[l.to] else { return [] }
        if kind == .organization {
            // A stacked team hangs off the left of its lead.
            if abs(b.minX - a.minX - Self.indent) < 0.5 {
                return [CGPoint(x: a.minX + 10, y: a.maxY), CGPoint(x: a.minX + 10, y: b.midY), CGPoint(x: b.minX, y: b.midY)]
            }
            let mid = b.minY - Self.gap.height / 2
            return [CGPoint(x: a.midX, y: a.maxY), CGPoint(x: a.midX, y: mid), CGPoint(x: b.midX, y: mid), CGPoint(x: b.midX, y: b.minY)]
        }
        let out = a.maxX + Self.across * 0.4, into = b.minX - Self.across * 0.35
        if b.minX > a.maxX, b.minX - a.maxX <= Self.across + 1 {
            return a.midY == b.midY ? [CGPoint(x: a.maxX, y: a.midY), CGPoint(x: b.minX, y: b.midY)]
                : [CGPoint(x: a.maxX, y: a.midY), CGPoint(x: out, y: a.midY), CGPoint(x: out, y: b.midY), CGPoint(x: b.minX, y: b.midY)]
        }
        // Further on, or back: along the free space at the top of the row it ends in, never across a step.
        let top = (rows.last { $0.top <= b.minY }?.top ?? b.minY - Self.corridor) + Self.corridor / 2
        return [CGPoint(x: a.maxX, y: a.midY), CGPoint(x: out, y: a.midY), CGPoint(x: out, y: top), CGPoint(x: into, y: top),
                CGPoint(x: into, y: b.midY), CGPoint(x: b.minX, y: b.midY)]
    }
}

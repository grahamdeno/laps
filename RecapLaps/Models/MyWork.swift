import CoreGraphics
import Foundation

// Explain my work (0.32, approved 2026-12-28): the user's organization, teams and projects as one set of answers. It starts from what the app already
// has, works out on the device what's still missing, and asks one question at a time. A tapped answer needs no AI; only spoken or typed words do.
// Nothing new is stored here: who works for whom is the organization map (maps.json), teams and who covers a project are knowhow.json, and what
// waits on what is on the project's page. Only a project's lead is new (`ProjectStatus.lead`).

/// One thing an answer says.
enum WorkFact: Equatable, Hashable {
    /// Nil: nobody on the map, they're at the top.
    case worksFor(String, String?)
    case notUnder(String, String)
    case team(String, String, leads: Bool)
    case on(String, String)
    /// "" when nobody leads it yet.
    case leads(project: String, String)
    case waits(project: String, from: String, to: String, yes: Bool, words: String)
    case job(String, String)
    case newTeam(String)
    case newProject(String)
    case left(String)
    /// Two names, one person: the first goes, the second stays (0.35).
    case same(String, String)

    /// The person it's about, to open them by hand.
    var person: String? {
        switch self {
        case .worksFor(let p, _), .notUnder(let p, _), .team(let p, _, _), .on(let p, _), .job(let p, _): return p
        case .leads(_, let p): return p.isEmpty ? nil : p
        case .same(_, let p): return p
        default: return nil
        }
    }

    /// "Ravi works for Lena".
    func words(_ first: (String) -> String) -> String {
        switch self {
        case .worksFor(let p, let b): return b.map { "\(first(p)) works for \(first($0))" } ?? "\(first(p)) is at the top"
        case .notUnder(let p, let b): return "\(first(p)) doesn\u{2019}t work for \(first(b))"
        case .team(let p, let t, let l): return l ? "\(first(p)) leads \(t)" : "\(first(p)) is on \(t)"
        case .on(let p, let j): return "\(first(p)) is on \(j)"
        case .leads(let j, let p): return p.isEmpty ? "Nobody leads \(j) yet" : "\(first(p)) leads \(j)"
        case .waits(_, _, _, let yes, let w): return yes ? w : "Not so: \(w)"
        case .job(let p, let j): return "\(first(p)): \(j)"
        case .newTeam(let t): return "New team: \(t)"
        case .newProject(let j): return "New project: \(j)"
        case .left(let p): return "\(first(p)) is off the picture"
        case .same(let a, let b): return "\(a) is \(b)"
        }
    }
}

struct WorkQuestion: Identifiable, Equatable {
    struct Choice: Identifiable, Equatable {
        var words: String
        /// Empty: put aside, and not asked again until Start over.
        var facts: [WorkFact]
        var id: String { words }
    }
    enum About: String { case organization, teams, projects }
    var id: String
    var about: About
    var words: String
    var choices: [Choice]
    /// Where the name comes from: "Orion sync, Dec 12: Plan the pilot" (0.35).
    var hint = ""

    /// An answer that needs no AI: a choice's own words, or for "Which Tom is this?" someone the app knows (0.45).
    func plainAnswer(_ typed: String, people: [String]) -> Choice? {
        let t = KnowHow.plain(typed.trimmingCharacters(in: CharacterSet(charactersIn: " .!?\n")))
        guard !t.isEmpty else { return nil }
        if let c = choices.first(where: { KnowHow.plain($0.words) == t }) { return c }
        guard id.hasPrefix("same:"), choices.last?.words == "Someone else", case .same(let name, _)? = choices.first?.facts.first,
              let who = people.first(where: { KnowHow.plain($0) == t }), KnowHow.plain(who) != KnowHow.plain(name) else { return nil }
        return Choice(words: who, facts: [.same(name, who)])
    }
}

struct MyWork: Equatable {
    struct Cell: Equatable {
        var team: String
        /// What the team does there now, or the person when there's no step.
        var title: String
        var who: String?
        var sure = true
        /// Every open step it stands for, to draw what waits on what.
        var steps: Set<String> = []
    }
    struct Hold: Equatable {
        var from: String
        var to: String
        var fromTitle: String
        var toTitle: String
        var fromTeam: String?
        var toTeam: String?
        var sure: Bool
    }
    struct Project: Identifiable, Equatable {
        var name: String
        var lead: String?
        var cells: [Cell] = []
        /// Everyone on it: covers a team's part, or has open work there.
        var people: [String] = []
        var waits: [Hold] = []
        /// Open steps by id, for the AI to name.
        var steps: [(id: String, title: String)] = []
        var id: String { ProjectStatus.key(name) }
        static func == (a: Project, b: Project) -> Bool {
            a.name == b.name && a.lead == b.lead && a.cells == b.cells && a.people == b.people && a.waits == b.waits && a.steps.map(\.id) == b.steps.map(\.id)
        }
    }

    var org: WorkMap
    var teams: [FunctionalArea] = []
    var projects: [Project] = []
    var people: [Person] = []
    /// The user's own name, as it's on the lists. Empty when it isn't known.
    var me = ""
    /// Questions put aside.
    var aside: Set<String> = []
    /// Where each name was last given something to do, newest first, and how often, by plain name (0.35).
    var seen: [String: [String]] = [:]
    var times: [String: Int] = [:]

    // MARK: Who is where

    func projects(of person: String) -> [String] {
        let k = KnowHow.plain(person)
        return projects.filter { p in p.people.contains { KnowHow.plain($0) == k } || p.lead.map(KnowHow.plain) == k }.map(\.name)
    }
    func leads(of person: String) -> [String] { projects.filter { $0.lead.map(KnowHow.plain) == KnowHow.plain(person) }.map(\.name) }
    func team(of person: String) -> [FunctionalArea] { teams.filter { $0.everyone.contains { KnowHow.plain($0) == KnowHow.plain(person) } } }
    func box(_ person: String) -> WorkMap.Box? { org.boxes.first { KnowHow.plain($0.title) == KnowHow.plain(person) } }
    func boss(of person: String) -> (name: String, sure: Bool)? {
        guard let b = box(person), let l = org.before(b.id).first, let up = org.box(l.from) else { return nil }
        return (up.title, l.sure)
    }

    /// Someone in no team whose work points to one: where the map puts them, or the one team they work in.
    func likelyTeam(_ person: String) -> String? {
        guard team(of: person).isEmpty else { return nil }
        if let a = box(person)?.area, let t = teams.first(where: { $0.id == Subject.key(a) }) { return t.name }
        let k = KnowHow.plain(person)
        let found = Set(projects.flatMap(\.cells).filter { c in c.who.map(KnowHow.plain) == k }.map { Subject.key($0.team) })
        return found.count == 1 ? teams.first { found.contains($0.id) }?.name : nil
    }

    /// First names, with the last initial only when two people share one.
    func first(_ name: String) -> String {
        let f = MeetingBrief.first(name), k = f.lowercased(), mine = KnowHow.plain(name)
        let everyone = people.map(\.name) + teams.flatMap(\.everyone) + org.boxes.map(\.title)
        let clash = everyone.contains { KnowHow.plain($0) != mine && MeetingBrief.first($0).lowercased() == k && KnowHow.plain($0).contains(" ") }
        return clash ? TeamName.short(name) : f
    }

    /// The people worth placing: on the map, or with work on a project. A name only seen on an invite isn't asked about.
    var toPlace: [String] {
        var out: [String] = [], seen = Set<String>()
        for n in org.boxes.map(\.title) + projects.flatMap(\.people) {
            let k = KnowHow.plain(n)
            // A first name alone can't be told apart from someone already listed.
            if !k.isEmpty, k != KnowHow.plain(me), k != "you", seen.insert(k).inserted, team(of: n).isEmpty { out.append(n) }
        }
        return out
    }

    /// Names that may be one person: a first name alone and everyone it could be, or two spellings (0.35). `stays` is the fuller name.
    var doubles: [(name: String, could: [String], spelling: Bool)] {
        var all: [String] = [], had = Set([KnowHow.plain(me), "you", ""])
        for n in org.boxes.map(\.title) + teams.flatMap(\.everyone) + projects.flatMap(\.people) + people.map(\.name) where had.insert(KnowHow.plain(n)).inserted { all.append(n) }
        func words(_ n: String) -> [String] { KnowHow.plain(n).split(separator: " ").map(String.init) }
        // "Ravi and Marcus" is two people, never an answer to "which Ravi".
        all.removeAll { Tell.several($0) }
        let full = all.filter { words($0).count > 1 }
        var out: [(name: String, could: [String], spelling: Bool)] = []
        for n in all where words(n).count == 1 {
            let f = words(n)[0], could = full.filter { words($0)[0] == f || (f.count > 2 && words($0)[0].hasPrefix(f)) }
            if !could.isEmpty { out.append((n, could.sorted { (times[KnowHow.plain($0)] ?? 0) > (times[KnowHow.plain($1)] ?? 0) }, false)) }
        }
        for (i, a) in full.enumerated() {
            for b in full[(i + 1)...] {
                let x = words(a), y = words(b), short = min(x[0].count, y[0].count)
                guard OwnerNames.close(x[x.count - 1], y[y.count - 1]), OwnerNames.close(x[0], y[0]) || (short > 2 && (x[0].hasPrefix(y[0]) || y[0].hasPrefix(x[0]))) else { continue }
                out.append(x[0].count <= y[0].count ? (a, [b], true) : (b, [a], true))
            }
        }
        return out
    }

    // MARK: What's still missing

    var questions: [WorkQuestion] {
        typealias C = WorkQuestion.Choice
        var out: [WorkQuestion] = []
        func ask(_ id: String, _ about: WorkQuestion.About, _ words: String, _ choices: [C], last: C? = C(words: "Not sure", facts: []), hint: String = "") {
            guard !aside.contains(id) else { return }
            out.append(WorkQuestion(id: id, about: about, words: words, choices: Array(choices.prefix(3)) + [last].compactMap { $0 }, hint: hint))
        }
        if teams.isEmpty { ask("teams", .teams, "Which teams do you work with?", []) }

        // Who's who first: anything else asked about a name that's someone twice is wasted (0.35).
        var unsettled = Set<String>()
        for d in doubles {
            let id = "same:" + ([d.name] + (d.spelling ? d.could : [])).map(KnowHow.plain).sorted().joined(separator: "=")
            guard !aside.contains(id) else { continue }
            unsettled.insert(KnowHow.plain(d.name))
            let hint = seen[KnowHow.plain(d.name)]?.first ?? ""
            // Nothing says where the name came up, so nobody could answer it (0.41).
            if !d.spelling, hint.isEmpty, !seen.isEmpty { continue }
            if d.spelling, let other = d.could.first {
                ask(id, .organization, "Are \(d.name) and \(other) the same person?", [C(words: "Yes, \(other)", facts: [.same(d.name, other)]), C(words: "Yes, \(d.name)", facts: [.same(other, d.name)])], last: C(words: "No, two people", facts: []), hint: hint)
            } else {
                ask(id, .organization, d.could.count == 1 ? "Is \(d.name) \(d.could[0])?" : "Which \(d.name) is this?", d.could.map { C(words: d.could.count == 1 ? "Yes" : $0, facts: [.same(d.name, $0)]) }, last: C(words: "Someone else", facts: []), hint: hint)
            }
        }

        // Who works for whom.
        let roots = org.boxes.filter { org.before($0.id).isEmpty }, tops = roots.filter { !org.after($0.id).isEmpty }
        if !me.isEmpty, box(me) == nil, !org.boxes.isEmpty {
            ask("me", .organization, "Who do you work for?", (tops.isEmpty ? roots : tops).prefix(3).map { C(words: $0.title, facts: [.worksFor(me, $0.title)]) })
        }
        for t in teams {
            guard let lead = t.lead, let b = box(lead) else { continue }
            let open = org.after(b.id).filter { !$0.sure }.compactMap { org.box($0.to)?.title }.filter { n in t.members.contains { KnowHow.plain($0) == KnowHow.plain(n) } }
            guard !open.isEmpty else { continue }
            let who = open.count > 3 ? "everyone on \(t.name)" : NextStep.list(open.map(first))
            ask("under:" + t.id + ":" + open.map(KnowHow.plain).sorted().joined(separator: ","), .organization, "\(open.count == 1 || open.count > 3 ? "Does" : "Do") \(who) work for \(first(lead))?",
                [C(words: "Yes", facts: open.map { .worksFor($0, lead) })] + (open.count == 1 ? [C(words: "No", facts: [.notUnder(open[0], lead)])] : []),
                last: C(words: open.count == 1 ? "Not sure" : "Not all of them", facts: []))
        }
        let teamLinks = Set(teams.flatMap { t in t.members.map { KnowHow.plain(t.lead ?? "") + ">" + KnowHow.plain($0) } })
        for l in org.links where !l.sure {
            guard let a = org.box(l.from)?.title, let b = org.box(l.to)?.title, !teamLinks.contains(KnowHow.plain(a) + ">" + KnowHow.plain(b)) else { continue }
            ask("link:" + KnowHow.plain(b) + ">" + KnowHow.plain(a), .organization, "Does \(first(b)) work for \(first(a))?",
                [C(words: "Yes", facts: [.worksFor(b, a)]), C(words: "No", facts: [.notUnder(b, a)])])
        }
        // Several people at the top: each may work for one of the others. One left on top needs no question.
        if tops.count > 1 {
            for r in tops {
                ask("boss:" + KnowHow.plain(r.title), .organization, "Who does \(first(r.title)) work for?",
                    tops.filter { $0.id != r.id }.prefix(3).map { C(words: $0.title, facts: [.worksFor(r.title, $0.title)]) }, last: C(words: "Nobody here", facts: []))
            }
        }

        // Teams.
        for t in teams where (t.lead ?? "").isEmpty {
            ask("lead:" + t.id, .teams, "Who leads \(t.name)?", t.members.prefix(3).map { C(words: $0, facts: [.team($0, t.name, leads: true)]) }, last: C(words: "Nobody yet", facts: []))
        }

        // Projects.
        for p in projects {
            if p.lead == nil {
                // Whoever leads a team there first, then the others on it.
                let teamLeads = Set(teams.compactMap(\.lead).map(KnowHow.plain))
                let who = p.people.filter { teamLeads.contains(KnowHow.plain($0)) } + p.people.filter { !teamLeads.contains(KnowHow.plain($0)) }
                let offered = who.isEmpty ? teams.compactMap(\.lead) : who
                ask("project:" + p.id, .projects, "Who leads \(p.name)?", offered.prefix(3).map { C(words: $0, facts: [.leads(project: p.name, $0)]) }, last: C(words: "Nobody yet", facts: [.leads(project: p.name, "")]))
            }
            if p.people.isEmpty, !teams.isEmpty {
                ask("on:" + p.id, .projects, "Who works on \(p.name)?", teams.compactMap(\.lead).prefix(3).map { C(words: $0, facts: [.on($0, p.name)]) })
            }
            for w in p.waits where !w.sure {
                let says = "\(w.toTitle) waits on \(w.fromTitle)"
                ask("wait:" + p.id + w.from + ">" + w.to, .projects, "Does \(w.toTitle) wait on \(w.fromTitle)?",
                    [C(words: "Yes", facts: [.waits(project: p.name, from: w.from, to: w.to, yes: true, words: says)]), C(words: "No", facts: [.waits(project: p.name, from: w.from, to: w.to, yes: false, words: says)])])
            }
        }
        // What waits on what comes last: it's the least use for knowing who does what.
        out = out.filter { !$0.id.hasPrefix("wait:") } + placing(unsettled) + out.filter { $0.id.hasPrefix("wait:") }
        return out
    }

    /// Which team each person is on: whoever comes up most first. A name that came up once and isn't on the organization isn't asked about.
    private func placing(_ unsettled: Set<String>) -> [WorkQuestion] {
        guard !teams.isEmpty else { return [] }
        let names = toPlace.filter { n in let k = KnowHow.plain(n); return !unsettled.contains(k) && !aside.contains("team:" + k) && (box(n) != nil || times.isEmpty || (times[k] ?? 0) > 1) }
        return names.enumerated().sorted { a, b in
            let x = times[KnowHow.plain(a.element)] ?? 0, y = times[KnowHow.plain(b.element)] ?? 0
            return x != y ? x > y : a.offset < b.offset
        }.map(\.element).map { n in
            let likely = likelyTeam(n), order = teams.map(\.name).sorted { a, _ in a == likely }
            return WorkQuestion(id: "team:" + KnowHow.plain(n), about: .teams, words: "Which team is \(first(n)) on?",
                                choices: order.prefix(3).map { .init(words: $0, facts: [.team(n, $0, leads: false)]) } + [.init(words: "None of them", facts: [])], hint: seen[KnowHow.plain(n)]?.first ?? "")
        }
    }

    /// How far each part is, and a few words on it.
    func progress(_ a: WorkQuestion.About, _ open: [WorkQuestion]) -> (words: String, part: Double, warn: Bool) {
        let left = open.filter { $0.about == a }.count
        func part(_ all: Int) -> Double { all == 0 ? 0 : max(0.05, 1 - Double(left) / Double(max(all, left))) }
        func say(_ n: Int, _ one: String, _ many: String) -> String { "\(n) \(n == 1 ? one : many)" }
        let ask = left == 0 ? nil : "\(left) to confirm"
        switch a {
        case .organization:
            let n = org.boxes.count
            return ([say(n, "person", "people"), ask].compactMap { $0 }.joined(separator: ", "), part(n), false)
        case .teams:
            return (teams.isEmpty ? "None yet" : [say(teams.count, "team", "teams"), ask ?? "everyone placed"].joined(separator: ", "), part(teams.count + teams.flatMap(\.everyone).count), false)
        case .projects:
            let none = projects.filter { ($0.lead ?? "").isEmpty }.map(\.name)
            let words = projects.isEmpty ? "None yet" : none.count == 1 ? "\(none[0]) has nobody leading it" : none.count > 1 ? "\(none.count) have nobody leading them" : [say(projects.count, "project", "projects"), ask].compactMap { $0 }.joined(separator: ", ")
            return (words, part(projects.count * 2), !none.isEmpty)
        }
    }
}

extension WorkMap {
    /// The map with everyone in a team who isn't on it yet, dashed under their lead. Nobody already placed is moved.
    func filled(_ areas: [FunctionalArea], people: [Person]) -> WorkMap {
        var m = self
        func add(_ name: String, _ area: String) -> String {
            if let i = m.boxes.firstIndex(where: { KnowHow.plain($0.title) == KnowHow.plain(name) }) {
                if (m.boxes[i].area ?? "").isEmpty { m.boxes[i].area = area }
                return m.boxes[i].id
            }
            let role = people.first { KnowHow.plain($0.name) == KnowHow.plain(name) }?.role ?? ""
            let b = Box(id: Self.newID(), title: name, detail: role.isEmpty || role == area ? nil : role, area: area)
            m.boxes.append(b)
            return b.id
        }
        for a in areas {
            let lead = a.lead.map { add($0, a.name) }
            for n in a.members {
                let had = m.boxes.contains { KnowHow.plain($0.title) == KnowHow.plain(n) }
                let b = add(n, a.name)
                if !had, let lead, m.before(b).isEmpty { m.link(lead, b, sure: false) }
            }
        }
        return m
    }
}

// MARK: The drawing

/// One picture of the organization, the teams or the projects: boxes, lines and words with their places. The screen, the picture, the PDF and the
/// PowerPoint slide are all drawn from this, so they can't disagree.
struct WorkDrawing: Equatable {
    enum Style: Equatable { case plain, top, open }
    struct Box: Identifiable, Equatable {
        var id: String
        var rect: CGRect
        var title: String
        var sub: String
        var style: Style = .plain
        /// Whoever a tap opens, or the project.
        var person: String? = nil
        var project: String? = nil
    }
    struct Line: Identifiable, Equatable {
        var from: String
        var to: String
        var points: [CGPoint]
        var arrow = false
        var sure = true
        /// A team stacked under its lead hangs off the left side.
        var hangs = false
        var id: String { from + ">" + to }
    }
    struct Words: Identifiable, Equatable {
        enum Kind: Equatable { case label, name, small, warn }
        var id: String
        var text: String
        var rect: CGRect
        var kind: Kind
        var project: String? = nil
    }
    var title: String
    var boxes: [Box] = []
    var lines: [Line] = []
    var words: [Words] = []
    /// Thin lines across, between projects.
    var rules: [CGFloat] = []
    var size: CGSize = .zero
    var isEmpty: Bool { boxes.isEmpty && words.isEmpty }
    func box(_ id: String) -> Box? { boxes.first { $0.id == id } }

    static let box = CGSize(width: 150, height: 58)

    // MARK: Organization

    static func organization(_ w: MyWork) -> WorkDrawing {
        var out = WorkDrawing(title: "Organization")
        let l = MapLayout.build(w.org)
        for b in w.org.boxes {
            guard let r = l.spots[b.id] else { continue }
            let top = w.org.before(b.id).isEmpty && !w.org.after(b.id).isEmpty
            let leads = w.teams.filter { $0.lead.map(KnowHow.plain) == KnowHow.plain(b.title) }.map(\.name)
            let link = w.org.before(b.id).first
            let sub: String
            if !leads.isEmpty, !top { sub = "Leads " + leads.joined(separator: ", ") }
            else if let d = b.detail { sub = d }
            else { sub = w.team(of: b.title).first?.name ?? b.area ?? "" }
            out.boxes.append(Box(id: b.id, rect: r, title: b.title, sub: sub, style: top ? .top : b.sure && (link?.sure ?? true) ? .plain : .open, person: b.title))
        }
        for k in w.org.links {
            let p = l.route(k, .organization)
            guard !p.isEmpty else { continue }
            out.lines.append(Line(from: k.from, to: k.to, points: p, sure: k.sure, hangs: p.count == 3))
        }
        out.size = l.size
        return out
    }

    // MARK: Teams

    static func teams(_ w: MyWork) -> WorkDrawing {
        var out = WorkDrawing(title: "Teams")
        let across = min(4, max(1, w.teams.count)), gap: CGFloat = 22
        var y: CGFloat = 0
        for row in stride(from: 0, to: w.teams.count, by: across) {
            var tall: CGFloat = 0
            for (i, t) in w.teams[row..<min(row + across, w.teams.count)].enumerated() {
                let x = CGFloat(i) * (box.width + gap)
                out.words.append(Words(id: "t" + t.id, text: t.name.uppercased(), rect: CGRect(x: x, y: y, width: box.width, height: 20), kind: .label))
                var at = y + 26
                func add(_ n: String, _ style: Style, _ lead: Bool) {
                    let on = w.projects(of: n).prefix(3).joined(separator: ", ")
                    out.boxes.append(Box(id: t.id + "|" + KnowHow.plain(n), rect: CGRect(origin: CGPoint(x: x, y: at), size: box), title: n,
                                         sub: style == .open ? "On \(t.name)?" : [lead ? "Leads" : nil, on.isEmpty ? nil : on].compactMap { $0 }.joined(separator: ". "), style: style, person: n))
                    at += box.height + 10
                }
                if let l = t.lead { add(l, .top, true) }
                for m in t.members { add(m, .plain, false) }
                for n in w.toPlace where w.likelyTeam(n) == t.name { add(n, .open, false) }
                tall = max(tall, at - y)
            }
            y += tall + 18
        }
        out.size = CGSize(width: CGFloat(across) * (box.width + gap) - gap, height: max(0, y - 28))
        return out
    }

    // MARK: Projects

    static func projects(_ w: MyWork) -> WorkDrawing {
        var out = WorkDrawing(title: "Projects")
        var cols: [String] = []
        for t in w.teams where w.projects.contains(where: { $0.cells.contains { Subject.key($0.team) == t.id } }) { cols.append(t.name) }
        for c in w.projects.flatMap(\.cells) where !cols.contains(where: { Subject.key($0) == Subject.key(c.team) }) { cols.append(c.team) }
        let names: CGFloat = 132, gap: CGFloat = 26, high: CGFloat = 92
        func x(_ i: Int) -> CGFloat { names + CGFloat(i) * (box.width + gap) }
        for (i, c) in cols.enumerated() { out.words.append(Words(id: "c\(i)", text: c.uppercased(), rect: CGRect(x: x(i), y: 0, width: box.width, height: 20), kind: .label)) }
        for (r, p) in w.projects.enumerated() {
            let y = 28 + CGFloat(r) * high
            out.rules.append(y)
            let lead = p.lead ?? ""
            out.words.append(Words(id: "n" + p.id, text: p.name, rect: CGRect(x: 0, y: y + 20, width: names - 12, height: 26), kind: .name, project: p.name))
            out.words.append(Words(id: "l" + p.id, text: lead.isEmpty ? "Nobody leads" : "\(w.first(lead)) leads", rect: CGRect(x: 0, y: y + 48, width: names - 12, height: 20), kind: lead.isEmpty ? .warn : .small, project: p.name))
            for c in p.cells {
                guard let i = cols.firstIndex(where: { Subject.key($0) == Subject.key(c.team) }) else { continue }
                out.boxes.append(Box(id: p.id + "|" + Subject.key(c.team), rect: CGRect(x: x(i), y: y + 17, width: box.width, height: box.height), title: c.title,
                                     sub: c.who.map { c.sure ? w.first($0) : w.first($0) + "?" } ?? "Nobody", style: c.who == nil || !c.sure ? .open : .plain, person: c.who, project: p.name))
            }
            for h in p.waits where h.sure {
                guard let a = h.fromTeam.flatMap({ t in out.box(p.id + "|" + Subject.key(t)) }), let b = h.toTeam.flatMap({ t in out.box(p.id + "|" + Subject.key(t)) }),
                      a.id != b.id, !out.lines.contains(where: { $0.from == a.id && $0.to == b.id }) else { continue }
                let right = b.rect.minX > a.rect.minX, next = abs(b.rect.minX - a.rect.minX) < box.width + gap + 1
                let pts: [CGPoint]
                if next {
                    pts = right ? [CGPoint(x: a.rect.maxX, y: a.rect.midY), CGPoint(x: b.rect.minX, y: b.rect.midY)] : [CGPoint(x: a.rect.minX, y: a.rect.midY), CGPoint(x: b.rect.maxX, y: b.rect.midY)]
                } else {
                    // Under the boxes between them.
                    let low = a.rect.maxY + 10
                    pts = [CGPoint(x: a.rect.midX, y: a.rect.maxY), CGPoint(x: a.rect.midX, y: low), CGPoint(x: b.rect.midX, y: low), CGPoint(x: b.rect.midX, y: b.rect.maxY)]
                }
                out.lines.append(Line(from: a.id, to: b.id, points: pts, arrow: true))
            }
        }
        out.size = CGSize(width: cols.isEmpty ? names : x(cols.count) - gap, height: 28 + CGFloat(w.projects.count) * high)
        return out
    }

    /// "The arrow: Cutover waits on Rerun the copy test."
    static func arrowWords(_ w: MyWork) -> String? {
        let all = w.projects.flatMap(\.waits).filter { $0.sure && $0.fromTeam != nil && $0.toTeam != nil && $0.fromTeam != $0.toTeam }
        guard let h = all.first else { return nil }
        return all.count == 1 ? "The arrow: \(h.toTitle) waits on \(h.fromTitle)." : "An arrow points to what has to wait."
    }

    // MARK: For another tool

    /// The same picture as Mermaid text.
    var mermaid: String {
        func q(_ s: String) -> String {
            s.replacingOccurrences(of: "&", with: "#amp;").replacingOccurrences(of: "\"", with: "#quot;").replacingOccurrences(of: "<", with: "#lt;").replacingOccurrences(of: ">", with: "#gt;").replacingOccurrences(of: "\n", with: " ")
        }
        var id: [String: String] = [:]
        for (i, b) in boxes.enumerated() { id[b.id] = "b\(i + 1)" }
        func node(_ b: Box) -> String { "\(id[b.id] ?? "")[\"\(q(b.title))\(b.sub.isEmpty ? "" : "<br/>" + q(b.sub))\"]" }
        var out = [title == "Organization" ? "flowchart TD" : "flowchart LR"]
        // Teams by column, projects by row.
        let heads = title == "Teams" ? words.filter { $0.kind == .label } : title == "Projects" ? words.filter { $0.kind == .name } : []
        var placed = Set<String>()
        for (n, h) in heads.enumerated() {
            let mine = boxes.filter { b in title == "Teams" ? "t" + b.id.split(separator: "|", omittingEmptySubsequences: false)[0] == h.id : b.project == h.project }
            let lead = title == "Projects" ? words.first { $0.id == "l" + h.id.dropFirst() }?.text : nil
            out.append("    subgraph g\(n + 1)[\"\(q(h.text))\(lead.map { ", " + q($0) } ?? "")\"]")
            for b in mine where placed.insert(b.id).inserted { out.append("        " + node(b)) }
            out.append("    end")
        }
        for b in boxes where placed.insert(b.id).inserted { out.append("    " + node(b)) }
        for l in lines { if let a = id[l.from], let b = id[l.to] { out.append("    \(a) \(l.sure ? "-->" : "-.->") \(b)") } }
        let open = boxes.filter { $0.style == .open }.compactMap { id[$0.id] }
        if !open.isEmpty { out.append("    classDef open stroke-dasharray: 5 5"); out.append("    class \(open.joined(separator: ",")) open") }
        return out.joined(separator: "\n") + "\n"
    }
}

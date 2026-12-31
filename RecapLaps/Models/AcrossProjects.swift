import Foundation

/// What only shows when the projects are looked at together (0.15, approved 2026-12-25): who is wanted in two places at once, work from a
/// combined meeting that isn't on a project yet, and the last combined meeting sorted by project. It replaced one long list of
/// everything. Worked out on the device; nothing is stored.
struct AcrossProjects {
    struct Wanted: Equatable { var name: String; var project: String; var what: String; var date: Date }
    /// Someone wanted by two or more projects within three days.
    struct Pull: Identifiable, Equatable {
        var name: String
        var items: [Wanted]
        var from: Date { items.map(\.date).min() ?? .distantPast }
        var to: Date { items.map(\.date).max() ?? .distantPast }
        var id: String { KnowHow.plain(name) }
    }
    struct Line: Identifiable, Equatable {
        var id: String
        var text: String
        var note: String
        var late = false
    }
    struct Part: Identifiable, Equatable { var project: String; var lines: [Line]; var more: Int; var id: String { project } }

    /// From the next two weeks' dated work, late work included as today's. The closest pair decides who's pulled; one entry a project.
    static func pulls(_ work: [Wanted], now: Date = Date(), calendar: Calendar = .current) -> [Pull] {
        let today = calendar.startOfDay(for: now), end = today.addingTimeInterval(15 * 86_400)
        let soon = work.map { w -> Wanted in var w = w; w.date = max(calendar.startOfDay(for: w.date), today); return w }
            .filter { $0.date < end && !KnowHow.plain($0.name).isEmpty }
        var out: [Pull] = []
        for (_, all) in Dictionary(grouping: soon, by: { KnowHow.plain($0.name) }) {
            let items = all.sorted { $0.date != $1.date ? $0.date < $1.date : $0.project < $1.project }
            var best: [Wanted] = []
            for (i, first) in items.enumerated() {
                var here: [Wanted] = []
                for w in items[i...] where w.date.timeIntervalSince(first.date) <= 3.5 * 86_400 {
                    if !here.contains(where: { ProjectStatus.key($0.project) == ProjectStatus.key(w.project) }) { here.append(w) }
                }
                if here.count > best.count { best = here }
            }
            if best.count > 1 { out.append(Pull(name: best[0].name, items: best)) }
        }
        return out.sorted { $0.from != $1.from ? $0.from < $1.from : $0.name < $1.name }
    }

    /// Open actions from combined meetings that nobody put on a project, and whose words don't name one.
    static func loose(_ meetings: [Meeting], pages: [ProjectStatus], days: Double = 21, now: Date = Date()) -> [(meeting: Meeting, item: ActionItem)] {
        meetings.filter { now.timeIntervalSince($0.startedAt) < days * 86_400 && MeetingLibrary.projects(of: $0).count > 1 }
            .sorted { $0.startedAt > $1.startedAt }
            .flatMap { m in
                (m.actions ?? []).filter { a in
                    !a.done && !a.isDismissed && !a.isMaybe && (a.project ?? "").isEmpty && named(a.text, MeetingLibrary.projects(of: m), pages) == nil
                }.map { (meeting: m, item: $0) }
            }
    }

    /// The one project some words name, by any of its names. Nil for none or more than one.
    static func named(_ text: String, _ projects: [String], _ pages: [ProjectStatus]) -> String? {
        let words = Subject.Words(text)
        let hits = projects.filter { p in
            ([p] + (pages.first { $0.matches(p) }.map { [$0.name] + $0.aliases } ?? [])).contains { words.name(Subject.key($0)) }
        }
        return hits.count == 1 ? hits[0] : nil
    }

    /// One combined meeting, sorted by project: what it changed on each page, then who does what, then what the summary said. What names no
    /// project comes last, under "".
    static func split(_ m: Meeting, pages: [ProjectStatus], most: Int = 4, now: Date = Date()) -> [Part] {
        let projects = MeetingLibrary.projects(of: m)
        func has(_ lines: [Line], _ t: String) -> Bool { lines.contains { GapMatch.similar($0.text, t) } }
        var used = Set<String>()
        var out: [Part] = []
        func action(_ a: ActionItem) -> Line {
            let due = ActionDue.date(from: a.due, meetingDate: m.startedAt)
            let late = due.map { $0 < Calendar.current.startOfDay(for: now) } ?? false
            let day = due.map { (late ? "was due " : "due ") + $0.formatted(.dateTime.month(.abbreviated).day()) }
            let who = a.mine == true ? "You" : a.owner
            return Line(id: a.id.uuidString, text: a.text, note: [who, day].compactMap { $0 }.joined(separator: ", "), late: late)
        }
        let open = (m.actions ?? []).filter { !$0.done && !$0.isDismissed && !$0.isMaybe }
        let said = (m.summary ?? "").split(separator: "\n").map { $0.trimmingCharacters(in: CharacterSet(charactersIn: " -•*\t")) }.filter { !$0.isEmpty }
        for p in projects {
            var lines: [Line] = []
            for i in pages.first(where: { $0.matches(p) })?.items ?? [] where i.outOfPlan != true && i.sources.contains(where: { $0.meetingID == m.id }) {
                let kinds: [String: String] = ["MILESTONE": "Date", "RISK": "Risk", "DECISION": "Decided", "ASK": "Asked for"]
                let note: String = i.closed ? "Closed" : kinds[i.kind.single] ?? ""
                if !has(lines, i.text) { lines.append(Line(id: i.id.uuidString, text: i.text, note: note, late: false)) }
            }
            for a in open {
                let there: Bool
                if let own = a.project, !own.isEmpty { there = ProjectStatus.key(own) == ProjectStatus.key(p) } else { there = named(a.text, projects, pages) == p }
                if there { used.insert(a.id.uuidString); if !has(lines, a.text) { lines.append(action(a)) } }
            }
            for s in said where named(s, projects, pages) == p {
                used.insert(s)
                // "Orion: the copy test is late" is on Orion's own card.
                var t = s
                if let r = s.range(of: ": "), s.distance(from: s.startIndex, to: r.lowerBound) < 40, named(String(s[..<r.lowerBound]), projects, pages) == p { t = String(s[r.upperBound...]) }
                if lines.isEmpty { lines.append(Line(id: p + s, text: t, note: "")) }
            }
            out.append(Part(project: p, lines: Array(lines.prefix(most)), more: max(0, lines.count - most)))
        }
        var rest: [Line] = open.filter { !used.contains($0.id.uuidString) && ($0.project ?? "").isEmpty }.map { action($0) }
        for s in said where !used.contains(s) && named(s, projects, pages) == nil { rest.append(Line(id: "said" + s, text: s, note: "")) }
        if !rest.isEmpty { out.append(Part(project: "", lines: Array(rest.prefix(most)), more: max(0, rest.count - most))) }
        return out
    }

    static func words(_ pulls: [Pull], isMe: (String) -> Bool = { _ in false }) -> String {
        guard !pulls.isEmpty else { return "Nobody is wanted in two places at once in the next two weeks." }
        let names = pulls.prefix(3).map { isMe($0.name) ? "You" : $0.name.split(separator: " ").first.map(String.init) ?? $0.name }
        let day = (pulls.map(\.from).min() ?? Date()).formatted(.dateTime.month(.abbreviated).day())
        return "\(NextStep.list(Array(names))) \(pulls.count == 1 && !isMe(pulls[0].name) ? "is" : "are") wanted in two places at once, from \(day)."
    }
}

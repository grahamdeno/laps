import Foundation

/// The meeting library: shelves by project and series, all worked out from what's already stored
/// (Claude's PROJECTS line, meeting titles, calendar invitees). Nothing new is saved. From 0.5.
enum MeetingLibrary {
    enum Kind: String, CaseIterable, Identifiable, Hashable {
        case projects = "Projects", series = "Series", date = "By date"   // People dropped (0.6)
        var id: String { rawValue }
    }

    /// Meetings about more than one project: team-wide meetings like sprint planning.
    static let shared = "Shared capacity"

    struct Shelf: Identifiable, Hashable {
        var kind: Kind
        var name: String
        var meetingIDs: [UUID]
        var lastLine: String
        var openCount: Int
        var includesShared: Bool
        var id: String { kind.rawValue + "/" + name.lowercased() }
    }

    static func key(_ s: String) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }

    /// Other names for a project (from merged status pages), keyed by `key(name)`, mapped to the page's name; and
    /// names the user said aren't projects (deleted pages). Set by MeetingStore whenever the pages change (0.8.2).
    nonisolated(unsafe) static var aliases: [String: String] = [:]
    nonisolated(unsafe) static var notProjects: Set<String> = []
    /// The user's teams, by key: a meeting for one can cover more projects (0.44).
    nonisolated(unsafe) static var teams: Set<String> = []

    /// The projects a meeting is about, as Claude named them in the summary, with merged names folded into the
    /// page they were merged into and names the user deleted left out (0.8.2).
    static func projects(of m: Meeting) -> [String] {
        var seen = Set<String>()
        // The project the user chose comes first (0.9.2, Fable #6), then Claude's.
        let names: [String] = ((m.project.map { [$0] } ?? []) + (m.given?.projects ?? []) + (m.record?.projects ?? [])).compactMap { p in
            let raw = cleanProjectName(p)
            let t = aliases[key(raw)] ?? raw
            guard !t.isEmpty, !["none", "n/a", "unknown"].contains(key(t)), !notProjects.contains(key(t)),
                  seen.insert(key(t)).inserted else { return nil }
            return t
        }
        // At most 3 per meeting, as the summary is told (0.8.2; earlier summaries listed up to 10).
        // One for a whole team, like sprint planning, covers up to 6 and the team (0.44).
        return Array(names.prefix(m.project.map { teams.contains(key($0)) } == true ? 7 : max(3, m.given?.projects?.count ?? 0)))
    }

    /// A project name, not a description: anything in brackets or after a dash or colon goes, and a name longer
    /// than 6 words or 40 characters is not a name (0.8.2: "Jira rollout and sprint reporting (Web, COMET, …)").
    private static let names = Kept<String, String>()
    static func cleanProjectName(_ p: String) -> String { names.value(p) { workOutName(p) } }
    private static func workOutName(_ p: String) -> String {
        var t = p.trimmingCharacters(in: .whitespacesAndNewlines)
        if let r = t.firstIndex(of: "(") { t = String(t[..<r]) }
        for sep in [" - ", " – ", ": "] { if let r = t.range(of: sep) { t = String(t[..<r.lowerBound]) } }
        t = t.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        let words = t.split(separator: " ").count
        return (words > 6 || t.count > 40) ? "" : t
    }

    /// A meeting series: the same cleaned title more than once ("CAB weekly", "Sprint review").
    static func seriesName(_ m: Meeting) -> String? {
        guard m.title != Meeting.defaultTitle(for: m.startedAt) else { return nil }
        let base = m.title.components(separatedBy: " · ").first ?? m.title
        return base.trimmingCharacters(in: .whitespaces)
    }

    static func shelves(_ meetings: [Meeting], kind: Kind) -> [Shelf] {
        let sorted = meetings.sorted { $0.startedAt > $1.startedAt }
        var groups: [(name: String, items: [Meeting], shared: Bool)] = []
        func add(_ name: String, _ m: Meeting, shared: Bool = false) {
            if let i = groups.firstIndex(where: { key($0.name) == key(name) }) {
                if !groups[i].items.contains(where: { $0.id == m.id }) { groups[i].items.append(m) }
                groups[i].shared = groups[i].shared || shared
            } else {
                groups.append((name, [m], shared))
            }
        }
        for m in sorted {
            switch kind {
            case .projects:
                let ps = projects(of: m)
                for p in ps { add(p, m, shared: ps.count > 1) }
                if ps.count > 1 { add(shared, m) }
            case .series:
                if let s = seriesName(m) { add(s, m) }
            case .date:
                break
            }
        }
        let minCount = kind == .series ? 2 : 1
        return groups.filter { $0.items.count >= minCount }.map { g in
            Shelf(kind: kind, name: g.name, meetingIDs: g.items.map(\.id), lastLine: lastLine(g.items.first),
                  openCount: stillOpen(g.items).count, includesShared: kind == .projects && g.shared && g.name != shared)
        }
        .sorted { a, b in
            if a.name == shared { return false }
            if b.name == shared { return true }
            let da = meetings.first { $0.id == a.meetingIDs.first }?.startedAt ?? .distantPast
            let db = meetings.first { $0.id == b.meetingIDs.first }?.startedAt ?? .distantPast
            return da != db ? da > db : a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
        }
    }

    /// The first line of the latest summary, without list marks.
    static func lastLine(_ m: Meeting?) -> String {
        guard let s = m?.summary else { return "" }
        let first = s.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.first { !$0.isEmpty } ?? ""
        return first.hasPrefix("- ") ? String(first.dropFirst(2)) : first
    }

    struct Dated: Hashable { var text: String; var since: Date }

    /// An action still open in one of the meetings, with the day it first came up.
    struct OpenAction: Identifiable { var meeting: Meeting; var item: ActionItem; var since: Date; var id: UUID { item.id } }

    /// Open questions and open actions, newest meeting first, each with the date it first came up.
    static func stillOpen(_ meetings: [Meeting]) -> [Dated] {
        let asks = openAsks(meetings), taken = Set(asks.map { key($0.text) })
        return (asks + openActions(meetings).filter { !taken.contains(key($0.item.text)) }.map { a in Dated(text: (a.item.owner.map { "\($0): " } ?? "") + a.item.text, since: a.since) })
            .sorted { $0.since > $1.since }
    }

    /// Questions nobody has answered. One goes when a decision repeats it, or the user or a meeting says it's answered (0.35).
    static func openAsks(_ meetings: [Meeting]) -> [Dated] {
        var seen = Set(meetings.flatMap { ($0.record?.decisions ?? []) + ($0.answeredOpen ?? []) }.map(key))
        return meetings.sorted { $0.startedAt < $1.startedAt }.flatMap { m in
            (m.record?.openQuestions ?? []).filter { seen.insert(key($0)).inserted }.map { Dated(text: $0, since: m.startedAt) }
        }.sorted { $0.since > $1.since }
    }

    /// Actions not done, clear ones before ideas, newest first; the same words twice count once.
    static func openActions(_ meetings: [Meeting]) -> [OpenAction] {
        var seen = Set(meetings.flatMap { ($0.record?.decisions ?? []) + ($0.answeredOpen ?? []) }.map(key))
        let all = meetings.sorted { $0.startedAt < $1.startedAt }.flatMap { m in
            (m.actions ?? []).filter { !$0.done && !$0.isDismissed && seen.insert(key($0.text)).inserted }.map { OpenAction(meeting: m, item: $0, since: m.startedAt) }
        }
        return all.sorted { a, b in a.item.isMaybe != b.item.isMaybe ? !a.item.isMaybe : a.since > b.since }
    }

    static func decided(_ meetings: [Meeting], now: Date = Date()) -> [Dated] {
        var seen = Set<String>()
        return meetings.sorted { $0.startedAt > $1.startedAt }.flatMap { m in
            m.standingDecisions.filter { !OneDay.isOver($0, said: m.startedAt, now: now) }.compactMap { d in seen.insert(key(d)).inserted ? Dated(text: OneDay.dated(d, said: m.startedAt, now: now), since: m.startedAt) : nil }
        }
    }

    /// "3 briefs · 1 photo · you asked 1 · back at 10:24" for a topic row on a meeting page.
    static func topicLine(_ m: Meeting, topic: String) -> String {
        let entries = MeetingTopics.thread(m, topic: topic)
        let briefs = entries.filter { $0.kind == .brief }.count
        let photos = entries.filter { $0.kind == .photo }.count
        let asks = (m.liveAsks ?? []).filter { ($0.answer?.topics ?? []).contains { MeetingTopics.sameTopic($0, topic) } }.count
        let open = MeetingTopics.questions(m).first { MeetingTopics.sameTopic($0.topic, topic) }?
            .questions.filter { !$0.asked && $0.answeredAt == nil }.count ?? 0
        var parts = [briefs == 1 ? "1 brief" : "\(briefs) briefs"]
        if photos > 0 { parts.append(photos == 1 ? "1 photo" : "\(photos) photos") }
        if asks > 0 { parts.append("you asked \(asks)") }
        if open > 0 { parts.append(open == 1 ? "1 open question" : "\(open) open questions") }
        if let back = MeetingTopics.questions(m).first(where: { MeetingTopics.sameTopic($0.topic, topic) })?.cameBackAt {
            parts.append("back at \(back.formatted(date: .omitted, time: .shortened))")
        }
        return parts.joined(separator: " · ")
    }
}

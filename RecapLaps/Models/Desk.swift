import Foundation

/// The iPad and Mac desk (0.8.5): what to bring to the next meeting (Prep) and what moved
/// (Today). The Inbox is in Inbox.swift. Derived from what's stored; nothing is sent anywhere.

/// What to walk into a meeting with: last time, questions to ask, what's open with these people, terms.
struct PrepSheet: Equatable {
    struct Ask: Equatable, Hashable {
        var text: String
        var why: String
        var project: String?
        /// Other projects asking the same question (0.9.3: shown once, answered for all).
        var also: [String] = []
        /// The meeting an unasked question came from.
        var meetingID: UUID? = nil
        var projects: [String] { (project.map { [$0] } ?? []) + also }
    }
    var last: Meeting?
    var projects: [String]
    var open: [(meetingID: UUID, item: ActionItem)]
    var asks: [Ask]
    var terms: [GlossaryTerm]

    static func == (a: PrepSheet, b: PrepSheet) -> Bool {
        a.last?.id == b.last?.id && a.projects == b.projects && a.open.map(\.item.id) == b.open.map(\.item.id)
            && a.asks == b.asks && a.terms == b.terms
    }

    static func build(title: String, attendees: [String], meetings: [Meeting], projects pages: [ProjectStatus],
                      glossary: [GlossaryTerm], chosen: String? = nil) -> PrepSheet {
        let key = MeetingLibrary.key(title)
        let series = meetings.filter { MeetingLibrary.key($0.title) == key }.sorted { $0.startedAt > $1.startedAt }
        let last = series.first
        // Projects: from the series' summaries, or a project named in the title.
        var projects: [String] = chosen.map { [$0] } ?? []
        for m in series.prefix(3) where chosen == nil {
            for p in MeetingLibrary.projects(of: m) where !projects.contains(where: { MeetingLibrary.key($0) == MeetingLibrary.key(p) }) {
                projects.append(p)
            }
        }
        if projects.isEmpty {
            let words = Set(key.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init))
            projects = pages.map(\.name).filter { words.contains(MeetingLibrary.key($0)) }
        }
        let projectKeys = Set(projects.map(MeetingLibrary.key))
        let firstNames = attendees.compactMap { $0.split(separator: " ").first.map { $0.lowercased() } }.filter { $0.count > 2 }
        let seriesIDs = Set(series.map(\.id))
        var open: [(meetingID: UUID, item: ActionItem)] = []
        for m in meetings.sorted(by: { $0.startedAt > $1.startedAt }) {
            let inProject = MeetingLibrary.projects(of: m).contains { projectKeys.contains(MeetingLibrary.key($0)) }
            for a in m.actions ?? [] where !a.done && !a.isDismissed && !a.isMaybe {
                let text = (a.text + " " + (a.owner ?? "")).lowercased()
                let withThem = firstNames.contains { name in text.split(whereSeparator: { !$0.isLetter }).contains { $0 == name } }
                if seriesIDs.contains(m.id) || inProject || withThem { open.append((m.id, a)) }
            }
        }
        var asks: [Ask] = []
        for p in pages where projectKeys.contains(MeetingLibrary.key(p.name)) {
            for g in p.openGaps {
                // The same question from another project is shown once, with both names (0.9.3).
                if let i = asks.firstIndex(where: { GapMatch.similar($0.text, g) }) {
                    if !asks[i].projects.contains(p.name) { asks[i].also.append(p.name) }
                    asks[i].why = asks[i].projects.joined(separator: " and ") + " reports can't say yet"
                } else {
                    asks.append(Ask(text: g, why: "\(p.name) report can't say yet", project: p.name))
                }
            }
        }
        if let last {
            for q in MeetingTopics.unasked(last) where !asks.contains(where: { MeetingTopics.key($0.text) == MeetingTopics.key(q) }) {
                asks.append(Ask(text: q, why: "Not asked last time", project: projects.first, meetingID: last.id))
            }
        }
        let hay = ((last?.summary ?? "") + " " + series.prefix(3).map(\.title).joined(separator: " ")).lowercased()
        let terms = glossary.filter { t in
            let k = t.term.lowercased()
            return k.count > 1 && hay.range(of: "\\b\(NSRegularExpression.escapedPattern(for: k))\\b", options: .regularExpression) != nil
        }
        return PrepSheet(last: last, projects: projects, open: Array(open.prefix(8)), asks: Array(asks.prefix(6)),
                         terms: Array(terms.prefix(8)))
    }
}

/// Two questions that ask the same thing (most of their words shared), so they're shown once (0.9.3).
enum GapMatch {
    static func words(_ s: String) -> Set<String> {
        let stop: Set<String> = ["the", "and", "who", "what", "when", "will", "does", "from", "with", "that", "this", "are", "for", "now", "how", "why"]
        return Set(s.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init).filter { $0.count > 2 && !stop.contains($0) })
    }

    static func similar(_ a: String, _ b: String) -> Bool {
        if MeetingLibrary.key(a) == MeetingLibrary.key(b) { return true }
        let x = words(a), y = words(b)
        guard x.count >= 2, y.count >= 2 else { return false }
        return Double(x.intersection(y).count) / Double(min(x.count, y.count)) >= 0.6
    }
}

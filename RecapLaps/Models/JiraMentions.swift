import Foundation

/// Which meetings talked about a Jira item, and which items a meeting talked about (0.9.5). Matched on the device: by
/// the item's key, written or spoken ("COMET-12", "comet 12"), or by most of its title's words in the meeting's record.
enum JiraMentions {
    struct MeetingHit: Identifiable, Equatable {
        var meeting: Meeting
        /// The key itself was said; otherwise a likely match by words.
        var exact: Bool
        var id: UUID { meeting.id }
    }
    struct ItemHit: Identifiable, Equatable {
        var item: JiraItem
        var exact: Bool
        var id: String { item.key }
    }

    /// What a meeting holds, ready to compare with many items.
    struct Heard {
        var keys: Set<String>
        var words: Set<String>

        init(_ m: Meeting) {
            // Words from the record only: a whole transcript shares words with everything.
            var parts: [String] = [m.title, m.summary ?? ""]
            for a in m.actions ?? [] { parts.append(a.text) }
            if let r = m.record {
                parts += r.decisions
                parts += r.risks
                parts += r.openQuestions
            }
            let record = parts.joined(separator: " ")
            words = JiraMilestones.words(record)
            keys = JiraMentions.keys(in: record + " " + m.allTranscript)
        }

        /// True when the key was said, false when the words match, nil when neither.
        func match(_ it: JiraItem) -> Bool? {
            if keys.contains(it.key.lowercased()) { return true }
            let want = JiraMilestones.words(it.summary)
            let shared = want.intersection(words).count
            return shared >= 3 && Double(shared) / Double(want.count) >= 0.75 ? false : nil
        }
    }

    /// Everything that reads like an issue key, as "comet-12".
    static func keys(in text: String) -> Set<String> {
        guard let re = keyPattern else { return [] }
        var out = Set<String>()
        re.enumerateMatches(in: text, range: NSRange(text.startIndex..., in: text)) { m, _, _ in
            guard let m, let a = Range(m.range(at: 1), in: text), let b = Range(m.range(at: 2), in: text) else { return }
            let word = text[a].lowercased()
            // "Phase 2" with a space is ordinary speech, even when a project's key is PHASE.
            if everyday.contains(word), text[a.upperBound] == " " { return }
            out.insert("\(word)-\(text[b])")
        }
        return out
    }
    private static let keyPattern = try? NSRegularExpression(pattern: "\\b([A-Za-z][A-Za-z0-9]{1,9})[- ](\\d{1,6})\\b")
    private static let everyday: Set<String> = ["phase", "sprint", "week", "day", "step", "version", "option", "team", "line", "page", "room",
                                                "level", "release", "wave", "stage", "part", "item", "tier", "section", "test", "build"]

    /// Newest first. A words-only match counts only in a meeting about the item's project, which needs a status page.
    static func meetings(for item: JiraItem, in meetings: [Meeting], page: String?, limit: Int = 8) -> [MeetingHit] {
        var out: [MeetingHit] = []
        for m in meetings.sorted(by: { $0.startedAt > $1.startedAt }) where out.count < limit {
            guard let exact = Heard(m).match(item) else { continue }
            if exact || page.map({ MeetingFocus.isAbout(m, project: $0) }) ?? false { out.append(MeetingHit(meeting: m, exact: exact)) }
        }
        return out
    }

    /// Items said by key first, then likely ones.
    static func items(in meeting: Meeting, book: JiraBook, pageFor: (String) -> String?, limit: Int = 8) -> [ItemHit] {
        guard !book.isEmpty else { return [] }
        let heard = Heard(meeting)
        var about: [String: Bool] = [:]
        var hits: [ItemHit] = []
        for it in book.items where !it.proposed {
            guard let exact = heard.match(it) else { continue }
            if !exact {
                let ok = about[it.project] ?? (pageFor(it.project).map { MeetingFocus.isAbout(meeting, project: $0) } ?? false)
                about[it.project] = ok
                guard ok else { continue }
            }
            hits.append(ItemHit(item: it, exact: exact))
        }
        return Array((hits.filter(\.exact) + hits.filter { !$0.exact }).prefix(limit))
    }
}

/// A Jira item the Inbox asks about (0.9.5): late and not started, or dated differently from what a meeting said. Each
/// becomes a question for the team; Not now puts it off until the next import, like advice.
struct JiraNudge: Identifiable, Equatable {
    var id: String
    var key: String
    var summary: String
    var problem: String
    var detail: String
    var question: String
    /// The status page the question goes to, when the item's project has one.
    var page: String?

    static let limit = 10

    static func build(_ book: JiraBook, pages: [ProjectStatus], now: Date = Date()) -> [JiraNudge] {
        guard !book.isEmpty else { return [] }
        let snoozed = Set(book.snoozed)
        let day = { (d: Date) in d.formatted(.dateTime.month(.abbreviated).day()) }
        // Each Jira project's page, by name, alias or key.
        var pageOf: [String: ProjectStatus] = [:]
        for p in book.projects {
            let names = Set(book.items.filter { $0.project == p }.compactMap(\.projectName).map(MeetingLibrary.key) + [MeetingLibrary.key(p)])
            pageOf[p] = pages.first { s in ([s.name] + s.aliases).contains { names.contains(MeetingLibrary.key($0)) } }
        }
        let dated = JiraMilestones.dated(book.items).filter { !$0.isDone }
        // What meetings said about linked milestones.
        var heard: [String: Date] = [:]
        for (project, page) in pageOf {
            let mine = dated.filter { $0.project == project }
            guard !mine.isEmpty else { continue }
            for r in MilestoneOrder.rows(page.open(.milestone).filter { $0.outOfPlan != true }) {
                if let due = r.due, let l = JiraMilestones.link(r.item, among: mine) { heard[l.item.key] = due }
            }
        }
        var out: [(order: Date, nudge: JiraNudge)] = []
        for it in dated {
            guard let end = it.targetEnd else { continue }
            let page = pageOf[it.project]?.name
            let late = end < now && JiraMilestones.notStarted(it)
            if let said = heard[it.key], abs(said.timeIntervalSince(end)) > 2 * 86_400, !snoozed.contains("inbox-date-\(it.key)") {
                out.append((end, JiraNudge(id: "inbox-date-\(it.key)", key: it.key, summary: it.summary, problem: "Dates differ",
                                           detail: "Jira says \(day(end)). A meeting said \(day(said)).",
                                           question: "Is \(it.key) \(it.summary) due \(day(end)) or \(day(said))?", page: page)))
            } else if late, !snoozed.contains("inbox-late-\(it.key)") {
                out.append((end, JiraNudge(id: "inbox-late-\(it.key)", key: it.key, summary: it.summary, problem: "Late, not started",
                                           detail: "Due \(day(end)) and still \(it.status).",
                                           question: "\(it.key) \(it.summary) was due \(day(end)). What's the new date?", page: page)))
            }
        }
        return Array(out.sorted { ($0.order, $0.nudge.key) < ($1.order, $1.nudge.key) }.map(\.nudge).prefix(limit))
    }
}

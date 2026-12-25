import Foundation

/// Jira's milestones next to the ones heard in meetings, and the date problems between them (0.9.3).
/// Worked out on the device from the import; nothing is sent anywhere.
enum JiraMilestones {
    /// Items that carry a date the plan hangs on: milestones, epics and initiatives with a target end.
    static func dated(_ items: [JiraItem], project: String? = nil) -> [JiraItem] {
        items.filter { ($0.isMilestone || $0.isEpic || $0.isInitiative) && $0.targetEnd != nil && !$0.proposed
            && (project == nil || $0.project == project) }
    }

    static func notStarted(_ it: JiraItem) -> Bool {
        ["to do", "todo", "draft", "backlog", "open", "new", "not started", "funnel"].contains(it.status.lowercased())
    }

    static func words(_ s: String) -> Set<String> {
        let stop: Set<String> = ["the", "and", "for", "with", "from", "into", "date", "done", "ready", "first", "team"]
        return Set(s.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init).filter { $0.count > 2 && !stop.contains($0) })
    }

    /// The Jira item a meeting milestone is about: the one the user linked, else the best word match (a suggestion).
    static func link(_ item: ProjectStatus.Item, among candidates: [JiraItem]) -> (item: JiraItem, suggested: Bool)? {
        if let k = item.jiraKey {
            if k.isEmpty { return nil } // the user said none
            if let j = candidates.first(where: { $0.key == k }) { return (j, false) }
        }
        let want = words(item.text.split(separator: ";").first.map(String.init) ?? item.text)
        guard !want.isEmpty else { return nil }
        var best: (JiraItem, Double)?
        for c in candidates {
            let have = words(c.summary + " " + (c.epicName ?? ""))
            guard !have.isEmpty else { continue }
            let shared = want.intersection(have).count
            // Two shared words at least, so a one-word summary ("Reporting") doesn't match everything (Fable review).
            guard shared >= 2 || (want.count == 1 && have.count == 1) else { continue }
            let score = Double(shared) / Double(min(want.count, have.count))
            if score > (best?.1 ?? 0) { best = (c, score) }
        }
        guard let b = best, b.1 >= 0.6 else { return nil }
        return (b.0, true)
    }

    /// The end date written in an item's title, as teams often do: "14–25DEC", "30NOV–11DEC", "07-11 JAN".
    static func titleEnd(_ summary: String, near: Date, calendar: Calendar = .current) -> Date? {
        let months = ["jan": 1, "feb": 2, "mar": 3, "apr": 4, "may": 5, "jun": 6, "jul": 7, "aug": 8, "sep": 9, "oct": 10, "nov": 11, "dec": 12]
        let pattern = #"(\d{1,2})\s*([A-Za-z]{3})?\s*[–—-]\s*(\d{1,2})\s*([A-Za-z]{3})(?![A-Za-z])"#
        guard let re = try? NSRegularExpression(pattern: pattern),
              let m = re.firstMatch(in: summary, range: NSRange(summary.startIndex..., in: summary)),
              let dr = Range(m.range(at: 3), in: summary), let mr = Range(m.range(at: 4), in: summary),
              let day = Int(summary[dr]), let month = months[summary[mr].lowercased()], (1...31).contains(day) else { return nil }
        // The year that puts it nearest the target end.
        let y = calendar.component(.year, from: near)
        let options = [y - 1, y, y + 1].compactMap { calendar.date(from: DateComponents(year: $0, month: month, day: day)) }
        return options.min { abs($0.timeIntervalSince(near)) < abs($1.timeIntervalSince(near)) }
    }

    enum Problem: Equatable {
        case lateNotStarted
        case titleSays(Date)
        case meetingSays(Date)
        case cluster(Int)

        var words: String {
            switch self {
            case .lateNotStarted: return "Late, not started"
            case .titleSays(let d): return "Title says \(d.formatted(.dateTime.month(.abbreviated).day()))"
            case .meetingSays(let d): return "Meeting said \(d.formatted(.dateTime.month(.abbreviated).day()))"
            case .cluster(let n): return "\(n) share this date"
            }
        }
    }

    static func sameDay(_ a: Date, _ b: Date, calendar: Calendar = .current) -> Bool { calendar.isDate(a, inSameDayAs: b) }

    /// What's wrong with an item's date, if anything. `heard`: the date a linked meeting milestone gives.
    static func problems(_ it: JiraItem, among all: [JiraItem], heard: Date? = nil, now: Date = Date()) -> [Problem] {
        guard let end = it.targetEnd, !it.isDone else { return [] }
        var out: [Problem] = []
        if end < now, notStarted(it) { out.append(.lateNotStarted) }
        if let t = titleEnd(it.summary, near: end), abs(t.timeIntervalSince(end)) > 36 * 3600 { out.append(.titleSays(t)) }
        if let h = heard, abs(h.timeIntervalSince(end)) > 2 * 86400 { out.append(.meetingSays(h)) }
        let same = all.filter { !$0.isDone && $0.targetEnd.map { sameDay($0, end) } == true }.count
        if same >= 4 { out.append(.cluster(same)) }
        return out
    }

    enum Group: String, CaseIterable, Identifiable {
        case late = "Late", soon = "Next 2 weeks", quarter = "Next 3 months", later = "Later", done = "Done"
        var id: String { rawValue }
    }

    static func group(_ it: JiraItem, now: Date = Date()) -> Group {
        guard !it.isDone else { return .done }
        guard let end = it.targetEnd else { return .later }
        if end < now { return .late }
        if end < now.addingTimeInterval(14 * 86400) { return .soon }
        if end < now.addingTimeInterval(92 * 86400) { return .quarter }
        return .later
    }

    /// The fix list: one row per date problem, for cleaning up Jira in one pass (CSV, opened in a spreadsheet).
    static func fixListCSV(_ items: [JiraItem], heard: [String: Date] = [:], now: Date = Date()) -> String {
        func q(_ s: String) -> String { "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\"" }
        var rows = ["Key,Summary,Status,Target end,Problem,Suggested fix"]
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        for it in dated(items).sorted(by: { $0.targetEnd! < $1.targetEnd! }) {
            for p in problems(it, among: items, heard: heard[it.key], now: now) {
                let fix: String
                switch p {
                case .lateNotStarted: fix = "Set a new target end, or start it"
                case .titleSays(let d): fix = "Make the target end \(f.string(from: d)), or fix the title"
                case .meetingSays(let d): fix = "Check with the team: \(f.string(from: d)) was said in a meeting"
                case .cluster: fix = "Check this is a real date, not a placeholder"
                }
                rows.append([q(it.key), q(it.summary), q(it.status), q(f.string(from: it.targetEnd!)), q(p.words), q(fix)].joined(separator: ","))
            }
        }
        return rows.joined(separator: "\n") + "\n"
    }
}

/// Signals worked out on the device that back up or challenge a project's status (0.9.3 status rules).
enum StatusSignals {
    static func reasons(_ page: ProjectStatus, jira: [JiraItem], now: Date = Date()) -> [String] {
        var out: [String] = []
        let overdue = MilestoneOrder.rows(page.open(.milestone).filter { $0.outOfPlan != true }).filter { ($0.due ?? .distantFuture) < now }
        if let o = overdue.first { out.append(overdue.count == 1 ? "Overdue: \(o.item.text)" : "\(overdue.count) milestones overdue") }
        let risks = page.open(.risk).filter { $0.outOfPlan != true }
        let red = risks.filter { RiskBoard.Column(stored: $0.roam) == .notRoamed && ($0.likelihood ?? 0) >= 3 && ($0.impact ?? 0) >= 3 }
        if !red.isEmpty { out.append("\(red.count) likely, high-impact risk\(red.count == 1 ? "" : "s") nobody owns") }
        let lateEpics = jira.filter { ($0.isEpic || $0.isMilestone) && !$0.isDone && ($0.targetEnd ?? .distantFuture) < now && JiraMilestones.notStarted($0) }
        if !lateEpics.isEmpty { out.append(lateEpics.count == 1 ? "1 Jira item is late and not started" : "\(lateEpics.count) Jira items late and not started") }
        return out
    }

    /// The level the rules point to from the device's signals alone (the AI weighs the meeting too).
    static func suggested(_ page: ProjectStatus, jira: [JiraItem], now: Date = Date()) -> ProjectStatus.Level? {
        let r = reasons(page, jira: jira, now: now)
        return r.isEmpty ? nil : .atRisk
    }

    static let rules = """
    STATUS RULES (apply them; say which one decided):
    - on_track: dated milestones are holding, and every serious risk has an owner (owned, mitigated or accepted).
    - at_risk: a dated milestone is likely to slip, or a likely, high-impact risk has no owner, or a blocker has no owner.
    - off_track: a committed date has been missed or certainly will be, and it needs help from above.
    - unknown: the record says too little to tell.
    For at_risk and off_track, the first sentence of status_note names what could slip, or what is blocked and by what; \
    never open with good news.
    Open problems that are normal work, or that THE READER'S POSITION rules out, do not make a project at risk.
    """
}

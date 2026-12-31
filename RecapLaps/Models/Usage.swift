import Foundation

// What Jonas uses (0.67, drawing 79, approved 2026-12-30): every AI call's tokens and an estimate in dollars, by day, by what it was for and by meeting.
// Kept beside the meetings, one small file per device. Never sent to the AI or Google Drive. No names: a meeting is only its ID, and what a call was for
// comes from the fixed list below.

/// What an AI call was for.
enum UsageJob: String, CaseIterable {
    case day, dayUpdate, brief, note, summary, status, after, ask
    case line, morning, followUps, report, sheet, jira, risks, plan, make, given, setup, jobs, decisions, other

    enum Group: String, CaseIterable, Identifiable {
        case day, briefs, summaries, ask, rest
        var id: String { rawValue }
        var title: String {
            switch self {
            case .day: return "Today, worked through"
            case .briefs: return "Briefs in meetings"
            case .summaries: return "Summaries and projects"
            case .ask: return "Ask and talking"
            case .rest: return "Everything else"
            }
        }
    }

    var group: Group {
        switch self {
        case .day, .dayUpdate: return .day
        case .brief, .note: return .briefs
        case .summary, .status, .after: return .summaries
        case .ask: return .ask
        default: return .rest
        }
    }

    var title: String {
        switch self {
        case .day: return "Today, worked through"
        case .dayUpdate: return "Today, updated after a meeting"
        case .brief: return "Briefs"
        case .note: return "Notes and the wrap-up"
        case .summary: return "Summary"
        case .status: return "Updating projects"
        case .after: return "What it answered, and what I could start"
        case .ask: return "Questions"
        case .line: return "The first line before a meeting"
        case .morning: return "Your morning, out loud"
        case .followUps: return "Follow-ups"
        case .report: return "Reports"
        case .sheet: return "Working an action through"
        case .jira: return "Jira"
        case .risks: return "Risks"
        case .plan: return "Planning"
        case .make: return "Slides, stories and practice"
        case .given: return "What you gave me to read"
        case .setup: return "Setting up your teams"
        case .jobs: return "Jobs"
        case .decisions: return "Decisions"
        case .other: return "Other"
        }
    }

    /// These run without a tap.
    var runsByItself: Bool { [.status, .after, .line, .followUps].contains(self) }

    /// Which one a call is, from the file it's made in (`#fileID`), when it doesn't say.
    static func from(_ file: String) -> UsageJob {
        switch file.split(separator: "/").last.map({ $0.replacingOccurrences(of: ".swift", with: "") }) ?? "" {
        case "DayWorker": return .day
        case "MeetingSession": return .brief
        case "NotePrompt", "NoteViews": return .note
        case "StatusPrompt": return .status
        case "StartPrompt": return .after
        case "AppLookup", "ActionChatViews", "MapViews", "ExplainWorkView": return .ask
        case "MeetingBriefView": return .line
        case "MorningPrompt": return .morning
        case "FollowUps": return .followUps
        case "ReportWriter", "SprintWriter": return .report
        case "SheetWorker", "ScheduleViews", "CloseOut": return .sheet
        case "JiraAssist", "JiraFixer", "JiraViews": return .jira
        case "RiskChecker", "RiskSteps": return .risks
        case "BackPlanPrompt", "TriageViews": return .plan
        case "MakePrompt": return .make
        case "GivenReader": return .given
        case "PeopleViews": return .setup
        case "Jobs": return .jobs
        case "DecisionPrompt": return .decisions
        default: return .other
        }
    }
}

/// Said around a run, for the calls made inside it.
enum UsageNow {
    /// Nobody tapped for it.
    @TaskLocal static var byItself = false
    /// Nothing had changed since the last time.
    @TaskLocal static var sameAsBefore = false
}

/// The counts that come back with every reply.
struct UsageTokens: Equatable, Sendable {
    var input = 0, output = 0, cacheRead = 0
    /// Kept for five minutes, and for an hour: they cost differently.
    var written5 = 0, written60 = 0

    var read: Int { input + cacheRead + written5 + written60 }

    init(input: Int = 0, output: Int = 0, cacheRead: Int = 0, written5: Int = 0, written60: Int = 0) {
        self.input = input; self.output = output; self.cacheRead = cacheRead; self.written5 = written5; self.written60 = written60
    }

    init?(_ json: [String: Any]?) {
        guard let json, json["input_tokens"] != nil || json["output_tokens"] != nil else { return nil }
        func n(_ d: [String: Any], _ k: String) -> Int { max(0, (d[k] as? NSNumber)?.intValue ?? 0) }
        input = n(json, "input_tokens"); output = n(json, "output_tokens"); cacheRead = n(json, "cache_read_input_tokens")
        let all = n(json, "cache_creation_input_tokens"), split = json["cache_creation"] as? [String: Any] ?? [:]
        written60 = min(all, n(split, "ephemeral_1h_input_tokens"))
        written5 = all - written60
    }

    /// A whole reply.
    static func of(_ data: Data) -> UsageTokens? {
        UsageTokens((try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["usage"] as? [String: Any])
    }

    /// One line of a reply as it's written: the start says what was read, later ones how much was written so far.
    mutating func take(_ event: [String: Any]) {
        if event["type"] as? String == "message_start", let u = UsageTokens((event["message"] as? [String: Any])?["usage"] as? [String: Any]) { self = u }
        if event["type"] as? String == "message_delta", let o = ((event["usage"] as? [String: Any])?["output_tokens"] as? NSNumber)?.intValue { output = max(output, o) }
    }
}

/// Claude's published prices, dollars for a million tokens (platform.claude.com/docs/en/about-claude/pricing, read 2026-12-30). A dollar for a million
/// tokens is a millionth of a dollar for one, so tokens times price is millionths of a dollar.
enum UsagePrice {
    struct Rate { var input, output, cacheRead: Double }

    static func rate(_ model: String, read: Int) -> Rate {
        if model.contains("opus") { return Rate(input: 4, output: 20, cacheRead: 0.2) }
        if model.contains("haiku") { return read > 100_000 ? Rate(input: 0.5, output: 2.5, cacheRead: 0.05) : Rate(input: 0.1, output: 0.5, cacheRead: 0.01) }
        return Rate(input: 2, output: 10, cacheRead: 0.1)
    }

    /// Millionths of a dollar, for what was read and what was written.
    static func micros(_ t: UsageTokens, model: String) -> (read: Int, written: Int) {
        let r = rate(model, read: t.read)
        let read = Double(t.input) * r.input + Double(t.cacheRead) * r.cacheRead + Double(t.written5) * r.input * 1.25 + Double(t.written60) * r.input * 2
        return (Int(read.rounded()), Int((Double(t.output) * r.output).rounded()))
    }
}

/// One day's calls for one thing.
struct UsageRow: Codable, Equatable, Sendable {
    /// "2026-12-30"; after 90 days, the first of its month.
    var day: String
    var job: String
    var meeting: UUID?
    var times = 0
    /// Of those: without a tap, with nothing new, and not finished.
    var byItself = 0
    var same = 0
    var failed = 0
    var read = 0
    var written = 0
    /// Millionths of a dollar, at the price of the day.
    var readCost = 0
    var writtenCost = 0
    /// What the ones with nothing new cost.
    var sameCost = 0

    var cost: Int { readCost + writtenCost }
    var tokens: Int { read + written }
    var what: UsageJob { UsageJob(rawValue: job) ?? .other }

    func isLike(_ o: UsageRow) -> Bool { day == o.day && job == o.job && meeting == o.meeting }

    mutating func add(_ o: UsageRow) {
        times += o.times; byItself += o.byItself; same += o.same; failed += o.failed
        read += o.read; written += o.written; readCost += o.readCost; writtenCost += o.writtenCost; sameCost += o.sameCost
    }
}

/// One device's counts. Only that device writes it, so two never disagree.
struct UsageFile: Codable, Equatable, Sendable {
    var rows: [UsageRow] = []
    /// Dollars in a month to say something at. The newest answer on any device counts.
    var tellAt: Int?
    var tellSetAt: Date?
    /// "2026-12 25": told, and the user said OK.
    var toldOK: [String]?

    mutating func add(_ r: UsageRow) {
        if let i = rows.firstIndex(where: { $0.isLike(r) }) { rows[i].add(r) } else { rows.append(r) }
    }

    /// Days for 90 days, then a month at a time without its meetings, for a year.
    func trimmed(now: Date, calendar: Calendar = .current) -> UsageFile {
        let days = UsageBook.day(calendar.date(byAdding: .day, value: -90, to: now) ?? now, calendar)
        let gone = UsageBook.day(calendar.date(byAdding: .month, value: -13, to: now) ?? now, calendar)
        var out = self
        out.rows = []
        for r in rows where r.day >= gone {
            guard r.day < days else { out.add(r); continue }
            var r = r
            r.day = String(r.day.prefix(7)) + "-01"
            r.meeting = nil
            out.add(r)
        }
        return out
    }
}

/// Every device's counts together, and what the page says about them.
struct UsageBook: Equatable {
    var rows: [UsageRow]

    static func day(_ d: Date, _ calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
    static func month(_ d: Date, _ calendar: Calendar = .current) -> String { String(day(d, calendar).prefix(7)) }

    func month(_ m: String) -> UsageBook { UsageBook(rows: rows.filter { $0.day.hasPrefix(m) }) }
    func of(_ g: UsageJob.Group) -> UsageBook { UsageBook(rows: rows.filter { $0.what.group == g }) }
    func of(_ j: UsageJob) -> UsageBook { UsageBook(rows: rows.filter { $0.what == j }) }
    func of(meeting id: UUID) -> UsageBook { UsageBook(rows: rows.filter { $0.meeting == id }) }

    var total: UsageRow { rows.reduce(into: UsageRow(day: "", job: "")) { $0.add($1) } }
    var cost: Int { rows.reduce(0) { $0 + $1.cost } }
    var isEmpty: Bool { rows.isEmpty }
    var firstDay: String? { rows.map(\.day).min() }
    var meetings: [UUID] {
        var by: [UUID: Int] = [:]
        for r in rows { if let m = r.meeting { by[m, default: 0] += r.cost } }
        return by.sorted { ($0.value, $0.key.uuidString) > ($1.value, $1.key.uuidString) }.map(\.key)
    }
    /// The kinds in it, the most costly first.
    var jobs: [UsageJob] { UsageJob.allCases.filter { !of($0).isEmpty }.sorted { of($0).cost > of($1).cost } }
    var groups: [UsageJob.Group] { UsageJob.Group.allCases.filter { !of($0).isEmpty }.sorted { $0 != .rest && ($1 == .rest || of($0).cost > of($1).cost) } }

    /// Each of the last days, oldest first.
    func days(_ n: Int, now: Date, calendar: Calendar = .current) -> [(date: Date, cost: Int)] {
        let by = Dictionary(grouping: rows, by: \.day).mapValues { $0.reduce(0) { $0 + $1.cost } }
        return (0..<n).reversed().compactMap { i in calendar.date(byAdding: .day, value: -i, to: now).map { ($0, by[Self.day($0, calendar)] ?? 0) } }
    }

    /// This month so far less last month by the same day. Nil unless last month was counted from its start.
    func sinceLastMonth(now: Date, calendar: Calendar = .current) -> Int? {
        guard let last = calendar.date(byAdding: .month, value: -1, to: now), let first = firstDay, first <= Self.month(last, calendar) + "-01" else { return nil }
        let m = Self.month(last, calendar), end = Self.day(last, calendar)
        return month(Self.month(now, calendar)).cost - rows.filter { $0.day.hasPrefix(m) && $0.day <= end }.reduce(0) { $0 + $1.cost }
    }

    /// Where the month ends at this pace. Nil in its first days, or when counting began partway into it.
    func pace(now: Date, calendar: Calendar = .current) -> Int? {
        let d = calendar.component(.day, from: now), m = Self.month(now, calendar)
        guard d >= 4, let first = firstDay, first < m + "-04", let n = calendar.range(of: .day, in: .month, for: now)?.count else { return nil }
        return month(m).cost * n / d
    }

    /// What a finished meeting usually costs: the middle one. Nil under five.
    var usualMeeting: Int? {
        let all = meetings.map { of(meeting: $0) }.filter { !$0.of(.summary).isEmpty }.map(\.cost).sorted()
        return all.count < 5 ? nil : all[all.count / 2]
    }
}

/// The words for it.
enum UsageWords {
    /// "$18.40", and in a sentence under a dollar "48 cents".
    static func money(_ micros: Int) -> String {
        if micros > 0, micros < 5_000 { return "under $0.01" }
        return String(format: "$%.2f", Double(micros) / 1_000_000)
    }
    static func said(_ micros: Int) -> String {
        let cents = Int((Double(micros) / 10_000).rounded())
        if cents >= 100 { return money(micros) }
        if cents == 0 { return micros == 0 ? "nothing" : "under a cent" }
        return cents == 1 ? "1 cent" : "\(cents) cents"
    }
    static func tokens(_ n: Int) -> String {
        if n >= 1_000_000 { return String(format: "%.1f", Double(n) / 1_000_000).replacingOccurrences(of: ".0", with: "") + " million" }
        return n >= 1_000 ? "\((n + 500) / 1_000),000" : "\(n)"
    }

    /// "Tell me at $25", "let me know when it passes 25 dollars". Nil: something else.
    static func amount(_ words: String) -> Int? {
        let t = words.lowercased().replacingOccurrences(of: ",", with: "")
        guard let r = t.range(of: #"\$?\s*\d+(\.\d+)?"#, options: .regularExpression), t[r.upperBound...].range(of: #"\d"#, options: .regularExpression) == nil,
              t.contains("$") || t.contains("dollar") || t.contains("tell") || t.contains("know") || t.trimmingCharacters(in: .whitespaces) == String(t[r]).trimmingCharacters(in: .whitespaces),
              let n = Double(t[r].filter { $0.isNumber || $0 == "." }), n >= 1, n <= 10_000 else { return nil }
        return Int(n.rounded(.up))
    }
}

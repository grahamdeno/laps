import Foundation

/// A report the user asked for in their own words and kept (0.39, approved 2026-12-28), written fresh each time. Kept in jobs.json; what it said last isn't.
struct KeptReport: Codable, Equatable, Identifiable {
    var id = UUID()
    var title: String
    /// The user's words.
    var ask: String
    /// Every so many weeks. Nil: only when asked.
    var everyWeeks: Int?
    var nextAt: Date?
    var changedAt = Date()
    /// The recipe (0.77, drawing 95, approved 2026-12-31): who it's for, when it comes, how long it is and what it never says. All optional: one kept before 0.77 has none.
    var who: String? = nil
    var when: ReportTimes? = nil
    var covers: String? = nil
    var length: String? = nil
    var never: [String]? = nil
    /// Advice says what to do first, then why.
    var advice: Bool? = nil
    /// When it last came by itself.
    var cameAt: Date? = nil

    init(title: String, ask: String, everyWeeks: Int?, now: Date = Date(), calendar: Calendar = .current) {
        self.title = title; self.ask = ask; self.everyWeeks = everyWeeks; changedAt = now
        nextAt = everyWeeks.map { KeptReport.next(from: now, weeks: $0, now: now, calendar: calendar) }
    }

    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        ask = try c.decode(String.self, forKey: .ask)
        title = (try? c.decodeIfPresent(String.self, forKey: .title)) ?? "Report"
        id = (try? c.decodeIfPresent(UUID.self, forKey: .id)) ?? UUID()
        everyWeeks = try? c.decodeIfPresent(Int.self, forKey: .everyWeeks)
        nextAt = try? c.decodeIfPresent(Date.self, forKey: .nextAt)
        changedAt = (try? c.decodeIfPresent(Date.self, forKey: .changedAt)) ?? .distantPast
        who = try? c.decodeIfPresent(String.self, forKey: .who)
        when = try? c.decodeIfPresent(ReportTimes.self, forKey: .when)
        covers = try? c.decodeIfPresent(String.self, forKey: .covers)
        length = try? c.decodeIfPresent(String.self, forKey: .length)
        never = try? c.decodeIfPresent([String].self, forKey: .never)
        advice = try? c.decodeIfPresent(Bool.self, forKey: .advice)
        cameAt = try? c.decodeIfPresent(Date.self, forKey: .cameAt)
    }

    func isDue(_ now: Date) -> Bool { everyWeeks != nil && (nextAt ?? .distantFuture) <= now }

    /// The same weekday, so many weeks on, always ahead of now: a month away doesn't leave a pile.
    static func next(from: Date, weeks: Int, now: Date, calendar: Calendar = .current) -> Date {
        var d = calendar.startOfDay(for: from)
        repeat { d = calendar.date(byAdding: .day, value: 7 * max(1, weeks), to: d) ?? now.addingTimeInterval(604_800) } while d <= now
        return d
    }

    /// Read just now: the next one is counted from when this one was due, so it stays on its day.
    /// Changed on one device and written on another (0.77.1): the newer recipe, and that it came.
    static func both(_ a: KeptReport, _ b: KeptReport) -> KeptReport {
        var x = a.changedAt >= b.changedAt ? a : b
        x.cameAt = [a.cameAt, b.cameAt].compactMap { $0 }.max()
        if x.everyWeeks != nil, a.everyWeeks == b.everyWeeks { x.nextAt = [a.nextAt, b.nextAt].compactMap { $0 }.max() }
        return x
    }

    mutating func ran(_ now: Date, calendar: Calendar = .current) {
        guard let w = everyWeeks, isDue(now) else { return }
        nextAt = KeptReport.next(from: nextAt ?? now, weeks: w, now: now, calendar: calendar)
    }

    var isAdvice: Bool { advice == true }

    /// What the writer is asked for: the user's words with the recipe's rules after them.
    var request: String {
        var t = ask
        if let who, !who.isEmpty { t += "\nIT'S FOR: \(who)." }
        if let covers, !covers.isEmpty { t += "\nIT COVERS: \(covers)." }
        if let length, !length.isEmpty { t += "\nLENGTH: \(length)." }
        if let never, !never.isEmpty { t += "\nNEVER SAY: " + never.joined(separator: "; ") + "." }
        return t
    }

    var detail: String {
        if let when { return when.words }
        guard let w = everyWeeks else { return "Only when you ask" }
        return (w == 1 ? "Every week" : "Every \(w) weeks") + (nextAt.map { isDue(Date()) ? ". Due now" : ". Next one \($0.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()))" } ?? "")
    }
}

/// What the user's words mean: checked against the app's own projects and people, and shown to them.
struct ReportPlan: Equatable {
    var title: String
    var from: Date
    /// The end of the last day.
    var to: Date
    /// How far ahead dates count, when they asked about what's coming.
    var ahead: Date?
    var projects: [String] = []
    var people: [String] = []
    var sections: [String] = []
    /// Names in the request that match nothing here.
    var unknown: [String] = []

    var chips: [String] {
        func day(_ d: Date) -> String { d.formatted(.dateTime.month(.abbreviated).day()) }
        let last = to.addingTimeInterval(-1)
        return [Calendar.current.isDate(from, inSameDayAs: last) ? day(from) : "\(day(from)) to \(day(last))"]
            + (projects.isEmpty ? ["Every project"] : projects.count > 3 ? ["\(projects.count) projects"] : projects)
            + (people.isEmpty ? [] : [people.map(Tell.first).joined(separator: ", ")]) + (ahead.map { ["Ahead to \(day($0))"] } ?? [])
    }
}

/// A written report.
struct WrittenReport: Equatable {
    struct Line: Equatable { var text: String; var note: String }
    struct Section: Equatable { var head: String; var lines: [Line] }
    var plan: ReportPlan
    var sections: [Section]
    /// What the app itself knows it didn't hear.
    var quiet: [String] = []

    var text: String {
        var out = plan.title + "\n" + plan.chips.joined(separator: " · ") + "\n"
        for s in sections {
            out += "\n\(s.head)\n" + (s.lines.isEmpty ? "- Nothing heard\n" : s.lines.map { "- \($0.text)\($0.note.isEmpty ? "" : " (\($0.note))")\n" }.joined())
        }
        if !quiet.isEmpty { out += "\n" + quiet.joined(separator: "\n") + "\n" }
        return out
    }
}

/// When a report comes: on days of the week at a time, when a sprint ends, on days the user names, or when something big changes.
struct ReportTimes: Codable, Equatable {
    /// 1 is Sunday, as the calendar counts.
    var days: [Int] = []
    /// Minutes after midnight.
    var minute = 7 * 60 + 30
    /// "sprint", "change" or "".
    var event = ""
    /// "2027-03-12".
    var dates: [String] = []

    init(days: [Int] = [], minute: Int = 450, event: String = "", dates: [String] = []) { self.days = days; self.minute = minute; self.event = event; self.dates = dates }
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        days = ((try? c.decodeIfPresent([Int].self, forKey: .days)) ?? nil) ?? []
        minute = ((try? c.decodeIfPresent(Int.self, forKey: .minute)) ?? nil) ?? 450
        event = ((try? c.decodeIfPresent(String.self, forKey: .event)) ?? nil) ?? ""
        dates = ((try? c.decodeIfPresent([String].self, forKey: .dates)) ?? nil) ?? []
    }

    var isEmpty: Bool { days.isEmpty && event.isEmpty && dates.isEmpty }

    /// The time it was last due, at or before now. Nil: never yet, or it waits for something that isn't a time.
    func last(_ now: Date, sprintEnd: Date?, calendar: Calendar = .current) -> Date? {
        func at(_ d: Date) -> Date? { calendar.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: d) }
        var all: [Date] = []
        for n in 0..<8 { if let d = calendar.date(byAdding: .day, value: -n, to: now), days.contains(calendar.component(.weekday, from: d)), let t = at(d), t <= now { all.append(t); break } }
        if event == "sprint", let e = sprintEnd, let t = at(e), t <= now { all.append(t) }
        for s in dates { if let d = JiraBook.day(s), let t = at(d), t <= now { all.append(t) } }
        return all.max()
    }
    func next(_ now: Date, sprintEnd: Date?, calendar: Calendar = .current) -> Date? {
        func at(_ d: Date) -> Date? { calendar.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: d) }
        var all: [Date] = []
        for n in 0..<8 { if let d = calendar.date(byAdding: .day, value: n, to: now), days.contains(calendar.component(.weekday, from: d)), let t = at(d), t > now { all.append(t); break } }
        if event == "sprint", let e = sprintEnd, let t = at(e), t > now { all.append(t) }
        for s in dates { if let d = JiraBook.day(s), let t = at(d), t > now { all.append(t) } }
        return all.min()
    }

    /// "Fridays at 3:00", "Weekdays at 7:30", "The day a sprint ends".
    var words: String {
        let names = ["Sundays", "Mondays", "Tuesdays", "Wednesdays", "Thursdays", "Fridays", "Saturdays"], d = Set(days)
        let time = String(format: "%d:%02d %@", (minute / 60 + 11) % 12 + 1, minute % 60, minute < 720 ? "AM" : "PM")
        var out: [String] = []
        if d.count == 7 { out.append("Every day at \(time)") } else if d == [2, 3, 4, 5, 6] { out.append("Weekdays at \(time)") }
        else if !d.isEmpty { out.append(NextStep.list(d.sorted().compactMap { (1...7).contains($0) ? names[$0 - 1] : nil }) + " at \(time)") }
        if event == "sprint" { out.append("The day a sprint ends") }
        if event == "change" { out.append("When something big changes") }
        let on = dates.compactMap { JiraBook.day($0) }.sorted()
        if !on.isEmpty { out.append("On " + NextStep.list(on.map { $0.formatted(.dateTime.month(.wide).day()) })) }
        return out.isEmpty ? "Only when you ask" : out.joined(separator: ". ")
    }
}

/// A report that was written, kept in the filing cabinet (0.77).
struct FiledReport: Codable, Equatable, Identifiable {
    var id = UUID()
    var recipe: UUID?
    var title = ""
    var text = ""
    var at = Date()
    var seenAt: Date?
    var advice: Advice?

    init(recipe: UUID?, title: String, text: String, advice: Advice? = nil, at: Date = Date()) { self.recipe = recipe; self.title = title; self.text = text; self.advice = advice; self.at = at }
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        text = try c.decode(String.self, forKey: .text)
        id = ((try? c.decodeIfPresent(UUID.self, forKey: .id)) ?? nil) ?? UUID()
        recipe = (try? c.decodeIfPresent(UUID.self, forKey: .recipe)) ?? nil
        title = ((try? c.decodeIfPresent(String.self, forKey: .title)) ?? nil) ?? "Report"
        at = ((try? c.decodeIfPresent(Date.self, forKey: .at)) ?? nil) ?? .distantPast
        seenAt = (try? c.decodeIfPresent(Date.self, forKey: .seenAt)) ?? nil
        advice = (try? c.decodeIfPresent(Advice.self, forKey: .advice)) ?? nil
    }
    static func both(_ a: FiledReport, _ b: FiledReport) -> FiledReport { var x = a; x.seenAt = a.seenAt ?? b.seenAt; return x }
}

/// A piece of advice: what to do, the ways to do it, what it rests on, and what isn't known.
struct Advice: Codable, Equatable {
    struct Option: Codable, Equatable { var title = ""; var why = ""; var who = ""; var words = ""; var best = false }
    struct Fact: Codable, Equatable { var title = ""; var detail = ""; var warn = false }
    var headline = ""
    var line = ""
    var options: [Option] = []
    var rests: [Fact] = []
    var unknown = ""

    var text: String {
        var t = headline + (line.isEmpty ? "" : "\n" + line)
        for (n, o) in options.enumerated() { t += "\n\n\(n + 1). \(o.title)\(o.best ? " (I\u{2019}d pick this)" : "")\n\(o.why)" }
        if !rests.isEmpty { t += "\n\nWhat it rests on\n" + rests.map { "- \($0.title): \($0.detail)" }.joined(separator: "\n") }
        if !unknown.isEmpty { t += "\n\nWhat I don\u{2019}t know\n" + unknown }
        return t
    }
}

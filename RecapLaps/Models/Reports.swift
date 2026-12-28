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
    }

    func isDue(_ now: Date) -> Bool { everyWeeks != nil && (nextAt ?? .distantFuture) <= now }

    /// The same weekday, so many weeks on, always ahead of now: a month away doesn't leave a pile.
    static func next(from: Date, weeks: Int, now: Date, calendar: Calendar = .current) -> Date {
        var d = calendar.startOfDay(for: from)
        repeat { d = calendar.date(byAdding: .day, value: 7 * max(1, weeks), to: d) ?? now.addingTimeInterval(604_800) } while d <= now
        return d
    }

    /// Read just now: the next one is counted from when this one was due, so it stays on its day.
    mutating func ran(_ now: Date, calendar: Calendar = .current) {
        guard let w = everyWeeks, isDue(now) else { return }
        nextAt = KeptReport.next(from: nextAt ?? now, weeks: w, now: now, calendar: calendar)
        changedAt = now
    }

    var detail: String {
        guard let w = everyWeeks else { return "Tap to write it again" }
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

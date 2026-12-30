import Foundation

// Finding a meeting (0.55, drawing 48, approved 2026-12-29): by who, what and about when, in one line of typing; the day it was on; and what a row says. All on the device.

/// What was typed, split into the words to look for and the days it could be.
struct MeetingQuery: Equatable {
    var words: [String] = []
    var from: Date?
    var to: Date?
    var isEmpty: Bool { words.isEmpty && from == nil }

    private static let months = ["january", "february", "march", "april", "may", "june", "july", "august", "september", "october", "november", "december"]
    private static let days = ["sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday"]
    /// Said in passing, and in nearly every meeting.
    private static let small: Set<String> = ["the", "a", "an", "about", "with", "and", "in", "on", "at", "of", "from", "around", "what", "did", "we", "say", "said", "was", "that", "meeting", "meetings", "when"]

    /// "ravi test server early dec": two weeks at a part of a month, so "early" on the 10th is still found.
    static func parse(_ text: String, now: Date = Date(), calendar: Calendar = .current) -> MeetingQuery {
        var t = Finder.words(text), q = MeetingQuery()
        let today = calendar.startOfDay(for: now)
        func add(_ n: Int, to d: Date) -> Date { calendar.date(byAdding: .day, value: n, to: d) ?? d }
        func span(_ a: Date, _ days: Int) { q.from = a; q.to = add(days, to: a) }
        func month(_ s: String) -> Int? { s.count < 3 ? nil : months.firstIndex { $0 == s || $0.prefix(3) == s || s == "sept" && $0 == "september" }.map { $0 + 1 } }
        /// The newest one that has begun.
        func first(_ m: Int) -> Date {
            let y = calendar.component(.year, from: now), d = calendar.date(from: DateComponents(year: y, month: m, day: 1)) ?? today
            return d > now ? calendar.date(from: DateComponents(year: y - 1, month: m, day: 1)) ?? d : d
        }
        func drop(_ i: Int, _ n: Int) { t.removeSubrange(i..<min(i + n, t.count)) }
        look: for i in t.indices {
            let w = t[i], next = i + 1 < t.count ? t[i + 1] : "", after = i + 2 < t.count ? t[i + 2] : ""
            if ["early", "mid", "late"].contains(w), let m = month(next) {
                let one = first(m), end = calendar.date(byAdding: .month, value: 1, to: one) ?? one
                if w == "early" { span(one, 14) } else if w == "mid" { span(add(8, to: one), 14) } else { q.from = add(-14, to: end); q.to = end }
                drop(i, 2); break look
            }
            if let m = month(w) {
                // "may" and "march" are also words: only with a day, or after "in".
                let n = Int(next.filter(\.isNumber)), before = i > 0 ? t[i - 1] : ""
                if let n, (1...31).contains(n), let d = calendar.date(byAdding: .day, value: n - 1, to: first(m)) { span(d > now ? calendar.date(byAdding: .year, value: -1, to: d) ?? d : d, 1); drop(i, 2); break look }
                if !["may", "march", "mar"].contains(w) || before == "in" || t.count == 1 { let a = first(m); q.from = a; q.to = calendar.date(byAdding: .month, value: 1, to: a); drop(i, 1); break look }
            }
            if w == "today" { span(today, 1); drop(i, 1); break look }
            if w == "yesterday" { span(add(-1, to: today), 1); drop(i, 1); break look }
            let week = add(-((calendar.component(.weekday, from: today) + 5) % 7), to: today)
            if w == "this", next == "week" { span(week, 7); drop(i, 2); break look }
            if w == "last", next == "week" { span(add(-7, to: week), 7); drop(i, 2); break look }
            if w == "last", next == "month" { let a = calendar.date(byAdding: .month, value: -1, to: calendar.dateInterval(of: .month, for: now)?.start ?? today) ?? today; q.from = a; q.to = calendar.dateInterval(of: .month, for: now)?.start; drop(i, 2); break look }
            if after == "ago", ["week", "weeks"].contains(next), let n = Int(w) ?? ["a": 1, "one": 1, "two": 2, "three": 3, "four": 4, "few": 3][w] { span(add(-7 * n - 4, to: today), 9); drop(i, 3); break look }
            if let d = days.firstIndex(of: w) {
                let back = (calendar.component(.weekday, from: today) - (d + 1) + 7) % 7
                span(add(-back, to: today), 1); drop(i, 1); break look
            }
        }
        q.words = t.filter { !small.contains($0) }
        return q
    }

    func fits(_ m: Meeting) -> Bool { from.map { m.startedAt >= $0 } ?? true && to.map { m.startedAt < $0 } ?? true }

    /// Newest first. What was said, who was there or invited, and the projects all count.
    func matches(_ meetings: [Meeting]) -> [Meeting] {
        guard !isEmpty else { return [] }
        return meetings.filter { m in
            guard fits(m) else { return false }
            if words.isEmpty { return true }
            let hay = MeetingSearch.haystack(m)
            return words.allSatisfy { hay.contains($0) }
        }
        .sorted { $0.startedAt > $1.startedAt }
    }

    /// The sentence that shows why: the one with the most of the words.
    func sentence(_ m: Meeting) -> String? {
        guard !words.isEmpty else { return nil }
        var best: (n: Int, s: String)?
        for text in [m.summary ?? ""] + m.laps.map(\.transcript) {
            text.enumerateSubstrings(in: text.startIndex..., options: .bySentences) { s, _, _, stop in
                guard let s else { return }
                let low = s.lowercased(), n = words.filter { low.contains($0) }.count
                if n > best?.n ?? 0 { best = (n, s.trimmingCharacters(in: CharacterSet(charactersIn: "-*>\u{2022} \n\t"))) }
                if n == words.count { stop = true }
            }
            if best?.n == words.count { break }
        }
        return best.map { String($0.s.prefix(180)) }
    }
}

/// What a meeting's row says.
enum MeetingLine {
    /// The first sentence that says something: never a date, a place or a blank to fill in.
    static func line(_ summary: String?) -> String {
        guard let summary else { return "No summary yet" }
        let form = #"^(date|time|location|place|attendees|participants|duration|meeting|title|subject|recorded|organizer|host)\s*:"#
        for raw in summary.components(separatedBy: .newlines) {
            if raw.trimmingCharacters(in: .whitespaces).hasPrefix("#") { continue }
            let s = raw.replacingOccurrences(of: #"^[\s>\-*\x{2022}]+"#, with: "", options: .regularExpression).replacingOccurrences(of: "**", with: "").trimmingCharacters(in: .whitespaces)
            if s.split(separator: " ").count < 3 || s.hasSuffix(":") || s.lowercased().contains("[insert") || s.range(of: form, options: [.regularExpression, .caseInsensitive]) != nil { continue }
            // To the end of the first sentence; "1.6.2" isn't one.
            if let r = s.range(of: #"[.!?](?=\s+[A-Z\x{201C}"])"#, options: .regularExpression) { return String(s[..<r.upperBound]) }
            return s
        }
        return ""
    }

    /// "Ravi and Priya", "Ravi, Kim and 3 more".
    static func people(_ m: Meeting, me: String) -> String {
        var all = m.attendees ?? []
        if all.isEmpty { all = (m.voices ?? []).filter(\.isNamed).map(\.label) }
        if all.isEmpty { all = m.laps.flatMap { $0.speakers ?? [] } }
        var seen = Set<String>()
        let names = all.filter { !$0.isEmpty && KnowHow.plain($0) != KnowHow.plain(me) && seen.insert(KnowHow.plain($0)).inserted }.map(MeetingBrief.first)
        if names.count < 3 { return names.joined(separator: " and ") }
        return names.prefix(2).joined(separator: ", ") + " and \(names.count - 2) more"
    }

    /// The user's own that are still to do.
    static func yours(_ m: Meeting) -> Int { (m.actions ?? []).filter { $0.mine == true && !$0.done && !$0.isDismissed && !$0.isMaybe }.count }
}

/// Which meetings the list shows.
enum MeetingFilter: Hashable {
    case all, meetings, given, shelf(MeetingLibrary.Kind, String)

    func title(_ of: String = "All meetings") -> String {
        switch self {
        case .all: return "All meetings"
        case .meetings: return "Meetings only"
        case .given: return "Emails and files"
        case .shelf(_, let n): return n
        }
    }
}

/// A month's days for the calendar, blanks first.
enum MonthGrid {
    static func days(_ month: Date, calendar: Calendar = .current) -> [Date?] {
        guard let one = calendar.dateInterval(of: .month, for: month)?.start, let n = calendar.range(of: .day, in: .month, for: month)?.count else { return [] }
        let blank = (calendar.component(.weekday, from: one) - calendar.firstWeekday + 7) % 7
        return Array(repeating: nil, count: blank) + (0..<n).map { calendar.date(byAdding: .day, value: $0, to: one) }
    }

    /// The day tapped, or the nearest one before it that had a meeting, else the first after.
    static func nearest(_ day: Date, in days: [Date]) -> Date? { days.filter { $0 <= day }.max() ?? days.min() }
}

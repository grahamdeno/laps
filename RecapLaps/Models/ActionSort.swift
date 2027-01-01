import Foundation

/// Action items: when each is due, which group it shows in, and the sorting the user's choices teach. Pure, on the
/// device, no Claude call. From 0.8.3.
enum ActionDue {
    enum Bucket: Int, CaseIterable, Comparable {
        case overdue, today, tomorrow, thisWeek, later, none
        static func < (a: Bucket, b: Bucket) -> Bool { a.rawValue < b.rawValue }
        var heading: String {
            switch self {
            case .overdue: return "OVERDUE"
            case .today: return "TODAY"
            case .tomorrow: return "TOMORROW"
            case .thisWeek: return "THIS WEEK"
            case .later: return "LATER"
            case .none: return "NO DATE"
            }
        }
    }

    private static let months = ["jan": 1, "feb": 2, "mar": 3, "apr": 4, "may": 5, "jun": 6, "jul": 7, "aug": 8,
                                 "sep": 9, "sept": 9, "oct": 10, "nov": 11, "dec": 12]
    private static let weekdays = ["sunday": 1, "monday": 2, "tuesday": 3, "wednesday": 4, "thursday": 5,
                                   "friday": 6, "saturday": 7, "sun": 1, "mon": 2, "tue": 3, "tues": 3, "wed": 4,
                                   "thu": 5, "thur": 5, "thurs": 5, "fri": 6, "sat": 7]

    /// The day an item is due, from the meeting's words ("Monday afternoon (Dec 28)", "before Jan 5", "Friday",
    /// "tomorrow", "end of the week"), counted from the meeting's date. Vague words ("after the draft") give nil.
    static func date(from words: String?, meetingDate: Date, calendar: Calendar = .current) -> Date? {
        guard let words, !words.isEmpty else { return nil }
        return kept.value(Asked(words: words, at: meetingDate, zone: calendar.timeZone, kind: calendar.identifier)) { workOut(words, meetingDate: meetingDate, calendar: calendar) }
    }

    /// Words the user types count from today, not from the day of the meeting (0.38): "next week" typed in January isn't a week in December.
    /// Words that mean the same day either way stay as they are.
    static func typed(_ words: String, now: Date = Date(), meetingDate: Date, calendar: Calendar = .current) -> String {
        let w = words.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let day = date(from: w, meetingDate: now, calendar: calendar), date(from: w, meetingDate: meetingDate, calendar: calendar) != day else { return w }
        let c = calendar.dateComponents([.month, .day], from: day)
        return "\(["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"][(c.month ?? 1) - 1]) \(c.day ?? 1)"
    }

    private struct Asked: Hashable { let words: String, at: Date, zone: TimeZone, kind: Calendar.Identifier }
    private static let kept = Kept<Asked, Date?>()

    private static func workOut(_ words: String, meetingDate: Date, calendar: Calendar) -> Date? {
        let w = words.lowercased()
        let start = calendar.startOfDay(for: meetingDate)
        let tokens = w.replacingOccurrences(of: "[^a-z0-9 ]", with: " ", options: .regularExpression)
            .split(separator: " ").map(String.init)
        // An explicit month and day wins: "Dec 28", "28 Dec", "January 5".
        for (i, t) in tokens.enumerated() {
            guard let month = months[String(t.prefix(4))] ?? months[String(t.prefix(3))] else { continue }
            let nums = [i + 1 < tokens.count ? tokens[i + 1] : "", i > 0 ? tokens[i - 1] : ""]
                .compactMap { Int($0.filter(\.isNumber)) }.filter { (1...31).contains($0) }
            guard let day = nums.first else { continue }
            var c = calendar.dateComponents([.year], from: start)
            c.month = month; c.day = day
            guard var d = calendar.date(from: c) else { continue }
            // A date well before the meeting means next year ("Jan 5" said in December).
            if d < calendar.date(byAdding: .day, value: -30, to: start)! { d = calendar.date(byAdding: .year, value: 1, to: d)! }
            // And one just gone when the year turned is last year's ("Dec 28" said on January 2; 0.76).
            else if let was = calendar.date(byAdding: .year, value: -1, to: d), was >= calendar.date(byAdding: .day, value: -30, to: start)! { d = was }
            return d
        }
        // Before "today" (0.38): "next week if not solved today" is due next week.
        if w.contains("next week") {
            // The week after this one: the day named in it, else its Friday. "Next week" means by the end of it, not first thing Monday.
            let monday = next(weekday: 2, from: start, calendar: calendar)
            let first = monday == start ? calendar.date(byAdding: .day, value: 7, to: monday)! : monday
            let day = tokens.compactMap { weekdays[$0] }.first ?? 6
            return calendar.date(byAdding: .day, value: day == 1 ? 6 : day - 2, to: first)
        }
        if tokens.contains("today") || w.contains("end of day") || w.contains("eod") { return start }
        if tokens.contains("tomorrow") { return calendar.date(byAdding: .day, value: 1, to: start) }
        if w.contains("end of the week") || w.contains("end of week") || w.contains("this week") {
            return next(weekday: 6, from: start, calendar: calendar)
        }
        for t in tokens { if let wd = weekdays[t] { return next(weekday: wd, from: start, calendar: calendar) } }
        return nil
    }

    private static func next(weekday: Int, from start: Date, calendar: Calendar) -> Date {
        let today = calendar.component(.weekday, from: start)
        let ahead = (weekday - today + 7) % 7
        return calendar.date(byAdding: .day, value: ahead, to: start)!
    }

    static func bucket(_ due: Date?, now: Date = Date(), calendar: Calendar = .current) -> Bucket {
        guard let due else { return .none }
        let today = calendar.startOfDay(for: now)
        let d = calendar.startOfDay(for: due)
        let days = calendar.dateComponents([.day], from: today, to: d).day ?? 0
        switch days {
        case ..<0: return .overdue
        case 0: return .today
        case 1: return .tomorrow
        case 2...6: return .thisWeek
        default: return .later
        }
    }

    /// The badge: words always, so colour is never the only signal.
    static func badge(_ due: Date?, now: Date = Date(), calendar: Calendar = .current) -> String {
        guard let due else { return "No date" }
        switch bucket(due, now: now, calendar: calendar) {
        case .overdue: return "Overdue · " + due.formatted(.dateTime.month(.abbreviated).day())
        case .today: return "Today"
        case .tomorrow: return "Tomorrow"
        case .thisWeek: return due.formatted(.dateTime.weekday(.abbreviated))
        case .later: return due.formatted(.dateTime.month(.abbreviated).day())
        case .none: return "No date"
        }
    }
}

/// What the user's "not an action" choices teach: similar items are shown under Maybe. Claude still lists
/// everything; this only sorts (learning must never make the app miss actions). Device-only.
enum ActionLearning {
    private static let key = "notActionExamples"

    static var examples: [String] {
        get { UserDefaults.standard.stringArray(forKey: key) ?? [] }
        set { UserDefaults.standard.set(Array(newValue.suffix(50)), forKey: key); version += 1 }
    }
    /// Goes up when the lessons change, so what was sorted by them is sorted again (0.32).
    nonisolated(unsafe) private(set) static var version = 0

    static func learn(notAnAction text: String) { examples = (examples + [text]) }

    /// Forget lessons like this one: the user said a Maybe like it was real.
    @discardableResult
    static func unlearn(like text: String) -> Int {
        let before = examples.count
        examples = examples.filter { similarity($0, text) < threshold }
        return before - examples.count
    }

    static func remove(_ text: String) { examples = examples.filter { $0 != text } }

    static let threshold = 0.5

    /// True when an item looks like something the user said wasn't an action.
    static func looksLikeNotAction(_ text: String, examples: [String] = ActionLearning.examples) -> Bool {
        examples.contains { similarity($0, text) >= threshold }
    }

    private static let wordsKept = Kept<String, Set<String>>(most: 5_000)
    /// The words of a text that say something: over three letters, lower case.
    static func longWords(_ s: String) -> Set<String> {
        wordsKept.value(s) { Set(s.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init).filter { $0.count > 3 }) }
    }

    /// Shared words over all words, ignoring short ones.
    static func similarity(_ a: String, _ b: String) -> Double {
        let x = longWords(a), y = longWords(b)
        guard !x.isEmpty, !y.isEmpty else { return 0 }
        return Double(x.intersection(y).count) / Double(x.union(y).count)
    }

    /// Where an open item shows: Actions or Maybe.
    static func showsAsMaybe(_ item: ActionItem, examples: [String] = ActionLearning.examples) -> Bool {
        if item.kind == "action" { return false } // the user moved it to Actions
        return item.isMaybe || looksLikeNotAction(item.text, examples: examples)
    }
}

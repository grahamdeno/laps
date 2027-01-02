import Foundation

// Every page says the next move (0.84, drawings 113 to 124, approved by the product owner 2027-01-01): where it stands, what to do next, how that's known. Everything else is under Show details or a question away.

/// The top of a page. Put together from what's kept, each time the page is drawn; nothing in it is saved.
@MainActor
struct PageMove {
    struct Act: Identifiable {
        let title: String
        let go: () -> Void
        nonisolated var id: String { title }
        init(_ title: String, _ go: @escaping () -> Void) { self.title = title; self.go = go }
    }
    /// One line in a list: words, what's under them, and at most one button or one place to go.
    struct Line: Identifiable {
        let id: String
        var title: String
        /// What it said before, crossed out in front of `title`'s new words.
        var was = ""
        var now = ""
        var detail = ""
        var warn = false
        var act: Act? = nil
        var open: (() -> Void)? = nil
        init(_ title: String, _ detail: String = "", was: String = "", now: String = "", warn: Bool = false, id: String? = nil, act: Act? = nil, open: (() -> Void)? = nil) {
            self.id = id ?? title + "|" + detail; self.title = title; self.detail = detail; self.was = was; self.now = now; self.warn = warn; self.act = act; self.open = open
        }
    }
    struct Part: Identifiable {
        let title: String
        var lines: [Line]
        nonisolated var id: String { title }
    }
    struct Said { var words: String; var by: String; var open: (() -> Void)? = nil }
    struct Standing { var words: String; var level: Level; enum Level { case fine, warn, unknown } }

    var standing: Standing? = nil
    var head = ""
    /// Where it stands, in one or two sentences.
    var stand = ""
    var said: Said? = nil
    /// Before the button: what it rests on.
    var parts: [Part] = []
    /// Words ready for someone, and the one thing to do.
    var draft = ""
    var main: Act? = nil
    var small: [Act] = []
    /// A question only the user can answer: no answer is highlighted, so the page doesn't push.
    var ask = ""
    var answers: [Act] = []
    /// After the button.
    var after: [Part] = []

    /// A part with nothing in it is left out.
    var shown: [Part] { parts.filter { !$0.lines.isEmpty } }
    var shownAfter: [Part] { after.filter { !$0.lines.isEmpty } }
}

/// The words on those pages. Worked out on the device.
enum MoveWords {
    /// "today at 2:00 PM", "tomorrow at 10:00 AM", "Monday at 10:00 AM".
    static func when(_ d: Date, now: Date, calendar: Calendar = .current) -> String { "\(day(d, now: now, calendar: calendar)) at \(d.clock)" }

    static func day(_ d: Date, now: Date, calendar: Calendar = .current) -> String {
        let n = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: d)).day ?? 0
        if n == 0 { return "today" }
        if n == 1 { return "tomorrow" }
        if n > 1, n < 7 { return d.formatted(.dateTime.weekday(.wide)) }
        return d.formatted(.dateTime.month(.wide).day())
    }

    /// "Ask Ravi on Monday", "Ask Ravi at 2:00 PM" today, "Ask Ravi tomorrow".
    static func askButton(_ first: String, _ start: Date, now: Date, calendar: Calendar = .current) -> String {
        let d = day(start, now: now, calendar: calendar)
        if d == "today" { return "Ask \(first) at \(start.clock)" }
        return d == "tomorrow" ? "Ask \(first) tomorrow" : "Ask \(first) on \(d)"
    }

    /// "19 days away", "tomorrow", "today", "3 days ago".
    static func away(_ d: Date, now: Date, calendar: Calendar = .current) -> String {
        let n = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: d)).day ?? 0
        switch n {
        case 0: return "Today"
        case 1: return "Tomorrow"
        case -1: return "Yesterday"
        case ..<0: return "\(-n) days ago"
        default: return "\(n) days away"
        }
    }

    /// How long ago, in whole words: "today", "yesterday", "5 days ago", "3 weeks ago".
    static func ago(_ d: Date, now: Date, calendar: Calendar = .current) -> String {
        let n = max(0, calendar.dateComponents([.day], from: calendar.startOfDay(for: d), to: calendar.startOfDay(for: now)).day ?? 0)
        if n == 0 { return "today" }
        if n == 1 { return "yesterday" }
        return n < 21 ? "\(n) days ago" : "\(n / 7) weeks ago"
    }

    static func list(_ names: [String]) -> String { names.formatted(.list(type: .and).locale(Locale(identifier: "en_US"))) }

    /// "The cutover waits on it." Nothing waits: nothing said.
    static func holds(_ titles: [String]) -> String {
        guard !titles.isEmpty else { return "" }
        return "\(list(Array(titles.prefix(2)))) \(titles.count == 1 ? "waits" : "wait") on it."
    }

    enum Hold: Equatable {
        /// What's against it, in plain words.
        case trouble([String])
        case fine
        /// The user said so, and nothing has happened since.
        case yourWord(Date)
        case cantTell
    }

    /// Will a date hold? Only from what the app has: what it waits on, serious risks against it, and the user's own word. Never a guess.
    /// `newest`: when anything about it was last heard. The user's word stands until something newer.
    static func hold(late: [String], open: [String], risks: [String], yourWord: Date?, newest: Date, anything: Bool) -> Hold {
        let against = late.map { "\($0) is late" } + risks
        if let w = yourWord, newest <= w { return .yourWord(w) }
        if !against.isEmpty { return .trouble(against) }
        return anything && open.isEmpty ? .fine : .cantTell
    }

    /// Two weeks without a word is quiet.
    static func isQuiet(_ last: Date, now: Date) -> Bool { now.timeIntervalSince(last) >= 14 * 86_400 }
}

import Foundation

/// How Jonas speaks up (0.62, approved 2026-12-30): what kind of news it is, in the same few words everywhere. Worked out on the device from what's already kept; nothing new is stored.
enum News: Equatable {
    case datePassed, comingUp, promise, readyToSend, someoneToTell, nobodyHas, quiet, decide, ask, disagree, look

    /// Where Jonas's work on it stands: a clock while it waits on time or a person, a question when the user has to say, a tick when it's ready, an empty ring when nothing is started.
    enum Mark: Equatable { case clock, question, ready, open }

    var words: String {
        switch self {
        case .datePassed: return "A date passed"
        case .comingUp: return "This is coming up"
        case .promise: return "You said you\u{2019}d do this"
        case .readyToSend: return "Ready to send"
        case .someoneToTell: return "Someone needs to know"
        case .nobodyHas: return "Nobody has this"
        case .quiet: return "Gone quiet"
        case .decide: return "You need to decide"
        case .ask: return "Nobody has answered this"
        case .disagree: return "Your Jira list disagrees"
        case .look: return "This needs a look"
        }
    }
    var mark: Mark {
        switch self {
        case .datePassed, .comingUp, .quiet: return .clock
        case .readyToSend: return .ready
        case .promise: return .open
        default: return .question
        }
    }

    /// What's known about the one thing a matter is named for.
    struct Facts: Equatable {
        var kind = ""
        var mine = false
        /// Somebody has it.
        var held = true
        var due: Date?
        /// It isn't certain: no message is offered as if it were.
        var doubt = false
        /// Decided already: someone still has to hear.
        var settled = false
        var words = false
        var choices = false
    }

    static func of(_ f: Facts, now: Date, calendar: Calendar = .current) -> News {
        if f.settled { return f.words ? .someoneToTell : .look }
        let today = calendar.startOfDay(for: now), day = f.due.map { calendar.startOfDay(for: $0) }
        let late = day.map { $0 < today } ?? false, soon = day.map { $0 >= today && $0 <= today.addingTimeInterval(3 * 86_400) } ?? false
        switch f.kind {
        case "date": return late ? .datePassed : f.choices ? .decide : soon ? .comingUp : f.words ? .someoneToTell : .look
        case "action":
            if f.mine { return f.words && !f.doubt ? .readyToSend : .promise }
            if !f.held { return .nobodyHas }
            return f.choices ? .decide : late ? .quiet : f.words ? .someoneToTell : .look
        case "risk": return !f.held ? .nobodyHas : f.choices ? .decide : f.words ? .someoneToTell : .look
        case "question": return f.choices ? .decide : .ask
        case "ticket": return f.choices ? .disagree : .look
        default: return f.choices ? .decide : f.words ? .readyToSend : .look
        }
    }
}

/// The names of people in a sentence, so they can stand out (0.62).
enum NameMarks {
    /// First names that are also ordinary words or months: marked only with the last name.
    static let words: Set<String> = ["april", "may", "june", "august", "will", "mark", "grace", "hope", "faith", "joy", "rose", "bill", "art", "jack", "drew", "chase", "grant", "rich", "summer", "autumn", "dawn", "page", "major", "frank", "chance", "chip", "guy", "ray", "sunny", "skip", "pat", "rob", "sue", "miles", "max", "dean", "lane", "wade", "reed", "cliff", "dale", "glen", "heath", "ivy", "olive", "pearl", "ruby", "daisy", "violet", "victor", "star", "angel", "christian", "earnest", "gene", "gale", "penny", "robin", "sandy", "stone", "ward", "wells", "west"]

    /// Nil when nobody is known. Names are matched whole and as written, longest first.
    static func pattern(_ people: [String]) -> NSRegularExpression? {
        var all = Set<String>()
        for p in people.map({ $0.trimmingCharacters(in: .whitespacesAndNewlines) }) where p.count > 1 && p.first?.isLetter == true {
            // "The vendor" and "data team" aren't people's names.
            guard p.first?.isUppercase == true, !p.lowercased().hasPrefix("the ") else { continue }
            all.insert(p)
            guard let first = p.split(separator: " ").first.map(String.init), first.count > 1, !words.contains(first.lowercased()) else { continue }
            if p.contains(" ") { all.insert(first) }
        }
        let list = all.filter { !words.contains($0.lowercased()) }.sorted { ($0.count, $0) > ($1.count, $1) }
        guard !list.isEmpty else { return nil }
        return try? NSRegularExpression(pattern: "(?<![\\p{L}\\p{N}])(?:" + list.map(NSRegularExpression.escapedPattern(for:)).joined(separator: "|") + ")(?![\\p{L}\\p{N}])")
    }

    static func ranges(_ text: String, _ pattern: NSRegularExpression?) -> [Range<String.Index>] {
        guard let pattern, !text.isEmpty else { return [] }
        return pattern.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { Range($0.range, in: text) }
    }
}

/// The line under the day's name.
enum NeedLine {
    static func words(_ n: Int, at: Date?, now: Date) -> String {
        let need = n == 0 ? "" : n == 1 ? "1 needs you. " : "\(n) need you. "
        guard let at else { return need.trimmingCharacters(in: .whitespaces) }
        return need + "Worked out \(Calendar.current.isDate(at, inSameDayAs: now) ? "" : TodayTalk.near(at, now) + " ")\(at.clock)"
    }
}

/// Everything behind the one thing on top.
enum UnderWay { static func link(_ n: Int, due: Int) -> String { n == 0 ? "Under way" : "Under way, \(n)" + (due > 0 ? ", \(due) due today" : "") } }

/// Whether a matter's line can stand without its title: it names the thing.
enum NewsLine {
    static func stands(_ m: Matter) -> Bool {
        // "It was due Monday" says nothing without the name before it, whatever words come later (0.64).
        let start = m.line.split(separator: " ").first.map { $0.lowercased() } ?? ""
        guard !["it", "it\u{2019}s", "it's", "this", "they", "nobody"].contains(start) else { return false }
        return !GapMatch.words(m.title).isDisjoint(with: GapMatch.words(m.line))
    }
}

/// The finish line (0.62): when nothing needs the user, it says so, and until when.
enum FinishLine {
    static func title(until next: Date?) -> String { next.map { "You\u{2019}re clear until \($0.clock)." } ?? "Nothing needs you." }
    /// `settled`: what the user dealt with today. `waiting`: people asked who haven't answered, by first name.
    static func line(settled: Int, waiting: [String]) -> String {
        var p: [String] = []
        if settled > 0 { p.append("You settled \(settled) \(settled == 1 ? "thing" : "things") today.") }
        if !waiting.isEmpty { p.append("Still waiting on " + NextStep.list(Array(waiting.prefix(3))) + (waiting.count > 3 ? " and \(waiting.count - 3) more" : "") + ".") }
        return p.isEmpty ? "I\u{2019}ll bring up anything that changes." : p.joined(separator: " ")
    }
}

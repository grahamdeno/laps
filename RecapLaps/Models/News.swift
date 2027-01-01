import Foundation

/// How Jonas speaks up (0.62, approved 2026-12-30): what kind of news it is, in the same few words everywhere. Worked out on the device from what's already kept; nothing new is stored.
enum News: Equatable {
    case datePassed, comingUp, promise, readyToSend, someoneToTell, nobodyHas, quiet, decide, ask, answer, disagree, look

    /// Where Jonas's work on it stands: a clock while it waits on time or a person, a question when the user has to say, a tick when it's ready, an empty ring when nothing is started.
    enum Mark: Equatable { case clock, question, ready, open }

    var words: String {
        switch self {
        case .datePassed: return "A date passed"
        case .comingUp: return "This is coming up"
        case .promise: return "You said you\u{2019}d do this"
        case .readyToSend: return "Ready to send"
        case .someoneToTell: return "Someone needs to know"
        case .nobodyHas: return "No owner heard yet"
        case .quiet: return "Gone quiet"
        case .decide: return "You need to decide"
        case .ask: return "Nobody has answered this"
        case .answer: return "You need an answer"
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
        /// It's something to find out, not to do or say.
        var asks = false
    }

    static func of(_ f: Facts, now: Date, calendar: Calendar = .current) -> News {
        if f.settled { return f.words ? .readyToSend : .look }
        if f.asks { return .answer }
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
    /// `whole`: what people go by, matched only as it is: "LTC" alone is nobody.
    static func pattern(_ people: [String], whole: [String] = []) -> NSRegularExpression? {
        var all = Set(whole)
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
    /// `due`: how many of them are due today or late. `stopped`: nothing is left to do tonight, and the rest keep until morning.
    static func words(_ n: Int, due: Int = 0, stopped: Bool = false, at: Date?, updated: Bool = false, now: Date) -> String {
        let need = n == 0 ? "" : stopped ? "\(n) more can wait. " : (n == 1 ? "1 needs you" : "\(n) need you") + (due == 0 ? "" : due == n ? ", due now" : ", \(due) of them due") + ". "
        guard let at else { return need.trimmingCharacters(in: .whitespaces) }
        return need + (updated ? "Updated " : "Worked out ") + "\(Calendar.current.isDate(at, inSameDayAs: now) ? "" : TodayTalk.near(at, now) + " ")\(at.clock)"
    }
}

/// "Tell Dana the firewall request is approved": the news itself, from the words already written, not only who and which project (0.68).
enum TellNews {
    static let asks = ["find out", "learn when", "learn whether", "work out when", "work out whether"]
    private static let openers: Set<String> = ["the", "a", "an", "we", "we're", "we've", "we'll", "you", "you're", "your", "our", "it", "it's", "this", "that", "that's", "these", "those", "there", "there's", "here", "here's", "they", "they're", "he", "he's", "she", "she's", "both", "all", "no", "nobody", "nothing", "please"]
    /// A matter that's a question to somebody.
    static func isQuestion(_ title: String) -> Bool { let t = title.lowercased(); return t.hasSuffix("?") || asks.contains { t.hasPrefix($0) } }

    static func line(_ words: String, who: String, short: String) -> String {
        var t = words.trimmingCharacters(in: .whitespacesAndNewlines)
        // "Hi Dana," and "Dana," in front of what's said.
        let first = NSRegularExpression.escapedPattern(for: MeetingBrief.first(who))
        t = t.replacingOccurrences(of: #"^(hi|hello|hey|good (morning|afternoon))?[\s,]*("# + first + #")?\s*[,:.!-]+\s*"#, with: "", options: [.regularExpression, .caseInsensitive])
        // The first sentence; "March 9. The rest" ends there, "2.4.1" doesn't.
        var said = t
        if let r = t.range(of: #"[.!?](\s|$)"#, options: .regularExpression) { said = String(t[..<t.index(after: r.lowerBound)]) }
        guard !said.isEmpty else { return "Tell \(short)" }
        if said.hasSuffix("?") { return "Ask \(short): \(said.prefix(1).uppercased() + said.dropFirst())" }
        said = said.trimmingCharacters(in: CharacterSet(charactersIn: ".! "))
        // The first word stays as written unless it's an everyday one: it's often a project's or a person's name.
        let opener = said.split(separator: " ").first.map { $0.lowercased().replacingOccurrences(of: "\u{2019}", with: "'") } ?? ""
        return "Tell \(short): \(openers.contains(opener) ? Tell.lower(said) : said)"
    }
}

/// What's due, before the user stops.
enum DueLine {
    static func words(late: Int, today: Int) -> String {
        func n(_ k: Int) -> String { k == 1 ? "One thing" : k == 2 ? "Two things" : k == 3 ? "Three things" : "\(k) things" }
        switch (late, today) {
        case (0, 0): return ""
        case (0, _): return "\(n(today)) \(today == 1 ? "is" : "are") due today."
        case (_, 0): return "\(n(late)) \(late == 1 ? "is" : "are") late."
        default: return "\(n(late)) \(late == 1 ? "is" : "are") late and \(today == 1 ? "one is" : "\(today) are") due today."
        }
    }
}

/// Everything behind the one thing on top.
enum UnderWay { static func link(_ n: Int, due: Int) -> String { n == 0 ? "Also needs you" : "Also needs you, \(n)" + (due > 0 ? ", \(due) due today" : "") } }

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

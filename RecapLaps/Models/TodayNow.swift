import Foundation

// Today after the argument (0.54, drawing 45, approved 2026-12-29): one matter with the real next step on its button, the next meeting, and one line for whoever asks. These are the rules, worked out on the device.

/// What the button beside a matter really does. Saving a date is never called progress when someone has to hear about it.
enum NextMove: Equatable {
    /// Someone in a meeting still to come today would know: it goes on that meeting's questions.
    case askAt(who: String, title: String, start: Date, question: String)
    /// The words are written, for someone the app knows.
    case write(Matter.Say)
    /// Words for a group, or someone it doesn't know: read and copy them.
    case read(Matter.Say)
    /// Takes a date or a person; `tell` still has to hear about it.
    case choose(Matter.Choice, tell: String?)
    case jira(Matter.Choice)
    case done, help, answer, finish
    case ask(who: String, question: String, project: String)
    /// Someone else's, late or gone quiet: how it's going, written on the device (0.62).
    case nudge(who: String, text: String, project: String, due: Date?)

    /// The best first, at most three. Everything else it can do is behind Why.
    /// `left`: who still has to hear. `mine`: it's named for an open action of the user's. `meeting`: one today where someone who'd know is coming.
    static func moves(_ m: Matter, left: [Matter.Say], settled: Bool, mine: Bool, knows: (String) -> Bool, meeting: (title: String, start: Date)?) -> [NextMove] {
        func tell(_ s: Matter.Say) -> NextMove { knows(s.who) ? .write(s) : .read(s) }
        if settled { return left.first.map { [tell($0)] } ?? [.finish] }
        var out: [NextMove] = []
        let question = m.unknown.isEmpty ? m.ref("question")?.id ?? "" : m.unknown
        if let meeting, !m.askWho.isEmpty, !question.isEmpty { out.append(.askAt(who: m.askWho, title: meeting.title, start: meeting.start, question: question)) }
        if let c = m.best {
            let moves: NextMove = c.date.isEmpty && c.who.isEmpty ? .jira(c) : .choose(c, tell: left.first?.who)
            // Words that hold the new date can't go before it's chosen.
            if let s = left.first, !s.words.contains("{date}"), c.who.isEmpty { out += [tell(s), moves] } else { out.append(moves) }
        } else if mine {
            if let s = left.first { out += [tell(s), .done] } else { out += [.done, .help] }
        } else if let q = m.ref("question") {
            if !m.askWho.isEmpty, meeting == nil { out.append(.ask(who: m.askWho, question: q.id, project: q.project)) }
            out.append(.answer)
        } else if let s = left.first { out += [tell(s), .finish] } else { out.append(.finish) }
        // It isn't certain yet: ask who'd know before a message says it as if it were (0.62).
        if !m.unknown.isEmpty, !m.askWho.isEmpty, meeting == nil, let s = out.first?.sent, KnowHow.plain(s.who) != KnowHow.plain(m.askWho) { out.insert(.ask(who: m.askWho, question: m.unknown, project: m.project), at: 0) }
        return Array(out.prefix(3))
    }

    /// The headline when someone has to be asked before the message goes (0.78): it names who the button writes to. Nil: the thing's own title. Before, "Tell James…" stood over "Open message to Roc".
    static func askFirst(_ moves: [NextMove]) -> String? {
        guard moves.count > 1 else { return nil }
        // A date or an owner can't be chosen well before the answer, either.
        let to: String
        if let s = moves[1].sent { to = s.who } else if case .choose = moves[1] { to = "" } else { return nil }
        switch moves[0] {
        case .ask(let who, let q, _) where KnowHow.plain(who) != KnowHow.plain(to): return "Ask \(MeetingBrief.first(who)): \(q)"
        case .askAt(let who, _, let start, let q) where KnowHow.plain(who) != KnowHow.plain(to): return "Ask \(MeetingBrief.first(who)) at \(start.clock): \(q)"
        default: return nil
        }
    }

    /// Words ready for someone.
    var sent: Matter.Say? { switch self { case .write(let s), .read(let s): return s; default: return nil } }

    /// What Jonas has started on it, said plainly. Nothing started is said too (0.62).
    var started: String {
        switch self {
        case .askAt(let who, let title, let start, _): return "\(MeetingBrief.first(who)) will be in \(title) at \(start.clock), so I\u{2019}d ask then."
        case .write(let s): return "I\u{2019}ve drafted a note to \(MeetingBrief.first(s.who))."
        case .read: return "I\u{2019}ve written the words."
        case .ask(let who, _, _): return "I\u{2019}ve written the question to \(MeetingBrief.first(who))."
        case .nudge(let who, _, _, _): return "I\u{2019}ve drafted a note to \(MeetingBrief.first(who)) to ask."
        case .choose(let c, _), .jira(let c): return "I\u{2019}d pick \(c.label). \(c.why)".trimmingCharacters(in: .whitespaces)
        case .done, .help: return "I haven\u{2019}t started this one. I can help."
        case .answer: return "Nobody I\u{2019}ve heard knows, so I haven\u{2019}t started."
        case .finish: return "There\u{2019}s nothing for me to write here."
        }
    }

    /// The words themselves, to read before anything opens. `date`: the one decided on.
    func draft(_ date: Date?) -> String? {
        switch self {
        case .write(let s), .read(let s): return Matter.words(s.words, date: date)
        case .ask(let who, let q, let p): return Tell.question(q, who: who, project: p.isEmpty ? nil : p).words
        case .nudge(let who, let text, let p, let due): return Tell.status(text, who: who, project: p, due: due).words
        default: return nil
        }
    }

    /// On the wide button.
    var button: String {
        switch self {
        case .write(let s): return "Open message to \(MeetingBrief.first(s.who))"
        case .ask(let who, _, _), .nudge(let who, _, _, _): return "Open message to \(MeetingBrief.first(who))"
        default: return words
        }
    }

    var words: String {
        switch self {
        case .askAt(let who, _, let start, _): return "Ask \(MeetingBrief.first(who)) at \(start.clock)"
        case .write(let s): return "Write to \(MeetingBrief.first(s.who))"
        case .read: return "Read the message"
        case .choose(let c, let tell):
            let what = c.date.isEmpty ? "Give it to \(MeetingBrief.first(c.who))" : "Use \(c.label)"
            guard let tell, !c.date.isEmpty else { return what }
            return "\(what), then tell \(tell == "Leaders" ? "leaders" : MeetingBrief.first(tell))"
        case .jira: return "Add to my Jira list"
        case .done: return "It\u{2019}s done"
        case .help: return "Help me with it"
        case .answer: return "I know it"
        case .finish: return "Mark handled"
        case .ask(let who, _, _), .nudge(let who, _, _, _): return "Ask \(MeetingBrief.first(who))"
        }
    }
}

/// The evening's quick checks: only what can be answered now with Yes or Not yet, chosen once a day and never refilled.
enum EveningCheck {
    static let most = 3
    private static let starts: Set<String> = ["did", "is", "are", "was", "were", "has", "have", "do", "does"]

    /// `ahead`: names of meetings still to come. `had`: those already held today. "Did CCB prep give a date?" isn't asked the day before CCB prep.
    static func fits(_ check: String, ahead: [String], had: [String]) -> Bool {
        let q = check.trimmingCharacters(in: .whitespacesAndNewlines)
        guard q.hasSuffix("?"), let first = q.split(separator: " ").first.map({ $0.lowercased() }), starts.contains(first) else { return false }
        let said = GapMatch.words(q), held = Set(had.map(MeetingLibrary.key))
        return !ahead.contains { t in
            let w = GapMatch.words(t)
            return !w.isEmpty && w.isSubset(of: said) && !held.contains(MeetingLibrary.key(t))
        }
    }

    /// The day's checks. The first time there are any they're kept on this device; answered ones aren't replaced.
    static func chosen(_ day: String, from ids: [String], keep: UserDefaults = .standard) -> [String] {
        let was = keep.stringArray(forKey: "eveningChecks") ?? []
        if was.first == day { return Array(was.dropFirst()) }
        let new = Array(ids.prefix(most))
        if !new.isEmpty { keep.set([day] + new, forKey: "eveningChecks") }
        return new
    }
}

/// The evening's first words. "You can stop" only when nothing known is due before the next working hours.
enum StopLine {
    /// `late`: how many of them were due before today; `was`: the day the only one was due, when it's late.
    static func words(due: [String], late: Int = 0, was: String? = nil, reportDue: Bool, tonight: (title: String, at: String)?, first: String?) -> (title: String, line: String) {
        if let t = tonight { return ("Before you stop", "\(t.title) is at \(t.at).") }
        if due.count == 1 { return ("Before you stop", "\(was.map { "This was due \($0)" } ?? "This is due today"): \(MeetingBrief.ended(Tell.lower(due[0])))") }
        if due.count > 1 { return ("Before you stop", late == due.count ? "\(due.count) things of yours are late." : late > 0 ? "\(due.count) things of yours are due, \(late) of them late." : "\(due.count) things of yours are due today.") }
        if reportDue { return ("Before you stop", "Your report is due.") }
        return ("You can stop", "Nothing I know of is due before \(first ?? "tomorrow morning").")
    }
}

/// The likely days for something to move to: tomorrow, the start of next week, a week on.
enum NewDays {
    static func list(_ now: Date, calendar: Calendar = .current) -> [Date] {
        let next = BackPlan.workday(now, 1, calendar)
        var monday = calendar.startOfDay(for: now)
        repeat { monday = calendar.date(byAdding: .day, value: 1, to: monday) ?? monday.addingTimeInterval(86_400) } while calendar.component(.weekday, from: monday) != 2
        var out = [next]
        for d in [monday, BackPlan.workday(now, 5, calendar)] where !out.contains(where: { calendar.isDate($0, inSameDayAs: d) }) { out.append(d) }
        return out
    }
}

/// One line that's true to say when someone asks how things stand.
enum StandLine {
    /// `about`: the project the page's matter is on, so the two never disagree.
    static func words(_ list: [(project: String, state: String)], about: String?, unknown: Int) -> String {
        // Two that stand the same are one sentence.
        var parts = list.count > 1 && list[0].state == list[1].state ? ["\(list[0].project) and \(list[1].project) are \(list[0].state)."] : list.prefix(2).map { "\($0.project) is \($0.state)." }
        if list.count > 2 { parts.append(list.count == 3 ? "1 more needs care." : "\(list.count - 2) more need care.") }
        if let a = about, !a.isEmpty, !list.contains(where: { MeetingLibrary.key($0.project) == MeetingLibrary.key(a) }), parts.count < 3 { parts.append("\(a) has something open.") }
        if parts.isEmpty { parts.append("Nothing you follow is marked late or at risk.") }
        if unknown > 0, parts.count < 3 { parts.append(unknown == 1 ? "1 has no status yet." : "\(unknown) have no status yet.") }
        return parts.joined(separator: " ")
    }
}

/// The last line of the page: what's waiting behind it, said plainly, with anything due today never hidden.
enum MoreLine {
    static func title(_ n: Int, due: Int) -> String { n == 0 ? "Everything else" : "\(n) more, " + (due == 0 ? "none due today" : due == n && n == 1 ? "due today" : "\(due) due today") }
    static func under(answers: Int, ready: Int, unrecorded: String?) -> String {
        var p: [String] = []
        if answers > 0 { p.append(answers == 1 ? "1 answer from a meeting" : "\(answers) answers from meetings") }
        if ready > 0 { p.append("\(ready) ready for you") }
        if let u = unrecorded { p.append("\(u) wasn\u{2019}t recorded") }
        return p.joined(separator: ", ")
    }
}

/// How Today is doing, in counts kept on the user's devices (approved 2026-12-29). No names, no words, nothing sent.
enum TodayUse: String, CaseIterable {
    case opened = "today:opened", acted = "today:acted", putOff = "today:putoff", evening = "today:evening", evenings = "today:evenings", wrong = "today:wrong", offered = "today:offered", asked = "today:asked", more = "today:more"

    struct Line: Equatable { var title: String; var now: String; var aim: String; var good: Bool? }
    static func lines(_ n: (TodayUse) -> Int) -> [Line] {
        func share(_ a: Int, _ b: Int) -> Int? { b == 0 ? nil : Int((Double(a) / Double(b) * 100).rounded()) }
        func line(_ t: String, _ a: Int, _ b: Int, _ aim: String, _ ok: (Int) -> Bool) -> Line {
            let s = share(a, b)
            return Line(title: t, now: s.map { "\($0)%, \(a) of \(b)" } ?? "Nothing yet", aim: aim, good: s.map(ok))
        }
        let took = n(.acted) + n(.putOff)
        return [line("You acted on the first thing", n(.acted), took, "Aim: 60% or more", { $0 >= 60 }),
                line("Evenings you finished", n(.evening), n(.evenings), "Aim: 4 of 5", { $0 >= 80 }),
                line("You asked what he suggested", n(.asked), n(.offered), "Aim: half or more", { $0 >= 50 }),
                line("It was wrong, or you couldn\u{2019}t say", n(.wrong), max(took, n(.wrong)), "Aim: under 1 in 10", { $0 < 10 }),
                line("You had to look for more", n(.more), n(.opened), "Aim: under a third", { $0 < 34 })]
    }
}

import Foundation

/// Telling someone about a change that touches their work (0.31): the words are written here, on the device, and the user sends them. Offered only when a
/// date or an owner changed for someone else.
struct Tell: Equatable, Identifiable {
    var who: String
    var project: String
    var words: String
    var subject: String
    /// Once it's gone to Teams or Mail: a question is marked asked.
    var done: (@MainActor () -> Void)? = nil
    /// The action it's for, so it's kept with it while it's in the user's hands (0.76).
    var about: UUID? = nil
    var id: String { who + words }
    static func == (a: Tell, b: Tell) -> Bool { a.id == b.id && a.project == b.project && a.subject == b.subject }

    /// "Ravi, where are we on the rollback plan? It's due Thursday."
    static func status(_ text: String, who: String, project: String, due: Date?, now: Date = Date()) -> Tell {
        let when = due.map { d in d < Calendar.current.startOfDay(for: now) ? " It was due \(TodayTalk.near(d, now))." : " It's due \(TodayTalk.near(d, now))." } ?? ""
        return Tell(who: who, project: project, words: "\(MeetingBrief.greet(who)), where are we on \(about(text))?\(when)", subject: String(text.prefix(80)))
    }

    /// The user's own "Ask Marcus Lee whether the access is approved", said to Marcus: "Marcus, can you tell me whether the access is approved?" Nil when the action isn't
    /// something to ask that person (0.68): "Send Priya the list" is the user's to do, so Priya isn't asked where it is.
    static func asking(_ text: String, who: String, project: String, due: Date?, now: Date = Date()) -> Tell? {
        let t = text.trimmingCharacters(in: CharacterSet(charactersIn: ". \n")), name = NSRegularExpression.escapedPattern(for: first(who)), whole = NSRegularExpression.escapedPattern(for: who)
        let verbs = "(ask|remind|check with|confirm with|follow up with|find out from|talk to|talk with|get with|hear from)"
        guard let r = t.range(of: "^\(verbs) (\(whole)|\(name))(?= )", options: [.regularExpression, .caseInsensitive]) else { return nil }
        let rest = t[r.upperBound...].trimmingCharacters(in: .whitespaces), w = rest.split(separator: " ", maxSplits: 1).map(String.init)
        guard w.count == 2 else { return nil }
        let words: String
        switch w[0].lowercased() {
        case "whether", "if", "when", "how", "what", "why", "who", "where", "which": words = "can you tell me \(rest)?"
        case "to": words = "can you \(w[1])?"
        case "for": words = "can you send me \(w[1])?"
        case "about", "on": words = "where are we on \(w[1])?"
        default: return nil
        }
        let when = due.map { d in d < Calendar.current.startOfDay(for: now) ? " I needed it by \(TodayTalk.near(d, now))." : " I need it \(TodayTalk.near(d, now))." } ?? ""
        return Tell(who: who, project: project, words: "\(MeetingBrief.greet(who)), \(words)\(when)", subject: String(t.prefix(80)))
    }

    static func question(_ text: String, who: String, project: String?) -> Tell {
        Tell(who: who, project: project ?? "", words: "\(MeetingBrief.greet(who)), \(lower(text))\(project.map { " I need it for \($0)." } ?? "")", subject: project.map { "Question on \($0)" } ?? "A question")
    }

    /// A question that's better coming from them (0.58): "Kim, can you find this out for Orion? Did the copy test pass?"
    static func yourQuestion(_ text: String, who: String, project: String?) -> Tell {
        Tell(who: who, project: project ?? "", words: "\(MeetingBrief.greet(who)), can you find this out\(project.map { " for \($0)" } ?? "")? \(text) I think it\u{2019}s better coming from you.", subject: project.map { "Question on \($0)" } ?? "A question")
    }

    static func first(_ name: String) -> String { MeetingBrief.first(name) }

    /// "Rowan and Dana" is two people, not a name (0.38).
    static func several(_ name: String) -> Bool { name.range(of: #"(?i)\S (and|&) \S"#, options: .regularExpression) != nil }

    /// "Ravi, the cutover moves from January 9 to January 16. Can you rerun the copy test before then?" `open`: something else of theirs with no date yet.
    static func moved(_ title: String, from: Date?, to: Date, who: String, project: String, open: String? = nil) -> Tell {
        func day(_ d: Date) -> String { d.formatted(.dateTime.month(.wide).day()) }
        let it = the(title)
        var words = from.map { "\(MeetingBrief.greet(who)), \(it) moves from \(day($0)) to \(day(to))." } ?? "\(MeetingBrief.greet(who)), \(it) is now set for \(day(to))."
        words += open.map { " Can you \(lower($0)) before then?" } ?? " Does that still work for you?"
        return Tell(who: who, project: project, words: words, subject: "\(project): \(title), \(day(to))")
    }

    static func given(_ title: String, who: String, project: String, risk: Bool) -> Tell {
        Tell(who: who, project: project, words: "\(MeetingBrief.greet(who)), can you take this one on \(project)? \(risk ? "It's a risk nobody has yet: " : "")\(MeetingBrief.ended(title))", subject: "\(project): \(title)")
    }

    /// The user's own job, done, to whoever was waiting for it (0.76).
    static func finished(_ title: String, who: String, project: String) -> Tell {
        let t = title.trimmingCharacters(in: CharacterSet(charactersIn: ". \n"))
        return Tell(who: who, project: project, words: "\(MeetingBrief.greet(who)), this is done: \(lower(t)).", subject: project.isEmpty ? String(t.prefix(80)) : "\(project): \(t.prefix(60))")
    }

    static func invite(_ who: String, meeting: String, at start: Date, why: String) -> Tell {
        let when = start.formatted(.dateTime.weekday(.wide).hour().minute())
        return Tell(who: who, project: meeting, words: "\(MeetingBrief.greet(who)), can you join \(meeting), \(when)? \(MeetingBrief.ended(why))", subject: "\(meeting), \(when)")
    }

    /// "Cutover" is "the cutover"; "SSO launch" is "the SSO launch"; "The copy test" stays as it is, small.
    static func the(_ title: String) -> String {
        let t = lower(title)
        return ["the ", "a ", "an ", "our "].contains { t.lowercased().hasPrefix($0) } ? t : "the " + t
    }

    /// The first letter small, unless the word is a name or short for something ("SSO").
    static func lower(_ s: String) -> String {
        guard let w = s.split(separator: " ").first else { return s }
        let tail = String(w.dropFirst())
        return tail == tail.lowercased() ? s.prefix(1).lowercased() + s.dropFirst() : s
    }

    /// "the rollback plan". An action with no thing to name is quoted: "where are we on find other tools?" isn't a sentence (0.73).
    static func about(_ text: String) -> String {
        let t = text.trimmingCharacters(in: CharacterSet(charactersIn: ". \n")), it = thing(text)
        guard it == t, let w = t.split(separator: " ").first, t.contains(" "), TodayTalk.isVerb(String(w)) else { return lower(it) }
        return "this: \u{201C}\(t)\u{201D}"
    }

    /// What an action is about, without its verb: "Write the rollback plan" is "The rollback plan".
    static func thing(_ text: String) -> String {
        let t = text.trimmingCharacters(in: CharacterSet(charactersIn: ". \n"))
        let w = t.split(separator: " ").map(String.init)
        guard let i = w.firstIndex(where: { ["the", "a", "an"].contains($0.lowercased()) }), i > 0, i < 3, i < w.count - 1 else { return t }
        var rest = Array(w[i...])
        if let to = rest.lastIndex(where: { $0.lowercased() == "to" }), to > 1, w[0].lowercased() == "send" { rest = Array(rest[..<to]) }
        let s = rest.joined(separator: " ")
        return s.prefix(1).uppercased() + s.dropFirst()
    }
}

/// Teams or Mail, remembered for each person (0.31): one email to a customer doesn't make the team's messages emails. Names stay on this device.
enum TellWay {
    private static let key = "tellByMail"
    static func byTeams(_ who: String, saved: UserDefaults = .standard) -> Bool { !(saved.stringArray(forKey: key) ?? []).contains(KnowHow.plain(who)) }
    static func set(_ who: String, byTeams: Bool, saved: UserDefaults = .standard) {
        var list = (saved.stringArray(forKey: key) ?? []).filter { $0 != KnowHow.plain(who) }
        if !byTeams { list.append(KnowHow.plain(who)) }
        saved.set(list, forKey: key)
    }
}

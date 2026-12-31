import Foundation

// The page for one thing (0.71, drawings 76 and 77): how its date is known, how it got here, and what else would change if it were done. Worked out on the device from what's kept.

extension KnownDate {
    /// Words that only point at a day: "sometime next week", "in a couple of weeks", "early January".
    static func isVague(_ words: String) -> Bool {
        let w = words.lowercased()
        // A day somebody actually named wins: "Jan 9", "the 23rd", "1/14", "Friday next week".
        if ProjectStatus.saysADay(w) { return false }
        let hints = ["next week", "this week", "next month", "this month", "end of the", "end of", "sometime", "in a ", "in two", "in three", "couple of", "few weeks", "few days", "early ", "mid ", "mid-", "late ", "soon", "around", "about", "weeks", "after the", "once "]
        return hints.contains(where: w.contains)
    }

    /// How a milestone's date is known when nothing was written down about it: from the newest meeting or change that gave it.
    static func worked(_ it: ProjectStatus.Item, day: Date?) -> KnownDate? {
        guard let day else { return nil }
        let r = ThingRef.line(it.id)
        // The version that first gave this day, not a later rewording.
        let all = it.timeline
        let v = all.first { v in ItemHistory.date(v).map { Calendar.current.isDate($0, inSameDayAs: day) } == true && !all.contains { $0.at > v.at && ItemHistory.date($0).map { !Calendar.current.isDate($0, inSameDayAs: day) } == true } } ?? all.last
        guard let v else { return nil }
        guard let s = v.source else {
            // Heard in a meeting before sources were kept, or the user's own.
            return KnownDate(thing: r, day: day, how: it.reportUses == "jira" ? .jira : .setByUser, said: nil, follows: it.reportUses == "jira" ? it.jiraKey : nil, updatedAt: v.at)
        }
        let words = s.heard?.trimmingCharacters(in: .whitespacesAndNewlines)
        let about = MilestoneOrder.dateWords(it.text)?.lowercased().contains("about") == true
        let vague = about || words.map(isVague) == true
        return KnownDate(thing: r, day: day, how: vague ? .workedOut : .said, said: SaidBy(words: words?.isEmpty == false ? words : nil, who: nil, meetingID: s.meetingID, meetingTitle: s.meetingTitle, at: s.date), updatedAt: s.date)
    }
}

extension ProjectStatus {
    /// A day somebody named: a month and a day, "the 23rd", "1/14", or a weekday.
    static func saysADay(_ words: String) -> Bool {
        let w = words.lowercased()
        let day = "\\b(jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*\\.? [0-9]{1,2}\\b|\\b[0-9]{1,2} (jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)|\\b[0-9]{1,2}(st|nd|rd|th)\\b|\\b[0-9]{1,2}/[0-9]{1,2}\\b|\\b(mon|tues|wednes|thurs|fri|satur|sun)day\\b|\\btomorrow\\b|\\btoday\\b"
        return w.range(of: day, options: .regularExpression) != nil
    }
}

/// How one thing got here, newest first.
struct ThingStory {
    struct Event: Identifiable, Equatable {
        var id: String
        var title: String
        /// Only for a date: how it was known then.
        var how: KnownDate.How?
        var detail: String
        var at: Date
        var meetingID: UUID?
    }

    static func day(_ d: Date) -> String { d.formatted(.dateTime.month(.wide).day()) }
    static func short(_ d: Date) -> String { d.formatted(.dateTime.month(.abbreviated).day()) }

    static func events(_ it: ProjectStatus.Item, known: KnownDate?) -> [Event] {
        var out: [Event] = []
        var last: Date?, who: String?
        for (n, v) in it.timeline.enumerated() {
            let from = v.source.map { "\($0.meetingTitle), \(short(v.at))" } ?? "You, \(short(v.at))"
            let quote = v.source?.heard?.trimmingCharacters(in: .whitespacesAndNewlines)
            let said = [quote.flatMap { $0.isEmpty ? nil : "\u{201C}\($0)\u{201D}" }, from].compactMap { $0 }.joined(separator: " ")
            if let d = ItemHistory.date(v), last.map({ !Calendar.current.isDate($0, inSameDayAs: d) }) ?? true {
                let how: KnownDate.How = v.source == nil ? .setByUser : quote.map(KnownDate.isVague) == true ? .workedOut : .said
                out.append(Event(id: "d\(n)", title: (how == .workedOut ? "About " : "") + day(d), how: how, detail: said + (last.map { ". It was \(day($0))" } ?? ""), at: v.at, meetingID: v.source?.meetingID))
                last = d
            }
            if let o = v.owner, o != who { out.append(Event(id: "o\(n)", title: "\(MeetingBrief.first(o)) \(who == nil ? "has it" : "took it")", how: nil, detail: said, at: v.at, meetingID: v.source?.meetingID)); who = o }
        }
        // What an import did, which the line's own history only knows as a change.
        for w in (known?.before ?? []) + (known.map { [KnownDate.Was(day: $0.day, how: $0.how, said: $0.said, until: $0.updatedAt)] } ?? []) where w.how == .jira {
            guard let d = w.day, let i = out.firstIndex(where: { $0.how != nil && $0.title.hasSuffix(day(d)) }) else { continue }
            out[i].how = .jira
            out[i].title = day(d)
            out[i].detail = "Your Jira import, \(short(out[i].at))"
            out[i].meetingID = nil
        }
        if let first = it.sources.min(by: { $0.date < $1.date }) {
            out.append(Event(id: "first", title: "First came up", how: nil, detail: "\(first.meetingTitle), \(short(first.date))", at: first.date.addingTimeInterval(-1), meetingID: first.meetingID))
        }
        return out.enumerated().sorted { ($0.element.at, $0.offset) > ($1.element.at, $1.offset) }.map(\.element)
    }
}

/// One thing that would change if something were done.
struct IfDone: Identifiable, Equatable {
    enum What: Equatable {
        case close
        /// Goes on the list of changes for Jira.
        case ticket
        /// Can start: it only waited for this.
        case frees
    }
    var thing: ThingRef
    var what: What
    var id: String { thing.name }

    /// The thing itself first, then what's on its thread, its tickets, and what waits on it. Only what's still open.
    static func list(_ r: ThingRef, in book: ThreadBook, waiting: [ThingRef], stillOpen: (ThingRef) -> Bool, waitsOnOthers: (ThingRef) -> Bool) -> [IfDone] {
        var out: [IfDone] = []
        for t in [r] + book.together(with: r) where stillOpen(t) { out.append(IfDone(thing: t, what: t.isJira ? .ticket : .close)) }
        out.sort { ($0.what == .ticket ? 1 : 0) < ($1.what == .ticket ? 1 : 0) }
        for w in waiting where stillOpen(w) && !waitsOnOthers(w) && !out.contains(where: { $0.thing == w }) { out.append(IfDone(thing: w, what: .frees)) }
        return out
    }
}

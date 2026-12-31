import Foundation

// The front pages of Work, People and Meetings (0.63, drawing 69 approved 2026-12-30): what needs the user first, in two or three lines, then "All". These are the words, worked out on the device.

enum FrontLines {
    /// "2 days late", "Due today", "Due Friday", "No date".
    static func due(_ d: Date?, now: Date, calendar: Calendar = .current) -> String {
        guard let d else { return "No date" }
        let n = daysLate(d, now: now, calendar: calendar)
        if n > 0 { return n == 1 ? "1 day late" : n < 15 ? "\(n) days late" : "Was due \(TodayTalk.near(d, now))" }
        return "Due \(TodayTalk.near(d, now))"
    }

    static func daysLate(_ d: Date?, now: Date, calendar: Calendar = .current) -> Int {
        guard let d else { return 0 }
        return max(0, calendar.dateComponents([.day], from: calendar.startOfDay(for: d), to: calendar.startOfDay(for: now)).day ?? 0)
    }

    /// Late first, the longest first; then what's due soonest; then what has no date, as it was.
    static func latestFirst<T>(_ list: [T], due: (T) -> Date?) -> [T] {
        list.enumerated().sorted { a, b in
            switch (due(a.element), due(b.element)) {
            case let (x?, y?): return x != y ? x < y : a.offset < b.offset
            case (_?, nil): return true
            case (nil, _?): return false
            default: return a.offset < b.offset
            }
        }.map(\.element)
    }

    /// Who's name an owner goes by in a line: "Dana", or "Dana and Ravi" when two have it.
    static func short(_ owner: String) -> String { Tell.several(owner) ? owner : MeetingBrief.first(owner) }

    /// Times and what to ask: "10:00 and 3:00. 2 things to ask".
    static func seen(at times: [String], toAsk n: Int) -> String {
        NextStep.list(Array(times.prefix(3))) + (n == 0 ? "" : n == 1 ? ". 1 thing to ask" : ". \(n) things to ask")
    }

    /// What came out of a meeting, in one line: a decision, else what the user owes, else what the summary says first.
    static func cameOut(_ m: Meeting) -> String {
        if m.summary == nil { return m.endedAt == nil ? "Not ended" : "No summary yet" }
        if let d = m.record?.decisions.first(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }) { return d }
        if let a = (m.actions ?? []).first(where: { $0.mine == true && !$0.done && !$0.isDismissed && !$0.isMaybe }) { return "Yours: \(Tell.lower(a.text))" }
        let l = MeetingLine.line(m.summary)
        return l.isEmpty ? "Nothing changed" : l
    }

    /// Who the user owes something, or who owes them: one line a person, the latest first.
    struct Between: Equatable, Identifiable {
        var who: String
        var under: String
        var late: Int
        var due: Date?
        /// The action it's about, and the meeting it came from.
        var action: UUID
        var meeting: UUID
        var mine: Bool
        var id: String { KnowHow.plain(who) }
    }

    struct Fact: Equatable {
        var action: UUID, meeting: UUID, text: String, due: Date?, who: String, mine: Bool
    }

    /// `facts`: the user's own things someone waits for, and what others have. Only what's late, or due within a week, is between them now.
    static func between(_ facts: [Fact], now: Date) -> [Between] {
        let near = facts.filter { f in f.due.map { $0 < now.addingTimeInterval(7 * 86_400) } ?? f.mine }
        var seen = Set<String>(), out: [Between] = []
        for f in latestFirst(near, due: { $0.due }) where TellAfter.isSomeone(KnowHow.plain(f.who)) && !Tell.several(f.who) && seen.insert(KnowHow.plain(f.who)).inserted {
            let n = daysLate(f.due, now: now), more = near.filter { KnowHow.plain($0.who) == KnowHow.plain(f.who) }.count - 1
            let when = f.due == nil ? "" : ", " + Tell.lower(due(f.due, now: now))
            out.append(Between(who: f.who, under: (f.mine ? "Yours for them: " : "Has: ") + Tell.lower(f.text.trimmingCharacters(in: CharacterSet(charactersIn: ". \n"))) + when + (more > 0 ? ". \(more) more" : ""),
                               late: n, due: f.due, action: f.action, meeting: f.meeting, mine: f.mine))
        }
        return out
    }
}

/// Projects in the sidebar (0.63): the ones that need the user, the ones they pinned, and the rest folded in one line.
enum SideProjects {
    struct Split: Equatable { var need: [String]; var pinned: [String]; var rest: [String]; var allOnTrack: Bool; var trouble = 0 }
    static func split(_ list: [(name: String, level: ProjectStatus.Level, look: Bool, need: Bool)], pinned: Set<String>) -> Split {
        let need = list.filter(\.need).map(\.name)
        let mine = list.filter { p in !need.contains(p.name) && pinned.contains(ProjectStatus.key(p.name)) }.map(\.name)
        let rest = list.filter { p in !need.contains(p.name) && !mine.contains(p.name) }
        return Split(need: need, pinned: mine, rest: rest.map(\.name), allOnTrack: rest.allSatisfy { $0.level == .onTrack && !$0.look }, trouble: rest.filter { $0.look || $0.level == .atRisk || $0.level == .offTrack }.count)
    }
    static func more(_ s: Split) -> String { s.need.isEmpty && s.pinned.isEmpty ? "\(s.rest.count) projects" : "\(s.rest.count) more" + (s.allOnTrack && s.rest.count > 0 ? ", all on track" : s.trouble > 0 ? ", \(s.trouble) in trouble" : "") }
}

import Foundation

/// Today around the user's meetings (0.31, drawing approved 2026-12-27): each thing sits under the first meeting it matters for, once. Only a person who is
/// coming, or a question the meeting can answer, puts it there; anything else is for any time.
enum TodayPlan {
    enum Row: Identifiable, Equatable {
        /// `with`: the person coming it's about.
        case card(TodayCard, with: String?)
        case ask(MeetingBrief.Line)
        case owed(MeetingBrief.Line)
        var id: String {
            switch self {
            case .card(let c, _): return c.id
            case .ask(let l), .owed(let l): return l.id
            }
        }
    }

    struct Stop: Identifiable, Equatable {
        var meeting: UpcomingMeeting
        var id: String { MeetingBrief.id(meeting.title, meeting.start) }
        var rows: [Row] = []
    }

    struct Day: Equatable {
        var stops: [Stop] = []
        var anyTime: [TodayCard] = []
        var isEmpty: Bool { anyTime.isEmpty && stops.allSatisfy(\.rows.isEmpty) }
    }

    /// How many of a meeting's things show before the rest are left to its brief.
    static func most(_ index: Int) -> Int { index == 0 ? 4 : 2 }

    /// `hide`: lines ticked, done or put off.
    static func build(cards: [TodayCard], coming: [UpcomingMeeting], briefs: [String: MeetingBrief], hide: (MeetingBrief.Line, MeetingBrief) -> Bool = { _, _ in false }) -> Day {
        var day = Day(stops: coming.map { Stop(meeting: $0) })
        var mine: [Int: [Row]] = [:], theirs: [Int: [Row]] = [:]
        for c in cards {
            guard case .topic(let t) = c else { day.anyTime.append(c); continue }
            switch t.kind {
            case .question(_, _, let title):
                // Already a line under its meeting.
                if !coming.contains(where: { $0.title == title }) { day.anyTime.append(c) }
            case .mine:
                if let (i, who) = first(coming, { a in a.first { MeetingBrief.names(t.subject, $0) } }) { mine[i, default: []].append(.card(c, with: who)) } else { day.anyTime.append(c) }
            case .theirs(_, _, let owner):
                if let (i, _) = first(coming, { a in MeetingBrief.isHere(owner, a) ? owner : nil }) { theirs[i, default: []].append(.card(c, with: MeetingBrief.first(owner))) } else { day.anyTime.append(c) }
            }
        }
        // An action that's a card anywhere isn't also a line, and a question is asked once, in the first meeting that can answer it.
        let shown = Set(cards.map(\.id))
        var asked: [String] = [], owed = Set<String>()
        for i in day.stops.indices {
            var asks: [Row] = [], owes: [Row] = []
            if let b = briefs[day.stops[i].id] {
                for l in b.asks where !hide(l, b) && !asked.contains(where: { GapMatch.similar($0, l.text) }) { asked.append(l.text); asks.append(.ask(l)) }
                for l in b.between where !hide(l, b) && !shown.contains("a-" + l.id.dropFirst(4)) && owed.insert(l.id).inserted { owes.append(.owed(l)) }
            }
            day.stops[i].rows = (mine[i] ?? []) + asks + (theirs[i] ?? []) + owes
        }
        return day
    }

    private static func first(_ coming: [UpcomingMeeting], _ who: ([String]) -> String?) -> (Int, String)? {
        for (i, m) in coming.enumerated() { if let w = who(m.attendees) { return (i, MeetingBrief.first(w)) } }
        return nil
    }
}

import Foundation

/// A project planned back from a day that's fixed (0.41, drawing approved 2026-12-28). Pure: the AI says what the steps are, how long they take and what waits on what; the days are worked out here.
struct BackPlan: Equatable {
    /// Where a length came from. A guess looks different on screen.
    enum From: String { case said, jira, guess, you }
    struct Step: Equatable, Identifiable {
        var id: String
        /// The milestone it already is on the page, else a new one.
        var itemID: UUID?
        var title: String
        /// Working days.
        var days: Int
        var from: From
        /// "Ravi said 2 weeks".
        var why: String
        var waitsOn: [String]
        var owner: String?
        var start: Date = .distantPast
        /// The last day of work on it.
        var end: Date = .distantPast
        var words: String { BackPlan.length(days) }
    }
    struct Question: Equatable, Identifiable {
        var step: String
        var text: String
        var choices: [String]
        /// Who would know.
        var ask: String?
        var id: String { step + text }
    }

    var goal: String
    var goalDate: Date
    var steps: [Step]
    var questions: [Question] = []

    /// Working days that are missing: the earliest step should have started this long ago.
    var short = 0
    var fits: Bool { short == 0 }

    static func length(_ d: Int) -> String { d % 5 == 0 ? (d == 5 ? "1 week" : "\(d / 5) weeks") : d == 1 ? "1 day" : "\(d) days" }

    /// "2 weeks", "a few days", "10 days" as working days.
    static func days(_ words: String) -> Int? {
        let w = words.lowercased()
        let n = w.split { !$0.isNumber }.compactMap { Int($0) }.first ?? (w.contains("couple") || w.contains("two") ? 2 : w.contains("few") || w.contains("three") ? 3 : w.contains("a ") || w.contains("one") || w.hasPrefix("an ") ? 1 : nil)
        guard let n, n > 0 else { return nil }
        let d = w.contains("month") ? n * 21 : w.contains("week") ? n * 5 : w.contains("day") ? n : nil
        return d.map { min($0, 260) }
    }

    /// A workday `n` before (negative) or after `d`. Weekends don't count; holidays aren't known.
    static func workday(_ d: Date, _ n: Int, _ cal: Calendar) -> Date {
        var out = cal.startOfDay(for: d), left = abs(n)
        let step = n < 0 ? -1 : 1
        while left > 0 {
            out = cal.date(byAdding: .day, value: step, to: out) ?? out
            if !cal.isDateInWeekend(out) { left -= 1 }
        }
        return out
    }

    /// Gives every step its days: what the goal waits on goes back from it, what waits on the goal goes on from it, and anything else ends with the goal.
    func scheduled(now: Date = Date(), calendar cal: Calendar = .current) -> BackPlan {
        var p = self
        guard let g = steps.first(where: { $0.id == goal }) else { return self }
        let ids = Set(steps.map(\.id)), by = Dictionary(steps.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        func waits(_ s: String) -> [String] { (by[s]?.waitsOn ?? []).filter { ids.contains($0) && $0 != s } }
        /// Everything that comes before `s`; a circle is only walked once.
        var before: Set<String> = [], look = waits(goal)
        while let s = look.popLast() { if s != goal, before.insert(s).inserted { look += waits(s) } }
        let after = Set(steps.map(\.id).filter { id in
            guard id != goal, !before.contains(id) else { return false }
            var seen: Set<String> = [], look = waits(id)
            while let s = look.popLast() { if s == goal { return true }; if seen.insert(s).inserted { look += waits(s) } }
            return false
        })
        var start: [String: Date] = [:], end: [String: Date] = [:]
        var last = cal.startOfDay(for: goalDate)
        end[goal] = last
        start[goal] = Self.workday(last, -(max(1, g.days) - 1), cal)
        func back(_ id: String, _ path: Set<String>) -> Date {
            if let s = start[id] { return s }
            // It has to end the workday before the first of what waits on it starts.
            let next = steps.filter { ($0.id == goal || before.contains($0.id)) && waits($0.id).contains(id) && !path.contains($0.id) }.map { back($0.id, path.union([id])) }.min() ?? start[goal] ?? last
            let e = Self.workday(next, -1, cal)
            end[id] = e
            let s = Self.workday(e, -(max(1, by[id]?.days ?? 1) - 1), cal)
            start[id] = s
            return s
        }
        for s in before.sorted() { _ = back(s, [s]) }
        func on(_ id: String, _ path: Set<String>) -> Date {
            if let e = end[id] { return e }
            let from = waits(id).filter { !path.contains($0) && ($0 == goal || after.contains($0) || before.contains($0)) }.map { on($0, path.union([id])) }.max() ?? last
            let s = Self.workday(from, 1, cal)
            start[id] = s
            let e = Self.workday(s, max(1, by[id]?.days ?? 1) - 1, cal)
            end[id] = e
            return e
        }
        for s in after.sorted() { _ = on(s, [s]) }
        // Nothing says how it's tied to the goal: it's due with it.
        for s in steps where start[s.id] == nil { end[s.id] = last; start[s.id] = Self.workday(last, -(max(1, s.days) - 1), cal) }
        for i in p.steps.indices { p.steps[i].start = start[p.steps[i].id] ?? last; p.steps[i].end = end[p.steps[i].id] ?? last }
        // The last step first, as it's read.
        p.steps.sort { $0.end != $1.end ? $0.end > $1.end : $0.start != $1.start ? $0.start > $1.start : $0.id < $1.id }
        last = cal.startOfDay(for: now)
        while cal.isDateInWeekend(last) { last = cal.date(byAdding: .day, value: 1, to: last) ?? last }
        p.short = 0
        if let first = p.steps.map(\.start).min(), first < last {
            var d = first
            while d < last { d = Self.workday(d, 1, cal); p.short += 1 }
        }
        return p
    }

    /// The step to blame when it doesn't fit: the one that should have started first.
    var late: Step? { short > 0 ? steps.min { $0.start < $1.start } : nil }
    /// The day the goal could be, with everything as long as it is.
    func goalThatFits(calendar: Calendar = .current) -> Date { Self.workday(goalDate, short, calendar) }
    /// The longest step between now and the goal that has room to lose the missing days.
    var canShorten: Step? {
        guard short > 0, let late else { return nil }
        // On the same chain as the late one, so shortening it helps.
        var chain: Set<String> = [late.id], grew = true
        while grew { grew = false; for s in steps where !chain.contains(s.id) && s.waitsOn.contains(where: chain.contains) { chain.insert(s.id); grew = true } }
        return steps.filter { chain.contains($0.id) && $0.id != goal && $0.days > short }.max { $0.days < $1.days }
    }

    mutating func setDays(_ id: String, _ d: Int) {
        guard let i = steps.firstIndex(where: { $0.id == id }) else { return }
        steps[i].days = min(max(1, d), 260); steps[i].from = .you; steps[i].why = "You said \(Self.length(steps[i].days))"
        questions.removeAll { $0.step == id }
    }
}

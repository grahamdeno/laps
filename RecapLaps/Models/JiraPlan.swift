import Foundation

/// Jira's plan as one picture and one short list (0.15, approved 2026-12-25). Worked out on the device from the import.
enum JiraPlan {
    /// One point on the roadmap: a date, or several too close to draw apart.
    struct Mark: Identifiable, Equatable {
        var items: [JiraItem]
        var late: Bool
        var check: Bool
        var date: Date
        var id: String { items.map(\.key).joined(separator: ",") }
        var sameDay: Bool
        func title(calendar: Calendar = .current) -> String {
            guard items.count > 1 else { return items.first.map { $0.isEpic ? $0.epicName ?? $0.summary : $0.summary } ?? "" }
            return late ? "\(items.count) late" : sameDay ? "\(items.count) on one date" : "\(items.count) dates"
        }
    }
    struct Lane: Identifiable, Equatable {
        var id: String
        var name: String
        var key: String?
        var done: Int
        var total: Int
        var marks: [Mark]
    }
    struct Road: Equatable {
        var start: Date
        var end: Date
        var months: [Date]
        var lanes: [Lane]
        /// Dated after the window.
        var beyond: Int
        /// Initiatives with nothing dated.
        var undated: [JiraItem]
        func place(_ d: Date) -> Double { min(1, max(0, d.timeIntervalSince(start) / end.timeIntervalSince(start))) }
    }

    /// "MILESTONE - Release and adoption" and "Release and adoption" are one row.
    static func laneName(_ s: String) -> String {
        for p in ["milestones", "milestone", "epic", "initiative"] where s.lowercased().hasPrefix(p) {
            let rest = s.dropFirst(p.count).drop { $0 == " " }
            if let f = rest.first, "-–—:".contains(f) {
                let t = rest.dropFirst().trimmingCharacters(in: .whitespaces)
                if !t.isEmpty { return t }
            }
        }
        return s
    }

    /// `apart`: how close two dates can be, as a part of the width, before they're one mark.
    static func road(_ book: JiraBook, project: String, heard: [String: Date] = [:], apart: Double = 0.05, now: Date = Date(), calendar: Calendar = .current) -> Road {
        let mine = book.items.filter { $0.project == project }
        let dated = JiraMilestones.dated(mine).filter { !$0.isDone }
        func month(_ d: Date) -> Date { calendar.date(from: calendar.dateComponents([.year, .month], from: d)) ?? d }
        // From a month back at most, so one old item doesn't push the window into the past.
        let start = month(max(min(dated.compactMap(\.targetEnd).min() ?? now, now), calendar.date(byAdding: .month, value: -1, to: now) ?? now))
        let end = calendar.date(byAdding: .month, value: 5, to: start) ?? now
        let span = end.timeIntervalSince(start)
        var order: [String] = [], byLane: [String: (name: String, key: String?, items: [JiraItem])] = [:]
        func lane(_ name: String, _ key: String?) -> String {
            let n = laneName(name), k = Subject.key(n)
            if byLane[k] == nil { byLane[k] = (n, key, []); order.append(k) }
            // The initiative itself names the row before a milestone holder does.
            if n == name, let key { byLane[k]?.key = key }
            return k
        }
        for it in dated {
            guard let d = it.targetEnd, d < end else { continue }
            let p = it.parent.flatMap { book.item($0) }
            // An initiative's own date sits on its own row.
            let k = it.isInitiative ? lane(it.summary, it.key) : p.map { lane($0.summary, $0.key) } ?? lane("No initiative", nil)
            byLane[k]?.items.append(it)
        }
        let inis = mine.filter(\.isInitiative)
        let lanes = order.compactMap { k -> Lane? in
            guard let l = byLane[k] else { return nil }
            // A row can stand for two items in Jira; their work counts together.
            let keys = Set(inis.filter { Subject.key(laneName($0.summary)) == k }.map(\.key) + (l.key.map { [$0] } ?? []))
            let sum = keys.map { book.rollup($0) }.reduce((done: 0, total: 0)) { ($0.done + $1.done, $0.total + $1.total) }
            return Lane(id: k, name: l.name, key: l.key, done: sum.done, total: sum.total,
                        marks: marks(l.items, all: mine, heard: heard, apart: apart * span, now: now, calendar: calendar))
        }.sorted { a, b in
            let x = a.marks.first?.date ?? .distantFuture, y = b.marks.first?.date ?? .distantFuture
            return x != y ? x < y : a.name < b.name
        }
        let shown = Set(order)
        return Road(start: start, end: end, months: (0..<5).compactMap { calendar.date(byAdding: .month, value: $0, to: start) }, lanes: lanes,
                    beyond: dated.filter { ($0.targetEnd ?? .distantPast) >= end }.count,
                    undated: inis.filter { !$0.isDone && !shown.contains(Subject.key(laneName($0.summary))) })
    }

    static func marks(_ items: [JiraItem], all: [JiraItem], heard: [String: Date], apart: TimeInterval, now: Date, calendar: Calendar) -> [Mark] {
        var out: [Mark] = []
        let today = calendar.startOfDay(for: now)
        for it in items.sorted(by: { ($0.targetEnd ?? now, $0.key) < ($1.targetEnd ?? now, $1.key) }) {
            guard let d = it.targetEnd else { continue }
            let late = d < today
            let check = JiraMilestones.problems(it, among: all, heard: heard[it.key], now: now).contains { $0 != .lateNotStarted }
            // Late and still to come are never one mark: they mean different things.
            if let last = out.last, last.late == late, d.timeIntervalSince(last.date) < apart {
                out[out.count - 1].items.append(it)
                out[out.count - 1].check = last.check || check
                out[out.count - 1].sameDay = last.sameDay && calendar.isDate(d, inSameDayAs: last.date)
            } else { out.append(Mark(items: [it], late: late, check: check, date: d, sameDay: true)) }
        }
        return out
    }

    // MARK: To fix

    struct Fix: Identifiable, Equatable {
        enum Kind: String { case late, sameDate, mismatch, loose, noCriteria }
        var kind: Kind
        var title: String
        var detail: String
        var keys: [String]
        var id: String { kind.rawValue + title }
        var serious: Bool { kind != .loose && kind != .noCriteria }
    }

    static func fixes(_ book: JiraBook, project: String, heard: [String: Date] = [:], now: Date = Date(), calendar: Calendar = .current) -> [Fix] {
        let mine = book.items.filter { $0.project == project && !$0.proposed && !$0.isDone }
        let dated = JiraMilestones.dated(mine)
        var out: [Fix] = []
        func n(_ c: Int, _ one: String, _ many: String) -> String { "\(c) \(c == 1 ? one : many)" }
        let late = dated.filter { ($0.targetEnd ?? now) < calendar.startOfDay(for: now) && JiraMilestones.notStarted($0) }
        let days = Dictionary(grouping: dated, by: { calendar.startOfDay(for: $0.targetEnd ?? now) }).filter { $0.value.count >= 4 }
        for (day, its) in days.sorted(by: { $0.value.count != $1.value.count ? $0.value.count > $1.value.count : $0.key < $1.key }) {
            out.append(Fix(kind: .sameDate, title: "\(its.count) dates are all \(day.formatted(.dateTime.month(.abbreviated).day()))",
                           detail: "Looks like a placeholder. Give each its own date.", keys: its.map(\.key)))
        }
        if !late.isEmpty {
            let none = late.filter { $0.assignee == nil }.count
            let detail: String
            if none == late.count { detail = none == 1 ? "It has no owner." : "None has an owner." }
            else if none == 0 { detail = late.count == 1 ? "Set a new date, or start it." : "Set new dates, or start them." }
            else { detail = n(none, "has", "have") + " no owner." }
            out.append(Fix(kind: .late, title: n(late.count, "is", "are") + " late and not started", detail: detail, keys: late.map(\.key)))
        }
        let off = dated.filter { it in
            JiraMilestones.problems(it, among: mine, heard: heard[it.key], now: now).contains { p in
                switch p { case .titleSays, .meetingSays: return true; default: return false }
            }
        }
        if !off.isEmpty {
            out.append(Fix(kind: .mismatch, title: "\(n(off.count, "date doesn't", "dates don't")) match", detail: "The title or a meeting says another day.", keys: off.map(\.key)))
        }
        let loose = mine.filter { $0.isEpic && $0.parent == nil }
        if !loose.isEmpty { out.append(Fix(kind: .loose, title: "\(n(loose.count, "epic is", "epics are")) under no initiative", detail: "Jonas can suggest one for \(loose.count == 1 ? "it" : "each").", keys: loose.map(\.key))) }
        let bare = mine.filter { $0.isWork && $0.sprint != nil && $0.acceptance.isEmpty }
        if !bare.isEmpty { out.append(Fix(kind: .noCriteria, title: "\(n(bare.count, "sprint story has", "sprint stories have")) no acceptance criteria", detail: "Jonas can draft them.", keys: bare.map(\.key))) }
        return out
    }

    /// The first thing to know, in a sentence or two.
    static func words(_ fixes: [Fix], dated: Int, project: String) -> String {
        guard dated > 0 else { return "Nothing in \(project) has a date yet." }
        var out: [String] = []
        if let l = fixes.first(where: { $0.kind == .late }) { out.append(l.title + ".") }
        if let s = fixes.first(where: { $0.kind == .sameDate }) { out.append("\(s.title), so the plan around then is a guess.") }
        if out.isEmpty, let m = fixes.first(where: { $0.kind == .mismatch }) { out.append(m.title + ".") }
        return out.isEmpty ? "Nothing is late, and no date looks wrong." : out.joined(separator: " ")
    }

    /// What Talk it through is asked for a fix; nil when it's the user's to fix in Jira.
    static func ask(_ f: Fix, project: String) -> String? {
        switch f.kind {
        case .loose: return "These epics in \(project) are under no initiative: \(f.keys.prefix(30).joined(separator: ", ")). Suggest which initiative each belongs under, and why."
        case .noCriteria: return "These sprint stories in \(project) have no acceptance criteria: \(f.keys.prefix(15).joined(separator: ", ")). Draft generic, outcome-level criteria for each."
        default: return nil
        }
    }
}

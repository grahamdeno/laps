import Foundation

/// Changing a milestone by hand (0.26). Its date lives in its words ("Cutover; Jan 9, 2027"), as it always has, so reports, the AI, Google Drive
/// and earlier versions all read the same thing, and its history keeps every date it had.
enum MilestoneEdit {
    /// The words with a new date, or with none.
    static func dated(_ text: String, _ date: Date?) -> String {
        let when = date.map { $0.formatted(.dateTime.month(.abbreviated).day().year()) } ?? "no date"
        if let semi = text.lastIndex(of: ";") {
            let tail = String(text[text.index(after: semi)...])
            // Only a part that says when is replaced ("Set up servers; test them" keeps both).
            if saysWhen(tail) { return String(text[..<semi]) + "; " + when }
            return text + "; " + when
        }
        if let d = MilestoneOrder.writtenDate(text), let r = text.range(of: d, options: .backwards) {
            let after = text[r.upperBound...]
            if after.contains(where: \.isLetter), date != nil { return text.replacingCharacters(in: r, with: when) }
            if !after.contains(where: \.isLetter) { return ProjectLine.title(text) + "; " + when }
        }
        return text + "; " + when
    }

    static func saysWhen(_ s: String) -> Bool {
        // A few words at most: "test them all by Friday" says what, too.
        guard s.split(separator: " ").count <= 4 else { return false }
        let t = s.lowercased()
        return ["no date", "not given", "unknown", "tbd"].contains(where: t.contains) || ActionDue.date(from: s, meetingDate: Date()) != nil
    }

    static func add(_ text: String, date: Date?, owner: String?, to page: ProjectStatus, at now: Date = Date()) -> ProjectStatus {
        var p = page
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return page }
        p.items.append(.init(id: UUID(), kind: .milestone, text: date == nil ? t : dated(t, date), heardCount: 1, confirmed: true, closed: false, sources: [], updatedAt: now, roamOwner: owner))
        return p
    }

    static func finish(_ id: UUID, _ done: Bool, in page: ProjectStatus, at now: Date = Date()) -> ProjectStatus {
        var p = page
        guard let i = p.items.firstIndex(where: { $0.id == id && $0.kind == .milestone }) else { return page }
        p.items[i].closed = done
        p.items[i].confirmed = true
        p.items[i].updatedAt = now
        p.proposals.removeAll { $0.itemID == id }
        return p
    }

    /// Not needed any more: it leaves the page, which remembers it, so a later meeting doesn't bring it back.
    static let dropped = "dropped"
    static func drop(_ id: UUID, from page: ProjectStatus, at now: Date = Date()) -> ProjectStatus {
        var p = page
        guard let it = p.items.first(where: { $0.id == id && $0.kind == .milestone }) else { return page }
        let ref = WorkStep.ref(id)
        p.items.removeAll { $0.id == id }
        p.proposals.removeAll { $0.itemID == id }
        p.needs.removeAll { $0.from == ref || $0.to == ref }
        p.movedAway.removeAll { $0.id == id }
        p.movedAway.append(.init(id: id, text: it.text, to: page.name, at: now, became: dropped, was: it))
        p.movedAway = Array(p.movedAway.suffix(100))
        return p
    }

    /// Whether a milestone a meeting adds is one the user finished lately or dropped.
    static func isSettled(_ text: String, on page: ProjectStatus, now: Date = Date()) -> Bool {
        let t = ProjectLine.title(text)
        // Taken off the plan, or moved to another project (0.34.1).
        if page.movedAway.contains(where: { ($0.became == dropped || $0.became == nil) && StatusBook.sameRisk(ProjectLine.title($0.text), t) }) { return true }
        return page.items.contains { $0.kind == .milestone && $0.closed && $0.asideAt == nil && $0.confirmed && now.timeIntervalSince($0.updatedAt) < 45 * 86_400 && ProjectStatus.key(ProjectLine.title($0.text)) == ProjectStatus.key(t) }
    }

    /// Finished lately, for the AI.
    static func doneLately(_ page: ProjectStatus, now: Date = Date()) -> [String] {
        page.items.filter { $0.kind == .milestone && $0.closed && $0.asideAt == nil && now.timeIntervalSince($0.updatedAt) < 45 * 86_400 }.sorted { $0.updatedAt > $1.updatedAt }.prefix(10).map(\.text)
    }
}

/// What on a project waits for the user, first on its page (0.26). Worked out on the device.
struct ProjectNeeds: Equatable {
    var late: [MilestoneOrder.Row] = []
    var undated: [ProjectStatus.Item] = []
    /// The milestone finished since the status was set, when nothing the rules look at is wrong any more.
    var backOnTrack: ProjectStatus.Item?

    static func build(_ page: ProjectStatus, signals: [String], hasDate: (ProjectStatus.Item) -> Bool = { _ in false }, now: Date = Date(), calendar: Calendar = .current) -> ProjectNeeds {
        var out = ProjectNeeds()
        let today = calendar.startOfDay(for: now)
        let rows = MilestoneOrder.rows(page.open(.milestone).filter { $0.outOfPlan != true }, calendar: calendar)
        for r in rows {
            if let d = r.due { if calendar.startOfDay(for: d) < today { out.late.append(r) } } else if !hasDate(r.item) { out.undated.append(r.item) }
        }
        if page.level == .atRisk || page.level == .offTrack, signals.isEmpty, out.late.isEmpty {
            let since = max(page.levelChangedAt ?? .distantPast, now.addingTimeInterval(-3 * 86_400))
            out.backOnTrack = page.items.filter { $0.kind == .milestone && $0.closed && $0.asideAt == nil && $0.updatedAt > since }.max { $0.updatedAt < $1.updatedAt }
        }
        return out
    }
}

/// How a project got here (0.26): the days something turned, not every meeting. Decisions, milestones finished, dates that moved, and the status.
struct TurningPoints: Equatable {
    struct Event: Equatable, Identifiable {
        enum Kind: Int { case moved, done, decided, status, started }
        var id: String
        var kind: Kind
        var text: String
        var itemID: UUID?
        var meetingID: UUID?
    }
    struct Day: Equatable, Identifiable {
        var date: Date
        var events: [Event]
        var id: Date { date }
    }
    var days: [Day] = []
    /// Fewer than three days say nothing a roadmap doesn't, unless a date moved (0.29).
    var isStory: Bool { days.count >= 3 || days.contains { $0.events.contains { $0.kind == .moved } } }

    static let most = 12

    static func build(_ page: ProjectStatus, meetings: [Meeting], now: Date = Date(), calendar: Calendar = .current) -> TurningPoints {
        func short(_ d: Date) -> String { d.formatted(.dateTime.month(.abbreviated).day()) }
        var all: [(at: Date, event: Event)] = []
        if let m = meetings.min(by: { $0.startedAt < $1.startedAt }) {
            all.append((m.startedAt, Event(id: "start", kind: .started, text: "First meeting: \(m.title)", itemID: nil, meetingID: m.id)))
        }
        for i in page.items where i.outOfPlan != true && i.asideAt == nil {
            let id = i.id.uuidString
            switch i.kind {
            case .decision:
                if !ItemHistory.wasReplaced(i, on: page) { all.append((MilestoneOrder.firstHeard(i), Event(id: "d" + id, kind: .decided, text: "Decided: \(i.text)", itemID: i.id, meetingID: nil))) }
            case .milestone:
                if i.closed { all.append((i.updatedAt, Event(id: "f" + id, kind: .done, text: "Done: \(ProjectLine.title(i.text))", itemID: i.id, meetingID: nil))) }
                var was: Date?
                for (n, v) in i.timeline.enumerated() {
                    guard let d = ItemHistory.date(v) else { continue }
                    if let w = was, calendar.startOfDay(for: w) != calendar.startOfDay(for: d) {
                        all.append((v.at, Event(id: "m\(n)" + id, kind: .moved, text: "\(ProjectLine.title(v.text)) moved from \(short(w)) to \(short(d))", itemID: i.id, meetingID: nil)))
                    }
                    was = d
                }
            default: break
            }
        }
        if let at = page.levelChangedAt, page.level != .unknown {
            all.append((at, Event(id: "status", kind: .status, text: page.previousLevel.map { $0 == .unknown ? "Status: \(page.level.words)" : "Status went from \($0.words.lowercased()) to \(page.level.words.lowercased())" } ?? "Status: \(page.level.words)", itemID: nil, meetingID: nil)))
        }
        var byDay: [Date: [Event]] = [:]
        for e in all where e.at <= now { byDay[calendar.startOfDay(for: e.at), default: []].append(e.event) }
        var days = byDay.map { Day(date: $0.key, events: $0.value.sorted { ($0.kind.rawValue, $0.id) < ($1.kind.rawValue, $1.id) }) }.sorted { $0.date < $1.date }
        if days.count > most {
            // The first day stays; then the days that turned the most, a moved date before a decision.
            func weight(_ d: Day) -> Int { d.events.reduce(0) { $0 + (5 - $1.kind.rawValue) } }
            let keep = Set(days.dropFirst().sorted { weight($0) != weight($1) ? weight($0) > weight($1) : $0.date > $1.date }.prefix(most - 1).map(\.date) + [days[0].date])
            days = days.filter { keep.contains($0.date) }
        }
        return TurningPoints(days: days)
    }
}

extension TrackLayout {
    /// The date a place on the roadmap stands for: between the dates of the steps either side of it. The roadmap is in order, not to scale, so
    /// this only suggests one; the user checks it.
    func date(at column: Int, steps: [WorkStep], moving: String, now: Date = Date(), calendar: Calendar = .current) -> Date {
        let today = calendar.startOfDay(for: now)
        var before: Date?, after: Date?
        for s in steps where s.id != moving {
            guard let d = s.date, let c = self.column[s.id] else { continue }
            if c < column { before = max(before ?? d, d) } else { after = min(after ?? d, d) }
        }
        let day: TimeInterval = 86_400
        var out: Date
        switch (before, after) {
        case (let b?, let a?): out = b.addingTimeInterval(a.timeIntervalSince(b) / 2)
        case (let b?, nil): out = b.addingTimeInterval(7 * day)
        case (nil, let a?): out = a.addingTimeInterval(-7 * day)
        case (nil, nil): out = today.addingTimeInterval(7 * day)
        }
        // A new date is one that can still be met.
        if out < today { out = min(after ?? today.addingTimeInterval(7 * day), today.addingTimeInterval(7 * day)) }
        return calendar.startOfDay(for: max(out, today))
    }
}

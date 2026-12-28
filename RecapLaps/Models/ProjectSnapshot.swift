import Foundation

/// One project on one screen (0.9.5), for a leader's "how's it going?" or a shared screen: where it stands, what's next,
/// what could stop it, who owes what, what was decided and what isn't known yet. Built on the device from the status
/// page and actions; nothing is sent, and nothing new is stored.
struct ProjectSnapshot: Equatable {
    struct Line: Equatable, Identifiable {
        var text: String
        /// A short lead ("Jan 9", "Dana", "Not handled yet").
        var lead: String?
        var alert = false
        var id: String { (lead ?? "") + "|" + text }
    }

    var name: String
    var level: ProjectStatus.Level
    var was: ProjectStatus.Level?
    var why: String
    var setByUser: Bool
    /// "Updated after Standup, Dec 23", or how long it has been quiet.
    var asOf: String
    var quiet: Bool
    var next: [Line]
    var risks: [Line]
    /// Not ROAMed, owned, mitigated, accepted.
    var riskCounts: [Int]
    var mine: [Line]
    var others: [Line]
    var decided: [Line]
    var unknown: [Line]

    /// After this many days without a meeting the snapshot says so: an old "on track" isn't one.
    static let quietAfter = 14
    static let maxLines = 3

    static func build(_ page: ProjectStatus, actions: [(item: ActionItem, meeting: Meeting)], now: Date = Date()) -> ProjectSnapshot {
        var s = page
        s.items.removeAll { $0.outOfPlan == true } // what the reader's position rules out never shows (0.9.2)
        let cal = Calendar.current
        let day = { (d: Date) in d.formatted(.dateTime.month(.abbreviated).day()) }

        let next = MilestoneOrder.rows(s.open(.milestone)).prefix(maxLines).map { r -> Line in
            let text = r.due == nil ? r.item.text : (r.item.text.split(separator: ";").first.map { $0.trimmingCharacters(in: .whitespaces) } ?? r.item.text)
            let late = r.due.map { cal.startOfDay(for: $0) < cal.startOfDay(for: now) } ?? false
            return Line(text: text, lead: r.due.map { late ? "Late, \(day($0))" : day($0) } ?? "No date", alert: late)
        }

        // Unhandled and most serious first.
        let score = { (i: ProjectStatus.Item) in (i.likelihood ?? 0) * (i.impact ?? 0) }
        let open = s.open(.risk).sorted { a, b in
            let ra = RiskBoard.Column(stored: a.roam) == .notRoamed, rb = RiskBoard.Column(stored: b.roam) == .notRoamed
            if ra != rb { return ra }
            if score(a) != score(b) { return score(a) > score(b) }
            return MilestoneOrder.firstHeard(a) < MilestoneOrder.firstHeard(b)
        }
        let risks = open.prefix(maxLines).map { r -> Line in
            let col = RiskBoard.Column(stored: r.roam)
            return Line(text: r.text, lead: r.roamOwner ?? (col == .notRoamed ? "No owner" : col.words), alert: col == .notRoamed)
        }
        let c = RiskBoard.counts(s)

        func line(_ a: (item: ActionItem, meeting: Meeting), who: Bool) -> Line {
            let due = ActionDue.date(from: a.item.due, meetingDate: a.meeting.startedAt)
            let late = ActionDue.bucket(due, now: now) == .overdue
            let when = due.map { late ? "Late, \(day($0))" : day($0) }
            let owner = a.item.owner.flatMap { ["unknown", "none", ""].contains($0.lowercased()) ? nil : $0 } ?? "No owner"
            return Line(text: a.item.text, lead: who ? [owner, when].compactMap { $0 }.joined(separator: ", ") : when, alert: late)
        }
        let mine = actions.filter { $0.item.mine == true }.prefix(maxLines).map { line($0, who: false) }
        let asks = s.open(.ask).prefix(maxLines).map { Line(text: $0.text, lead: "Ask") }
        let others = asks + actions.filter { $0.item.mine != true }.map { line($0, who: true) }

        let recent = now.addingTimeInterval(-14 * 86_400)
        let decided = s.items.filter { $0.kind == .decision && !$0.closed && MilestoneOrder.firstHeard($0) >= recent }
            .sorted { MilestoneOrder.firstHeard($0) > MilestoneOrder.firstHeard($1) }
            .prefix(maxLines).map { Line(text: $0.text, lead: day(MilestoneOrder.firstHeard($0))) }

        let last = s.lastMeetingDate ?? s.items.flatMap(\.sources).map(\.date).max()
        let days = last.map { cal.dateComponents([.day], from: cal.startOfDay(for: $0), to: cal.startOfDay(for: now)).day ?? 0 }
        let quiet = (days ?? 0) >= quietAfter
        let asOf: String
        if let last, let days {
            asOf = quiet ? "Nothing heard for \(days) days, since \(day(last))" : "Updated after \(s.lastMeetingTitle ?? "a meeting"), \(day(last))"
        } else { asOf = "No meeting folded in yet" }

        return ProjectSnapshot(name: s.name, level: s.level, was: s.previousLevel.flatMap { $0 == s.level || $0 == .unknown ? nil : $0 },
                               why: s.note, setByUser: s.levelSetByUser == true, asOf: asOf, quiet: quiet,
                               next: Array(next), risks: Array(risks), riskCounts: [c.notRoamed, c.owned, c.mitigated, c.accepted],
                               mine: Array(mine), others: Array(others.prefix(maxLines)), decided: Array(decided),
                               unknown: s.openGaps.prefix(maxLines).map { Line(text: $0) })
    }

    var statusLine: String { level.words + (was.map { " (was \($0.words))" } ?? "") }

    /// The same thing as plain text, for a message.
    var text: String {
        func block(_ title: String, _ lines: [Line]) -> String {
            lines.isEmpty ? "" : "\n\(title)\n" + lines.map { l in "- " + (l.lead.map { "\($0): " } ?? "") + l.text }.joined(separator: "\n") + "\n"
        }
        return "\(name): \(statusLine)\n" + (why.isEmpty ? "" : why + "\n") + asOf + "\n"
            + block("Next", next) + block("What could stop it", risks) + block("With me", mine) + block("With others", others)
            + block("Decided lately", decided) + block("Not known yet", unknown)
    }
}

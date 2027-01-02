import Foundation

/// One rule for "needs you" (0.74, drawing 83, approved 2026-12-31): something needs the user when only they can do the next step, and that is what Today lists. The sidebar, Projects and
/// Work read it from there, so no two pages give different answers.
struct Needed: Equatable {
    /// A few words, the same as Today's: "A date passed", "Yours, due today".
    var word: String
    /// What it is, in a line.
    var what: String

    /// Beside a project's name, so it can't be read as how the project stands (0.85): "Ready to send" looked like a status.
    static func said(_ n: News) -> String { n == .readyToSend ? "A message to send" : n.words }
}

@MainActor
extension MeetingStore {
    /// What Today lists now.
    func todayList(_ now: Date) -> DayList { dayList(todayStack(now: now, hasKey: true, triage: 0), now: now) }

    /// How many meetings have changes the user hasn't said yes to (0.63; on Today from 0.77).
    var meetingsWaiting: Int {
        once("meetingsWaiting") {
            var ids = Set<UUID>()
            for s in settleSteps(.all) { ids.formUnion(s.changes.map(\.meetingID)); ids.formUnion(s.actions.map(\.meetingID)) }
            return ids.filter { id in meeting(id).map { !$0.isDeleted && !$0.isArchived && !$0.isOwn } ?? false }.count
        }
    }

    /// Projects with something on Today, and the first of it.
    func needed(_ now: Date = Date()) -> [String: Needed] {
        once("needed|\(Int(now.timeIntervalSince1970 / 60))|" + TodayLog.shared.left(now).sorted().joined()) { workOutNeeded(now) }
    }

    private func workOutNeeded(_ now: Date) -> [String: Needed] {
        let list = todayList(now), due = Set(ownDue(now).map { "a-" + $0.id.uuidString })
        var out: [String: Needed] = [:]
        func put(_ project: String, _ n: Needed) { if let p = self.project(named: project)?.name, out[p] == nil { out[p] = n } }
        for m in list.checks + list.live { put(m.project, .init(word: Needed.said(news(m, now: now)), what: Push.bare(m.title, m.project))) }
        for c in list.first + list.due + list.rest {
            guard case .topic(let t) = c else { continue }
            switch t.kind {
            case .mine(let meeting, let action), .theirs(let meeting, let action, _):
                guard let m = self.meeting(meeting), let a = m.actions?.first(where: { $0.id == action }) else { continue }
                let word = a.mine == true ? (due.contains(c.id) ? "Your action, due now" : "Your action") : "Action late, with \(MeetingBrief.first(a.owner ?? ""))"
                for p in a.projects(in: m) { put(p, .init(word: word, what: a.text)) }
            case .question(let text, let project, _): put(project, .init(word: "Something to ask", what: text))
            }
        }
        return out
    }

    /// How many of these actions Today lists.
    func onToday(_ actions: [UUID], now: Date = Date()) -> Int {
        let list = todayList(now)
        var ids = Set((list.live + list.checks).flatMap(\.refs).filter { $0.kind == "action" }.map(\.id))
        ids.formUnion((list.first + list.due + list.rest).map(\.id).filter { $0.hasPrefix("a-") }.map { String($0.dropFirst(2)) })
        ids.formUnion(list.onPage.map { $0.id.uuidString })
        return actions.filter { ids.contains($0.uuidString) }.count
    }
}

import Foundation

/// The few questions worth asking first (0.15), each with its reason. Worked out on the device from the status pages, today's
/// calendar and who covers what. A reason is only ever something the records show; a question with none stays with the rest.
enum AskFirst {
    static let most = 5

    struct Pick: Identifiable, Equatable {
        var question: OpenQuestion
        /// Strongest first.
        var reasons: [String]
        /// The strongest reason is a date or a project in trouble.
        var urgent: Bool
        /// Who could answer it; someone in a meeting today comes first.
        var who: String?
        var meeting: UpcomingMeeting?
        var id: String { question.id }
    }

    /// `today`: meetings still ahead. `answers`: who could answer a question, best first. Asked ones are left out by `waiting`.
    static func picks(_ questions: [OpenQuestion], pages: [ProjectStatus], today: [UpcomingMeeting], waiting: (OpenQuestion) -> Bool,
                      answers: (OpenQuestion) -> [String], now: Date = Date(), calendar: Calendar = .current) -> [Pick] {
        var scored: [(score: Int, at: Int, pick: Pick)] = []
        for (at, q) in questions.enumerated() where !waiting(q) {
            let mine = pages.filter { p in q.projects.contains { ProjectStatus.key($0) == ProjectStatus.key(p.name) } }
            var found: [(score: Int, words: String, urgent: Bool)] = []
            if let d = date(q, mine, now: now, calendar: calendar) {
                let late = d < calendar.startOfDay(for: now)
                let words = late ? "Tied to a date that has passed, \(day(d))" : "Tied to the \(day(d)) date"
                found.append((late || d.timeIntervalSince(now) < 14 * 86_400 ? 6 : 4, words, true))
            }
            if let p = mine.first(where: { inTrouble($0, q) }) {
                found.append((5, "Part of why \(p.name) is \(p.level.words.lowercased())", true))
            }
            let who = answers(q)
            let meeting = seat(who, today)
            if let meeting {
                found.append((3, "\(MeetingBrief.first(meeting.name)) is in your \(time(meeting.at.start)) meeting", false))
            }
            if q.projects.count > 1 { found.append((2, "\(NextStep.list(q.projects)) \(q.projects.count == 2 ? "both" : "all") need this", false)) }
            guard !found.isEmpty else { continue }
            let order = found.sorted { $0.score > $1.score }
            let pick = Pick(question: q, reasons: order.map(\.words), urgent: order[0].urgent, who: meeting?.name ?? who.first, meeting: meeting?.at)
            scored.append((found.reduce(0) { $0 + $1.score }, at, pick))
        }
        scored.sort { a, b in a.score != b.score ? a.score > b.score : a.at < b.at }
        return scored.prefix(most).map(\.pick)
    }

    static func time(_ d: Date) -> String { d.formatted(date: .omitted, time: .shortened) }
    private static func day(_ d: Date) -> String { d.formatted(.dateTime.month(.abbreviated).day()) }

    /// The first person who could answer it and is invited to a meeting still ahead today.
    private static func seat(_ who: [String], _ today: [UpcomingMeeting]) -> (name: String, at: UpcomingMeeting)? {
        for m in today.sorted(by: { $0.start < $1.start }) {
            if let name = who.first(where: { MeetingBrief.isHere($0, m.attendees) }) { return (name, m) }
        }
        return nil
    }

    /// The nearest milestone in the next six weeks, or one missed, that the question is about.
    private static func date(_ q: OpenQuestion, _ pages: [ProjectStatus], now: Date, calendar: Calendar) -> Date? {
        var best: Date?
        for p in pages {
            for r in MilestoneOrder.rows(p.open(.milestone).filter { $0.outOfPlan != true }, calendar: calendar) {
                guard let due = r.due, due.timeIntervalSince(now) < 42 * 86_400, about(q.text, r.item.text, p.name) else { continue }
                if best == nil || due < best! { best = due }
            }
        }
        return best
    }

    /// The project is at risk or off track, and its reason or an open serious risk is about the same thing.
    private static func inTrouble(_ p: ProjectStatus, _ q: OpenQuestion) -> Bool {
        guard p.level == .atRisk || p.level == .offTrack else { return false }
        if about(q.text, p.note, p.name) { return true }
        if let r = StatusReport.reason(p), about(q.text, r, p.name) { return true }
        return p.open(.risk).contains { $0.outOfPlan != true && (($0.likelihood ?? 0) >= 3 || ($0.impact ?? 0) >= 3) && about(q.text, $0.text, p.name) }
    }

    private static let common: Set<String> = ["date", "dates", "project", "work", "team", "need", "needs", "needed", "done", "finish", "finished", "next", "month",
                                              "week", "day", "has", "have", "been", "not", "can", "could", "should", "would", "which", "where", "long", "many", "much",
                                              "take", "get", "set", "its", "our", "their", "they", "was", "were", "before", "after", "still", "each", "any", "all",
                                              "jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]

    /// At least two of the same telling words, or one when it's most of what the question says. The project's name doesn't count.
    static func about(_ question: String, _ other: String, _ project: String) -> Bool {
        func words(_ s: String) -> Set<String> {
            let w = GapMatch.words(s).subtracting(GapMatch.words(project)).subtracting(common)
            return Set(w.filter { !$0.allSatisfy(\.isNumber) })
        }
        let q = words(question)
        let shared = q.intersection(words(other)).count
        return shared >= 2 || (shared == 1 && q.count <= 2)
    }
}

/// Questions the user said they'd ask in a meeting: first in that meeting's brief. This device only, gone after a day.
/// Questions ticked as asked, by meeting (0.31): a tick belongs to the meeting it was made in. On this device, for a day.
@MainActor
final class AskedHere: ObservableObject {
    static let shared = AskedHere()
    private static let key = "askedHere"
    @Published private var all: [String: [String]] = (UserDefaults.standard.dictionary(forKey: AskedHere.key) as? [String: [String]]) ?? [:]

    func has(_ question: String, _ meeting: String) -> Bool { all[meeting]?.contains(question) == true }
    func set(_ question: String, _ meeting: String, _ on: Bool, now: Date = Date()) {
        var kept = all.filter { id, _ in (id.split(separator: "|").last.flatMap { Double($0) } ?? 0) > now.timeIntervalSince1970 - 86_400 }
        var list = (kept[meeting] ?? []).filter { $0 != question }
        if on { list.append(question) }
        kept[meeting] = list.isEmpty ? nil : list
        save(kept)
    }
    /// Taken back from Today's list, where the meeting isn't known any more.
    func forget(_ question: String) {
        let kept = all.mapValues { $0.filter { !GapMatch.similar($0, question) } }.filter { !$0.value.isEmpty }
        if kept != all { save(kept) }
    }
    private func save(_ kept: [String: [String]]) {
        all = kept
        if !Demo.isOn { UserDefaults.standard.set(kept, forKey: Self.key) }
    }
}

enum AskAt {
    private static let key = "askAtMeeting"

    static func list(_ now: Date = Date()) -> [String: [String]] {
        let all = (UserDefaults.standard.dictionary(forKey: key) as? [String: [String]]) ?? [:]
        return all.filter { id, _ in (id.split(separator: "|").last.flatMap { Double($0) } ?? 0) > now.timeIntervalSince1970 - 86_400 }
    }

    static func questions(_ meeting: String) -> [String] { list()[meeting] ?? [] }

    static func set(_ question: String, _ meeting: String, _ on: Bool) {
        var all = list()
        var asks = (all[meeting] ?? []).filter { $0 != question }
        if on { asks.append(question) }
        all[meeting] = asks.isEmpty ? nil : asks
        UserDefaults.standard.set(all, forKey: key)
    }
}

import Foundation

/// What nobody has mentioned for a while (0.20), worked out on the device: something the user waits on, something they owe someone, or a
/// project no meeting has touched. Jonas can't see email, so "quiet" is only about meetings, what the user marked, and what they opened in Mail here.
struct QuietItem: Identifiable, Equatable, Sendable {
    enum Kind: Equatable, Sendable { case waiting, owed, project }
    var kind: Kind
    /// Who has it, or who it's for. Empty for a project.
    var who: String
    var text: String
    var actionID: UUID?
    var meetingID: UUID?
    var meetingTitle: String = ""
    var project: String?
    /// The last time it was mentioned, answered or followed up.
    var since: Date
    var days: Int
    /// Meetings on the same project since then, none of which mentioned it.
    var meetingsSince = 0
    var followedUp = false

    var id: String { actionID?.uuidString ?? "project-" + ProjectStatus.key(text) }
    var settleKey: String { "quiet:" + id }

    /// Why it's here, in the records' own terms.
    var why: String {
        let d = since.formatted(.dateTime.month(.abbreviated).day())
        switch kind {
        case .project: return "No meeting has been about it since \(d)."
        case .owed, .waiting:
            let start = followedUp ? "You last followed up on \(d)." : kind == .waiting ? "\(MeetingBrief.first(who)) has it, from \(meetingTitle). Last heard of on \(d)." : "It's for \(who), from \(meetingTitle). Last heard of on \(d)."
            return start + (meetingsSince == 0 ? "" : meetingsSince == 1 ? " The meeting since didn't mention it." : " The \(meetingsSince) meetings since didn't mention it.")
        }
    }
}

enum Quiet {
    static let projectDays = 14
    /// Older than this, it's history, not something gone quiet.
    static let tooOld = 60.0

    /// Whether a meeting spoke of an action: most of its words close together in the record or one stretch of talk. It leans to yes, so Jonas
    /// doesn't chase something that was just discussed.
    static func mentions(_ m: Meeting, _ words: Set<String>) -> Bool {
        guard words.count >= 2 else { return false }
        let need = max(2, Int((Double(words.count) * 0.7).rounded(.up)))
        var parts = (m.summary ?? "").components(separatedBy: "\n")
        parts += (m.actions ?? []).map(\.text)
        if let r = m.record { parts += r.decisions; parts += r.risks; parts += r.openQuestions }
        for l in m.laps { parts += l.threadPieces; parts += l.notes ?? [] }
        return parts.contains { GapMatch.words($0).intersection(words).count >= need }
    }

    /// `sent`: when the user last opened an email about an action in Mail. `settled`: when they marked something answered or fine.
    static func find(meetings: [Meeting], projects: [ProjectStatus], sent: [UUID: Date], settled: [String: Date], never: [String], people: [String], me: String,
                     after days: Int, now: Date = Date()) -> [QuietItem] {
        let kept = meetings.filter { !$0.isDeleted }.sorted { $0.startedAt < $1.startedAt }
        let quiet = now.addingTimeInterval(-Double(days) * 86_400), oldest = now.addingTimeInterval(-tooOld * 86_400)
        let stay = Set(never.map(KnowHow.plain))
        var out: [QuietItem] = []
        for m in kept where m.startedAt <= quiet && m.startedAt >= oldest {
            for a in m.actions ?? [] where !a.done && !a.isDismissed && !a.isMaybe {
                // Not due yet: it isn't quiet, it's early.
                if let due = ActionDue.date(from: a.due, meetingDate: m.startedAt), due >= Calendar.current.startOfDay(for: now) { continue }
                let owner = (a.owner ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                var item: QuietItem
                if a.mine == true {
                    guard let to = ActionRank.waitingOn(a.text, people: people, me: me, owner: a.owner) else { continue }
                    item = QuietItem(kind: .owed, who: to, text: a.text, since: m.startedAt, days: 0)
                } else {
                    guard !owner.isEmpty, !["unknown", "none", "you"].contains(owner.lowercased()), VoiceLabel.isNamed(owner), !stay.contains(KnowHow.plain(owner)) else { continue }
                    item = QuietItem(kind: .waiting, who: owner, text: a.text, since: m.startedAt, days: 0)
                }
                item.actionID = a.id
                item.meetingID = m.id
                item.meetingTitle = m.title
                item.project = a.projects(in: m).first
                if let s = settled[item.settleKey], s > item.since { item.since = s }
                if let s = sent[a.id], s > item.since { item.since = s; item.followedUp = true }
                guard item.since <= quiet else { continue }
                let words = GapMatch.words(a.text)
                let later = kept.filter { $0.startedAt > item.since && $0.id != m.id }
                if let last = later.last(where: { mentions($0, words) }), last.startedAt > item.since { item.since = last.startedAt; item.followedUp = false }
                guard item.since <= quiet else { continue }
                if let p = item.project { item.meetingsSince = later.filter { $0.startedAt > item.since && MeetingFocus.isAbout($0, project: p) }.count }
                item.days = Int(now.timeIntervalSince(item.since) / 86_400)
                out.append(item)
            }
        }
        for p in projects where !p.items.allSatisfy(\.closed) {
            guard let last = p.lastMeetingDate, last >= oldest else { continue }
            let since = max(last, settled["quiet:project-" + p.id] ?? .distantPast)
            let n = Int(now.timeIntervalSince(since) / 86_400)
            if n >= projectDays { out.append(QuietItem(kind: .project, who: "", text: p.name, project: p.name, since: since, days: n)) }
        }
        return out.sorted { $0.days != $1.days ? $0.days > $1.days : $0.id < $1.id }
    }
}

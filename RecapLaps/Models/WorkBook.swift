import Foundation

// Jobs, what Jonas did without asking, and how each new feature is doing (0.22). One file, jobs.json, synced and merged like the others; never sent
// to Google Drive.

enum JobKind: String, Codable, CaseIterable, Hashable, Identifiable {
    case own, premortem, agenda, themes, audiences, retro
    var id: String { rawValue }
    init(from d: Decoder) throws { self = JobKind(rawValue: (try? d.singleValueContainer().decode(String.self)) ?? "") ?? .own }
    static let ready: [JobKind] = [.premortem, .agenda, .themes, .audiences, .retro]
    var title: String {
        switch self {
        case .own: return "Your own job"
        case .premortem: return "Pre-mortem"
        case .agenda: return "Write an agenda"
        case .themes: return "What keeps coming up"
        case .audiences: return "One update, several audiences"
        case .retro: return "Run a retrospective"
        }
    }
    var detail: String {
        switch self {
        case .own: return ""
        case .premortem: return "It failed. Why?"
        case .agenda: return "From the purpose, people and time"
        case .themes: return "Themes across your meetings"
        case .audiences: return "Same facts, different words"
        case .retro: return "Ends in actions"
        }
    }
    var symbol: String {
        switch self {
        case .own: return "sparkles"
        case .premortem: return "exclamationmark.magnifyingglass"
        case .agenda: return "list.number"
        case .themes: return "arrow.triangle.2.circlepath"
        case .audiences: return "person.3.sequence"
        case .retro: return "arrow.uturn.backward.circle"
        }
    }
    /// The switch for this one job.
    var key: String { "job:" + rawValue }
}

struct JobPart: Codable, Equatable, Identifiable {
    /// Something to do about it: never done until the user taps and adds it.
    struct Next: Codable, Equatable { var label: String; var action: String; var owner: String? }
    var id = UUID()
    var group: String?
    var title: String
    var text: String = ""
    var minutes: Int?
    /// What this version leaves out, said plainly.
    var leftOut: String?
    /// The page's lines and the meetings it rests on.
    var items: [UUID] = []
    var meetings: [UUID] = []
    var next: Next?
    var added: Bool?
}

struct JobRun: Codable, Equatable, Identifiable {
    var id = UUID()
    var kind: JobKind
    var title: String
    var project: String?
    var lead: String?
    var parts: [JobPart] = []
    /// How many meetings it read, for "5 of 8".
    var read: Int?
    var madeAt = Date()
    var changedAt = Date()

    /// To paste anywhere.
    var text: String {
        var out = title + "\n"
        if let lead, !lead.isEmpty { out += "\n" + lead + "\n" }
        var group: String?
        for p in parts {
            if let g = p.group, g != group { out += "\n\(g)\n"; group = g }
            let head = p.title.isEmpty ? p.text : p.title + (p.minutes.map { " (\($0) min)" } ?? "") + (p.text.isEmpty ? "" : ": " + p.text)
            out += (kind == .audiences ? "" : "- ") + head + "\n"
        }
        return out
    }
}

/// Something Jonas did without asking, with what it takes to undo it, even after the app was closed.
struct Did: Codable, Equatable, Identifiable {
    enum Rule: String, Codable, CaseIterable { case date, line, calendar, repeats, placed
        init(from d: Decoder) throws { self = Rule(rawValue: (try? d.singleValueContainer().decode(String.self)) ?? "") ?? .line }
        var title: String {
            switch self {
            case .date: return "Confirm a date heard in 2 meetings"
            case .line: return "Confirm a risk, decision or ask heard in 2 meetings"
            case .calendar: return "Mark a meeting action done when it's on my calendar"
            case .repeats: return "Join an action that's the same job as a newer one"
            case .placed: return "Put someone on a team, or join two names, when two things agree"
            }
        }
        var key: String { "alone:" + rawValue }
        /// The calendar one was there before 0.22. Joining repeats is on for everyone since 0.75 (approved 2026-12-31).
        var usually: Bool { true }
    }
    var id = UUID()
    var rule: Rule
    var title: String
    var detail: String
    var at = Date()
    var project: String?
    var itemID: UUID?
    var meetingID: UUID?
    var actionID: UUID?
    var proposals: [ProjectStatus.Proposal] = []
    var previousText: String?
    var undoneAt: Date?
    /// Who was put on which team (0.76).
    var person: String?
    var team: String?
}

/// Uses and AI calls of one feature, on one device on one day, so two devices never count over each other.
struct UseDay: Codable, Equatable, Identifiable {
    var key: String
    var day: Date
    var device: String
    var n = 0
    var calls = 0
    var id: String { "\(key)|\(Int(day.timeIntervalSince1970))|\(device)" }
}

/// A switch, when a feature was first there, or an answer to "Keep it?".
struct WorkMark: Codable, Equatable, Identifiable {
    var key: String
    var on: Bool
    var at = Date()
    var until: Date?
    var id: String { key }
}

struct WorkBook: Codable, Equatable {
    var runs: [JobRun] = []
    var did: [Did] = []
    var uses: [UseDay] = []
    var marks: [WorkMark] = []
    /// What Jonas wrote after a meeting, or for an action, and what the user did with it (0.38).
    var started: [Started] = []
    /// Reports the user keeps (0.39).
    var reports: [KeptReport] = []
    /// Each sprint's tickets on its first day and at its end, and how the user wants the reports (0.46).
    var sprints: [SprintList] = []
    var sprintSetup: SprintSetup?
    /// Each time everything was worked through, what the user did with each matter, what they told people, and what meetings answered (0.49).
    var days: [DayRun] = []
    var matters: [MatterMark] = []
    var told: [Told] = []
    var answers: [HeardAnswer] = []
    /// Actions talked through (0.50).
    var sheets: [TalkSheet] = []
    /// Each evening's story, two weeks of them (0.75): the next one goes on from the last.
    var stories: [DayStory] = []
    /// Each project's page in groups (0.75).
    var maps: [ProjectMap] = []
    /// What the user took to do outside the app, and what became of it (0.76).
    var handed: [Handed] = []
    /// Reports that were written, the newest 300 (0.77).
    var filed: [FiledReport] = []
    var updatedAt: Date = .distantPast
    var isEmpty: Bool { filed.isEmpty && handed.isEmpty && maps.isEmpty && stories.isEmpty && sheets.isEmpty && days.isEmpty && matters.isEmpty && told.isEmpty && answers.isEmpty && sprints.isEmpty && sprintSetup == nil && runs.isEmpty && did.isEmpty && uses.isEmpty && marks.isEmpty && started.isEmpty && reports.isEmpty }

    init() {}
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        runs = ((try? c.decodeIfPresent([Lossy<JobRun>].self, forKey: .runs)) ?? []).compactMap(\.value)
        did = ((try? c.decodeIfPresent([Lossy<Did>].self, forKey: .did)) ?? []).compactMap(\.value)
        uses = ((try? c.decodeIfPresent([Lossy<UseDay>].self, forKey: .uses)) ?? []).compactMap(\.value)
        marks = ((try? c.decodeIfPresent([Lossy<WorkMark>].self, forKey: .marks)) ?? []).compactMap(\.value)
        started = ((try? c.decodeIfPresent([Lossy<Started>].self, forKey: .started)) ?? []).compactMap(\.value)
        reports = ((try? c.decodeIfPresent([Lossy<KeptReport>].self, forKey: .reports)) ?? []).compactMap(\.value)
        sprints = ((try? c.decodeIfPresent([Lossy<SprintList>].self, forKey: .sprints)) ?? []).compactMap(\.value)
        sprintSetup = try? c.decodeIfPresent(SprintSetup.self, forKey: .sprintSetup)
        days = ((try? c.decodeIfPresent([Lossy<DayRun>].self, forKey: .days)) ?? []).compactMap(\.value)
        matters = ((try? c.decodeIfPresent([Lossy<MatterMark>].self, forKey: .matters)) ?? []).compactMap(\.value)
        told = ((try? c.decodeIfPresent([Lossy<Told>].self, forKey: .told)) ?? []).compactMap(\.value)
        answers = ((try? c.decodeIfPresent([Lossy<HeardAnswer>].self, forKey: .answers)) ?? []).compactMap(\.value)
        sheets = ((try? c.decodeIfPresent([Lossy<TalkSheet>].self, forKey: .sheets)) ?? []).compactMap(\.value)
        stories = ((try? c.decodeIfPresent([Lossy<DayStory>].self, forKey: .stories)) ?? []).compactMap(\.value)
        maps = ((try? c.decodeIfPresent([Lossy<ProjectMap>].self, forKey: .maps)) ?? []).compactMap(\.value)
        handed = ((try? c.decodeIfPresent([Lossy<Handed>].self, forKey: .handed)) ?? []).compactMap(\.value)
        filed = ((try? c.decodeIfPresent([Lossy<FiledReport>].self, forKey: .filed)) ?? []).compactMap(\.value)
        updatedAt = (try? c.decodeIfPresent(Date.self, forKey: .updatedAt)) ?? .distantPast
    }

    static func merge(mine: WorkBook, theirs: WorkBook, base: WorkBook?) -> WorkBook {
        let p = mine.updatedAt >= theirs.updatedAt
        var out = WorkBook()
        out.runs = SyncMerge.list(mine.runs, theirs.runs, base?.runs, preferMine: p, key: { $0.id }, both: { m, t, _ in m.changedAt >= t.changedAt ? m : t })
        // Undone on either device is undone.
        out.did = SyncMerge.list(mine.did, theirs.did, base?.did, preferMine: p, key: { $0.id }, both: { m, t, _ in m.undoneAt != nil ? m : t })
        out.uses = SyncMerge.list(mine.uses, theirs.uses, nil, preferMine: p, key: { $0.id }, both: { m, t, _ in
            var u = m
            u.n = max(m.n, t.n)
            u.calls = max(m.calls, t.calls)
            return u
        })
        out.marks = SyncMerge.list(mine.marks, theirs.marks, base?.marks, preferMine: p, key: { $0.key }, both: { m, t, _ in
            // First seen is the earlier one; a switch is the later one.
            m.key.hasPrefix("since:") ? (m.at <= t.at ? m : t) : (m.at >= t.at ? m : t)
        })
        out.reports = SyncMerge.list(mine.reports, theirs.reports, base?.reports, preferMine: p, key: { $0.id }, both: { m, t, _ in m.changedAt >= t.changedAt ? m : t })
        out.started = SyncMerge.list(mine.started, theirs.started, base?.started, preferMine: p, key: { $0.id }, both: { m, t, _ in m.changedAt >= t.changedAt ? m : t })
        out.sprints = SyncMerge.list(mine.sprints, theirs.sprints, base?.sprints, preferMine: p, key: { $0.id }, both: { m, t, _ in SprintList.both(m, t) })
        out.sprintSetup = [mine.sprintSetup, theirs.sprintSetup].compactMap { $0 }.max { $0.changedAt < $1.changedAt }
        out.days = SyncMerge.list(mine.days, theirs.days, base?.days, preferMine: p, key: { $0.id }, both: { m, t, _ in DayRun.both(m, t) })
        out.matters = SyncMerge.list(mine.matters, theirs.matters, base?.matters, preferMine: p, key: { $0.id }, both: { m, t, _ in m == t ? m : MatterMark.both(m, t) })
        out.told = SyncMerge.list(mine.told, theirs.told, base?.told, preferMine: p, key: { $0.id }, both: { m, _, _ in m })
        out.answers = SyncMerge.list(mine.answers, theirs.answers, base?.answers, preferMine: p, key: { $0.id }, both: { m, t, b in m.state == t.state ? m : b.map { $0.state == m.state ? t : m } ?? (m.state.isEmpty ? t : m) })
        out.sheets = SyncMerge.list(mine.sheets, theirs.sheets, base?.sheets, preferMine: p, key: { $0.id }, both: { m, t, b in m == t ? m : TalkSheet.both(m, t, base: b) })
        out.stories = SyncMerge.list(mine.stories, theirs.stories, base?.stories, preferMine: p, key: { $0.id }, both: { m, t, _ in DayStory.both(m, t) })
        out.maps = SyncMerge.list(mine.maps, theirs.maps, base?.maps, preferMine: p, key: { $0.id }, both: { m, t, _ in ProjectMap.both(m, t) })
        out.handed = SyncMerge.list(mine.handed, theirs.handed, base?.handed, preferMine: p, key: { $0.id }, both: { m, t, _ in Handed.both(m, t) })
        out.filed = SyncMerge.list(mine.filed, theirs.filed, base?.filed, preferMine: p, key: { $0.id }, both: { m, t, _ in FiledReport.both(m, t) })
        out.updatedAt = max(mine.updatedAt, theirs.updatedAt)
        return out.trimmed()
    }

    func trimmed() -> WorkBook {
        var b = self
        b.runs = Array(b.runs.sorted { $0.madeAt < $1.madeAt }.suffix(60))
        b.did = Array(b.did.sorted { $0.at < $1.at }.suffix(200))
        b.uses = Array(b.uses.sorted { $0.day < $1.day }.suffix(800))
        b.sprints = Array(b.sprints.sorted { $0.start < $1.start }.suffix(12))
        b.sheets = Array(b.sheets.sorted { $0.changedAt < $1.changedAt }.suffix(120))
        b.days = Array(b.days.sorted { $0.madeAt < $1.madeAt }.suffix(6))
        b.matters = Array(b.matters.sorted { $0.at < $1.at }.suffix(300))
        b.told = Array(b.told.sorted { $0.at < $1.at }.suffix(60))
        b.answers = Array(b.answers.sorted { $0.at < $1.at }.suffix(80))
        b.stories = Array(b.stories.sorted { $0.id < $1.id }.suffix(14))
        b.handed = Array(b.handed.sorted { $0.at < $1.at }.suffix(80))
        b.filed = Array(b.filed.sorted { $0.at < $1.at }.suffix(300))
        b.started = Array(b.started.sorted { $0.madeAt < $1.madeAt }.suffix(200))
        return b
    }

    /// A meeting deleted for good isn't pointed at any more, and what was said in it goes.
    mutating func forget(_ meeting: UUID) {
        for i in runs.indices { for j in runs[i].parts.indices { runs[i].parts[j].meetings.removeAll { $0 == meeting } } }
        started.removeAll { $0.meetingID == meeting }
        handed.removeAll { $0.meeting == meeting }
        for i in handed.indices where handed[i].heardIn == meeting { handed[i].quote = nil; handed[i].heardIn = nil; handed[i].how = "You said so" }
        days.removeAll { $0.meetings.contains(meeting) || ($0.covered ?? []).contains(meeting) }
        stories.removeAll { $0.meetings.contains(meeting) || $0.parts.contains { $0.lines.contains { $0.sources.contains { $0.meeting == meeting } } } }
        for i in maps.indices { maps[i].forget(meeting) }
        sheets.removeAll { $0.meetingID == meeting || $0.meetings.contains(meeting) }
        answers.removeAll { $0.meetingID == meeting }
        matters.removeAll { $0.meetings.contains(meeting) }
        did.removeAll { $0.meetingID == meeting || $0.proposals.contains { $0.meetingID == meeting } }
    }

    // MARK: Switches

    func mark(_ key: String) -> WorkMark? { marks.first { $0.key == key } }
    mutating func set(_ key: String, _ on: Bool, until: Date? = nil, now: Date = Date()) {
        marks.removeAll { $0.key == key }
        marks.append(WorkMark(key: key, on: on, at: now, until: until))
    }
    func isOn(_ key: String, usually: Bool = true) -> Bool { mark(key)?.on ?? usually }
    var paused: Bool { isOn("pause", usually: false) }

    // MARK: Uses

    mutating func used(_ key: String, calls: Int = 0, count: Int = 1, device: String, now: Date = Date()) {
        let day = Calendar.current.startOfDay(for: now)
        var u = UseDay(key: key, day: day, device: device)
        if let i = uses.firstIndex(where: { $0.id == u.id }) { u = uses.remove(at: i) }
        u.n += count
        u.calls += calls
        uses.append(u)
    }
    /// A feature's uses with its parts' ("jobs" counts "job:premortem").
    func total(_ keys: [String]) -> (n: Int, calls: Int) { uses.filter { keys.contains($0.key) }.reduce((0, 0)) { ($0.0 + $1.n, $0.1 + $1.calls) } }
}

/// Everything added after 0.18, each with its own switch.
enum Feature: String, CaseIterable, Hashable, Identifiable {
    case roadmap, riskcheck, aloud, triage, piplan, jirafix, jobs, record, alone, thread, make, followups, quiet, drums
    var id: String { rawValue }
    var title: String {
        switch self {
        case .roadmap: return "A project page to act on"
        case .riskcheck: return "Not a risk"
        case .aloud: return "Your morning, out loud"
        case .triage: return "Jira triage"
        case .piplan: return "PI plan"
        case .jirafix: return "Jira, worked out"
        case .jobs: return "Jobs"
        case .record: return "One-press Record"
        case .alone: return "Without asking"
        case .thread: return "One conversation per project"
        case .make: return "Slides, stories and practice"
        case .followups: return "Follow-ups"
        case .quiet: return "Gone quiet"
        case .drums: return "Haptics"
        }
    }
    var about: String {
        switch self {
        case .roadmap: return "What needs you comes first, the roadmap can be changed, and the timeline shows what turned. Off, the page looks as it did before; milestones can still be marked done."
        case .riskcheck: return "Say what a risk really is, clean up the ones you have, and check new ones before they're added."
        case .aloud: return "One voice tells you what changed, what's stuck and your meetings today. Made when you open it."
        case .triage: return "New and older Jira items, one at a time, each with a suggested priority. Your answers go on the change list; Jonas never changes Jira."
        case .piplan: return "What the teams committed to, from a picture or words. Off, triage uses its simpler rules."
        case .jirafix: return "Jonas finds what's missing or out of step in Jira and brings the fix, from your meetings and your plan. After a meeting it checks what changed. It never changes Jira."
        case .jobs: return "Hand Jonas a piece of work, your own or a ready-made one."
        case .record: return "A Record button for the Action button and Control Center. It opens Jonas already recording."
        case .alone: return "Small things Jonas may do by itself. It never sends or deletes anything, and never changes a project's status."
        case .thread: return "Ask about it, on a project, picks up where you left off and says what changed since."
        case .make: return "On a project's page: slides, one page to paste, how it got here, and practice for the hard questions."
        case .followups: return "Emails written for you when something goes quiet. Set on each device."
        case .quiet: return "What nobody has mentioned for a while, in Work and on Today."
        case .drums: return "Taps you feel when you finish something, on iPhone."
        }
    }
    var usually: Bool { self != .alone && self != .followups }
    /// What counts as using it.
    var keys: [String] { self == .jobs ? JobKind.allCases.map(\.key) : [rawValue] }

    static let trial = 14.0

    /// The one to ask "Keep it?" about: on for two weeks, used, and not answered yet.
    static func toAsk(_ b: WorkBook, isOn: (Feature) -> Bool, uses: (Feature) -> Int, now: Date = Date()) -> Feature? {
        allCases.first { f in
            guard isOn(f), uses(f) > 0, let since = b.mark("since:" + f.rawValue)?.at, now.timeIntervalSince(since) >= trial * 86_400 else { return false }
            guard let answer = b.mark("keep:" + f.rawValue) else { return true }
            return answer.until.map { $0 <= now } ?? false
        }
    }
}

/// What Jonas may do without asking, found on the device from the records. Nothing here sends, deletes or changes a status.
enum Alone {
    struct Found: Equatable { var did: Did; var pageID: String? }

    static func find(_ pages: [ProjectStatus], meetings: [Meeting], isOn: (Did.Rule) -> Bool, already: [Did]) -> [Found] {
        // Taken back once, it isn't done again to the same thing.
        let no = Set(already.filter { $0.undoneAt != nil }.compactMap { $0.itemID ?? $0.actionID })
        var out: [Found] = []
        for p in pages {
            for i in p.items where !i.confirmed && !i.closed && i.heardCount >= 2 && i.outOfPlan != true && !no.contains(i.id) {
                let rule: Did.Rule = i.kind == .milestone ? .date : .line
                guard isOn(rule) else { continue }
                let waiting = p.proposals.filter { $0.itemID == i.id }
                // One that would close it, or might replace an older decision, is the user's call.
                guard !waiting.isEmpty, waiting.allSatisfy({ $0.action == .add || $0.action == .update }), i.mayReplace == nil else { continue }
                var seen: [String] = []
                for s in i.sources.suffix(i.heardCount) where !seen.contains(s.meetingTitle) { seen.append(s.meetingTitle) }
                out.append(Found(did: Did(rule: rule, title: i.text, detail: "Heard in \(NextStep.list(seen))", project: p.name, itemID: i.id, proposals: waiting, previousText: i.previousText), pageID: p.id))
            }
        }
        if isOn(.repeats) {
            // The same job, the same person, still open in two meetings: the newer one stays.
            var newest: [ActionItem] = []
            for m in meetings.filter({ !$0.isDeleted }).sorted(by: { $0.startedAt > $1.startedAt }) {
                for a in m.actions ?? [] where !a.done && !a.isDismissed {
                    guard newest.contains(where: { b in SameJob.owner(a) == SameJob.owner(b) && KnowHow.plain(a.project ?? "") == KnowHow.plain(b.project ?? "") && ((a.due ?? "").isEmpty || !(b.due ?? "").isEmpty) && SameJob.same(a.text, b.text) }) else { newest.append(a); continue }
                    if !no.contains(a.id) { out.append(Found(did: Did(rule: .repeats, title: a.text, detail: "The same as a newer one. From \(m.title)", project: a.projects(in: m).first, meetingID: m.id, actionID: a.id), pageID: nil)) }
                }
            }
        }
        return out
    }

    static func confirm(_ d: Did, on p: ProjectStatus) -> ProjectStatus { d.proposals.reduce(p) { StatusBook.confirm($1.id, in: $0) } }

    /// Back to waiting for the user, unless they changed the line since.
    static func undo(_ d: Did, on p: ProjectStatus) -> ProjectStatus {
        var s = p
        guard let id = d.itemID, let i = s.items.firstIndex(where: { $0.id == id }), s.items[i].text == d.title else { return p }
        s.items[i].confirmed = false
        s.items[i].previousText = d.previousText
        s.proposals += d.proposals.filter { q in !s.proposals.contains { $0.id == q.id } }
        return s
    }
}

/// What moved on a project since the user last asked about it (0.22), worked out on the device.
enum SinceAsked {
    static func lines(_ p: ProjectStatus, since: Date, most: Int = 4) -> [String] {
        var out: [String] = []
        if let at = p.levelChangedAt, at > since { out.append("It's \(p.level.words.lowercased()) now" + (p.previousLevel.map { ", was \($0.words.lowercased())" } ?? "") + ".") }
        for i in p.items.filter({ $0.updatedAt > since && $0.outOfPlan != true && $0.asideAt == nil }).sorted(by: { $0.updatedAt > $1.updatedAt }) {
            out.append(i.closed ? "Done or closed: \(i.text)" : i.text)
        }
        return out.count > most ? Array(out.prefix(most)) + ["And \(out.count - most) more on its page."] : out
    }
}

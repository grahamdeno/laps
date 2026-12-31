import Foundation

/// Today as a conversation (0.11): what Jonas says first, then the few things that need the user, one at a time, each
/// with what it rests on. Worked out on the device from what's stored; nothing is sent, and nothing is made up.
enum TodayTalk {
    /// At most this many before Jonas stops and says so.
    static let round = 3

    struct Topic: Identifiable, Equatable {
        enum Kind: Equatable {
            /// The user's own action.
            case mine(meetingID: UUID, actionID: UUID)
            /// Someone else's action that's late.
            case theirs(meetingID: UUID, actionID: UUID, owner: String)
            /// An open question that fits a meeting still ahead today.
            case question(text: String, project: String, meeting: String)
        }
        var id: String
        var kind: Kind
        /// What it's about, in the records' own words.
        var subject: String
        var say: String
        /// What it rests on.
        var why: String
        var source: String
        // The card's words (0.31): a short question, a line under it, and the likely answer.
        var ask = ""
        var under = ""
        var yes = "Yes, it\u{2019}s done"
        /// "Orion is your #1", when the user's order is part of why it's here (0.35).
        var pill = ""
    }

    /// An open action as the ranking knows it, best first.
    struct Action: Equatable {
        var item: ActionItem
        var meetingID: UUID
        var meetingTitle: String
        var meetingDate: Date
        var due: Date?
        var reason: String
    }

    /// A question open on the project of a meeting still ahead today.
    struct Ahead: Equatable {
        var title: String
        var start: Date
        var project: String
        var questions: [String]
    }

    // MARK: What needs the user

    static func topics(actions: [Action], ahead: [Ahead], left: Set<String> = [], now: Date = Date(),
                       calendar: Calendar = .current) -> [Topic] {
        func bucket(_ a: Action) -> ActionDue.Bucket { ActionDue.bucket(a.due, now: now, calendar: calendar) }
        let mine = actions.filter { $0.item.mine == true }
        var pressing = mine.filter { bucket($0) <= .today }
        // Nothing due: the first on the user's own list, so there's always one thing to start with.
        if pressing.isEmpty, let first = mine.first { pressing = [first] }
        let late = actions.filter { $0.item.mine != true && bucket($0) == .overdue && !owner($0).isEmpty }

        let owed = pressing.map { yours($0, bucket($0), now) }
        var questions: [(soon: Bool, topic: Topic)] = []
        for m in ahead.filter({ $0.start > now }).sorted(by: { $0.start < $1.start }) {
            guard let q = m.questions.first(where: { !left.contains(questionID($0, m.project)) }),
                  !questions.contains(where: { $0.topic.id == questionID(q, m.project) }) else { continue }
            questions.append((m.start.timeIntervalSince(now) <= 3600, question(q, m)))
        }
        // A meeting within the hour can't wait; otherwise what the user owes, then what a later meeting could answer.
        let all = questions.filter(\.soon).map(\.topic) + owed + questions.filter { !$0.soon }.map(\.topic) + late.map { theirs($0, now) }
        return all.filter { !left.contains($0.id) }
    }

    private static func owner(_ a: Action) -> String { (a.item.owner ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
    private static func firstName(_ s: String) -> String { s.split(separator: " ").first.map(String.init) ?? s }
    static func questionID(_ q: String, _ project: String) -> String { "q-\(MeetingLibrary.key(project))-\(MeetingLibrary.key(q))" }
    private static func quoted(_ s: String) -> String {
        "\u{201C}" + s.trimmingCharacters(in: CharacterSet(charactersIn: ". \n")) + "\u{201D}"
    }
    nonisolated static func day(_ d: Date) -> String { d.formatted(.dateTime.month(.abbreviated).day()) }
    private static func source(_ a: Action) -> String { "\(a.meetingTitle), \(day(a.meetingDate))" }

    private static func yours(_ a: Action, _ b: ActionDue.Bucket, _ now: Date) -> Topic {
        let when: String
        switch b {
        case .overdue: when = "was due \(a.due.map(day) ?? "already")"
        case .today: when = "is due today"
        default: when = "is first on your list"
        }
        let q = asDone(a.item.text, by: nil)
        return Topic(id: "a-" + a.item.id.uuidString, kind: .mine(meetingID: a.meetingID, actionID: a.item.id), subject: a.item.text,
                     say: "\(quoted(a.item.text)) \(when). Is it done?", why: a.reason, source: source(a), ask: q.ask,
                     under: a.due.map { "You said you\u{2019}d \(q.went ? "send" : "do") it \(near($0, now))" } ?? "From \(source(a))", yes: q.went ? "Yes, it went" : "Yes, it\u{2019}s done")
    }

    private static func theirs(_ a: Action, _ now: Date) -> Topic {
        let who = owner(a)
        return Topic(id: "a-" + a.item.id.uuidString, kind: .theirs(meetingID: a.meetingID, actionID: a.item.id, owner: who), subject: a.item.text,
                     say: "\(firstName(who)) has \(quoted(a.item.text)), due \(a.due.map(day) ?? "already"). I haven't heard that it's done. I would ask how it's going.",
                     why: a.reason, source: source(a), ask: asDone(a.item.text, by: firstName(who)).ask,
                     under: "It was due \(a.due.map { near($0, now) } ?? "already"). \(source(a))", yes: "Yes, it\u{2019}s done")
    }

    private static func question(_ q: String, _ m: Ahead) -> Topic {
        let time = m.start.clock
        let more = m.questions.count - 1
        return Topic(id: questionID(q, m.project), kind: .question(text: q, project: m.project, meeting: m.title), subject: q,
                     say: "\(m.title) is at \(time). " + (q.hasSuffix("?") ? "I would ask: \(quoted(q))" : "This is still open: \(quoted(q))"),
                     why: "Your \(m.project) page can't answer this yet." + (more == 1 ? " 1 more question is open." : more > 1 ? " \(more) more questions are open." : ""),
                     source: "From your calendar and the \(m.project) page", ask: q, under: "For \(m.title) at \(time)", yes: "I\u{2019}ll ask it")
    }

    // MARK: The card's words

    /// Words an action starts with, so "Book the room" can become "Did you book the room?".
    static func isVerb(_ w: String) -> Bool { verbs.contains(w.lowercased()) }
    private static let verbs: Set<String> = ["expand", "identify", "investigate", "log", "mark", "post", "reach", "reset", "rework", "track", "upgrade", "add", "agree", "approve", "arrange", "ask", "book", "bring", "build", "call", "check", "clean", "close", "collect", "compare", "confirm",
        "create", "decide", "draft", "email", "find", "finish", "fix", "follow", "get", "give", "invite", "list", "look", "make", "meet", "message", "move", "open", "order", "plan",
        "prepare", "propose", "pull", "put", "read", "remind", "reply", "request", "rerun", "review", "run", "schedule", "send", "set", "share", "sort", "start", "submit", "talk", "tell",
        "test", "train", "tune", "turn", "update", "upload", "work", "write"]

    /// An action as a question: "Send Priya the vendor list" is "Did the vendor list go to Priya?". `went`: it was something to send.
    static func asDone(_ text: String, by who: String?) -> (ask: String, went: Bool) {
        let t = text.trimmingCharacters(in: CharacterSet(charactersIn: ". \n"))
        var w = t.split(separator: " ").map(String.init)
        guard let verb = w.first?.lowercased(), verbs.contains(verb), w.count > 1 else { return ("Is this done? \(t)", false) }
        if verb == "send" {
            let articles = ["the", "a", "an", "my", "our"]
            var thing = "", to = ""
            if let i = w.lastIndex(where: { $0.lowercased() == "to" }), i > 1, i < w.count - 1 {
                thing = w[1..<i].joined(separator: " "); to = w[(i + 1)...].joined(separator: " ")
            } else if w.count > 3, w[1].first?.isUppercase == true, articles.contains(w[2].lowercased()) {
                thing = w[2...].joined(separator: " "); to = w[1]
            }
            if !thing.isEmpty { return ("Did \(yourWords(thing)) go to \(to)?", true) }
        }
        w[0] = verb
        return ("Did \(who ?? "you") \(who == nil ? yourWords(w.joined(separator: " ")) : w.joined(separator: " "))?", verb == "send")
    }

    private static func yourWords(_ s: String) -> String {
        s.split(separator: " ").map { $0.lowercased() == "my" ? "your" : $0.lowercased() == "me" ? "you" : String($0) }.joined(separator: " ")
    }

    /// "Monday" for a day close by, else "Dec 9".
    /// Short answers to the thing on top, for the box (0.65).
    static func replies(_ m: Matter?) -> [String] {
        guard let m else { return [] }
        return ["That\u{2019}s done", m.unknown.isEmpty && m.askWho.isEmpty ? nil : "I don\u{2019}t know yet", m.how.contains { $0.label == "WAITS ON IT" } ? "What waits on it?" : "Why does it matter?", "Say it shorter"].compactMap { $0 }
    }

    static func near(_ d: Date, _ now: Date, calendar: Calendar = .current) -> String {
        let n = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: d)).day ?? 0
        switch n {
        case 0: return "today"
        case 1: return "tomorrow"
        case -6 ... -1, 2...6: return d.formatted(.dateTime.weekday(.wide))
        default: return day(d)
        }
    }

    /// The project the headline is about: off track first, in the user's order.
    static func inDoubt(_ projects: [ProjectStatus], place: (ProjectStatus) -> Int? = { _ in nil }) -> ProjectStatus? {
        projects.filter { $0.level == .offTrack || $0.level == .atRisk }
            .sorted { a, b in
                // The user's own order first (0.35).
                let m = place(a) ?? 999, n = place(b) ?? 999
                if m != n { return m < n }
                if a.level != b.level { return a.level == .offTrack }
                let x = a.levelChangedAt ?? .distantPast, y = b.levelChangedAt ?? .distantPast
                return x != y ? x > y : a.name < b.name
            }
            .first
    }

    /// What stands under the headline (0.48): why, its dates, what changed, the other projects, and the day. Short sentences, each from the records; one with nothing to say is left out.
    static func brief(_ projects: [ProjectStatus], why: (ProjectStatus) -> String, meetings: [(title: String, start: Date)], now: Date = Date(), calendar: Calendar = .current, place: (ProjectStatus) -> Int? = { _ in nil }) -> [String] {
        let today = calendar.startOfDay(for: now), since = now.addingTimeInterval(-36 * 3600)
        func end(_ t: String) -> String { let c = t.trimmingCharacters(in: .whitespacesAndNewlines); return c.isEmpty || ".!?".contains(c.last ?? ".") ? c : c + "." }
        func day(_ d: Date) -> String { d.formatted(.dateTime.month(.abbreviated).day()) }
        func rows(_ p: ProjectStatus) -> [MilestoneOrder.Row] { MilestoneOrder.rows(p.open(.milestone).filter { $0.outOfPlan != true }, calendar: calendar).filter { $0.due != nil } }
        func passed(_ p: ProjectStatus) -> [MilestoneOrder.Row] { rows(p).filter { ($0.due ?? now) < today } }
        var out: [String] = []
        let focus = inDoubt(projects, place: place)
        if let p = focus {
            let reason = end(why(p))
            if !reason.isEmpty { out.append(reason) }
            let late = passed(p)
            if late.count > 1 { out.append("\(late.count) of its dates have passed.") }
            else if let l = late.first, let d = l.due { out.append("\(ProjectLine.title(l.item.text)) was due \(day(d)).") }
            if let n = rows(p).first(where: { ($0.due ?? .distantPast) >= today }), let d = n.due {
                let what = ProjectLine.title(n.item.text)
                // Its words often hold the day already.
                let said = [d.formatted(.dateTime.month(.abbreviated).day()), d.formatted(.dateTime.month(.wide).day())].contains { what.range(of: $0 + "(?![0-9])", options: [.regularExpression, .caseInsensitive]) != nil }
                out.append("Next on \(p.name): \(what)\(said ? "" : ", \(day(d))").")
            }
        }
        // The rest: who else is in trouble, and a status its own dates disagree with.
        let others = projects.filter { $0.id != focus?.id && $0.level != .unknown }
        for p in others where p.level == .offTrack || p.level == .atRisk {
            let r = why(p).trimmingCharacters(in: CharacterSet(charactersIn: ". \n"))
            out.append("\(p.name) is \(p.level.words.lowercased()) too" + (r.isEmpty ? "." : ": \(r)."))
            if out.count > 5 { break }
        }
        let fine = others.filter { $0.level == .onTrack }, doubt = fine.filter { !passed($0).isEmpty }.map(\.name)
        if !doubt.isEmpty {
            out.append(doubt.count <= 3 ? "\(NextStep.list(doubt)) \(doubt.count == 1 ? "is" : "are") marked on track, with dates that have passed." : "\(doubt.count) projects are marked on track, with dates that have passed.")
        } else if focus != nil, !fine.isEmpty { out.append(fine.count == 1 ? "\(fine[0].name) is on track." : "The other \(fine.count) are on track.") }
        // What changed since yesterday.
        for p in projects where (p.levelChangedAt ?? .distantPast) >= since && p.id != focus?.id && p.level == .onTrack && (p.previousLevel == .atRisk || p.previousLevel == .offTrack) { out.append("\(p.name) is back on track.") }
        let decided = projects.flatMap { p in p.items.filter { $0.kind == .decision && !$0.closed && $0.outOfPlan != true && $0.updatedAt >= since }.map { (name: p.name, item: $0) } }.max { $0.item.updatedAt < $1.item.updatedAt }
        if let d = decided { out.append("Decided on \(d.name): \(end(d.item.text))") }
        if let m = meetings.first {
            let at = m.start.formatted(date: .omitted, time: .shortened)
            out.append(meetings.count == 1 ? "1 meeting left today: \(m.title), \(at)." : "\(meetings.count) meetings left today. First is \(m.title), \(at).")
        }
        return out
    }

    /// Today's one line: the project in most trouble, and what's in doubt on it.
    static func headline(_ projects: [ProjectStatus], just: String? = nil, now: Date = Date(), calendar: Calendar = .current, place: (ProjectStatus) -> Int? = { _ in nil }) -> String {
        if let p = inDoubt(projects, place: place) {
            let next = MilestoneOrder.rows(p.open(.milestone).filter { $0.outOfPlan != true }, calendar: calendar).first { $0.due != nil }
            if let next {
                var words = ProjectLine.title(next.item.text).split(separator: " ").map(String.init)
                if words.count <= 3, let first = words.first {
                    // "Cutover" reads as a word in the middle of a line; "SSO" stays as it is.
                    if first.dropFirst() == first.dropFirst().lowercased()[...] { words[0] = first.lowercased() }
                    return "The \(p.name) \(words.joined(separator: " ")) is in doubt."
                }
            }
            return "\(p.name) is \(p.level.words.lowercased())."
        }
        if let just { return just }
        let known = projects.filter { $0.level != .unknown }
        return !known.isEmpty && known.count == projects.count ? "Everything is on track." : greeting(now, calendar: calendar)
    }

    // MARK: What Jonas says first

    static func greeting(_ now: Date = Date(), calendar: Calendar = .current) -> String {
        switch calendar.component(.hour, from: now) {
        case 4..<12: return "Good morning."
        case 12..<17: return "Good afternoon."
        default: return "Good evening."
        }
    }

    /// The point of the day in two or three sentences: the projects in most trouble or that just moved, then the newest
    /// decision. `why` gives a project's reason, nil when nothing says why.
    static func opening(projects: [ProjectStatus], just: String? = nil, why: (ProjectStatus) -> String?, now: Date = Date(), calendar: Calendar = .current) -> String {
        let since = now.addingTimeInterval(-36 * 3600)
        func moved(_ p: ProjectStatus) -> Bool { (p.levelChangedAt ?? .distantPast) >= since }
        func weight(_ p: ProjectStatus) -> Int {
            let base = p.level == .offTrack ? 2 : p.level == .atRisk ? 1 : 0
            return base * 2 + (moved(p) ? 1 : 0)
        }
        let worth = projects.filter { weight($0) > 0 && $0.level != .unknown }
            .sorted { weight($0) != weight($1) ? weight($0) > weight($1) : $0.name < $1.name }
        var lines = [greeting(now, calendar: calendar)]
        if let just { lines.append(just) }
        for p in worth.prefix(just == nil ? 2 : 1) {
            var line = "\(p.name) \(moved(p) ? "is now" : "is still") \(p.level.words.lowercased())"
            if let r = why(p) { line += ". " + r }
            lines.append(line + ".")
        }
        let decided = projects.flatMap { p in p.items.filter { $0.kind == .decision && !$0.closed && $0.updatedAt >= since }.map { (p.name, $0) } }
            .max { $0.1.updatedAt < $1.1.updatedAt }
        if let (name, d) = decided, lines.count < 3 {
            lines.append("Decided on \(name): \(d.text.trimmingCharacters(in: CharacterSet(charactersIn: ". \n"))).")
        }
        if lines.count == 1 { lines.append("Nothing has moved on your projects since yesterday.") }
        return lines.joined(separator: " ")
    }

    /// "Orion sync left 2 decisions and 3 actions, 1 of them yours." for a meeting that ended in the last two hours.
    static func justEnded(_ meetings: [Meeting], now: Date = Date()) -> String? {
        guard let m = meetings.filter({ m in m.summary != nil && m.endedAt.map { $0 <= now && now.timeIntervalSince($0) < 2 * 3600 } == true })
            .max(by: { $0.startedAt < $1.startedAt }) else { return nil }
        let decided = m.record?.decisions.count ?? 0
        let actions = (m.actions ?? []).filter { !$0.isMaybe && !$0.isDismissed }
        let mine = actions.filter { $0.mine == true }.count
        var parts: [String] = []
        if decided > 0 { parts.append(decided == 1 ? "1 decision" : "\(decided) decisions") }
        if !actions.isEmpty { parts.append((actions.count == 1 ? "1 action" : "\(actions.count) actions")) }
        guard !parts.isEmpty else { return "\(m.title) left nothing to do." }
        let yours = mine == 0 ? "" : actions.count == 1 ? ", yours" : ", \(mine) of them yours"
        return "\(m.title) left " + parts.joined(separator: " and ") + yours + "."
    }

    // MARK: Moving something

    /// The next weekday, in words the due date reader understands from any meeting's date: "Monday" and "Dec 28".
    static func nextWorkday(after now: Date = Date(), calendar: Calendar = .current) -> (name: String, due: String) {
        var d = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) ?? now
        while calendar.isDateInWeekend(d) { d = calendar.date(byAdding: .day, value: 1, to: d) ?? d.addingTimeInterval(86_400) }
        let f = DateFormatter()
        f.calendar = calendar
        f.timeZone = calendar.timeZone
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "MMM d"
        let due = f.string(from: d)
        f.dateFormat = "EEEE"
        return (f.string(from: d), due)
    }

    /// Today's meetings still to come, soonest first, and one that started in the last ten minutes (0.31).
    static func coming(_ list: [UpcomingMeeting], now: Date) -> [UpcomingMeeting] {
        list.filter { $0.start > now || (now.timeIntervalSince($0.start) < 600 && ($0.end ?? .distantFuture) > now) }.sorted { $0.start < $1.start }
    }

    /// Where "Move it to" goes: the workday after today, or after the day it's already due, so a move always moves it.
    /// `until`: the last day it stays off Today.
    static func nextMove(due: Date?, now: Date = Date(), calendar: Calendar = .current) -> (name: String, due: String, until: Date) {
        let from = max(due ?? now, now)
        let next = nextWorkday(after: from, calendar: calendar)
        var day = calendar.startOfDay(for: from)
        repeat { day = calendar.date(byAdding: .day, value: 1, to: day) ?? day.addingTimeInterval(86_400) } while calendar.isDateInWeekend(day)
        // A weekday's name is only clear within the week.
        let near = day.timeIntervalSince(calendar.startOfDay(for: now)) < 6.5 * 86_400
        return (near ? next.name : next.due, next.due, calendar.date(byAdding: .day, value: -1, to: day) ?? now)
    }

    /// What the user typed or said, with what it's about, so an answer like "she has it" makes sense in Ask.
    static func question(_ said: String, about t: Topic?) -> String {
        guard let t else { return said }
        return "About \(quoted(t.subject)): \(said)"
    }
}

/// What was settled on Today, and what the user left for another day. The lines last until the app closes; what was left
/// comes back tomorrow (this device only).
@MainActor
final class TodayLog: ObservableObject {
    static let shared = TodayLog()

    struct Line: Identifiable, Codable, Equatable {
        var id = UUID()
        let text: String
        /// Its place in the app's Undo list, when it changed something. That list is kept in memory only.
        var undo: UUID?
        /// The card it hid, to show again.
        var leftID: String?
        /// Put off to another day, whether or not that changed a date.
        var aside = false
        /// How to put it back once the Undo list has let go of it (0.31).
        var back: Back?
        /// The day it was handled: the list is only ever today's.
        var day = ""
    }

    /// What a line changed, and how it was before (0.31).
    enum Back: Codable, Equatable {
        case done(meeting: UUID, action: UUID)
        case due(meeting: UUID, action: UUID, was: String?, now: String?)
        case question(text: String, project: String, was: ProjectStatus.GapState?, now: ProjectStatus.GapState.State)
    }

    @Published private(set) var lines: [Line] = []
    /// Lines since the last stop, so the user is asked at most `TodayTalk.round` things in a row.
    @Published private(set) var inRound = 0
    @Published private var leftOn: [String: String]
    private static let key = "todayLeft"

    private static let linesKey = "todayLines"
    private let saved: UserDefaults

    init(saved: UserDefaults = .standard) {
        self.saved = saved
        leftOn = (saved.dictionary(forKey: Self.key) as? [String: String]) ?? [:]
        if !Demo.isOn, let d = saved.data(forKey: Self.linesKey), let l = try? JSONDecoder().decode([Line].self, from: d) { lines = l.filter { $0.day == Self.day() } }
    }

    /// What was handled today; yesterday's is gone at midnight.
    func shown(_ now: Date = Date()) -> [Line] { let today = Self.day(now); return lines.filter { $0.day == today } }

    /// Kept on this device, so a restart doesn't lose the way back.
    private func keep() {
        guard !Demo.isOn else { return }
        saved.set(try? JSONEncoder().encode(lines), forKey: Self.linesKey)
    }
    private func add(_ line: Line) {
        if lines.contains(where: { $0.day != line.day }) { inRound = 0 }
        lines = lines.filter { $0.day == line.day } + [line]
        inRound += 1
        keep()
    }

    nonisolated static func day(_ now: Date = Date()) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: now)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    func left(_ now: Date = Date()) -> Set<String> {
        let today = Self.day(now)
        return Set(leftOn.filter { $0.value >= today }.keys)
    }

    func leave(_ id: String, _ text: String, now: Date = Date()) {
        hide(id, until: now, now: now)
        let line = Line(text: text, undo: nil, leftID: id, aside: true, day: Self.day(now))
        add(line)
        UndoCenter.shared.record(text) { [weak self] in self?.show(id); self?.remove(line.id) }
    }

    /// The last day it stays off Today, by id.
    private func hide(_ id: String, until: Date, now: Date = Date()) {
        let today = Self.day(now)
        leftOn = leftOn.filter { $0.value >= today }
        leftOn[id] = Self.day(until)
        saved.set(leftOn, forKey: Self.key)
    }

    private func show(_ id: String) {
        leftOn[id] = nil
        saved.set(leftOn, forKey: Self.key)
    }

    /// Runs a change and keeps a line for it, only when something really changed. `leaving`: moved to another day, so it's off
    /// Today until then even when it's still first on the list (0.15.1).
    func did(_ text: String, leaving: (id: String, until: Date)? = nil, back: Back? = nil, _ change: () -> Void) {
        let before = UndoCenter.shared.recent.first?.id
        change()
        guard let entry = UndoCenter.shared.recent.first?.id, entry != before else { return }
        let line = Line(text: text, undo: entry, leftID: leaving?.id, aside: leaving != nil, back: back, day: Self.day())
        add(line)
        if let leaving { hide(leaving.id, until: leaving.until) }
        UndoCenter.shared.whenUndone(entry) { [weak self] in
            if let leaving { self?.show(leaving.id) }
            self?.remove(line.id)
        }
    }

    /// Whether Undo would still do something: not once what it changed has been changed again since.
    func canUndo(_ line: Line, in store: MeetingStore) -> Bool {
        if let e = line.undo, UndoCenter.shared.recent.contains(where: { $0.id == e }) { return true }
        func action(_ m: UUID, _ a: UUID) -> ActionItem? { store.meeting(m)?.actions?.first { $0.id == a } }
        switch line.back {
        case .done(let m, let a): return action(m, a)?.done == true
        case .due(let m, let a, _, let now): return action(m, a).map { !$0.done && $0.due == now } ?? false
        case .question(let q, let p, _, let now): return store.project(named: p)?.gapState(q)?.state == now
        case nil: return line.undo == nil && line.leftID != nil
        }
    }

    /// The app's own Undo while it has it, else put back from what the line remembers.
    func undo(_ line: Line, in store: MeetingStore? = nil) {
        if let e = line.undo, UndoCenter.shared.recent.contains(where: { $0.id == e }) { UndoCenter.shared.undo(e); return }
        if let store, line.back != nil {
            guard canUndo(line, in: store) else { return }
            switch line.back {
            case .done(let m, let a): store.setAction(meetingID: m, actionID: a, done: false)
            case .due(let m, let a, let was, _): store.updateAction(meetingID: m, actionID: a, label: "Date put back") { $0.due = was }
            case .question(let q, let p, let was, _):
                store.setGap(q, was?.state, answer: was?.answer, in: p)
                AskedHere.shared.forget(q)
            case nil: break
            }
        }
        if let id = line.leftID { show(id) }
        remove(line.id)
    }

    func keepGoing() { inRound = 0 }

    /// "2 done, 3 for another day": what the folded line says.
    var words: String {
        let list = shown(), aside = list.filter(\.aside).count, done = list.count - aside
        return [done > 0 ? "\(done) done" : nil, aside > 0 ? "\(aside) for another day" : nil].compactMap { $0 }.joined(separator: ", ")
    }

    private func remove(_ id: UUID) {
        guard lines.contains(where: { $0.id == id }) else { return }
        lines.removeAll { $0.id == id }
        inRound = max(inRound - 1, 0)
        keep()
    }
}

extension Date {
    /// "9:00": a time today, short enough for a label. A 24-hour clock stays as it is.
    var clock: String {
        formatted(date: .omitted, time: .shortened).replacingOccurrences(of: #"[\s\u202F]*[AaPp]\.?[Mm]\.?$"#, with: "", options: .regularExpression)
    }
}

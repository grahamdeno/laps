import Foundation

// Projects, from its purpose (0.56, drawings 52 and 53 A, approved 2026-12-29): see where work is stuck across every project, and leave knowing the one thing to push and who can move it.
// Today and Projects share this one pick. Worked out on the device from what's already kept; nothing new is stored.

/// Something that's stuck, or may be.
struct Stuck: Equatable, Identifiable {
    struct Held: Equatable { var title: String; var date: Date? }
    var project: String
    /// Its place in the user's order.
    var place: Int?
    var itemID: UUID
    /// "date" for a milestone, "ask" for help needed from outside.
    var kind: String
    var title: String
    var was: String
    var due: Date?
    var holder: String?
    /// The user has it themself (0.68).
    var yours = false
    /// What waits on it, nearest first. Only links the user confirmed.
    var held: [Held] = []
    /// The last time a meeting said it, and the words.
    var heard: Date
    var said = ""
    var from = ""
    var meeting: UUID?

    var ref: Matter.Ref { .init(kind: kind, id: itemID.uuidString, project: project, was: was, meeting: nil) }
    var id: String { Matter.id([ref]) }
    func isLate(_ now: Date, _ calendar: Calendar = .current) -> Bool { due.map { calendar.startOfDay(for: $0) < calendar.startOfDay(for: now) } ?? false }
}

/// One thing may wait on another, and only the user can say. Asked instead of shouting.
struct MaybeStuck: Equatable { var project: String; var from: String; var to: String; var title: String; var waits: String; var who: String? }

enum Push {
    /// Something nobody has said in this long may be finished, so it's never what to push.
    static let fresh: TimeInterval = 30 * 86_400
    static let askFresh: TimeInterval = 14 * 86_400

    private static func words(_ i: ProjectStatus.Item) -> (at: Date, said: String, from: String, meeting: UUID?) {
        let s = i.sources.max { $0.date < $1.date }, quoted = i.sources.filter { !($0.heard ?? "").isEmpty }.max { $0.date < $1.date }
        return (s?.date ?? i.updatedAt, quoted?.heard ?? "", quoted.map { "\($0.meetingTitle), \($0.date.formatted(.dateTime.month(.wide).day()))" } ?? "", quoted?.meetingID)
    }

    /// What's stuck on one project: a step others wait on that's late, or due within two weeks with nobody on it; and help from outside that was asked for lately.
    static func stuck(_ page: ProjectStatus, _ work: ProductWork, place: Int?, now: Date, calendar: Calendar = .current) -> [Stuck] {
        var out: [Stuck] = []
        let today = calendar.startOfDay(for: now)
        for s in work.steps where s.state != .done {
            guard let id = s.itemID, let item = page.items.first(where: { $0.id == id }), !item.closed, item.outOfPlan != true else { continue }
            let held = work.heldUp(by: s.id)
            guard !held.isEmpty else { continue }
            let w = words(item), late = s.state == .late, holder = item.holder ?? s.who
            guard now.timeIntervalSince(max(w.at, item.updatedAt)) < fresh else { continue }
            guard late || holder == nil && (s.date.map { $0.timeIntervalSince(today) < 14 * 86_400 } ?? false) else { continue }
            out.append(Stuck(project: page.name, place: place, itemID: id, kind: "date", title: s.title, was: item.text, due: s.date, holder: holder,
                             held: held.map { .init(title: $0.title, date: $0.date) }, heard: w.at, said: w.said, from: w.from, meeting: w.meeting))
        }
        for i in page.open(.ask) where i.outOfPlan != true && (i.confirmed || i.heardCount > 1) {
            let w = words(i)
            guard now.timeIntervalSince(w.at) < askFresh else { continue }
            out.append(Stuck(project: page.name, place: place, itemID: i.id, kind: "ask", title: ProjectLine.title(i.text), was: i.text, due: nil, holder: i.holder, heard: w.at, said: w.said, from: w.from, meeting: w.meeting))
        }
        return out
    }

    /// How much it's worth pushing. `needed`: Today's own reading already says it needs the user.
    static func weight(_ s: Stuck, needed: Bool, now: Date) -> Int {
        var n = needed ? 3 : 0
        if s.isLate(now) { n += 3 }
        if s.holder == nil { n += 1 }
        n += min(s.held.count, 3) * 2
        if let first = s.held.compactMap(\.date).min() {
            let days = first.timeIntervalSince(now) / 86_400
            n += days <= 7 ? 3 : days <= 21 ? 2 : days <= 45 ? 1 : 0
        }
        if let p = s.place { n += p == 1 ? 3 : p <= 3 ? 1 : 0 }
        return n
    }

    /// The most worth pushing first. Never a tie: the same facts always give the same order.
    static func ranked(_ all: [Stuck], needed: (Stuck) -> Bool, now: Date) -> [Stuck] {
        all.map { (s: $0, w: weight($0, needed: needed($0), now: now)) }
            .sorted { a, b in
                if a.w != b.w { return a.w > b.w }
                let x = a.s.held.compactMap(\.date).min() ?? a.s.due ?? .distantFuture, y = b.s.held.compactMap(\.date).min() ?? b.s.due ?? .distantFuture
                return x != y ? x < y : a.s.id < b.s.id
            }.map(\.s)
    }

    // MARK: Words

    static func near(_ d: Date, _ now: Date) -> String { TodayTalk.near(d, now) }
    /// A day ahead with its date: "Wednesday, January 6" can't be read as yesterday (0.73).
    static func ahead(_ d: Date, _ now: Date) -> String {
        let n = TodayTalk.near(d, now), day = TodayTalk.day(d)
        return d < now || ["today", "tomorrow", day].contains(n) ? n : "\(n), \(day)"
    }
    /// The title without the project's own name in it: "Orion is stuck on Orion access" says it twice (0.73).
    static func bare(_ title: String, _ project: String) -> String {
        let p = NSRegularExpression.escapedPattern(for: project)
        let t = title.replacingOccurrences(of: "(?i)\\b\(p)\\b(?!['\u{2019}-]) ", with: "", options: .regularExpression).trimmingCharacters(in: .whitespaces)
        return t.count < 4 ? title : t.prefix(1).uppercased() + t.dropFirst()
    }

    /// "Orion is stuck on test access". An ask reads as what's needed.
    static func headline(_ s: Stuck) -> String {
        // Whole: cut off, it left out what mattered (0.68).
        let t = bare(s.title, s.project)
        return s.kind == "ask" ? "\(s.project) needs \(Tell.lower(t))" : "\(s.project) is stuck on \(Tell.lower(t))"
    }

    static func why(_ s: Stuck, now: Date) -> String {
        var out: [String] = []
        if let d = s.due { out.append(s.isLate(now) ? "It was due \(near(d, now))." : "It\u{2019}s due \(ahead(d, now)).") }
        if let f = s.held.first {
            let when = f.date.map { " \($0 < now ? "It was" : "It\u{2019}s") due \(ahead($0, now))." } ?? ""
            out.append(s.held.count == 1 ? "\(f.title) waits on it.\(when)" : "\(s.held.count) things wait on it. The first is \(Tell.the(f.title))\(f.date.map { ", \($0 < now ? "was due" : "due") \(near($0, now))" } ?? "").")
        }
        if s.kind == "ask" { out.append("It last came up \(near(s.heard, now)), and nobody has said it\u{2019}s sorted.") }
        out.append(s.yours ? "You have it." : s.holder.map { "\(MeetingBrief.first($0)) has it." } ?? "No owner heard yet.")
        return out.joined(separator: " ")
    }

    /// As one of Today's matters, so both pages do the same things with it. `could`: who'd most likely take it when nobody has it.
    static func matter(_ s: Stuck, could: String?, now: Date) -> Matter {
        var m = Matter(id: s.id, project: s.project, title: headline(s), line: why(s, now: now))
        m.refs = [s.ref]
        let it = Tell.the(s.title)
        if s.yours {
            // Nobody to ask or tell: it's the user's own.
        } else if s.kind == "ask" {
            // Help the project needs is said as a need (0.75): "take the approvers to clear the requests" made no sense.
            if let w = s.holder ?? could {
                let need = Tell.lower(bare(s.title, s.project)).trimmingCharacters(in: CharacterSet(charactersIn: ". "))
                m.tell = [.init(who: w, words: "\(MeetingBrief.first(w)), \(s.project) needs \(need). \(s.holder == nil ? "Can you help, or tell me who can?" : "Where does that stand?")")]
                m.askWho = w
            }
            m.unknown = s.holder == nil ? "Who can help with this?" : "Is this sorted?"
        } else if let h = s.holder {
            let due = s.due.map { d in s.isLate(now) ? " It was due \(near(d, now))" : " It\u{2019}s due \(near(d, now))" } ?? ""
            let waits = s.held.first.map { "\(due.isEmpty ? " " : ", and ")\(due.isEmpty ? Tell.the($0.title).prefix(1).uppercased() + Tell.the($0.title).dropFirst() : Tell.the($0.title)) waits on it" } ?? ""
            m.tell = [.init(who: h, words: "\(MeetingBrief.first(h)), where are we on \(it) for \(s.project)?\(due)\(waits)\(due.isEmpty && waits.isEmpty ? "" : ".") What would help you finish it?")]
            m.askWho = h
            m.unknown = "When will \(it) be done?"
        } else if let c = could {
            m.tell = [.init(who: c, words: "\(MeetingBrief.first(c)), nobody has \(Tell.the(bare(s.title, s.project))) on \(s.project) yet. Can you take it, or tell me who should?\(s.held.first.map { " \($0.title) waits on it\($0.date.map { ", \($0 < now ? "and was due" : "due") \(ahead($0, now))" } ?? "")." } ?? "")")]
            m.askWho = c
            m.unknown = "Who can take \(it)?"
        }
        if !s.said.isEmpty { m.how.append(.init(label: "HEARD", text: "\u{201C}\(s.said)\u{201D}", from: s.from, meeting: s.meeting)) }
        for h in s.held.prefix(4) { m.how.append(.init(label: "WAITS ON IT", text: h.title, from: h.date.map { "\($0 < now ? "Was due" : "Due") \(ahead($0, now))" } ?? "No date yet")) }
        return m
    }
}

/// How a project stands in one honest line (0.56). The same mark everywhere, so two places never disagree.
struct ProjectStand: Equatable {
    /// Something needs a look; nothing known is in the way; or there isn't enough to say. Silence is never a tick.
    enum Mark: Equatable { case warn, fine, unknown
        var words: String { self == .warn ? "Needs a look" : self == .fine ? "Moving" : "Not enough known" }
    }
    var mark: Mark
    var text: String
    static let quiet = 10

    /// `asked`: someone was written to about what's stuck and hasn't answered. `last`: its newest meeting.
    static func make(_ page: ProjectStatus, stuck: Stuck?, asked: String?, last: Date?, signals: [String], now: Date, calendar: Calendar = .current) -> ProjectStand {
        if let asked { return .init(mark: .warn, text: "Waiting on \(asked)") }
        if let s = stuck { return .init(mark: .warn, text: s.kind == "ask" ? "Needs \(Tell.lower(s.title))" : "Stuck on \(Tell.lower(s.title))") }
        let today = calendar.startOfDay(for: now), rows = MilestoneOrder.rows(page.open(.milestone).filter { $0.outOfPlan != true })
        // One nobody has mentioned for a month may be done: it isn't called late.
        let late = rows.filter { r in (r.due.map { $0 < today } ?? false) && now.timeIntervalSince(max(r.item.updatedAt, r.item.sources.map(\.date).max() ?? .distantPast)) < Push.fresh }
        if let r = late.first, let d = r.due {
            return .init(mark: .warn, text: "\(ProjectLine.title(r.item.text)) was due \(Push.near(d, now))" + (late.count > 1 ? ", and \(late.count - 1) more" : ""))
        }
        if page.level == .atRisk || page.level == .offTrack {
            let why = StatusReport.say(page, signals: signals)
            return .init(mark: .warn, text: why.isEmpty ? page.level.words : why.hasSuffix(".") ? String(why.dropLast()) : why)
        }
        let next = rows.first { ($0.due ?? .distantPast) >= today }.flatMap { r in r.due.map { "Next: \(ProjectLine.title(r.item.text)), \(Push.near($0, now))" } }
        guard let last else { return .init(mark: .unknown, text: next ?? "Nothing heard yet") }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: last), to: today).day ?? 0
        if days >= quiet { return .init(mark: .unknown, text: "Not enough known. Last heard \(days) days ago") }
        if page.level == .unknown { return .init(mark: .unknown, text: next.map { "No status yet. \($0)" } ?? "No status yet") }
        return .init(mark: .fine, text: next.map { "Moving. \($0)" } ?? "Moving. No dates yet")
    }
}

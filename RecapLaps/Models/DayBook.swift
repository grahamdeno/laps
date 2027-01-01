import Foundation

// Today, worked through (0.49, approved 2026-12-29). In the evening, after a meeting and in the morning Jonas joins what's known about one thing (an action, a question, a risk, a date, a ticket) into one
// matter with one next step, and follows it until it's finished. Kept in jobs.json with the other things Jonas makes; never sent to Google Drive.

/// One thing that needs the user, with everything it rests on.
struct Matter: Codable, Equatable, Identifiable {
    struct Ref: Codable, Equatable, Hashable {
        /// "date", "risk", "action", "question" or "ticket".
        var kind: String
        /// An item's or action's id, a question's words, or a Jira key.
        var id: String
        var project = ""
        /// The words it had, so a change made since can be told.
        var was = ""
        /// For an action: its meeting.
        var meeting: UUID?
    }
    struct Choice: Codable, Equatable, Identifiable {
        var id = UUID()
        var label = ""
        var why = ""
        /// "2027-01-19", for a new date.
        var date = ""
        /// Who gets it.
        var who = ""
        /// What it changes in Jira, on the user's list only.
        var edits: [JiraFix.Edit] = []
        var best = false
        /// The one thing in the matter it changes.
        var ref: Ref?
        var day: Date? { JiraBook.day(date) }
    }
    struct Step: Codable, Equatable { var label = ""; var text = ""; var from = ""; var meeting: UUID? }
    /// Words for someone it changes something for. "{date}" stands for the date chosen.
    struct Say: Codable, Equatable { var who = ""; var words = "" }
    /// Something that may be the same thing, for the user to say.
    struct Same: Codable, Equatable { var ref: Ref; var title = ""; var why = "" }

    var id: String
    var project = ""
    var title = ""
    var line = ""
    /// The evening's words for it: "Did you send Dana the vendor list?"
    var check = ""
    var refs: [Ref] = []
    var choices: [Choice] = []
    var unknown = ""
    var askWho = ""
    var minutes: Int?
    var how: [Step] = []
    var tell: [Say] = []
    var same: Same?
    var team: [String] = []
    /// When a meeting last changed it, after the day was worked through (0.75). Nil: it's as old as the run.
    var at: Date? = nil
    /// Why it comes where it does in today's order (0.75).
    var place: String? = nil
    /// What is true once it's done, when the records say so (0.76): "People can see what the system is doing".
    var outcome: String? = nil
    /// What happens once it's done, in a sentence starting with "Then" (0.77).
    var then: String? = nil
    /// What it sets free, step by step, the last one what it's all for (0.77).
    struct Free: Codable, Equatable { var what = ""; var under = "" }
    var frees: [Free]? = nil
    /// The user put it on today themselves.
    var added: Date? = nil

    /// The same matter keeps its id from one run to the next: it goes by the weightiest thing in it.
    static func id(_ refs: [Ref]) -> String {
        lead(refs).map { "m-\($0.kind)-" + ($0.kind == "question" ? MeetingLibrary.key($0.id) : $0.id) } ?? "m-"
    }
    static func lead(_ refs: [Ref]) -> Ref? {
        let order = ["date", "risk", "action", "question", "ticket", "ask"]
        return refs.min { (order.firstIndex(of: $0.kind) ?? 9, $0.id) < (order.firstIndex(of: $1.kind) ?? 9, $1.id) }
    }
    /// What it's named for: only this is ever finished with it.
    var lead: Ref? { Self.lead(refs) }
    func ref(_ kind: String) -> Ref? { refs.first { $0.kind == kind } }
    var best: Choice? { choices.first(where: \.best) ?? choices.first }

    /// The words to send, with the date chosen in them.
    static func words(_ s: String, date: Date?) -> String {
        let day = date.map { $0.formatted(.dateTime.month(.wide).day()) } ?? "the new date"
        return s.replacingOccurrences(of: "{date}", with: day)
    }
}

/// One time Jonas worked through everything.
struct DayRun: Codable, Equatable, Identifiable {
    struct Line: Codable, Equatable { var project: String; var text: String }
    var id = UUID()
    var madeAt = Date()
    /// What changed, what's known now that wasn't, and what that does to the plan.
    var changed: [String] = []
    var known: [String] = []
    var plan = ""
    /// What the user can say out loud, for each project.
    var say: [Line] = []
    var matters: [Matter] = []
    /// The meetings it read. One deleted for good takes the run with it.
    var meetings: [UUID] = []
    /// Everything it was given that was Jira's was this old.
    var jiraAt: Date?
    /// Meetings added to it since, a small update each time (0.75): when the last one was, what it was after, and which are in.
    var updatedAt: Date? = nil
    var updatedAfter: String? = nil
    var covered: [UUID]? = nil
    /// What today is about, in a sentence (0.75).
    var opening: String? = nil

    /// When what it says was last true.
    var asOf: Date { max(madeAt, updatedAt ?? .distantPast) }
}

/// What the user did with a matter, kept from one run to the next.
struct MatterMark: Codable, Equatable, Identifiable {
    var id: String
    /// "", "settled" (decided, someone may still have to hear), "done" or "dropped".
    var state = ""
    var title = ""
    var date = ""
    /// Days the user said "Not today", as "2026-12-29".
    var putOff: [String] = []
    var told: [String] = []
    /// Their answer to "Same thing?", by the other one's id.
    var same: [String: Bool] = [:]
    var inJira = false
    /// "Decide after 10:00": away until then, and not counted as put off.
    var hiddenUntil: Date?
    var project = ""
    /// Meetings it came from: one deleted for good takes it along.
    var meetings: [UUID] = []
    var at = Date()

    /// After this many days it asks what to do with it.
    static let tooOften = 3
    func isAway(_ today: String, _ now: Date) -> Bool { putOff.contains(today) || (hiddenUntil ?? .distantPast) > now }
    var isStuck: Bool { state.isEmpty && Set(putOff).count >= Self.tooOften }
}

/// Something the user told people, so Jonas can say when it stops being true.
struct Told: Codable, Equatable, Identifiable {
    var id = UUID()
    var to: String
    var words: String
    var projects: [String] = []
    var at = Date()
}

/// What became of a question in the meeting it was to be asked in.
struct HeardAnswer: Codable, Equatable, Identifiable {
    var id = UUID()
    var meetingID: UUID
    var meetingTitle: String
    var question: String
    var project = ""
    var answered: Bool
    var answer = ""
    var quote = ""
    /// Dealt with: "yes", "ask" or "dropped".
    var state = ""
    var at = Date()
    /// The user's own action this says is finished, waiting for their yes (0.76).
    var action: UUID? = nil
}

/// What Today is about right now.
enum DayMoment: Equatable {
    case morning, between, evening

    /// `had`: a meeting today already started. `next`: the first one still to come.
    static func now(_ now: Date, had: Bool, next: Date?, calendar: Calendar = .current) -> DayMoment {
        let h = calendar.component(.hour, from: now)
        if h >= 18 || (h >= 16 && next == nil) { return .evening }
        if h < 4 { return .evening }
        return had && next != nil ? .between : .morning
    }
}

enum DayRules {
    /// Whether everything should be worked through again. `tried`: the last attempt, whether or not it worked. `fresh`: there's something it hasn't read.
    static func isDue(last: Date?, tried: Date?, fresh: Bool, today: Int, now: Date, onlyNew: Bool = false, updated: Bool = false, calendar: Calendar = .current) -> Bool {
        guard today < 4, tried.map({ now.timeIntervalSince($0) > 45 * 60 }) ?? true else { return false }
        guard let last else { return true }
        if onlyNew, !fresh, !updated { return false }
        let age = now.timeIntervalSince(last)
        guard age > 45 * 60 else { return false }
        switch calendar.component(.hour, from: now) {
        // A new day is worked through once, new things or not: yesterday's page never stands under today's name (0.73, his ask).
        case 4..<12: return fresh || !calendar.isDate(last, inSameDayAs: now)
        case 12..<16: return !calendar.isDate(last, inSameDayAs: now)
        // After small updates through the day, the evening reads everything once (0.75).
        default: return fresh || age > 10 * 3600 || (updated && (!calendar.isDate(last, inSameDayAs: now) || calendar.component(.hour, from: last) < 16))
        }
    }

    /// The matters still to deal with, in Jonas's order, without what was put off today. `open`: whether what it's about is still open.
    static func live(_ run: DayRun?, marks: [MatterMark], today: String, now: Date = Date(), open: (Matter) -> Bool) -> [Matter] {
        guard let run else { return [] }
        let by = Dictionary(marks.map { ($0.id, $0) }, uniquingKeysWith: { a, b in a.at >= b.at ? a : b })
        return run.matters.filter { m in
            guard let k = by[m.id] else { return open(m) }
            let raised = max(run.madeAt, m.at ?? .distantPast)
            if k.isAway(today, now) { return false }
            switch k.state {
            // Finished or dropped, and brought up again by something newer.
            case "done", "dropped": return raised > k.at && open(m)
            case "settled": return raised > k.at ? open(m) : !left(m, k).isEmpty
            default: return open(m)
            }
        }
    }

    /// People who still have to hear about it.
    static func left(_ m: Matter, _ k: MatterMark) -> [Matter.Say] { m.tell.filter { s in !k.told.contains { KnowHow.plain($0) == KnowHow.plain(s.who) } } }
}

extension WorkBook {
    /// What the user did with it. Brought up again by a newer run, what they decided the time before no longer counts.
    func matterMark(_ id: String) -> MatterMark? {
        guard var k = matters.last(where: { $0.id == id }) else { return nil }
        if !k.state.isEmpty, let run = days.max(by: { $0.madeAt < $1.madeAt }), max(run.madeAt, run.matters.first { $0.id == id }?.at ?? .distantPast) > k.at { k.state = ""; k.date = ""; k.told = []; k.inJira = false }
        return k
    }
    mutating func mark(_ m: Matter, _ change: (inout MatterMark) -> Void) {
        var k = matterMark(m.id) ?? MatterMark(id: m.id, title: m.title)
        k.title = m.title
        k.project = m.project
        k.meetings = Array(Set(k.meetings + m.refs.compactMap(\.meeting) + m.how.compactMap(\.meeting)))
        change(&k)
        k.at = Date()
        matters.removeAll { $0.id == m.id }
        matters.append(k)
    }
}

extension ActionDue {
    /// "Jan 19": a day in words the due date reader understands from any meeting's date.
    static func words(_ d: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.month, .day], from: d)
        return "\(["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"][(c.month ?? 1) - 1]) \(c.day ?? 1)"
    }
}

/// What Jira has now beside what Jonas suggests (0.49): crossed out, or BLANK.
struct NowNew: Equatable, Identifiable {
    var field: String
    /// Empty: there's nothing there now.
    var now: [String]
    var new: [String]
    var id: String { field + new.joined() }

    static func title(_ field: String) -> String {
        switch field {
        case "Summary": return "Title"
        case "Component/s": return "Team"
        case "Acceptance Criteria": return "Done when"
        case "Epic Link": return "Epic"
        case "Parent Link": return "Initiative"
        case "Assignee": return "Who has it"
        case JiraBook.targetStart: return "Starts"
        case JiraBook.targetEnd: return "Ends"
        case "Issue link": return "Link"
        default: return field
        }
    }

    /// `name`: an item's title by its key, for a parent.
    static func make(_ field: String, from: String, to: String, name: (String) -> String? = { _ in nil }) -> NowNew {
        func words(_ v: String) -> [String] {
            let t = v.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !t.isEmpty else { return [] }
            switch field {
            case "Acceptance Criteria": let l = JiraItem.lines(t); return l.isEmpty ? [t] : l
            case JiraBook.targetStart, JiraBook.targetEnd: return [JiraBook.day(t).map(JiraReview.day) ?? t]
            case "Assignee": return [PersonName.clean(t)]
            case "Epic Link", "Parent Link": return [name(t).map { "\($0), \(t)" } ?? t]
            default: return [t]
            }
        }
        return NowNew(field: title(field), now: words(from), new: words(to))
    }

    /// One suggested change against the item as it is. A link has nothing now, unless it's there.
    static func edit(_ e: JiraFix.Edit, _ book: JiraBook, name: @escaping (String) -> String?) -> NowNew {
        guard e.act != "link" else { return NowNew(field: "Link", now: [], new: ["\(e.field) \(name(e.to).map { "\($0), \(e.to)" } ?? e.to)"]) }
        return make(e.field, from: book.item(e.key)?.value(e.field) ?? "", to: e.to, name: name)
    }

    /// "Ends: now Jan 8. New: Jan 19."
    var spoken: String { "\(field). Now \(now.isEmpty ? "blank" : now.joined(separator: ", ")). New: \(new.isEmpty ? "blank" : new.joined(separator: ", "))" }
}

extension JiraItem {
    /// A field's value as the change list writes it.
    func value(_ field: String) -> String {
        switch field {
        case "Summary": return summary
        case "Description": return description
        case "Component/s": return components.joined(separator: ", ")
        case "Acceptance Criteria": return acceptance
        case "Parent Link", "Epic Link": return parent ?? ""
        case "Priority": return priority ?? ""
        case "Assignee": return assignee ?? ""
        case "Status": return status
        case "PI": return pi ?? ""
        case "Sprint": return sprint ?? ""
        case JiraBook.targetStart: return JiraBook.dayText(targetStart)
        case JiraBook.targetEnd: return JiraBook.dayText(targetEnd)
        default: return ""
        }
    }
}

// MARK: Reading it

/// A field that's missing or of another shape reads as its default, so one odd field never loses the rest.
private extension KeyedDecodingContainer {
    func get<T: Decodable>(_ k: Key, _ or: T) -> T { ((try? decodeIfPresent(T.self, forKey: k)) ?? nil) ?? or }
    func maybe<T: Decodable>(_ k: Key) -> T? { (try? decodeIfPresent(T.self, forKey: k)) ?? nil }
    func list<T: Decodable>(_ k: Key) -> [T] { ((try? decodeIfPresent([Lossy<T>].self, forKey: k)) ?? []).compactMap(\.value) }
}

extension Matter.Ref {
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        self.init(kind: try c.decode(String.self, forKey: .kind), id: try c.decode(String.self, forKey: .id), project: c.get(.project, ""), was: c.get(.was, ""), meeting: c.maybe(.meeting))
    }
}
extension Matter.Choice {
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        self.init(id: c.get(.id, UUID()), label: c.get(.label, ""), why: c.get(.why, ""), date: c.get(.date, ""), who: c.get(.who, ""), edits: c.list(.edits), best: c.get(.best, false), ref: c.maybe(.ref))
    }
}
extension Matter {
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        self.init(id: try c.decode(String.self, forKey: .id), project: c.get(.project, ""), title: c.get(.title, ""), line: c.get(.line, ""), check: c.get(.check, ""), refs: c.list(.refs), choices: c.list(.choices), unknown: c.get(.unknown, ""),
                  askWho: c.get(.askWho, ""), minutes: c.maybe(.minutes), how: c.list(.how), tell: c.list(.tell), same: c.maybe(.same), team: c.get(.team, []), at: c.maybe(.at), place: c.maybe(.place), outcome: c.maybe(.outcome), then: c.maybe(.then), frees: c.maybe(.frees), added: c.maybe(.added))
    }
}
extension DayRun {
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        self.init(id: c.get(.id, UUID()), madeAt: try c.decode(Date.self, forKey: .madeAt), changed: c.get(.changed, []), known: c.get(.known, []), plan: c.get(.plan, ""), say: c.list(.say), matters: c.list(.matters), meetings: c.get(.meetings, []), jiraAt: c.maybe(.jiraAt),
                  updatedAt: c.maybe(.updatedAt), updatedAfter: c.maybe(.updatedAfter), covered: c.maybe(.covered), opening: c.maybe(.opening))
    }
}
extension MatterMark {
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        self.init(id: try c.decode(String.self, forKey: .id), state: c.get(.state, ""), title: c.get(.title, ""), date: c.get(.date, ""), putOff: c.get(.putOff, []), told: c.get(.told, []), same: c.get(.same, [:]), inJira: c.get(.inJira, false),
                  hiddenUntil: c.maybe(.hiddenUntil), project: c.get(.project, ""), meetings: c.get(.meetings, []), at: c.get(.at, .distantPast))
    }
    /// Two devices' marks: the later decision, with everyone told and every day put off on either.
    static func both(_ a: MatterMark, _ b: MatterMark) -> MatterMark {
        var k = a.at >= b.at ? a : b
        let o = a.at >= b.at ? b : a
        if k.state == o.state { k.told += o.told.filter { !k.told.contains($0) } }
        k.putOff += o.putOff.filter { !k.putOff.contains($0) }
        k.same.merge(o.same) { mine, _ in mine }
        k.meetings += o.meetings.filter { !k.meetings.contains($0) }
        return k
    }
}

/// What a meeting changed on Today, added to the day's run without reading everything again (0.75, approved 2026-12-31).
struct DayUpdate: Equatable {
    /// Ids of matters it settled.
    var gone: [String] = []
    /// New ones, and ones it changed, whole.
    var matters: [Matter] = []
    var changed: [String] = []
    var known: [String] = []

    static let most = 7

    /// The order the user was reading in stays: a changed one keeps its place, and a new one comes after the first.
    func on(_ run: DayRun, after title: String, meetings: [UUID], now: Date = Date()) -> DayRun {
        var r = run
        r.matters.removeAll { gone.contains($0.id) }
        for new in matters {
            var m = new
            m.at = now
            let same = r.matters.indices.filter { r.matters[$0].id == m.id || !Set(r.matters[$0].refs).isDisjoint(with: m.refs) }
            if let first = same.first {
                r.matters[first] = m
                for i in same.dropFirst().reversed() { r.matters.remove(at: i) }
            } else { r.matters.insert(m, at: min(1, r.matters.count)) }
        }
        r.matters = Array(r.matters.prefix(Self.most + r.matters.filter { $0.added != nil }.count))
        r.changed = Array((changed + r.changed).prefix(3))
        r.known = Array((known + r.known).prefix(2))
        // What was said out loud about a project may no longer hold.
        let touched = Set(matters.map(\.project))
        if !matters.isEmpty || !gone.isEmpty { r.say.removeAll { touched.contains($0.project) } }
        r.updatedAt = now
        r.updatedAfter = title
        r.covered = (r.covered ?? []) + meetings.filter { !(r.covered ?? []).contains($0) }
        return r
    }

    /// Which meetings are ready to be added: gone through by the user, or half an hour over.
    static func ready(_ m: (id: UUID, ended: Date, settled: Bool), now: Date) -> Bool { m.settled || now.timeIntervalSince(m.ended) >= 30 * 60 }
}

extension DayRun {
    /// The same run on two devices: the one updated last, and every meeting either has in it.
    static func both(_ a: DayRun, _ b: DayRun) -> DayRun {
        var r = (a.updatedAt ?? .distantPast) >= (b.updatedAt ?? .distantPast) ? a : b
        let all = (a.covered ?? []) + (b.covered ?? []).filter { !(a.covered ?? []).contains($0) }
        r.covered = all.isEmpty ? nil : all
        return r
    }
}

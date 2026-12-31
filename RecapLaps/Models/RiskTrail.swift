import Foundation

/// Something that belongs to a risk's story (0.40, drawing approved 2026-12-28): an action, a meeting, a decision or a Jira item. Kept on the risk's line in projects.json.
struct RiskLink: Codable, Equatable, Identifiable {
    enum Kind: String { case action, meeting, decision, ticket }
    /// Kept as text, so a kind a later version adds never loses the line.
    var kind: String
    /// An action's, meeting's or decision line's id, or a Jira key. A decision said only in a meeting has its words here.
    var ref: String
    var text: String = ""
    var at: Date
    var meetingID: UUID? = nil
    var byUser: Bool? = nil
    /// The user said it isn't part of this; kept so it isn't linked again.
    var wrong: Bool? = nil

    var id: String { kind + "|" + ref.lowercased() }
    var what: Kind? { Kind(rawValue: kind) }

    init(_ k: Kind, _ ref: String, text: String = "", at: Date, meetingID: UUID? = nil, byUser: Bool? = nil) {
        kind = k.rawValue; self.ref = ref; self.text = text; self.at = at; self.meetingID = meetingID; self.byUser = byUser
    }
}

extension ProjectStatus.Item {
    var story: [RiskLink] { (links ?? []).filter { $0.wrong != true }.sorted { $0.at < $1.at } }

    /// Adds what isn't there. One the user took off stays off, unless they add it themselves.
    mutating func link(_ new: [RiskLink]) {
        var all = links ?? []
        for l in new {
            if let i = all.firstIndex(where: { $0.id == l.id }) { if l.byUser == true { all[i] = l } } else { all.append(l) }
        }
        links = all.isEmpty ? nil : Array(all.suffix(40))
    }
    mutating func unlink(_ id: String) { if let i = links?.firstIndex(where: { $0.id == id }) { links?[i].wrong = true } }

    /// Two devices: everything either one linked, and a no from either stands.
    static func mergedLinks(_ a: [RiskLink]?, _ b: [RiskLink]?) -> [RiskLink]? {
        var out = a ?? []
        for l in b ?? [] { if let i = out.firstIndex(where: { $0.id == l.id }) { if l.wrong == true { out[i].wrong = true } } else { out.append(l) } }
        return out.isEmpty ? nil : out.sorted { $0.at != $1.at ? $0.at < $1.at : $0.id < $1.id }
    }
}

/// One risk from heard to over: only the steps it really had, and the one it's on.
struct RiskTrail: Equatable {
    enum State { case done, now, ahead }
    struct Step: Equatable, Identifiable {
        var id: String
        var title: String
        var detail: String
        var state: State
        var link: RiskLink?
        /// Something Jonas wrote for it that's waiting.
        var started: UUID?
    }
    var steps: [Step] = []
    /// 1 heard, 2 someone has it or it's been met on, 3 decided or something was done, 4 in Jira, 5 the work is done.
    var reached = 1
    /// Somebody is moving it: an open action or an open Jira item, or it's accepted.
    var moving = false
    /// The line under it in a list.
    var next = ""
    /// Everything on it is finished, so the user is asked whether it's over.
    var askOver = false

    struct Act: Equatable { var text: String; var owner: String?; var due: Date?; var done: Bool }

    static func hasIt(_ who: String) -> String { who.lowercased() == "you" ? "You have it" : "\(who) has it" }

    static func make(_ r: ProjectStatus.Item, acts: [UUID: Act], meetings: [UUID: String], decisions: [UUID: String], book: JiraBook, started: [Started], now: Date = Date(),
                     calendar: Calendar = .current) -> RiskTrail {
        func day(_ d: Date) -> String { d.formatted(.dateTime.month(.abbreviated).day()) }
        var t = RiskTrail()
        let first = r.sources.min { $0.date < $1.date }, who = r.holder, column = r.column
        t.steps.append(.init(id: "heard", title: "Risk heard", detail: [first.map { "\(day($0.date)) in \($0.meetingTitle)" }, who.map(hasIt) ?? "No owner heard yet"].compactMap { $0 }.joined(separator: ". "), state: .done))
        if who != nil { t.reached = 2 }
        var open: [String] = [], finished = 0
        for l in r.story {
            switch l.what {
            case .meeting:
                guard let title = l.meetingID.flatMap({ meetings[$0] }) else { continue }
                t.steps.append(.init(id: l.id, title: "Met on it", detail: "\(day(l.at)), \(title)", state: .done, link: l)); t.reached = max(t.reached, 2)
            case .decision:
                let words = UUID(uuidString: l.ref).flatMap { decisions[$0] } ?? l.text
                guard !words.isEmpty else { continue }
                t.steps.append(.init(id: l.id, title: "Decided: \(words)", detail: day(l.at), state: .done, link: l)); t.reached = max(t.reached, 3)
            case .action:
                guard let a = UUID(uuidString: l.ref).flatMap({ acts[$0] }) else { continue }
                let has = (a.owner ?? "").isEmpty ? "No owner heard yet" : hasIt(a.owner ?? "")
                let late = a.due.map { $0 < calendar.startOfDay(for: now) } ?? false
                t.steps.append(.init(id: l.id, title: a.text, detail: a.done ? "Done" : has + (a.due.map { late ? ", late, was due \(day($0))" : ", due \(day($0))" } ?? ""), state: a.done ? .done : .now, link: l))
                if a.done { finished += 1; t.reached = max(t.reached, 3) } else { t.reached = max(t.reached, 2); open.append(has + (a.due.map { ", due \(day($0))" } ?? "")) }
            case .ticket:
                let i = book.item(l.ref.uppercased())
                t.steps.append(.init(id: l.id, title: "Ticket \(l.ref.uppercased())\(i.map { ": \($0.summary)" } ?? "")", detail: i.map { $0.status.isEmpty ? "In Jira" : $0.status } ?? "Not in your export yet",
                                     state: i?.isDone == true ? .done : .now, link: l))
                t.reached = max(t.reached, 4)
                if i?.isDone == true { finished += 1 } else { open.append("\(l.ref.uppercased())\(i.map { $0.status.isEmpty ? "" : ", \($0.status.lowercased())" } ?? "")") }
            case nil: continue
            }
        }
        // What was written for it: waiting for the user, or sent and not seen in Jira yet.
        for s in started where s.state != .dropped && s.kind != .there {
            let key = s.isTicket ? s.key ?? (s.state == .done ? book.items.first { !$0.proposed && MeetingLibrary.key($0.summary) == MeetingLibrary.key(s.title) }?.key : nil) : nil
            if let key, r.story.contains(where: { $0.what == .ticket && $0.ref.uppercased() == key.uppercased() }), s.state == .done { continue }
            let what = s.isTicket ? "Ticket" : s.kind == .meeting ? "Meeting" : "Message"
            if s.state == .waiting {
                t.steps.append(.init(id: s.id.uuidString, title: "\(what): \(s.title)", detail: s.isTicket ? "Written. It isn\u{2019}t in Jira yet" : "Written. It hasn\u{2019}t gone out yet", state: .now, started: s.id))
                if t.next.isEmpty { t.next = s.isTicket ? "Ticket written, not in Jira yet" : s.kind == .meeting ? "A meeting is ready to schedule" : "A message\(s.draft.flatMap { $0.to.first }.map { " to \(Tell.first($0))" } ?? "") is written" }
            } else if let key, let i = book.item(key), s.kind == .ticket {
                t.steps.append(.init(id: s.id.uuidString, title: "Ticket \(key): \(i.summary)", detail: i.status.isEmpty ? "In Jira" : i.status, state: i.isDone ? .done : .now))
                t.reached = max(t.reached, 4)
                if i.isDone { finished += 1 } else { open.append("\(key), \(i.status.lowercased())") }
            } else {
                t.steps.append(.init(id: s.id.uuidString, title: "\(what): \(s.title)", detail: s.outcome ?? "Sent", state: .done))
            }
            if s.isTicket { t.reached = max(t.reached, 3) }
        }
        let accepted = column == .accepted
        t.moving = !open.isEmpty || accepted
        if r.closed {
            t.reached = 5
            t.steps.append(.init(id: "over", title: "Risk over", detail: day(r.updatedAt), state: .done))
        } else if accepted {
            t.steps.append(.init(id: "accepted", title: "Living with it", detail: "Nothing more to do unless it changes", state: .done))
        } else {
            if finished > 0, open.isEmpty, !t.steps.contains(where: { $0.started != nil }) {
                t.reached = 5; t.askOver = true
                t.steps.append(.init(id: "over", title: "Is it over?", detail: "Everything on it is done", state: .now))
            } else {
                if !open.isEmpty { t.steps.append(.init(id: "work", title: "Work done", detail: r.story.contains { $0.what == .ticket } ? "I check each Jira export you load" : "When its actions are done", state: .ahead)) }
                t.steps.append(.init(id: "over", title: "Risk over", detail: "I ask you before it closes", state: .ahead))
            }
        }
        if t.askOver { t.next = "Everything on it is done. Is it over?" }
        else if let o = open.first { t.next = t.next.isEmpty ? o : t.next }
        else if t.next.isEmpty { t.next = accepted ? "Living with it" : who.map { hasIt($0) + ", with no next step" } ?? "No owner heard yet" }
        return t
    }
}

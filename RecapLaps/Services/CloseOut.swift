import Foundation

/// "What can we close?" (0.38, drawing approved 2026-12-28): everything open, read once against what was said since, on the user's tap.
struct CloseOut: Equatable {
    enum Ref: Equatable, Hashable {
        case action(meeting: UUID, id: UUID)
        case question(String)
        case risk(project: String, id: UUID)
    }
    struct Row: Identifiable, Equatable {
        let id = UUID()
        var ref: Ref
        var text: String
        var why: String
        /// The ones that go into this one.
        var also: [Ref] = []
        /// The one line they become.
        var joined: String?
    }
    var done: [Row] = []
    var old: [Row] = []
    var same: [Row] = []
    /// Next steps written for what's stuck, kept with everything else Jonas started.
    var stuck: [UUID] = []
    var counts = (actions: 0, questions: 0, risks: 0)
    var total: Int { counts.actions + counts.questions + counts.risks }
    var closing: Int { done.count + old.count + same.count }

    /// Without the ones set aside meanwhile (0.59).
    func without(_ gone: Set<Ref>) -> CloseOut {
        guard !gone.isEmpty else { return self }
        var out = self
        out.done.removeAll { gone.contains($0.ref) }; out.old.removeAll { gone.contains($0.ref) }; out.same.removeAll { gone.contains($0.ref) }
        return out
    }

    static func == (a: CloseOut, b: CloseOut) -> Bool { a.done == b.done && a.old == b.old && a.same == b.same && a.stuck == b.stuck }
}

enum ClosePrompt {
    struct Open { let handle: String; let ref: CloseOut.Ref; let text: String; let line: String }

    static let ask = """
        Go through every open item and find the ones that can close, with the reason. Reply with one JSON object and nothing else:
        {"done": [{"id": "A3", "meeting": "M2", "quote": "", "why": ""}], "old": [{"id": "R2", "why": ""}], "same": [{"id": "A1", "also": ["A4"], "text": ""}], \
        "stuck": [{"id": "Q5", "kind": "message", "title": "", "why": "", ...}]}
        - "done": the records show it happened, was answered or was decided. "meeting" is where, and it can't be before the item was first heard. "quote" is copied word for word \
        from that meeting's record, at most 15 words. "why" only when there's nothing to quote. Somebody planning to do it is not done.
        - "old": time or a decision has passed it by: the day is over, the plan changed, it can no longer happen. "why" in at most 12 words. Being old or late is never a reason by itself.
        - "same": the same thing written twice, both of the same letter and, for risks and questions, on the same project. "id" is the clearest one, "text" is the one line to keep. Related isn't the same.
        - "stuck": at most 3 that stay open with nobody on them or no movement for weeks and that matter most. Write the next step, as a "message" or a "meeting", whole and ready to send.
        Each item goes in one list at most. When unsure, leave it out: it stays open. An open item nobody mentioned stays open.
        """

    static func request(_ open: [Open], meetings: String, now: Date) -> BriefRequest {
        BriefRequest(instructions: StartPrompt.rules + ask + """

            A "message" has "to" (names), "subject", "body". A "meeting" has "with" (names), "length", "purpose", "agenda" (2 to 4 lines).
            """, background: "", meetingSoFar: "TODAY: \(now.formatted(.dateTime.weekday(.wide).month(.wide).day().year()))\n\nOPEN ITEMS (A: action, Q: question, R: risk):\n"
                + open.map(\.line).joined(separator: "\n") + "\n\nMEETINGS, NEWEST FIRST:\n" + meetings,
            ask: "What can we close?", maxTokens: 7000, mustBeComplete: true)
    }

    private struct Wire: Decodable {
        struct D: Decodable { let id: String?; let meeting: String?; let quote: String?; let why: String? }
        struct S: Decodable { let id: String?; let also: [String]?; let text: String? }
        let done: [Lossy<D>]?, old: [Lossy<D>]?, same: [Lossy<S>]?, stuck: [Lossy<StartPrompt.Wire>]?
    }

    static func plain(_ s: String) -> String { s.lowercased().map { $0.isLetter || $0.isNumber ? String($0) : " " }.joined().split(separator: " ").joined(separator: " ") }

    /// Reads the reply and keeps only what holds up: a real item, once; done only with a meeting behind it, and a quote only when it's really in that meeting's record.
    static func read(_ reply: String, open: [Open], meetings: [String: (title: String, day: String, at: Date, text: String)], heard: [String: Date]) -> (out: CloseOut, stuck: [StartPrompt.Wire])? {
        guard let a = reply.firstIndex(of: "{"), let b = reply.lastIndex(of: "}"), a < b, let d = String(reply[a...b]).data(using: .utf8), let w = try? JSONDecoder().decode(Wire.self, from: d) else { return nil }
        let all = Dictionary(open.map { ($0.handle, $0) }, uniquingKeysWith: { a, _ in a })
        var used = Set<String>(), out = CloseOut()
        func take(_ id: String?) -> Open? {
            guard let h = id?.uppercased().trimmingCharacters(in: .whitespaces), let o = all[h], used.insert(h).inserted else { return nil }
            return o
        }
        func clean(_ s: String?) -> String { (s ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
        for x in (w.done ?? []).compactMap(\.value) {
            guard let m = x.meeting.flatMap({ meetings[$0.uppercased().trimmingCharacters(in: .whitespaces)] }), let h = x.id?.uppercased() else { continue }
            // Said before the item existed: it can't be what finished it.
            if let since = heard[h], m.at < since { continue }
            let quote = clean(x.quote).trimmingCharacters(in: CharacterSet(charactersIn: "\"\u{201C}\u{201D}")), real = quote.split(separator: " ").count > 1 && plain(m.text).contains(plain(quote))
            let why = clean(x.why)
            guard real || !why.isEmpty, let o = take(x.id) else { continue }
            out.done.append(.init(ref: o.ref, text: o.text, why: "\(m.title), \(m.day): " + (real ? "\u{201C}\(quote)\u{201D}" : why)))
        }
        for x in (w.old ?? []).compactMap(\.value) {
            let why = clean(x.why)
            guard !why.isEmpty, let o = take(x.id) else { continue }
            out.old.append(.init(ref: o.ref, text: o.text, why: why))
        }
        for x in (w.same ?? []).compactMap(\.value) {
            guard let h = x.id?.uppercased().trimmingCharacters(in: .whitespaces), let first = all[h], !used.contains(h) else { continue }
            let also = (x.also ?? []).compactMap { all[$0.uppercased().trimmingCharacters(in: .whitespaces)] }.filter { o in
                guard o.handle != h, !used.contains(o.handle) else { return false }
                switch (first.ref, o.ref) {
                case (.action, .action), (.question, .question): return true
                case (.risk(let p, _), .risk(let q, _)): return p == q
                default: return false
                }
            }
            guard !also.isEmpty else { continue }
            used.insert(h); used.formUnion(also.map(\.handle))
            let t = clean(x.text)
            out.same.append(.init(ref: first.ref, text: t.isEmpty ? first.text : t, why: "Also " + NextStep.list(also.map { "\u{201C}\($0.text)\u{201D}" }), also: also.map(\.ref), joined: t.isEmpty ? first.text : t))
        }
        let stuck = (w.stuck ?? []).compactMap(\.value).filter { s in s.id.flatMap { all[$0.uppercased()] }.map { !used.contains($0.handle) } ?? false }
        return (out, Array(stuck.prefix(3)))
    }
}

@MainActor
final class Closer: ObservableObject {
    static let shared = Closer()
    @Published private(set) var working = false
    @Published var out: CloseOut?
    @Published var problem: String?
    @Published private(set) var at: Date?

    /// Everything open that the user follows, each with a handle, and since when.
    static func open(_ store: MeetingStore) -> (items: [ClosePrompt.Open], heard: [String: Date], counts: (actions: Int, questions: Int, risks: Int)) {
        var out: [ClosePrompt.Open] = [], heard: [String: Date] = [:]
        func day(_ d: Date) -> String { d.formatted(.dateTime.month(.abbreviated).day()) }
        var n = 0
        for m in store.keptMeetings {
            for a in m.actions ?? [] where !a.done && !a.isDismissed && store.follows(a, in: m) {
                n += 1
                let h = "A\(n)"
                heard[h] = m.startedAt
                let due = ActionDue.date(from: a.due, meetingDate: m.startedAt).map { ", due \(day($0))" } ?? ""
                out.append(.init(handle: h, ref: .action(meeting: m.id, id: a.id), text: a.text,
                                 line: "\(h) \(a.text) | \(StartPrompt.who(a))\(due) | \(a.projects(in: m).first ?? "no project") | since \(day(m.startedAt))\(a.isMaybe ? " | only an idea" : "")"))
            }
        }
        var q = 0
        for x in store.openQuestions {
            q += 1
            out.append(.init(handle: "Q\(q)", ref: .question(x.text), text: x.text, line: "Q\(q) \(x.text) | \(x.projects.first ?? "no project")"))
        }
        var r = 0
        for p in store.products {
            for i in p.open(.risk) where i.outOfPlan != true && store.follows(i, on: p) {
                r += 1
                let since = i.sources.map(\.date).min()
                heard["R\(r)"] = since
                out.append(.init(handle: "R\(r)", ref: .risk(project: p.name, id: i.id), text: i.text, line: "R\(r) \(i.text) | \(i.roamOwner.map { TeamName.owner($0) } ?? "nobody has it") | \(p.name)\(since.map { " | since \(day($0))" } ?? "")"))
            }
        }
        return (out, heard, (n, q, r))
    }

    /// What it's going through, for the page while it works (0.49).
    @Published private(set) var reading = ""

    func run(_ store: MeetingStore) async {
        guard !working else { return }
        guard let client = ClaudeClient.current(deep: true) else { problem = ClaudeError.noKey.userMessage; return }
        let open = Self.open(store)
        guard !open.items.isEmpty else { out = CloseOut(); at = Date(); return }
        working = true
        problem = nil
        let going = KeepGoing("What can we close?", "Going through everything open")
        defer { working = false; going.end(out != nil && problem == nil ? "What can close is ready" : nil) }
        let recent = store.keptMeetings.filter { $0.summary != nil && $0.startedAt > Date().addingTimeInterval(-45 * 86_400) }.sorted { $0.startedAt > $1.startedAt }.prefix(25)
        func many(_ n: Int, _ one: String) -> String? { n == 0 ? nil : n == 1 ? "1 \(one)" : "\(n) \(one)s" }
        let what = [many(open.counts.actions, "action"), many(open.counts.questions, "question"), many(open.counts.risks, "risk")].compactMap { $0 }
        reading = "\(NextStep.list(what)), set against \(many(recent.count, "meeting") ?? "no meetings") from the last 45 days."
        var said: [String: (title: String, day: String, at: Date, text: String)] = [:], text = ""
        for (i, m) in recent.enumerated() {
            let d = m.startedAt.formatted(.dateTime.month(.abbreviated).day())
            let one = JobPrompt.meetings([m]).text.replacingOccurrences(of: "\nM1 ", with: "\nM\(i + 1) ")
            said["M\(i + 1)"] = (m.title, d, m.startedAt, one)
            text += one
        }
        do {
            let request = ClosePrompt.request(open.items, meetings: text, now: Date())
            var reply: String
            do { reply = try await client.send(request) } catch where going.cutOff(error) {
                await going.back()
                reply = try await client.send(request)
            }
            store.used("close", calls: 1)
            guard var found = ClosePrompt.read(reply, open: open.items, meetings: said, heard: open.heard) else { problem = "The answer couldn\u{2019}t be read. Try again."; return }
            found.out.counts = open.counts
            let made = found.stuck.compactMap { w -> Started? in
                guard var s = StartPrompt.checked(w, book: store.jira, name: store.fullName), !s.isTicket, let o = open.items.first(where: { $0.handle == w.id?.uppercased() }) else { return nil }
                if case .action(let m, let a) = o.ref { s.meetingID = m; s.actionID = a }
                if case .risk(let p, let r) = o.ref { s.project = p; s.riskID = r }
                // One already waiting isn't written twice.
                return store.waitingStarted.contains { $0.kind == s.kind && GapMatch.similar($0.title, s.title) } ? nil : s
            }
            if !made.isEmpty { store.changeWork { $0.started += made } }
            found.out.stuck = made.map(\.id)
            out = found.out
            at = Date()
        } catch { problem = ClaudeClient.message(for: error) }
    }

    enum Part { case done, old, same }

    /// Closes the ones the user left ticked, as one Undo.
    func close(_ part: Part, _ rows: [CloseOut.Row], store: MeetingStore) {
        guard !rows.isEmpty else { return }
        TubeDrums.play(.done)
        let was = out
        UndoCenter.shared.together(part == .same ? "Joined \(rows.count)" : "Closed \(rows.count)") {
            for r in rows {
                switch part {
                case .same: join(r, store)
                case .done, .old: end(r, done: part == .done, store)
                }
            }
        }
        let ids = Set(rows.map(\.id))
        out?.done.removeAll { ids.contains($0.id) }
        out?.old.removeAll { ids.contains($0.id) }
        out?.same.removeAll { ids.contains($0.id) }
        if let made = UndoCenter.shared.recent.first?.id { UndoCenter.shared.whenUndone(made) { [weak self] in self?.out = was } }
        Platform.announce(part == .same ? "Joined" : "Closed")
    }

    private func end(_ r: CloseOut.Row, done: Bool, _ store: MeetingStore) {
        switch r.ref {
        case .action(let m, let a):
            if done { store.setAction(meetingID: m, actionID: a, done: true) }
            else { store.updateAction(meetingID: m, actionID: a, label: "Out of date") { $0.dismissed = "old" } }
        case .question(let t):
            guard let q = store.allOpenQuestions.first(where: { $0.text == t }) else { return }
            store.answerQuestion(q, done ? .answered : .notNeeded, done ? r.why : nil)
        case .risk(let p, let id):
            store.editProject(p, label: done ? "The risk is over" : "Out of date") { page in
                guard let i = page.items.firstIndex(where: { $0.id == id }) else { return }
                page.items[i].closed = true
                page.items[i].confirmed = true
                page.items[i].updatedAt = Date()
            }
        }
    }

    private func join(_ r: CloseOut.Row, _ store: MeetingStore) {
        let text = r.joined ?? r.text
        switch r.ref {
        case .action(let m, let a):
            let others = r.also.compactMap { o -> UUID? in if case .action(_, let id) = o { return id } else { return nil } }
            // The kept one takes an owner and a date from the others when it has none.
            let all = store.keptMeetings.flatMap { $0.actions ?? [] }.filter { others.contains($0.id) }, mine = store.meeting(m)?.actions?.first { $0.id == a }
            let owner = (mine?.owner ?? "").isEmpty && mine?.mine != true ? all.compactMap(\.owner).first { !$0.isEmpty } : nil
            var due: String?
            if mine?.due == nil {
                due = store.keptMeetings.flatMap { x in (x.actions ?? []).filter { others.contains($0.id) }.compactMap { ActionDue.date(from: $0.due, meetingDate: x.startedAt) } }.min()
                    .map { ActionDue.typed("today", now: $0, meetingDate: .distantPast) }
            }
            store.mergeActions(a, in: m, with: others, text: text, owner: owner, due: due)
        case .question(let t):
            guard let first = store.allOpenQuestions.first(where: { $0.text == t }) else { return }
            let rest = r.also.compactMap { o -> OpenQuestion? in if case .question(let s) = o { return store.allOpenQuestions.first { $0.text == s } } else { return nil } }
            if let p = first.projects.first, rest.allSatisfy({ $0.projects.contains(p) }) { store.mergeQuestions([t] + rest.map(\.text), into: text, in: p) }
            // On different pages: the clearest one stays and the others are settled.
            else { for q in rest { store.answerQuestion(q, .notNeeded) } }
        case .risk(let p, let id):
            store.mergeLines(id, with: r.also.compactMap { if case .risk(_, let x) = $0 { return x } else { return nil } }, text: text, in: p)
        }
    }

    /// Sample data for the pictures.
    func pretend(_ o: CloseOut) { out = o; at = Date() }
    func pretendWorking(_ what: String) { reading = what; working = true }
}

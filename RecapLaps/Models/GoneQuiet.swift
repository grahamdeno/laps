import Foundation

/// What nobody has said for a while (0.59, drawing 55 approved 2026-12-30): mostly from old meetings, and probably not needed. Worked out on the device; the user sets it aside, and
/// it's never called done, since nobody said it was.
struct GoneQuiet: Equatable {
    enum Kind: Int, CaseIterable { case action, question, date, risk
        var word: String { switch self { case .action: "action"; case .question: "question"; case .date: "date"; case .risk: "risk" } }
    }
    enum Ref: Hashable {
        case action(meeting: UUID, id: UUID)
        case question(String)
        case line(project: String, id: UUID)
    }
    struct Thing: Identifiable, Equatable {
        var ref: Ref
        var kind: Kind
        var text: String
        /// Who has it, or the project.
        var who = ""
        var last: Date
        var meeting: UUID?
        /// Why it stays open anyway.
        var keep: String?
        var id: Ref { ref }
    }
    struct Group: Identifiable, Equatable {
        var id: String
        var title: String
        var at: Date
        var things: [Thing]
        /// "9 actions, 4 questions, 3 risks"
        var counts: String {
            Kind.allCases.compactMap { k in
                let n = things.filter { $0.kind == k }.count
                return n == 0 ? nil : "\(n) \(k.word)\(n == 1 ? "" : "s")"
            }.joined(separator: ", ")
        }
    }
    /// By the meeting that said it last, newest first.
    var groups: [Group] = []
    var kept: [Thing] = []
    var count: Int { groups.reduce(0) { $0 + $1.things.count } }

    static let choices = [30, 60, 90], usual = 60
    private static let key = "quietDays"
    static var days: Int {
        get { let n = UserDefaults.standard.integer(forKey: key); return choices.contains(n) ? n : usual }
        set { UserDefaults.standard.set(newValue, forKey: key) }
    }
    /// How an action that was set aside is marked.
    static let mark = "aside"

    /// `actions`: open ones the user follows. `questions`: with when each was last raised, and whether it's been asked. `busy`: actions the user is working on.
    static func find(actions: [(item: ActionItem, meeting: Meeting)], questions: [(text: String, last: Date, asked: Bool, meeting: UUID?, on: String)], pages: [ProjectStatus], follows: (ProjectStatus.Item, ProjectStatus) -> Bool = { _, _ in true },
                     titles: [UUID: (title: String, at: Date)], busy: Set<UUID> = [], days: Int, now: Date = Date(), calendar: Calendar = .current) -> GoneQuiet {
        let today = calendar.startOfDay(for: now), since = calendar.date(byAdding: .day, value: -days, to: today) ?? now
        var all: [Thing] = []
        func day(_ d: Date) -> String { d.formatted(.dateTime.month(.wide).day()) }

        // An action a later meeting says again, in nearly the same words, isn't quiet.
        let lately = actions.filter { $0.meeting.startedAt >= since }.map { GapMatch.words($0.item.text) }.filter { $0.count >= 2 }
        for (a, m) in actions where m.startedAt < since {
            let w = GapMatch.words(a.text)
            if w.count >= 2, lately.contains(where: { Double($0.intersection(w).count) / Double(min($0.count, w.count)) >= 0.6 }) { continue }
            var t = Thing(ref: .action(meeting: m.id, id: a.id), kind: .action, text: a.text, who: a.mine == true ? "You" : a.owner.flatMap { $0.isEmpty ? nil : $0 } ?? "nobody has it", last: m.startedAt, meeting: m.id)
            if let d = ActionDue.date(from: a.due, meetingDate: m.startedAt, calendar: calendar), d >= today { t.keep = "Due \(day(d))" }
            else if busy.contains(a.id) { t.keep = "You\u{2019}re working on it" }
            all.append(t)
        }
        for q in questions where q.last < since {
            all.append(Thing(ref: .question(q.text), kind: .question, text: q.text, who: q.on, last: q.last, meeting: q.meeting, keep: q.asked ? "Asked, waiting to hear" : nil))
        }
        for p in pages {
            // What an open line still waits on.
            let open = Set(p.items.filter { !$0.closed }.map { WorkStep.ref($0.id) })
            var holds: [String: String] = [:]
            for n in p.needs where n.state == .yes && (open.contains(n.to) || n.to.hasPrefix("jira:")) {
                holds[n.from] = p.items.first { WorkStep.ref($0.id) == n.to }.map { "\(ProjectLine.title($0.text)) waits on it" } ?? "Something in Jira waits on it"
            }
            for i in p.open(.milestone) + p.open(.risk) where i.outOfPlan != true && follows(i, p) {
                let newest = i.sources.max { $0.date < $1.date }, last = max(newest?.date ?? i.updatedAt, i.stillTrueAt ?? .distantPast)
                guard last < since else { continue }
                var t = Thing(ref: .line(project: p.name, id: i.id), kind: i.kind == .risk ? .risk : .date, text: i.kind == .risk ? i.text : ProjectLine.title(i.text), who: p.name, last: last, meeting: newest?.meetingID)
                if let d = i.kind == .milestone ? MilestoneOrder.rows([i], calendar: calendar).first?.due : nil, d >= today { t.keep = "A date, \(day(d))" }
                else if let h = holds[WorkStep.ref(i.id)] { t.keep = h }
                else if i.kind == .risk, (i.likelihood ?? 0) * (i.impact ?? 0) >= ChangeLines.serious, i.roam != "accepted" { t.keep = "Likely, and it would hurt" }
                all.append(t)
            }
        }
        var out = GoneQuiet(), groups: [String: Group] = [:]
        for t in all {
            guard t.keep == nil else { out.kept.append(t); continue }
            let m = t.meeting.flatMap { titles[$0] }, id = m == nil ? "gone" : t.meeting?.uuidString ?? "gone"
            groups[id, default: Group(id: id, title: m?.title ?? "Meetings you no longer have", at: m?.at ?? .distantPast, things: [])].things.append(t)
        }
        out.groups = groups.values.map { g in
            var g = g
            g.things.sort { $0.kind.rawValue != $1.kind.rawValue ? $0.kind.rawValue < $1.kind.rawValue : $0.text < $1.text }
            return g
        }.sorted { $0.at != $1.at ? $0.at > $1.at : $0.title < $1.title }
        out.kept.sort { $0.last != $1.last ? $0.last > $1.last : $0.text < $1.text }
        return out
    }
}

extension MeetingStore {
    /// Everything open that the user follows and nobody has said in `GoneQuiet.days`.
    func goneQuiet(now: Date = Date()) -> GoneQuiet {
        let kept = keptMeetings
        let actions = kept.flatMap { m in (m.actions ?? []).filter { !$0.done && !$0.isDismissed && follows($0, in: m) }.map { (item: $0, meeting: m) } }
        let questions = openQuestions.filter { !$0.unasked }.compactMap { q -> (text: String, last: Date, asked: Bool, meeting: UUID?, on: String)? in
            let on = q.projects.compactMap { project(named: $0) }
            guard let newest = on.max(by: { ($0.lastMeetingDate ?? .distantPast) < ($1.lastMeetingDate ?? .distantPast) }), let last = newest.lastMeetingDate else { return nil }
            return (q.text, last, isWaiting(q), newest.lastMeetingID, q.projects.joined(separator: " and "))
        }
        let busy = Set(work.sheets.map(\.id) + work.started.filter { $0.state == .waiting }.compactMap(\.actionID))
        return GoneQuiet.find(actions: actions, questions: questions, pages: products, follows: { follows($0, on: $1) },
                              titles: Dictionary(kept.map { ($0.id, (title: $0.title, at: $0.startedAt)) }, uniquingKeysWith: { a, _ in a }), busy: busy, days: GoneQuiet.days, now: now)
    }

    /// Sets them aside as one change with one Undo: each meeting and each page is saved once.
    func setAside(_ things: [GoneQuiet.Thing]) {
        guard !things.isEmpty else { return }
        let now = Date()
        UndoCenter.shared.together(things.count == 1 ? "1 set aside" : "\(things.count) set aside") {
            putAside(things.map(\.ref), true, at: now, label: "Set aside")
        }
        Platform.announce("Set aside")
    }

    func bringBack(_ refs: [GoneQuiet.Ref]) {
        guard !refs.isEmpty else { return }
        UndoCenter.shared.together(refs.count == 1 ? "Brought back" : "\(refs.count) brought back") { putAside(refs, false, at: Date(), label: "Brought back") }
        Platform.announce("Brought back")
    }

    private func putAside(_ refs: [GoneQuiet.Ref], _ on: Bool, at now: Date, label: String) {
        var inMeeting: [UUID: Set<UUID>] = [:], lines: [String: Set<UUID>] = [:], gaps: [String] = []
        for r in refs {
            switch r {
            case .action(let m, let a): inMeeting[m, default: []].insert(a)
            case .line(let p, let i): lines[p, default: []].insert(i)
            case .question(let t): gaps.append(t)
            }
        }
        if !inMeeting.isEmpty {
            markActions(inMeeting, on)
            UndoCenter.shared.record(label) { [weak self] in self?.markActions(inMeeting, !on) }
        }
        let asked = on ? allOpenQuestions : []
        for p in projects {
            let own = lines[p.name] ?? []
            let mine: [String] = on ? p.openGaps.filter { g in gaps.contains { t in t == g || asked.contains { $0.text == t && $0.projects.contains(p.name) } && GapMatch.similar(t, g) } }
                : p.gapStates.filter { $0.asideAt != nil && gaps.contains($0.text) }.map(\.text)
            guard !own.isEmpty || !mine.isEmpty else { continue }
            editProject(p.name, label: label) { page in
                for i in page.items.indices where own.contains(page.items[i].id) {
                    page.items[i].closed = on
                    page.items[i].asideAt = on ? now : nil
                }
                for g in mine {
                    let k = MeetingLibrary.key(g)
                    page.gapStates.removeAll { $0.key == k }
                    if on { page.gapStates.append(.init(key: k, text: g, state: .notNeeded, at: now, asideAt: now)) }
                }
                page.gapStates = Array(page.gapStates.suffix(200))
            }
        }
    }

    private func markActions(_ which: [UUID: Set<UUID>], _ on: Bool) {
        for (m, ids) in which {
            guard var meeting = meeting(m), var list = meeting.actions else { continue }
            for i in list.indices where ids.contains(list[i].id) {
                if on { if !list[i].done, list[i].dismissed == nil { list[i].dismissed = GoneQuiet.mark } } else if list[i].dismissed == GoneQuiet.mark { list[i].dismissed = nil }
            }
            guard list != meeting.actions else { continue }
            meeting.actions = list
            save(meeting)
        }
        DueReminders.refresh(keptMeetings)
    }

    /// What was set aside and is still there to bring back, newest first.
    var thingsAside: [GoneQuiet.Thing] {
        var out: [GoneQuiet.Thing] = []
        for m in keptMeetings {
            for a in m.actions ?? [] where a.dismissed == GoneQuiet.mark && !a.done { out.append(.init(ref: .action(meeting: m.id, id: a.id), kind: .action, text: a.text, who: a.mine == true ? "You" : a.owner ?? "", last: m.startedAt, meeting: m.id)) }
        }
        for p in projects {
            for i in p.items where i.asideAt != nil && i.closed {
                out.append(.init(ref: .line(project: p.name, id: i.id), kind: i.kind == .risk ? .risk : .date, text: i.kind == .risk ? i.text : ProjectLine.title(i.text), who: p.name, last: i.sources.map(\.date).max() ?? i.updatedAt))
            }
            for g in p.gapStates where g.asideAt != nil && p.gaps.contains(where: { MeetingLibrary.key($0) == g.key }) && !out.contains(where: { $0.ref == .question(g.text) }) {
                out.append(.init(ref: .question(g.text), kind: .question, text: g.text, who: p.name, last: p.lastMeetingDate ?? g.at))
            }
        }
        return out.sorted { $0.last != $1.last ? $0.last > $1.last : $0.text < $1.text }
    }
}

import Foundation

/// Threads in the app (0.70): what an import changes, and what a page already says about its milestones and tickets.
@MainActor
extension MeetingStore {
    /// Whether a thing is finished here. Nil: finishing means nothing for it, or it's gone.
    func isFinished(_ r: ThingRef) -> Bool? {
        guard let id = UUID(uuidString: r.id) else { return nil }
        if r.kind == "line" {
            for p in projects { if let i = p.items.first(where: { $0.id == id }) { return i.kind == .milestone || i.kind == .ask || i.kind == .risk ? i.closed : nil } }
        } else if r.kind == "action" {
            for m in keptMeetings { if let a = m.actions?.first(where: { $0.id == id }) { return a.isDismissed ? nil : a.done } }
        }
        return nil
    }

    /// A milestone the user linked to a ticket is on its thread, and one whose date they took from Jira follows it. Nothing already known is changed.
    func joined(_ book: ThreadBook, at now: Date) -> ThreadBook {
        var b = book
        for p in projects {
            for i in p.items where i.kind == .milestone && !i.closed {
                guard let k = i.jiraKey, !k.isEmpty else { continue }
                let r = ThingRef.line(i.id), t = ThingRef.jira(k)
                if !b.together(with: r).contains(t), !b.saidApart(r, t) { b.join(r, t, at: now) }
                guard b.date(of: r) == nil, let row = MilestoneOrder.rows([i]).first, let due = row.due else { continue }
                if i.reportUses == "jira" { b.setDate(r, due, how: .jira, follows: k.uppercased(), at: now) }
                else if i.reportUses == "meeting" { b.setDate(r, due, how: .setByUser, at: now) }
            }
        }
        // An action that names its ticket belongs to it. Nothing less certain joins by itself.
        let known = Set(jira.items.map { $0.key.uppercased() })
        for m in keptMeetings {
            for a in m.actions ?? [] where !a.done && !a.isDismissed && !a.isMaybe {
                for k in Self.keys(in: a.text) where known.contains(k) {
                    let r = ThingRef.action(a.id), t = ThingRef.jira(k)
                    if !b.together(with: r).contains(t), !b.saidApart(r, t) { b.join(r, t, at: now) }
                }
            }
        }
        return b
    }

    static func keys(in text: String) -> [String] {
        guard let rx = try? NSRegularExpression(pattern: "\\b[A-Z][A-Z0-9]{1,9}-[0-9]{1,6}\\b") else { return [] }
        return rx.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { Range($0.range, in: text).map { String(text[$0]) } }
    }

    /// After an import: proposals become their real tickets, Jira's links come in, and dates that follow a ticket move. The rest waits as questions (`importNews`).
    func followJira(_ items: [JiraItem], landed: [String], proposed: [JiraItem], now: Date = Date()) {
        var b = joined(threads, at: now)
        for k in landed {
            guard let p = proposed.first(where: { $0.key == k }),
                  let f = items.first(where: { $0.project == p.project && $0.type.lowercased() == p.type.lowercased() && $0.summary.lowercased() == p.summary.lowercased() }) else { continue }
            b.landed(k, as: f.key, at: now)
        }
        b = ThreadImport.links(b, from: items, at: now)
        let news = ThreadImport.news(b, items: items, exportedAt: now, isDone: { self.isFinished($0) })
        var moves: [(ThingRef, Date)] = []
        var follow: [ImportNews] = []
        for n in news {
            switch n.what {
            case .moved(_, let to): follow.append(n); moves.append((n.thing, to))
            case .landed: follow.append(n)
            default: break
            }
        }
        b = ThreadImport.approve(follow, in: b, at: now)
        guard b != threads else { return }
        changeThreads("Dates that follow Jira") { $0 = b }
        for (r, to) in moves { moveLine(r, to, at: now) }
    }

    /// What the last import says that needs the user: two dates that disagree, something finished on one side only, a ticket that's missing.
    var importNews: [ImportNews] {
        guard let at = jira.importedAt, !threads.isEmpty else { return [] }
        // Jira's copy here keeps a ticket the newest export didn't have; for this it counts as not there.
        let gone = Set(jira.lastDiff?.gone ?? [])
        return once("importNews") { ThreadImport.news(threads, items: jira.items.filter { !gone.contains($0.key) }, exportedAt: at, isDone: { self.isFinished($0) }).filter { !isLeft($0) && thingName($0.thing) != nil } }
    }
}

/// The import page (0.70, drawings 77 and 78).
@MainActor
extension MeetingStore {
    struct Moved: Identifiable { var id: String; var title: String; var from: Date?; var to: Date; var thing: ThingRef; var project: String }

    /// What a thing is called, whose it is and where it's kept.
    func thingName(_ r: ThingRef) -> (title: String, owner: String?, project: String?)? {
        if r.isJira { return jira.item(r.id).map { ("\($0.key), \($0.summary)", $0.assignee, nil) } }
        if let q = question(r) { return (q.text, nil, q.project.name) }
        guard let id = UUID(uuidString: r.id) else { return nil }
        if r.kind == "line" {
            for p in projects { if let i = p.items.first(where: { $0.id == id }) { return (ProjectLine.title(i.text), i.roamOwner, p.name) } }
        } else if r.kind == "action" {
            for m in keptMeetings { if let a = m.actions?.first(where: { $0.id == id }) { return (a.text, a.owner, a.projects(in: m).first) } }
        }
        return nil
    }

    /// The dates the last import moved.
    var movedByImport: [Moved] {
        guard let at = jira.importedAt else { return [] }
        return once("movedByImport") {
            threads.dates.compactMap { d in
                guard d.how == .jira, let to = d.day, let was = d.before.last, abs(was.until.timeIntervalSince(at)) < 2, let n = thingName(d.thing) else { return nil }
                return Moved(id: d.id, title: n.title, from: was.day, to: to, thing: d.thing, project: n.project ?? "")
            }.sorted { $0.to < $1.to }
        }
    }

    /// What waits on the dates that moved, each once.
    var waitsOnMoved: [(thing: ThingRef, on: Moved)] {
        var seen = Set(movedByImport.map(\.thing)), out: [(ThingRef, Moved)] = []
        for m in movedByImport { for w in threads.allWaiting(for: m.thing) where seen.insert(w).inserted && isFinished(w) != true && thingName(w) != nil { out.append((w, m)) } }
        return out
    }

    /// Finished in Jira and the only thing its ticket covers, so it can close with a tick. The rest is asked one by one.
    func canClose(_ n: ImportNews) -> Bool {
        guard case .finishedThere = n.what else { return false }
        return threads.together(with: n.thing).filter { $0.kind == n.thing.kind && isFinished($0) == false }.isEmpty
    }

    func close(_ r: ThingRef, _ done: Bool) {
        guard let id = UUID(uuidString: r.id) else { return }
        if r.kind == "action" {
            if let m = keptMeetings.first(where: { $0.actions?.contains { $0.id == id } == true }) { setAction(meetingID: m.id, actionID: id, done: done) }
        } else if let p = projects.first(where: { $0.items.contains { $0.id == id } }), let i = p.items.first(where: { $0.id == id }) {
            if i.kind == .milestone { finishMilestone(id, done, in: p.name) } else {
                editProject(p.name, label: done ? "Closed" : "Open again") { q in if let k = q.items.firstIndex(where: { $0.id == id }) { q.items[k].closed = done; q.items[k].updatedAt = Date() } }
            }
        }
    }

    /// Everything ticked, as one change.
    func approveImport(_ news: [ImportNews]) {
        UndoCenter.shared.together(news.count == 1 ? "1 thing from your import" : "\(news.count) things from your import") {
            for n in news {
                switch n.what {
                case .finishedThere: close(n.thing, true)
                case .notThere: close(n.thing, false)
                default: break
                }
            }
        }
    }

    /// The user keeps their date, so Jira's goes on the list of changes.
    func keepMyDate(_ n: ImportNews) {
        guard case .differs(let mine, _) = n.what else { return }
        try? jiraUpdate(n.ticket, [JiraBook.targetEnd: JiraBook.dayText(mine)], why: "You set this date")
    }

    func takeJiraDate(_ n: ImportNews) {
        guard case .differs(_, let to) = n.what else { return }
        UndoCenter.shared.together("Follows Jira") {
            let b = ThreadImport.takeJiras(n, in: threads, at: Date())
            changeThreads("Follows Jira") { $0 = b }
            moveLine(n.thing, to)
        }
    }

    /// The question is answered: it isn't asked again unless Jira says something new.
    func leaveImport(_ n: ImportNews) {
        var gone = UserDefaults.standard.stringArray(forKey: Self.leftKey) ?? []
        gone.append(leftMark(n))
        UserDefaults.standard.set(Array(gone.suffix(200)), forKey: Self.leftKey)
        objectWillChange.send()
    }
    static let leftKey = "importLeft"
    private func leftMark(_ n: ImportNews) -> String { n.id + "|" + (jira.item(n.ticket).map { "\($0.status)|\(JiraBook.dayText($0.targetEnd))" } ?? "") }
    func isLeft(_ n: ImportNews) -> Bool { (UserDefaults.standard.stringArray(forKey: Self.leftKey) ?? []).contains(leftMark(n)) }

    /// A milestone's words with a new date from Jira.
    func moveLine(_ r: ThingRef, _ to: Date, at now: Date = Date()) {
        guard r.kind == "line", let id = UUID(uuidString: r.id), let p = projects.first(where: { $0.items.contains { $0.id == id } }) else { return }
        editProject(p.name, label: "Moved with Jira") { p in
            guard let i = p.items.firstIndex(where: { $0.id == id }) else { return }
            p.items[i].previousText = p.items[i].text
            p.items[i].text = MilestoneEdit.dated(p.items[i].text, to)
            p.items[i].reportUses = "jira"
            p.items[i].updatedAt = now
        }
    }
}

extension MeetingStore {
    /// The last import has something to show.
    var importSays: Bool { !movedByImport.isEmpty || !importNews.isEmpty }
}

/// The page for one thing (0.71).
@MainActor
extension MeetingStore {
    func line(_ r: ThingRef) -> (item: ProjectStatus.Item, project: ProjectStatus)? {
        guard r.kind == "line", let id = UUID(uuidString: r.id) else { return nil }
        for p in projects { if let i = p.items.first(where: { $0.id == id }) { return (i, p) } }
        return nil
    }
    func action(_ r: ThingRef) -> (action: ActionItem, meeting: Meeting)? {
        guard r.kind == "action", let id = UUID(uuidString: r.id) else { return nil }
        for m in keptMeetings { if let a = m.actions?.first(where: { $0.id == id }) { return (a, m) } }
        return nil
    }
    /// A project's open question, as it's written on its page.
    func question(_ r: ThingRef) -> (text: String, project: ProjectStatus)? {
        guard r.kind == "question", let bar = r.id.firstIndex(of: "|") else { return nil }
        let p = String(r.id[..<bar]), t = String(r.id[r.id.index(after: bar)...])
        guard let page = projects.first(where: { $0.id == p }) else { return nil }
        return page.gaps.first { $0.lowercased().trimmingCharacters(in: .whitespacesAndNewlines) == t }.map { ($0, page) }
    }

    /// What's written down about its date, else what its history says.
    func knownDate(_ r: ThingRef) -> KnownDate? {
        let own = threads.date(of: r)
        guard let l = line(r), l.item.kind == .milestone else { return own }
        let day = MilestoneOrder.rows([l.item]).first?.due
        if let own, let a = own.day, let b = day, Calendar.current.isDate(a, inSameDayAs: b) { return own }
        // Its words name no day, but every list shows the one it follows in Jira: its page said "Nobody has given a day" beside "Was due" (0.85).
        if day == nil, let s = work(for: l.project.name).steps.first(where: { $0.itemID == l.item.id }), let d = s.date {
            if let own, let a = own.day, Calendar.current.isDate(a, inSameDayAs: d) { return own }
            return KnownDate(thing: r, day: d, how: s.key == nil ? .said : .jira, follows: s.key, before: own?.before ?? [], updatedAt: l.item.updatedAt)
        }
        // A meeting or the user changed it since: that's what counts now, with what came before.
        var now = KnownDate.worked(l.item, day: day)
        now?.before = own?.before ?? []
        return now
    }

    private static func refs(_ s: String) -> ThingRef? {
        if s.hasPrefix("item:"), let id = UUID(uuidString: String(s.dropFirst(5))) { return .line(id) }
        return s.hasPrefix("jira:") ? .jira(String(s.dropFirst(5))) : nil
    }
    private var pageWaits: [(from: ThingRef, to: ThingRef)] {
        once("pageWaits") { projects.flatMap { p in p.needs.filter { $0.state == .yes }.compactMap { n in Self.refs(n.from).flatMap { a in Self.refs(n.to).map { (from: a, to: $0) } } } } }
    }
    /// What waits on it, from threads and from the waits confirmed on its project's page.
    func waiting(for r: ThingRef) -> [ThingRef] {
        let me = Set([r] + threads.together(with: r))
        var seen = me
        return (threads.waiting(for: r) + pageWaits.filter { me.contains($0.from) }.map(\.to)).filter { seen.insert($0).inserted && isOpen($0) }
    }
    func waitsOn(_ r: ThingRef) -> [ThingRef] {
        let me = Set([r] + threads.together(with: r))
        var seen = me
        return (threads.waitsOn(r) + pageWaits.filter { me.contains($0.to) }.map(\.from)).filter { seen.insert($0).inserted && isOpen($0) }
    }

    func isOpen(_ r: ThingRef) -> Bool {
        if r.isJira { return jira.item(r.id).map { !$0.isDone } ?? false }
        if let q = question(r) { return q.project.openGaps.contains(q.text) }
        if let l = line(r) { return !l.item.closed && l.item.kind != .decision }
        if let a = action(r) { return !a.action.done && !a.action.isDismissed }
        return false
    }

    func ifDone(_ r: ThingRef) -> [IfDone] {
        let gone = Set([r] + threads.together(with: r))
        return IfDone.list(r, in: threads, waiting: waiting(for: r), stillOpen: { isOpen($0) }, waitsOnOthers: { w in waitsOn(w).contains { !gone.contains($0) } })
    }

    /// Everything ticked, as one change.
    func settle(_ list: [IfDone], label: String) {
        UndoCenter.shared.together(label) {
            for d in list {
                switch d.what {
                case .close:
                    if let q = question(d.thing) { setGap(q.text, .answered, in: q.project.name) } else { close(d.thing, true) }
                case .ticket: try? jiraUpdate(d.thing.id, ["Status": "Done"], why: "Finished here")
                case .frees: break
                }
            }
        }
    }

    /// Open things on the same project that may be part of this one: they share its words, and nobody said they aren't. Asked, never joined by itself.
    func mayGoWith(_ r: ThingRef) -> [ThingRef] {
        guard let l = line(r), !l.item.closed else { return [] }
        return once("mayGo|" + r.name) {
            let book = threads, want = JiraMilestones.words(ProjectLine.title(l.item.text)), mine = Set(book.together(with: r))
            guard !want.isEmpty else { return [] }
            func fits(_ t: String) -> Bool {
                let have = JiraMilestones.words(t), shared = want.intersection(have).count
                return shared >= 2 || shared == 1 && want.count == 1 && (want.first?.count ?? 0) >= 6
            }
            func ask(_ x: ThingRef) -> Bool { x != r && !mine.contains(x) && !book.saidApart(r, x) && book.thread(of: x) == nil }
            var out: [ThingRef] = []
            for i in l.project.items where !i.closed && [.risk, .ask].contains(i.kind) && fits(i.text) { out.append(.line(i.id)) }
            for q in l.project.openGaps where fits(q) { out.append(.question(q, project: l.project.name)) }
            for m in keptMeetings { for a in m.actions ?? [] where !a.done && !a.isDismissed && !a.isMaybe && a.counts(toward: l.project.name, in: m) && fits(a.text) { out.append(.action(a.id)) } }
            return Array(out.filter(ask).prefix(5))
        }
    }
    func goesWith(_ x: ThingRef, _ r: ThingRef) { changeThreads("Goes with it") { $0.join(r, x, at: Date()) } }
    func notWith(_ x: ThingRef, _ r: ThingRef) { changeThreads("Not part of it") { b in b.setApart(x, r, at: Date()) } }
    func takeOff(_ x: ThingRef) { changeThreads("Taken off") { $0.takeOff(x, at: Date()) } }
}

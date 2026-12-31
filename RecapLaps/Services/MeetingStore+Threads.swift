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
        return b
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
        for (r, to) in moves {
            guard r.kind == "line", let id = UUID(uuidString: r.id), let p = projects.first(where: { $0.items.contains { $0.id == id } }) else { continue }
            editProject(p.name, label: "Moved with Jira") { p in
                guard let i = p.items.firstIndex(where: { $0.id == id }) else { return }
                p.items[i].previousText = p.items[i].text
                p.items[i].text = MilestoneEdit.dated(p.items[i].text, to)
                p.items[i].reportUses = "jira"
                p.items[i].updatedAt = now
            }
        }
    }

    /// What the last import says that needs the user: two dates that disagree, something finished on one side only, a ticket that's missing.
    var importNews: [ImportNews] {
        guard let at = jira.importedAt, !threads.isEmpty else { return [] }
        return once("importNews") { ThreadImport.news(threads, items: jira.items, exportedAt: at, isDone: { self.isFinished($0) }) }
    }
}

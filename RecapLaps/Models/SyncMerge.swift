import Foundation

// Two devices changing the same thing (0.9.5). Rankings, Jira, project pages and discussions are single files that
// iCloud moves whole, so the later save used to replace the other device's work. Now both sides are merged:
// - Before a save, when the file changed since this device last read or wrote it: a three-way merge against what this
//   device last saw, so a removal on either side stays removed.
// - When iCloud reports two versions of a file: a merge of the two with no common version to compare with. Where it
//   can't tell a removal from an addition it keeps the thing: something coming back is better than something lost.
// Everything here is pure, so it can be tested.

enum SyncMerge {
    /// The side that changed; when both did, the preferred one. `base` nil: nothing to compare with.
    static func pick<P, T: Equatable>(_ mine: P, _ theirs: P, _ base: P?, preferMine: Bool, _ get: (P) -> T) -> T {
        let m = get(mine), t = get(theirs)
        if m == t { return m }
        if let base {
            let b = get(base)
            if m == b { return t }
            if t == b { return m }
        }
        return preferMine ? m : t
    }

    /// Two lists by key. One present on a single side is kept, unless the other side removed it (it was in `base` and
    /// this side hasn't changed it since) or, with no base, `keepAlone` says it was dealt with there.
    static func list<E: Equatable, K: Hashable>(_ mine: [E], _ theirs: [E], _ base: [E]?, preferMine: Bool,
                                               key: (E) -> K,
                                               keepAlone: (_ e: E, _ isMine: Bool) -> Bool = { _, _ in true },
                                               both: (_ mine: E, _ theirs: E, _ base: E?) -> E) -> [E] {
        let m = Dictionary(mine.map { (key($0), $0) }, uniquingKeysWith: { a, _ in a })
        let t = Dictionary(theirs.map { (key($0), $0) }, uniquingKeysWith: { a, _ in a })
        let b = base.map { Dictionary($0.map { (key($0), $0) }, uniquingKeysWith: { a, _ in a }) }
        var out: [E] = []
        var seen = Set<K>()
        for e in (preferMine ? mine + theirs : theirs + mine) {
            let k = key(e)
            guard seen.insert(k).inserted else { continue }
            if let x = m[k], let y = t[k] { out.append(both(x, y, b?[k])); continue }
            if let b {
                if let was = b[k], was == e { continue } // the other side removed it
                out.append(e)
            } else if keepAlone(e, m[k] != nil) {
                out.append(e)
            }
        }
        return out
    }

    /// A value as it reads back from its file, so dates compare equal to the ones on disk (files keep whole seconds).
    static func asStored<T: Codable>(_ value: T) -> T {
        let e = JSONEncoder(), d = JSONDecoder()
        e.dateEncodingStrategy = .iso8601
        d.dateDecodingStrategy = .iso8601
        guard let data = try? e.encode(value), let back = try? d.decode(T.self, from: data) else { return value }
        return back
    }
}

// MARK: Rankings

extension RankFile {
    /// Marks what changed, and when.
    mutating func touch(since before: RankFile, now: Date = Date()) {
        updatedAt = now
        if list != before.list { listAt = now }
        if payoff != before.payoff { payoffAt = now }
        if effort != before.effort { effortAt = now }
        if projects != before.projects { projectsAt = now }
        if portfolio != before.portfolio || portfolioBy != before.portfolioBy { portfolioAt = now }
    }

    /// Each order on its own: ranking payoff on the iPad and the list on the iPhone keeps both. Inbox decisions join.
    static func merge(mine: RankFile, theirs: RankFile, base: RankFile?) -> RankFile {
        var out = RankFile()
        func axis(_ order: (RankFile) -> [UUID], _ at: (RankFile) -> Date?) -> ([UUID], Date?) {
            // An order with no date hasn't changed since 0.9.5; with none on either side, the later file wins.
            let ma = at(mine), ta = at(theirs)
            let mineLater = ma == nil && ta == nil ? mine.updatedAt >= theirs.updatedAt : (ma ?? .distantPast) >= (ta ?? .distantPast)
            let v = SyncMerge.pick(mine, theirs, base, preferMine: mineLater, order)
            return (v, v == order(mine) ? at(mine) : at(theirs))
        }
        (out.list, out.listAt) = axis({ $0.list }, { $0.listAt })
        (out.payoff, out.payoffAt) = axis({ $0.payoff }, { $0.payoffAt })
        (out.effort, out.effortAt) = axis({ $0.effort }, { $0.effortAt })
        out.decided = Array(SyncMerge.list(mine.decided, theirs.decided, base?.decided, preferMine: mine.updatedAt >= theirs.updatedAt,
                                           key: { $0 }, both: { a, _, _ in a }).suffix(2000))
        // The projects' order: the later change wins. A version before 0.35 drops it without a date, which isn't the user clearing it.
        if theirs.projects.isEmpty, theirs.projectsAt == nil { (out.projects, out.projectsAt) = (mine.projects, mine.projectsAt) }
        else if mine.projects.isEmpty, mine.projectsAt == nil { (out.projects, out.projectsAt) = (theirs.projects, theirs.projectsAt) }
        else {
            let v = SyncMerge.pick(mine, theirs, base, preferMine: (mine.projectsAt ?? .distantPast) >= (theirs.projectsAt ?? .distantPast)) { $0.projects }
            (out.projects, out.projectsAt) = (v, v == mine.projects ? mine.projectsAt : theirs.projectsAt)
        }
        // The portfolio's order the same way: the later change, with who said it.
        let mineOrder = theirs.portfolioAt == nil || (mine.portfolioAt ?? .distantPast) >= (theirs.portfolioAt ?? .distantPast) ? mine : theirs
        out.portfolio = mineOrder.portfolio; out.portfolioAt = mineOrder.portfolioAt; out.portfolioBy = mineOrder.portfolioBy
        out.portfolioFine = Array(SyncMerge.list(mine.portfolioFine, theirs.portfolioFine, base?.portfolioFine, preferMine: true, key: { $0 }, both: { a, _, _ in a }).suffix(60))
        for h in mine.heard + theirs.heard {
            if let i = out.heard.firstIndex(where: { $0.id == h.id }) { out.heard[i].answered = out.heard[i].answered || h.answered } else { out.heard.append(h) }
        }
        out.heard = Array(out.heard.sorted { $0.at < $1.at }.suffix(20))
        out.updatedAt = max(mine.updatedAt, theirs.updatedAt)
        return out
    }
}

// MARK: Project pages

extension ProjectStatus {
    private struct LevelPart: Equatable {
        var level: Level, note: String, previous: Level?, at: Date?, byUser: Bool?, reason: String?
        init(_ p: ProjectStatus) {
            level = p.level; note = p.note; previous = p.previousLevel; at = p.levelChangedAt; byUser = p.levelSetByUser; reason = p.levelReason
        }
    }
    private struct LastPart: Equatable {
        var id: UUID?, title: String?, date: Date?, gaps: [String]
        init(_ p: ProjectStatus) { id = p.lastMeetingID; title = p.lastMeetingTitle; date = p.lastMeetingDate; gaps = p.gaps }
    }

    /// One page changed on two devices: the status, each line, each waiting change, notes and answers merge one by one.
    static func merge(mine: ProjectStatus, theirs: ProjectStatus, base: ProjectStatus?) -> ProjectStatus {
        let preferMine = mine.updatedAt >= theirs.updatedAt
        var out = preferMine ? mine : theirs
        out.aliases = SyncMerge.list(mine.aliases, theirs.aliases, base?.aliases, preferMine: preferMine, key: ProjectStatus.key, both: { a, _, _ in a })

        // The status that changed last wins, whichever page was saved last; one the user set beats the AI's.
        let mu = mine.levelSetByUser == true, tu = theirs.levelSetByUser == true
        let ma = mine.levelChangedAt ?? .distantPast, ta = theirs.levelChangedAt ?? .distantPast
        var levelMine = preferMine
        if mu != tu { levelMine = mu } else if ma != ta { levelMine = ma > ta }
        let lv = SyncMerge.pick(mine, theirs, base, preferMine: levelMine) { LevelPart($0) }
        out.level = lv.level; out.note = lv.note; out.previousLevel = lv.previous; out.levelChangedAt = lv.at
        out.levelSetByUser = lv.byUser; out.levelReason = lv.reason
        let rested = SyncMerge.pick(mine, theirs, base, preferMine: (mine.restAt ?? .distantPast) == (theirs.restAt ?? .distantPast) ? preferMine : (mine.restAt ?? .distantPast) > (theirs.restAt ?? .distantPast)) { [$0.rest, $0.restAt.map { "\($0.timeIntervalSince1970)" }] }
        let rests = rested == [mine.rest, mine.restAt.map { "\($0.timeIntervalSince1970)" }] ? mine : theirs
        out.rest = rests.rest; out.restAt = rests.restAt

        // The newest meeting's gaps. From the same meeting, a question the user added on either side stays.
        if mine.lastMeetingID == theirs.lastMeetingID {
            out.gaps = SyncMerge.list(mine.gaps, theirs.gaps, base?.gaps, preferMine: preferMine, key: ProjectStatus.key, both: { a, _, _ in a })
        } else {
            let md = mine.lastMeetingDate ?? .distantPast, td = theirs.lastMeetingDate ?? .distantPast
            let last = SyncMerge.pick(mine, theirs, nil, preferMine: md == td ? preferMine : md > td) { LastPart($0) }
            out.lastMeetingID = last.id; out.lastMeetingTitle = last.title; out.lastMeetingDate = last.date; out.gaps = last.gaps
        }

        let mineMeetings = Set(mine.meetingIDs), theirMeetings = Set(theirs.meetingIDs)
        out.items = SyncMerge.list(mine.items, theirs.items, base?.items, preferMine: preferMine, key: { $0.id },
            // No base: a line only the older page has, from meetings the newer page also read, was rejected there.
            keepAlone: { it, isMine in
                // One the user scored or linked is theirs, so it stays.
                guard isMine != preferMine, !it.sources.isEmpty, !it.confirmed, it.roamSuggested != false,
                      it.jiraKey == nil, it.reportUses == nil else { return true }
                let other = isMine ? theirMeetings : mineMeetings
                return !it.sources.allSatisfy { other.contains($0.meetingID) }
            },
            both: { m, t, b in Item.merge(mine: m, theirs: t, base: b, preferMine: preferMine) })
        out.proposals = SyncMerge.list(mine.proposals, theirs.proposals, base?.proposals, preferMine: preferMine, key: { $0.id },
            // No base: the other page read that meeting and has the line, but no longer waits on it: decided there.
            keepAlone: { p, isMine in
                guard (isMine ? theirMeetings : mineMeetings).contains(p.meetingID) else { return true }
                guard let item = p.itemID else { return isMine == preferMine }
                return !(isMine ? theirs.items : mine.items).contains { $0.id == item }
            },
            both: { m, _, _ in m })
        let ids = Set(out.items.map(\.id))
        out.proposals.removeAll { p in p.itemID.map { !ids.contains($0) } ?? false }

        out.meetingIDs = SyncMerge.list(mine.meetingIDs, theirs.meetingIDs, nil, preferMine: preferMine, key: { $0 }, both: { a, _, _ in a })
        out.position = SyncMerge.list(mine.position, theirs.position, base?.position, preferMine: preferMine, key: { $0.id },
                                      both: { m, t, b in SyncMerge.pick(m, t, b, preferMine: m.addedAt >= t.addedAt) { $0 } })
        out.gapStates = SyncMerge.list(mine.gapStates, theirs.gapStates, base?.gapStates, preferMine: preferMine, key: { $0.key },
                                       both: { m, t, b in SyncMerge.pick(m, t, b, preferMine: m.at >= t.at) { $0 } })
        out.movedAway = SyncMerge.list(mine.movedAway, theirs.movedAway, base?.movedAway, preferMine: preferMine, key: { $0.id },
                                       both: { m, t, _ in m.at >= t.at ? m : t })
        out.gapAreas = (preferMine ? mine : theirs).gapAreas.merging((preferMine ? theirs : mine).gapAreas) { a, _ in a }
        out.gapWhys = (preferMine ? mine : theirs).gapWhys.merging((preferMine ? theirs : mine).gapWhys) { a, _ in a }
        out.needs = SyncMerge.list(mine.needs, theirs.needs, base?.needs, preferMine: preferMine, key: { $0.id }, both: { m, t, b in
            // The user's answer on one device beats a suggestion still waiting on the other.
            let ms = m.state != .suggested, ts = t.state != .suggested
            return SyncMerge.pick(m, t, b, preferMine: ms != ts ? ms : m.at >= t.at) { $0 }
        })
        // With nothing to compare to, a name on one side beats nothing said on the other (0.32).
        out.lead = base == nil && (mine.lead == nil) != (theirs.lead == nil) ? mine.lead ?? theirs.lead : SyncMerge.pick(mine, theirs, base, preferMine: preferMine) { $0.lead }
        out.follow = base == nil && (mine.follow == nil) != (theirs.follow == nil) ? mine.follow ?? theirs.follow : SyncMerge.pick(mine, theirs, base, preferMine: preferMine) { $0.follow }
        // A risk moved off this page on either device is off it (0.10).
        let left = Set(out.movedAway.map(\.id))
        out.items.removeAll { left.contains($0.id) }
        out.proposals.removeAll { p in p.itemID.map(left.contains) ?? false }
        out.updatedAt = max(mine.updatedAt, theirs.updatedAt)
        return out
    }

    /// Takes in what changed on a page that was merged into this one, since `was`.
    func taking(_ d: ProjectStatus, since was: ProjectStatus?) -> ProjectStatus {
        var s = self
        let newer = updatedAt >= d.updatedAt
        for it in d.items where !(was?.items.contains(it) ?? false) {
            if let i = s.items.firstIndex(where: { $0.id == it.id }) {
                s.items[i] = Item.merge(mine: s.items[i], theirs: it, base: was?.items.first { $0.id == it.id }, preferMine: newer)
            } else if !s.items.contains(where: { ProjectStatus.key($0.text) == ProjectStatus.key(it.text) }) {
                s.items.append(it)
            }
        }
        let ids = Set(s.items.map(\.id))
        for p in d.proposals where !(was?.proposals.contains(p) ?? false) {
            guard let item = p.itemID, ids.contains(item), !s.proposals.contains(where: { $0.id == p.id }) else { continue }
            s.proposals.append(p)
        }
        for n in d.position where !(was?.position.contains(n) ?? false) {
            if let i = s.position.firstIndex(where: { $0.id == n.id }) {
                if n.addedAt > s.position[i].addedAt { s.position[i] = n }
            } else { s.position.append(n) }
        }
        for g in d.gapStates where !(was?.gapStates.contains(g) ?? false) {
            if let i = s.gapStates.firstIndex(where: { $0.key == g.key }) {
                if g.at > s.gapStates[i].at { s.gapStates[i] = g }
            } else { s.gapStates.append(g) }
        }
        s.movedAway += d.movedAway.filter { m in !s.movedAway.contains { $0.id == m.id } && !s.items.contains { $0.id == m.id } }
        s.needs = ProjectStatus.joined(s.needs, d.needs.filter { n in !(was?.needs.contains(n) ?? false) })
        if (s.lead ?? "").isEmpty, let l = d.lead, !l.isEmpty { s.lead = l }
        s.meetingIDs += d.meetingIDs.filter { !s.meetingIDs.contains($0) }
        s.updatedAt = max(updatedAt, d.updatedAt)
        return s
    }

    /// The same page, whenever each was saved.
    func sameContent(as other: ProjectStatus) -> Bool {
        var a = SyncMerge.asStored(self), b = SyncMerge.asStored(other)
        a.updatedAt = .distantPast
        b.updatedAt = .distantPast
        return a == b
    }

    /// This page with one earlier change (`before` to `after`) taken out; what changed since stays. For Undo.
    func takingOut(from before: ProjectStatus, to after: ProjectStatus) -> ProjectStatus {
        if sameContent(as: after) { return before }
        return ProjectStatus.merge(mine: SyncMerge.asStored(before), theirs: SyncMerge.asStored(self), base: SyncMerge.asStored(after))
    }
}

// MARK: Discussions

extension Discussion {
    /// The same discussion carried on from two devices: every question and answer of both, in the order asked.
    static func merge(_ a: Discussion, _ b: Discussion) -> Discussion {
        let aNewer = a.updatedAt >= b.updatedAt
        var out = aNewer ? a : b
        let other = aNewer ? b : a
        for t in other.turns {
            if let i = out.turns.firstIndex(where: { $0.id == t.id }) {
                // An older version drops what was sent with it.
                let sent = out.turns[i].attached ?? t.attached
                defer { out.turns[i].attached = sent }
                if out.turns[i].answer == nil, t.answer != nil { out.turns[i] = t }
                else {
                    if out.turns[i].draft == nil { out.turns[i].draft = t.draft }
                    if out.turns[i].moreDrafts == nil { out.turns[i].moreDrafts = t.moreDrafts }
                    out.turns[i].changes = ChatChange.merge(out.turns[i].changes, t.changes)
                }
            } else { out.turns.append(t) }
        }
        // Sorted only when something joined, so a discussion's own order never moves.
        if out.turns.count > (aNewer ? a : b).turns.count {
            out.turns.sort { ($0.askedAt, $0.id.uuidString) < ($1.askedAt, $1.id.uuidString) }
        }
        out.actionID = out.actionID ?? other.actionID
        return out
    }
}

extension ProjectStatus.Item {
    private struct Heard: Equatable {
        var kind: ProjectStatus.Kind, text: String, count: Int, confirmed: Bool, closed: Bool, sources: [ProjectStatus.Source]
        var at: Date, previous: String?
        init(_ i: ProjectStatus.Item) {
            kind = i.kind; text = i.text; count = i.heardCount; confirmed = i.confirmed; closed = i.closed; sources = i.sources
            at = i.updatedAt; previous = i.previousText
        }
    }
    private struct Risk: Equatable {
        var roam: String?, owner: String?, suggested: Bool?, likelihood: Int?, impact: Int?, out: Bool?
        init(_ i: ProjectStatus.Item) {
            roam = i.roam; owner = i.roamOwner; suggested = i.roamSuggested; likelihood = i.likelihood; impact = i.impact; out = i.outOfPlan
        }
    }

    /// One line changed on two devices: what was heard, how the risk is handled, and its Jira link merge separately,
    /// so scoring a risk on the iPad survives a new meeting on the iPhone.
    static func merge(mine: Self, theirs: Self, base: Self?, preferMine: Bool) -> Self {
        var out = preferMine ? mine : theirs
        // Heard again leaves the line's date alone, so on a tie the same words heard in more meetings win. Different
        // words on a tie: a change was put back on the page saved last.
        let same = mine.text == theirs.text && mine.closed == theirs.closed
        var later = preferMine
        if mine.updatedAt != theirs.updatedAt { later = mine.updatedAt > theirs.updatedAt }
        else if same, mine.sources.count != theirs.sources.count { later = mine.sources.count > theirs.sources.count }
        let h = SyncMerge.pick(mine, theirs, base, preferMine: later) { Heard($0) }
        out.riskSaid = SyncMerge.pick(mine, theirs, base, preferMine: preferMine) { $0.riskSaid }
        out.kind = h.kind; out.text = h.text; out.heardCount = h.count; out.closed = h.closed; out.sources = h.sources
        out.updatedAt = h.at; out.previousText = h.previous
        // The same words confirmed on either device are confirmed.
        out.confirmed = mine.text == theirs.text ? SyncMerge.pick(mine, theirs, base, preferMine: mine.confirmed) { $0.confirmed } : h.confirmed
        // What the user set beats a suggestion.
        let mineSet = mine.roamSuggested == false, theirsSet = theirs.roamSuggested == false
        let r = SyncMerge.pick(mine, theirs, base, preferMine: mineSet == theirsSet ? preferMine : mineSet) { Risk($0) }
        out.roam = r.roam; out.roamOwner = r.owner; out.roamSuggested = r.suggested; out.likelihood = r.likelihood
        out.impact = r.impact; out.outOfPlan = r.out
        // With no common version, a choice the user made on one device beats none on the other.
        func keep(_ get: (Self) -> String?) -> String? {
            let m = get(mine), t = get(theirs)
            let onlyOne: Bool = (m == nil) != (t == nil)
            let prefer: Bool = (base == nil && onlyOne) ? (m != nil) : preferMine
            return SyncMerge.pick(mine, theirs, base, preferMine: prefer, get)
        }
        out.jiraKey = keep { $0.jiraKey }
        out.reportUses = keep { $0.reportUses }
        out.area = keep { $0.area }
        // A plan's start, length and where it came from go together, with whoever's date was set last.
        let plan = SyncMerge.pick(mine, theirs, base, preferMine: later) { [$0.startsAt.map { "\($0.timeIntervalSince1970)" }, $0.days.map { "\($0)" }, $0.daysFrom] } == [mine.startsAt.map { "\($0.timeIntervalSince1970)" }, mine.days.map { "\($0)" }, mine.daysFrom] ? mine : theirs
        out.startsAt = plan.startsAt; out.days = plan.days; out.daysFrom = plan.daysFrom
        // Set aside on one device: closed, whatever the other's date says, until it's brought back or said again.
        out.asideAt = SyncMerge.pick(mine, theirs, base, preferMine: base == nil && (mine.asideAt == nil) != (theirs.asideAt == nil) ? mine.asideAt != nil : preferMine) { $0.asideAt }
        if let a = out.asideAt { if out.sources.contains(where: { $0.date >= a }) { out.asideAt = nil } else { out.closed = true } }
        out.happenedAt = SyncMerge.pick(mine, theirs, base, preferMine: base == nil ? mine.happenedAt != nil : preferMine) { $0.happenedAt }
        out.holdsAt = SyncMerge.pick(mine, theirs, base, preferMine: base == nil ? (mine.holdsAt ?? .distantPast) >= (theirs.holdsAt ?? .distantPast) : preferMine) { $0.holdsAt }
        // Someone told on either device knows.
        let told = SyncMerge.list(mine.knows ?? [], theirs.knows ?? [], base?.knows, preferMine: preferMine, key: { KnowHow.plain($0) }, both: { a, _, _ in a })
        out.knows = told.isEmpty ? nil : told
        out.apart = mine.apart == true || theirs.apart == true ? true : nil
        out.links = mergedLinks(mine.links, theirs.links)
        out.versions = ItemHistory.merge(mine, theirs, base, into: out)
        out.mayReplace = SyncMerge.pick(mine, theirs, base, preferMine: preferMine) { $0.mayReplace }
        out.stillTrueAt = [mine.stillTrueAt, theirs.stillTrueAt].compactMap { $0 }.max()
        if let base, mine.stillTrueAt == nil || theirs.stillTrueAt == nil { out.stillTrueAt = SyncMerge.pick(mine, theirs, base, preferMine: preferMine) { $0.stillTrueAt } }
        return out
    }
}

// MARK: Jira

extension JiraBook {
    /// When anything here last changed: an import or the user's own change.
    var lastChanged: Date { max(importedAt ?? .distantPast, updatedAt ?? .distantPast) }

    /// When this book last took in a Jira project.
    private func stamp(_ project: String) -> Date { importedProjects[project] ?? importedAt ?? .distantPast }

    /// Items come from whichever device imported that Jira project last; the user's own changes from both devices then
    /// go on top. A proposal made on both devices under the same "NEW-n" gets a new number on the other device's side.
    static func merge(mine: JiraBook, theirs other: JiraBook, base: JiraBook?) -> JiraBook {
        let theirs = other.renumbered(besides: mine)
        let preferMine = (mine.importedAt ?? .distantPast, mine.updatedAt ?? .distantPast) >= (theirs.importedAt ?? .distantPast, theirs.updatedAt ?? .distantPast)
        var out = preferMine ? mine : theirs
        out.nextNew = max(mine.nextNew, theirs.nextNew)
        out.updatedAt = [mine.updatedAt, theirs.updatedAt].compactMap { $0 }.max()
        out.importedProjects = mine.importedProjects.merging(theirs.importedProjects) { max($0, $1) }

        // Which changes still stand.
        let mineIDs = Set(mine.changes.map(\.id)), theirIDs = Set(theirs.changes.map(\.id)), baseIDs = base.map { Set($0.changes.map(\.id)) }
        var kept: [JiraChange] = [], dropped: [JiraChange] = []
        for c in mine.changes + theirs.changes.filter({ !mineIDs.contains($0.id) }) {
            let inBoth = mineIDs.contains(c.id) && theirIDs.contains(c.id)
            guard !inBoth, let baseIDs, baseIDs.contains(c.id) else { kept.append(c); continue }
            // Taken back (or found in Jira) on the other device. A proposal worked on here since stays.
            if c.kind == .create, let was = base?.changes.first(where: { $0.id == c.id }), var old = base?.item(was.key) {
                old.key = c.key
                if let now = (mineIDs.contains(c.id) ? mine : theirs).item(c.key), now != old { kept.append(c); continue }
            }
            dropped.append(c)
        }
        // The same field changed on both devices: the later one stands.
        var latest: [String: JiraChange] = [:]
        for c in kept where c.kind == .update {
            let k = c.key + "|" + c.field
            if let have = latest[k], (have.at, have.id.uuidString) >= (c.at, c.id.uuidString) { continue }
            latest[k] = c
        }
        kept.removeAll { c in c.kind == .update && latest[c.key + "|" + c.field]?.id != c.id }

        // Items: each from the book that imported its project last.
        let m = Dictionary(mine.items.map { ($0.key, $0) }, uniquingKeysWith: { a, _ in a })
        let t = Dictionary(theirs.items.map { ($0.key, $0) }, uniquingKeysWith: { a, _ in a })
        let created = Set(kept.filter { $0.kind == .create }.map(\.key))
        var items: [JiraItem] = []
        var fromMine: [String: Bool] = [:]
        var seen = Set<String>()
        for k in (preferMine ? mine.items + theirs.items : theirs.items + mine.items).map(\.key) where seen.insert(k).inserted {
            let a = m[k], b = t[k]
            if (a ?? b)?.proposed == true {
                guard created.contains(k) else { continue } // taken back on the other device
                if let a, let b {
                    let mineLater = (mine.updatedAt ?? .distantPast) >= (theirs.updatedAt ?? .distantPast)
                    items.append(JiraBook.mergeProposal(a, b, base?.item(k), preferMine: mineLater))
                } else if let x = a ?? b { items.append(x) }
                continue
            }
            let useMine: Bool
            if let a, b != nil { useMine = mine.stamp(a.project) == theirs.stamp(a.project) ? preferMine : mine.stamp(a.project) > theirs.stamp(a.project) }
            else { useMine = a != nil }
            if let x = useMine ? a : b { items.append(x); fromMine[k] = useMine }
        }
        out.items = items

        // A proposal the other device already found in Jira is done; what pointed at it points at the real item.
        var landed: [String: String] = [:]
        let droppedProposals = dropped.filter { $0.kind == .create }.compactMap { m[$0.key] ?? t[$0.key] }
        for p in items.filter(\.proposed) + droppedProposals {
            // Only an item the proposal's own device hadn't seen: a proposal made next to a twin was made on purpose.
            let knew = m[p.key] != nil ? m : t
            if let real = items.first(where: { knew[$0.key] == nil && !$0.proposed && $0.project == p.project
                && $0.type.lowercased() == p.type.lowercased() && $0.summary.lowercased() == p.summary.lowercased() }) {
                landed[p.key] = real.key
            }
        }
        if !landed.isEmpty {
            out.items.removeAll { landed[$0.key] != nil }
            kept.removeAll { $0.kind == .create && landed[$0.key] != nil }
            for i in out.items.indices { if let p = out.items[i].parent, let k = landed[p] { out.items[i].parent = k } }
            kept = kept.map { $0.pointing(landed) }
        }

        // A change taken back leaves the item as Jira had it, when that item still carries the change.
        for c in dropped {
            guard let i = out.items.firstIndex(where: { $0.key == c.key }), let isMine = fromMine[c.key],
                  isMine == mineIDs.contains(c.id) else { continue }
            if c.kind == .update, latest[c.key + "|" + c.field] == nil {
                JiraBook.apply(JiraChange(kind: .update, key: c.key, field: c.field, to: c.from), to: &out.items[i])
            } else if let l = JiraBook.link(from: c), let j = out.items[i].links.lastIndex(of: l) {
                out.items[i].links.remove(at: j)
            }
        }
        // A change made on one device that the other's newer import already shows is done.
        kept.removeAll { c in
            guard c.kind != .create, mineIDs.contains(c.id) != theirIDs.contains(c.id), let isMine = fromMine[c.key],
                  isMine != mineIDs.contains(c.id), let it = out.items.first(where: { $0.key == c.key }) else { return false }
            if let l = JiraBook.link(from: c) { return it.links.contains(l) }
            var after = it
            JiraBook.apply(c, to: &after)
            return after == it
        }
        // Everything that stands is on its item. Doing it again changes nothing.
        kept.sort { ($0.at, $0.id.uuidString) < ($1.at, $1.id.uuidString) }
        for c in kept {
            guard let i = out.items.firstIndex(where: { $0.key == c.key }) else { continue }
            if c.kind == .update { JiraBook.apply(c, to: &out.items[i]) }
            else if let l = JiraBook.link(from: c), !out.items[i].links.contains(l) { out.items[i].links.append(l) }
        }
        // Nothing hangs under a proposal that's gone.
        let keys = Set(out.items.map(\.key))
        for i in out.items.indices { if let p = out.items[i].parent, p.hasPrefix("NEW-"), !keys.contains(p) { out.items[i].parent = nil } }
        kept.removeAll { c in
            if c.key.hasPrefix("NEW-"), !keys.contains(c.key) { return true }
            if c.kind == .update, c.to.hasPrefix("NEW-"), ["Parent Link", "Epic Link"].contains(c.field) { return !keys.contains(c.to) }
            if let l = JiraBook.link(from: c), l.key.hasPrefix("NEW-") { return !keys.contains(l.key) }
            return false
        }
        out.changes = kept

        // Advice put off: together while on the same import; a newer import cleared the older list.
        if mine.importedAt == theirs.importedAt {
            out.snoozed = SyncMerge.list(mine.snoozed, theirs.snoozed, base?.snoozed, preferMine: preferMine, key: { $0 }, both: { a, _, _ in a })
        }
        // Answers: the user's word beats waiting, then the later one (0.45).
        var fixes = Dictionary(mine.fixes.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        for f in theirs.fixes {
            guard let m = fixes[f.id] else { fixes[f.id] = f; continue }
            let answered = (m.state == "ready" ? 0 : 1, f.state == "ready" ? 0 : 1)
            if m.basis == f.basis, answered.0 != answered.1 { if answered.1 > answered.0 { fixes[f.id] = f } } else if f.madeAt > m.madeAt { fixes[f.id] = f }
        }
        out.fixes = Array(fixes.values.sorted { ($0.madeAt, $0.id) < ($1.madeAt, $1.id) }.suffix(300))
        out.heardFrom = Array((mine.heardFrom + theirs.heardFrom.filter { !mine.heardFrom.contains($0) }).suffix(400))
        let withItems = Set(out.items.map(\.project))
        out.emptyProjects = SyncMerge.list(mine.emptyProjects, theirs.emptyProjects, base?.emptyProjects, preferMine: preferMine, key: { $0 }, both: { a, _, _ in a })
            .filter { !withItems.contains($0) }
        return out
    }

    /// One proposal worked on from two devices: field by field.
    private static func mergeProposal(_ a: JiraItem, _ b: JiraItem, _ base: JiraItem?, preferMine: Bool) -> JiraItem {
        var out = preferMine ? a : b
        out.summary = SyncMerge.pick(a, b, base, preferMine: preferMine) { $0.summary }
        out.epicName = SyncMerge.pick(a, b, base, preferMine: preferMine) { $0.epicName }
        out.description = SyncMerge.pick(a, b, base, preferMine: preferMine) { $0.description }
        out.acceptance = SyncMerge.pick(a, b, base, preferMine: preferMine) { $0.acceptance }
        out.components = SyncMerge.pick(a, b, base, preferMine: preferMine) { $0.components }
        out.parent = SyncMerge.pick(a, b, base, preferMine: preferMine) { $0.parent }
        out.links = SyncMerge.pick(a, b, base, preferMine: preferMine) { $0.links }
        return out
    }

    /// This book with any "NEW-n" that `other` uses for a different proposal given a number neither has used.
    private func renumbered(besides other: JiraBook) -> JiraBook {
        let theirs = Dictionary(other.changes.filter { $0.kind == .create }.map { ($0.key, $0.id) }, uniquingKeysWith: { a, _ in a })
        var next = max(nextNew, other.nextNew)
        var map: [String: String] = [:]
        for c in changes where c.kind == .create {
            if let id = theirs[c.key], id != c.id { map[c.key] = "NEW-\(next)"; next += 1 }
        }
        guard !map.isEmpty else { return self }
        var b = self
        b.nextNew = next
        for i in b.items.indices {
            if let k = map[b.items[i].key] { b.items[i].key = k }
            if let p = b.items[i].parent, let k = map[p] { b.items[i].parent = k }
            for j in b.items[i].links.indices { if let k = map[b.items[i].links[j].key] { b.items[i].links[j].key = k } }
        }
        b.changes = b.changes.map { c in
            var x = c.pointing(map)
            if let k = map[c.key] { x.key = k }
            return x
        }
        return b
    }
}

extension JiraChange {
    /// The change with its parent or link target renamed.
    fileprivate func pointing(_ map: [String: String]) -> JiraChange {
        var c = self
        if kind == .update, ["Parent Link", "Epic Link"].contains(field) {
            if let k = map[to] { c.to = k }
            if let k = map[from] { c.from = k }
        }
        if kind == .link, let l = JiraBook.link(from: self), let k = map[l.key] { c.to = "\(l.relation) \(k)" }
        return c
    }
}

// MARK: iCloud's two versions of a file

/// When two devices change a file while apart, iCloud keeps one version and sets the other aside. The app reads the
/// other one, merges it in, and only then lets it go.
enum SyncConflicts {
    static func waiting(_ url: URL) -> [NSFileVersion] {
        guard FileManager.default.isUbiquitousItem(at: url) else { return [] }
        return NSFileVersion.unresolvedConflictVersionsOfItem(at: url) ?? []
    }

    /// Folds in every version that can be read. One that can't is left waiting, never thrown away.
    static func fold<T>(_ versions: [NSFileVersion], into current: T, decode: (Data) -> T?, merge: (T, T) -> T) -> (value: T, read: [NSFileVersion]) {
        var out = current
        var read: [NSFileVersion] = []
        for v in versions {
            guard let data = try? Data(contentsOf: v.url), let other = decode(data) else { continue }
            out = merge(out, other)
            read.append(v)
        }
        return (out, read)
    }

    /// Call only after the merged file is saved.
    static func settle(_ versions: [NSFileVersion]) {
        for v in versions {
            v.isResolved = true
            try? v.remove()
        }
    }
}

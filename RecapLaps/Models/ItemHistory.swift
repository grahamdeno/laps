import Foundation

/// What a line on a project's page said before (0.18): each date, owner and wording, when it changed and which meeting changed it.
extension ProjectStatus.Item {
    struct Version: Codable, Equatable, Identifiable {
        var text: String
        var owner: String?
        var at: Date
        /// The meeting that said it; nil when the user changed it.
        var source: ProjectStatus.Source?
        var id: String { "\(Int(at.timeIntervalSince1970))|\(text)|\(owner ?? "")" }
        func says(_ i: ProjectStatus.Item) -> Bool { text == i.text && owner == i.roamOwner }
    }

    /// Oldest first, ending with what it says now. A line from before 0.18 has what it said once before, when that was kept.
    var timeline: [Version] {
        if let v = versions, !v.isEmpty { return v }
        let now = Version(text: text, owner: roamOwner, at: sources.last?.date ?? updatedAt, source: sources.last)
        guard let was = previousText, was != text else { return [now] }
        return [Version(text: was, owner: roamOwner, at: sources.first?.date ?? updatedAt, source: sources.first), now]
    }
}

enum ItemHistory {
    static let most = 30

    /// The page with each line that changed remembering what it said. A line whose history the caller already changed (Undo, Not right, a
    /// meeting folded in) is left as it is.
    static func recorded(_ after: ProjectStatus, since before: ProjectStatus?, now: Date = Date()) -> ProjectStatus {
        guard let before else { return after }
        var p = after
        let old = Dictionary(before.items.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        for i in p.items.indices {
            let it = p.items[i]
            guard let was = old[it.id], it.versions == was.versions, was.text != it.text || was.roamOwner != it.roamOwner else { continue }
            var all = was.timeline
            let heard = it.sources.count > was.sources.count ? it.sources.last : nil
            let next = ProjectStatus.Item.Version(text: it.text, owner: it.roamOwner, at: heard?.date ?? now, source: heard)
            // "Voice 2" given a name is the same thing said, not a change.
            if was.text.range(of: "Voice [0-9]", options: .regularExpression) != nil || (was.roamOwner ?? "").hasPrefix("Voice ") { all[all.count - 1] = next } else { all.append(next) }
            p.items[i].versions = all.count > most ? [all[0]] + all.suffix(most - 1) : all
        }
        return p
    }

    /// A closed decision a newer one took the place of: it shows as the newer one's history, not beside it.
    static func wasReplaced(_ it: ProjectStatus.Item, on page: ProjectStatus) -> Bool {
        it.closed && page.open(it.kind).contains { ($0.versions ?? []).dropLast().contains { $0.text == it.text } }
    }

    /// Takes the newest change off, for Not right.
    static func dropLast(_ it: inout ProjectStatus.Item) {
        guard var v = it.versions else { return }
        v.removeLast()
        it.versions = v.count > 1 ? v : nil
    }

    /// Two devices' histories of one line, in order, ending with what it says after the merge.
    static func merge(_ mine: ProjectStatus.Item, _ theirs: ProjectStatus.Item, _ base: ProjectStatus.Item?, into out: ProjectStatus.Item) -> [ProjectStatus.Item.Version]? {
        guard mine.versions != nil || theirs.versions != nil else { return nil }
        if mine.versions == theirs.versions, let v = mine.versions, v.last?.says(out) == true { return v }
        let all = SyncMerge.list(mine.timeline, theirs.timeline, base.map(\.timeline), preferMine: true, key: { $0.id }, both: { m, _, _ in m })
            .sorted { $0.at < $1.at }
        var list: [ProjectStatus.Item.Version] = []
        for v in all where !(list.last?.text == v.text && list.last?.owner == v.owner) { list.append(v) }
        if let i = list.lastIndex(where: { $0.says(out) }) { list.append(list.remove(at: i)) } else if !list.isEmpty { list.append(.init(text: out.text, owner: out.roamOwner, at: out.updatedAt, source: nil)) }
        return list.count > 1 ? Array(list.suffix(most)) : nil
    }

    static func date(_ v: ProjectStatus.Item.Version) -> Date? { ActionDue.date(from: MilestoneOrder.dateWords(v.text), meetingDate: v.at) }

    /// What one meeting or email said: its own words when they were kept, else the date or wording it gave.
    static func said(_ v: ProjectStatus.Item.Version, of it: ProjectStatus.Item) -> String {
        var out: [String] = []
        // The wording and the owner only when they changed too.
        let sameName = Set(it.timeline.map { ProjectLine.title($0.text) }).count == 1, sameOwner = Set(it.timeline.map { $0.owner ?? "" }).count == 1
        if let d = it.kind == .milestone && sameName ? date(v) : nil { out.append("Said " + d.formatted(.dateTime.month(.abbreviated).day())) } else { out.append(v.text) }
        if let h = v.source?.heard?.trimmingCharacters(in: .whitespacesAndNewlines), !h.isEmpty { out.append("\u{201C}\(h)\u{201D}") }
        if !sameOwner, let o = v.owner { out.append("\(o) has it") }
        return out.joined(separator: "\n")
    }

    /// The different dates it has had, in order. Empty for a line without dates.
    static func dates(_ it: ProjectStatus.Item) -> [Date] {
        guard it.kind == .milestone else { return [] }
        var out: [Date] = []
        for d in it.timeline.compactMap(date) where out.last != d { out.append(d) }
        return out
    }

    /// "Moved twice, 10 days later than first planned." Nil when nothing changed.
    static func headline(_ it: ProjectStatus.Item) -> String? {
        let all = it.timeline
        guard all.count > 1 else { return nil }
        let days = dates(it)
        guard days.count > 1, let first = days.first, let last = days.last else {
            let n = all.count - 1
            return n == 1 ? "Changed once." : "Changed \(n) times."
        }
        let n = days.count - 1
        let moved = n == 1 ? "Moved once" : n == 2 ? "Moved twice" : "Moved \(n) times"
        let gap = Calendar.current.dateComponents([.day], from: first, to: last).day ?? 0
        if gap == 0 { return moved + ", back to the first date." }
        return "\(moved), \(abs(gap)) \(abs(gap) == 1 ? "day" : "days") \(gap > 0 ? "later" : "earlier") than first planned."
    }

    /// One line for the AI and for Google Drive: "Cutover Jan 5 (Nov 30, Kickoff), then Cutover Jan 9 (Dec 22, the reader)".
    static func line(_ it: ProjectStatus.Item, day: (Date) -> String) -> String? {
        let all = it.timeline
        guard all.count > 1 else { return nil }
        return all.map { v in
            v.text + (v.owner.map { ", owner \(TeamName.owner($0))" } ?? "") + " (\(day(v.at)), \(v.source?.meetingTitle ?? "the reader"))"
        }.joined(separator: ", then ")
    }

    /// Lines that changed lately, newest first.
    static func lately(_ pages: [ProjectStatus], days: Double = 30, now: Date = Date()) -> [(project: String, item: ProjectStatus.Item)] {
        pages.flatMap { p in p.items.filter { !$0.closed && $0.timeline.count > 1 && now.timeIntervalSince($0.timeline.last?.at ?? .distantPast) < days * 86_400 }.map { (project: p.name, item: $0) } }
            .sorted { ($0.item.timeline.last?.at ?? .distantPast) > ($1.item.timeline.last?.at ?? .distantPast) }
    }
}

extension StatusBook {
    /// A decision that took an older one's place: the old one closes and stays as the new one's history.
    static func replace(_ old: UUID, with new: UUID, in page: ProjectStatus, at now: Date) -> ProjectStatus {
        var p = page
        guard let o = p.items.firstIndex(where: { $0.id == old }), let n = p.items.firstIndex(where: { $0.id == new }), o != n else { return page }
        var all = p.items[o].timeline
        for v in p.items[n].timeline where !(all.last?.text == v.text && all.last?.owner == v.owner) { all.append(v) }
        p.items[n].versions = all.count > 1 ? Array(all.suffix(ItemHistory.most)) : nil
        p.items[n].mayReplace = nil
        p.items[n].confirmed = true
        p.items[o].closed = true
        p.items[o].updatedAt = now
        p.proposals.removeAll { $0.itemID == old || $0.itemID == new }
        return p
    }
}

import Foundation

/// What was given to Jonas, kept together (0.64, drawing 70, approved 2026-12-30): the user's words, every file, email and photo, and what was added later.
/// Worked out from the records; nothing here is stored.
enum GivenGroup {
    /// The first record of a group: what a later one stays with.
    static func root(_ m: Meeting, in all: [Meeting]) -> Meeting {
        var now = m, seen: Set<UUID> = [m.id]
        while let w = now.given?.with, let up = all.first(where: { $0.id == w && !$0.isDeleted }), seen.insert(up.id).inserted { now = up }
        return now
    }

    /// Everything in the same group, the first given first.
    static func members(_ m: Meeting, in all: [Meeting]) -> [Meeting] {
        let given = all.filter { $0.given != nil && !$0.isDeleted }, top = root(m, in: given)
        return given.filter { root($0, in: given).id == top.id }.sorted { a, b in a.id == top.id || b.id == top.id ? a.id == top.id && b.id != top.id : a.startedAt < b.startedAt }
    }

    /// The things in one record. An older record, or one thing, is a part by itself.
    static func parts(_ m: Meeting) -> [Given.Part] {
        guard let g = m.given else { return [] }
        if let p = g.parts, !p.isEmpty { return p }
        let photo = m.laps.first?.photos?.first, file = m.files?.first
        return [Given.Part(id: m.id, name: g.kind == .email ? g.from.map { "Email from \(MeetingBrief.first($0))" } ?? m.title : m.title, kind: g.kind,
                           detail: g.kind == .file ? (file?.kind == .pdf ? "PDF" : "Text file") : nil, file: photo?.id ?? file?.id)]
    }

    static func symbol(_ p: Given.Part) -> String { p.detail == "PDF" ? "doc.richtext" : p.detail?.hasPrefix("Excel") == true ? "tablecells" : p.kind.symbol }

    /// "2 things, read together. For Orion and Lyra"
    static func line(_ m: Meeting) -> String {
        let n = parts(m).count, p = MeetingLibrary.projects(of: m)
        return [n > 1 ? "\(n) things, read together" : nil, p.isEmpty ? nil : "For \(NextStep.list(p))"].compactMap { $0 }.joined(separator: ". ")
    }

    /// What a project was given, newest first: one row for each group. Things the user only told Jonas aren't documents.
    static func documents(for project: String, matches: (String) -> Bool, in all: [Meeting]) -> [Meeting] {
        var seen = Set<UUID>()
        return all.filter { m in m.given.map { $0.told != true } == true && !m.isDeleted && MeetingLibrary.projects(of: m).contains(where: matches) }
            .sorted { $0.startedAt > $1.startedAt }
            .map { root($0, in: all) }.filter { seen.insert($0.id).inserted }
    }

    /// "Today. Also for Orion"
    static func under(_ m: Meeting, besides matches: (String) -> Bool, day: String) -> String {
        let others = MeetingLibrary.projects(of: m).filter { !matches($0) }
        return day + (others.isEmpty ? "" : ". Also for \(NextStep.list(others))")
    }
}

import Foundation

// What Jonas makes from a project (0.21): slides, the story of how it got here, and practice for a briefing. Kept in made.json, synced like the
// other files; never sent to Google Drive. The one-page picture is drawn from the project's page each time, so it isn't kept.

struct Slide: Codable, Equatable, Identifiable {
    enum Kind: String, Codable { case cover, points, dates
        init(from d: Decoder) throws { self = Kind(rawValue: (try? d.singleValueContainer().decode(String.self)) ?? "") ?? .points }
    }
    struct Point: Codable, Equatable {
        /// A short bold start ("One database admin."), when there is one.
        var lead: String?
        var text: String
    }
    var id = UUID()
    var kind: Kind
    var title: String
    var points: [Point] = []
    /// The project page's lines behind it, so each claim can be checked.
    var from: [UUID] = []
}

struct Deck: Codable, Equatable, Identifiable {
    enum Audience: String, Codable, CaseIterable { case leaders = "Leaders", team = "My team", customer = "The customer"
        init(from d: Decoder) throws { self = Audience(rawValue: (try? d.singleValueContainer().decode(String.self)) ?? "") ?? .leaders }
    }
    var id = UUID()
    var project: String
    var audience: Audience
    var slides: [Slide]
    var madeAt = Date()
    var changedAt = Date()
}

struct Story: Codable, Equatable, Identifiable {
    struct Beat: Codable, Equatable, Identifiable {
        var id = UUID()
        var day: String
        var title: String
        var text: String
        var from: UUID?
    }
    var id = UUID()
    var project: String
    var beats: [Beat]
    var madeAt = Date()

    /// To hear, or to paste.
    var text: String { "How \(project) got here\n\n" + beats.map { "\($0.day): \($0.title). \($0.text)" }.joined(separator: "\n") }
}

struct Practice: Codable, Equatable, Identifiable {
    struct Round: Codable, Equatable, Identifiable {
        var id = UUID()
        var question: String
        /// Lines on the page that help answer it.
        var from: [UUID] = []
        var answer: String?
        var landed: String?
        var tryThis: String?
    }
    var id = UUID()
    var project: String
    var rounds: [Round]
    var madeAt = Date()
    var changedAt = Date()
}

struct MadeBook: Codable, Equatable {
    var decks: [Deck] = []
    var stories: [Story] = []
    var practices: [Practice] = []
    var updatedAt: Date = .distantPast
    var isEmpty: Bool { decks.isEmpty && stories.isEmpty && practices.isEmpty }

    init() {}
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        decks = ((try? c.decodeIfPresent([Lossy<Deck>].self, forKey: .decks)) ?? []).compactMap(\.value)
        stories = ((try? c.decodeIfPresent([Lossy<Story>].self, forKey: .stories)) ?? []).compactMap(\.value)
        practices = ((try? c.decodeIfPresent([Lossy<Practice>].self, forKey: .practices)) ?? []).compactMap(\.value)
        updatedAt = (try? c.decodeIfPresent(Date.self, forKey: .updatedAt)) ?? .distantPast
    }

    static func merge(mine: MadeBook, theirs: MadeBook, base: MadeBook?) -> MadeBook {
        let p = mine.updatedAt >= theirs.updatedAt
        var out = MadeBook()
        out.decks = SyncMerge.list(mine.decks, theirs.decks, base?.decks, preferMine: p, key: { $0.id }, both: { m, t, _ in m.changedAt >= t.changedAt ? m : t })
        out.stories = SyncMerge.list(mine.stories, theirs.stories, base?.stories, preferMine: p, key: { $0.id }, both: { m, _, _ in m })
        out.practices = SyncMerge.list(mine.practices, theirs.practices, base?.practices, preferMine: p, key: { $0.id }, both: { m, t, _ in m.changedAt >= t.changedAt ? m : t })
        out.updatedAt = max(mine.updatedAt, theirs.updatedAt)
        return out.trimmed()
    }

    /// The newest of each.
    func trimmed() -> MadeBook {
        var b = self
        b.decks = Array(b.decks.sorted { $0.madeAt < $1.madeAt }.suffix(40))
        b.stories = Array(b.stories.sorted { $0.madeAt < $1.madeAt }.suffix(40))
        b.practices = Array(b.practices.sorted { $0.madeAt < $1.madeAt }.suffix(40))
        return b
    }

}

/// The dates a timeline shows: where it started, now, and what's ahead. From the project's page, never from the AI.
struct MakeDate: Equatable, Identifiable {
    var day: String
    var title: String
    var past: Bool
    var id: String { day + title }

    static func list(_ p: ProjectStatus, most: Int = 5, now: Date = Date()) -> [MakeDate] {
        func day(_ d: Date) -> String { d.formatted(.dateTime.month(.abbreviated).day()) }
        let rows = MilestoneOrder.rows(p.open(.milestone).filter { $0.outOfPlan != true }).compactMap { r in r.due.map { (r.item, $0) } }
        let start = Calendar.current.startOfDay(for: now)
        let late = rows.filter { $0.1 < start }.suffix(1), ahead = rows.filter { $0.1 >= start }
        var out: [MakeDate] = []
        if let first = p.items.flatMap(\.sources).min(by: { $0.date < $1.date }), first.date < start { out.append(.init(day: day(first.date), title: first.meetingTitle, past: true)) }
        out += late.map { .init(day: day($0.1), title: "Late: " + ProjectLine.title($0.0.text), past: true) }
        out.append(.init(day: day(now), title: "Now", past: true))
        out += ahead.prefix(max(1, most - out.count)).map { .init(day: day($0.1), title: ProjectLine.title($0.0.text), past: false) }
        return out
    }
}

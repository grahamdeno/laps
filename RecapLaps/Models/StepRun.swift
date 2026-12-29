import Foundation

/// Going through a project's work one after another (0.47, drawing 31 approved 2026-12-28). The order is set when the first one opens and holds still, so finishing one never reshuffles what's next.
struct StepRun: Equatable {
    struct Entry: Identifiable, Equatable {
        var id: String
        var itemID: UUID
        var title: String
        var late: Bool
    }
    /// Why one isn't open any more, and the change that undoes it.
    struct Left: Equatable { var words: String; var undo: UUID? }

    private(set) var list: [Entry] = []
    private(set) var left: [String: Left] = [:]
    /// The one on screen. Nil with a list: the end was reached.
    private(set) var at: String?

    var isOn: Bool { !list.isEmpty }
    var ended: Bool { isOn && at == nil }
    var entry: Entry? { at.flatMap { a in list.first { $0.id == a } } }

    /// Late first, the newest late one at the top; then by date; then with no date.
    static func order(_ steps: [WorkStep]) -> [WorkStep] {
        let open = steps.filter { $0.state != .done && $0.itemID != nil }
        let late = open.filter { $0.state == .late }.sorted { ($0.date ?? .distantPast, $1.title) > ($1.date ?? .distantPast, $0.title) }
        let dated = open.filter { $0.state != .late && $0.date != nil }.sorted { ($0.date ?? .distantFuture, $0.title) < ($1.date ?? .distantFuture, $1.title) }
        return late + dated + open.filter { $0.state != .late && $0.date == nil }
    }

    init() {}
    init(_ steps: [WorkStep]) { list = Self.order(steps).compactMap { s in s.itemID.map { Entry(id: s.id, itemID: $0, title: s.title, late: s.state == .late) } } }

    /// Shows one. False when it isn't in this run.
    @discardableResult mutating func show(_ id: String) -> Bool {
        guard list.contains(where: { $0.id == id }) else { return false }
        at = id
        return true
    }
    mutating func leave(_ id: String, _ words: String, undo: UUID?) { left[id] = Left(words: words, undo: undo) }
    mutating func back(_ id: String) { left[id] = nil; show(id) }
    /// Open again on its row, without showing it.
    mutating func restore(_ id: String) { left[id] = nil }

    /// The next one down that's still open; after the last, the end.
    mutating func next() {
        guard let a = at, let i = list.firstIndex(where: { $0.id == a }) else { return }
        at = list[(i + 1)...].first { left[$0.id] == nil }?.id
    }
    var hasEarlier: Bool { ended || (list.first?.id != at) }
    /// The one before, finished or not: that's how something finished by mistake is reached again.
    mutating func earlier() {
        guard let a = at else { at = list.last?.id; return }
        if let i = list.firstIndex(where: { $0.id == a }), i > 0 { at = list[i - 1].id }
    }

    /// "2 of 3 late", counted in its own group.
    var place: String {
        guard let e = entry else { return "" }
        let group = list.filter { $0.late == e.late }
        return "\((group.firstIndex { $0.id == e.id } ?? 0) + 1) of \(group.count) \(e.late ? "late" : "next")"
    }
    var stillLate: [Entry] { list.filter { $0.late && left[$0.id] == nil } }
    var finished: [Entry] { list.filter { left[$0.id]?.words == Self.done } }
    static let done = "Done just now"

    /// The one person known here whose first name the line starts with or holds: "Ravi updates the diagram". Nil when it could be two people.
    static func named(in title: String, people: [String]) -> String? {
        let hits = Set(people.filter { MeetingBrief.names(title, $0) })
        return hits.count == 1 ? hits.first : nil
    }
}

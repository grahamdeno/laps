import Foundation

/// The order the user works in today (0.75, drawing 87, approved 2026-12-31): five things at most, settled once in the morning, so finishing one brings the next and nothing else moves. This device, this day.
enum DayOrder {
    static let most = 5
    private static let key = "dayOrder"

    static func ids(_ day: String, keep: UserDefaults = .standard) -> [String] {
        let was = keep.stringArray(forKey: key) ?? []
        return was.first == day ? Array(was.dropFirst()) : []
    }
    static func set(_ ids: [String], _ day: String, keep: UserDefaults = .standard) { keep.set([day] + ids, forKey: key) }

    /// Things in the settled order first, then whatever came since, as Jonas has it.
    static func sorted<T>(_ list: [T], by ids: [String], id: (T) -> String) -> [T] {
        guard !ids.isEmpty else { return list }
        return list.enumerated().sorted { a, b in
            let x = ids.firstIndex(of: id(a.element)) ?? Int.max, y = ids.firstIndex(of: id(b.element)) ?? Int.max
            return x != y ? x < y : a.offset < b.offset
        }.map(\.element)
    }

    static func moved(_ ids: [String], _ id: String, by step: Int) -> [String] {
        guard let i = ids.firstIndex(of: id), ids.indices.contains(i + step) else { return ids }
        var out = ids
        out.swapAt(i, i + step)
        return out
    }

    /// The one on top is longer than what's left before a meeting, and a later one fits: which.
    static func fits<T>(_ list: [T], minutesLeft: Int?, minutes: (T) -> Int?) -> Int? {
        guard let left = minutesLeft, left > 0, left <= 60, let first = list.first.flatMap(minutes), first > left else { return nil }
        return list.indices.dropFirst().first { minutes(list[$0]).map { $0 <= left } ?? false }
    }
}

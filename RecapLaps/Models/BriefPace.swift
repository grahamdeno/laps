import Foundation

/// How long each brief took (0.62.1), on this device only: from the tap until it was sent, until its first words, and until it was done. Sizes and times, never any words.
struct BriefPace: Codable, Equatable {
    var at: Date
    /// Seconds from the tap.
    var sent: Double
    var first: Double
    var done: Double
    /// Characters sent, for telling a slow answer from a long question.
    var size: Int
    var model: String

    static let kept = 60
    private static let key = "briefPace"

    static func all(_ d: UserDefaults = .standard) -> [BriefPace] { d.data(forKey: key).flatMap { try? JSONDecoder().decode([BriefPace].self, from: $0) } ?? [] }
    static func add(_ p: BriefPace, _ d: UserDefaults = .standard) { d.set(try? JSONEncoder().encode(Array((all(d) + [p]).suffix(kept))), forKey: key) }

    static func middle(_ list: [Double]) -> Double { let s = list.sorted(); return s.isEmpty ? 0 : s[s.count / 2] }

    /// "Words show after about 3 seconds, and it's finished after 7. The slowest took 12."
    static func words(_ list: [BriefPace]) -> String? {
        guard !list.isEmpty else { return nil }
        func s(_ x: Double) -> String { let n = max(1, Int(x.rounded())); return n == 1 ? "1 second" : "\(n) seconds" }
        let slow = list.map(\.done).max() ?? 0
        return "Of the last \(list.count): the first words after about \(s(middle(list.map(\.first)))), all of it after \(s(middle(list.map(\.done)))). The slowest took \(s(slow))."
    }

    /// For tuning, as lines to copy.
    static func table(_ list: [BriefPace]) -> String {
        "when, sent, first words, done, characters, model\n" + list.map { p in
            "\(p.at.formatted(.iso8601)), \(String(format: "%.1f", p.sent)), \(String(format: "%.1f", p.first)), \(String(format: "%.1f", p.done)), \(p.size), \(p.model)"
        }.joined(separator: "\n")
    }
}

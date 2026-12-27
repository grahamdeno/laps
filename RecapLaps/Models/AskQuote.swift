import Foundation

/// Words the user selected on a page, asked about with their next question (0.28). Kept in the question's own words, so no stored format changed.
struct AskQuote: Equatable {
    var text: String
    /// Where they were read: "Sprint review, Dec 18".
    var from: String?

    static let most = 1_500
    private static let start = "About these words"

    init?(_ raw: String, from: String? = nil) {
        let t = raw.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return nil }
        text = t.count > Self.most ? String(t.prefix(Self.most)) + "\u{2026}" : t
        let f = (from ?? "").replacingOccurrences(of: "\n", with: " ").replacingOccurrences(of: ": \u{201C}", with: ", ").trimmingCharacters(in: .whitespaces)
        self.from = f.isEmpty ? nil : f
    }

    /// The question as it's asked and kept.
    func with(_ question: String) -> String {
        Self.start + (from.map { ", from \($0)" } ?? "") + ": \u{201C}\(text)\u{201D}\n\n" + question
    }

    /// Takes a kept question apart again.
    static func read(_ kept: String) -> (quote: AskQuote?, question: String) {
        guard kept.hasPrefix(start), let end = kept.range(of: "\u{201D}\n\n"), let open = kept.range(of: ": \u{201C}"), open.upperBound <= end.lowerBound else { return (nil, kept) }
        let source = kept[kept.index(kept.startIndex, offsetBy: start.count)..<open.lowerBound]
        let q = AskQuote(String(kept[open.upperBound..<end.lowerBound]), from: source.hasPrefix(", from ") ? String(source.dropFirst(7)) : nil)
        return (q, String(kept[end.upperBound...]))
    }

    static let ideas = ["What does this mean?", "Who said this, and why?", "What should I do about it?"]
}

import Foundation

/// A quiet bookmark at a natural turn in the conversation: after a pause, or a phrase like "moving on". Made on the
/// device from words already heard, kept only while the meeting is live (never stored, never sent). From 0.6.
struct Bookmark: Identifiable, Equatable {
    var id = UUID()
    var at: Date
    /// The lap the words will belong to.
    var lap: Int
    /// The index of the first piece after the turn, within that lap's pieces.
    var piece: Int
    /// The first few words said after the turn.
    var words: String
    /// Filled in when a brief tags the stretch.
    var topic: String?
}

enum Bookmarks {
    /// Phrases that usually start a new subject.
    static let turnPhrases = ["next item", "moving on", "move on", "switching to", "switch to", "next topic",
                              "let's talk about", "next up", "shifting to", "another thing", "the other thing",
                              "on to the", "onto the", "last item", "next on the agenda"]
    /// A bookmark at most every 3 minutes even without a turn, never closer than 1 minute.
    static let minGap: TimeInterval = 60
    static let maxGap: TimeInterval = 180
    static let pause: TimeInterval = 3

    static func shouldMark(piece: String, now: Date, lastPieceAt: Date?, lastMarkAt: Date?) -> Bool {
        let sinceMark = lastMarkAt.map { now.timeIntervalSince($0) } ?? .infinity
        guard sinceMark >= minGap else { return false }
        if sinceMark >= maxGap { return true }
        if let p = lastPieceAt, now.timeIntervalSince(p) >= pause { return true }
        let l = piece.lowercased()
        return turnPhrases.contains { l.contains($0) }
    }

    /// The first words of a piece, for the slide list.
    static func words(_ piece: String, count: Int = 8) -> String {
        let w = piece.split(separator: " ")
        let head = w.prefix(count).joined(separator: " ")
        return w.count > count ? head + "…" : head
    }

    /// For a long stretch since the last brief (over 6 minutes), where "now" starts: the latest bookmark 2 to 6
    /// minutes before the end, or else roughly the last 4 minutes of pieces. Nil means brief the whole stretch.
    static func nowStart(pieceCount: Int, start: Date, end: Date, marks: [Bookmark]) -> Int? {
        let length = end.timeIntervalSince(start)
        guard length > 360, pieceCount > 3 else { return nil }
        if let m = marks.filter({ end.timeIntervalSince($0.at) >= 120 && end.timeIntervalSince($0.at) <= 360 && $0.piece > 0 && $0.piece < pieceCount })
            .max(by: { $0.at < $1.at }) {
            return m.piece
        }
        let keep = Int((Double(pieceCount) * 240 / length).rounded(.up))
        return max(1, pieceCount - max(keep, 2))
    }
}

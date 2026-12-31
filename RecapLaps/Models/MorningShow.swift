import Foundation

/// The user's morning, out loud (0.24): a few short chapters, in one voice (0.71). Kept on this device for the day it was made.
struct MorningShow: Codable, Equatable {
    struct Line: Codable, Equatable {
        /// From when two voices took turns (until 0.71). Read so an older one is known and made again.
        var second = false
        var text: String
    }
    struct Chapter: Codable, Equatable {
        var title: String
        var lines: [Line]
    }
    enum Length: Int, CaseIterable, Identifiable {
        case two = 2, five = 5, eight = 8
        var id: Int { rawValue }
        var words: String { "\(rawValue) minutes" }
    }

    /// "2026-12-27", in the user's own calendar.
    var day: String
    var length: Int
    var chapters: [Chapter]

    static func day(_ now: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: now)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    // MARK: Where things are

    struct Cue: Equatable {
        var chapter: Int
        var line: Line
        /// Seconds from the start, worked out from the words.
        var start: Double
    }

    /// How long a line takes to say. `pace`: 1 at Apple's normal speed.
    static func seconds(_ text: String, pace: Double = 1) -> Double {
        Double(text.split(whereSeparator: \.isWhitespace).count) / (2.6 * max(pace, 0.1)) + 0.4
    }

    func cues(pace: Double = 1) -> [Cue] {
        var at = 0.0
        var out: [Cue] = []
        for (n, c) in chapters.enumerated() {
            for l in c.lines {
                out.append(Cue(chapter: n, line: l, start: at))
                at += Self.seconds(l.text, pace: pace)
            }
        }
        return out
    }

    /// The line that was being said about `seconds` before this one; always at least one line back.
    static func back(_ index: Int, by seconds: Double = 15, in cues: [Cue]) -> Int {
        guard cues.indices.contains(index), index > 0 else { return 0 }
        let goal = cues[index].start - seconds
        return min(index - 1, cues.lastIndex { $0.start <= goal } ?? 0)
    }

    /// The first line of the next chapter, or nil in the last one.
    static func skip(_ index: Int, in cues: [Cue]) -> Int? {
        guard cues.indices.contains(index) else { return nil }
        return cues.firstIndex { $0.chapter > cues[index].chapter }
    }

    static func clock(_ seconds: Double) -> String {
        let s = Int(seconds.rounded())
        return "\(s / 60):" + String(format: "%02d", s % 60)
    }

    // MARK: Written on the device

    static func lines(_ said: [String]) -> [Line] { said.map { Line(text: $0) } }

    /// Today's meetings, always written on the device: the calendar isn't sent anywhere for this.
    static func meetings(_ briefs: [MeetingBrief]) -> Chapter? {
        guard !briefs.isEmpty else { return nil }
        var said = [briefs.count == 1 ? "You have one meeting to get ready for." : "You have \(briefs.count) meetings ahead."]
        for b in briefs.prefix(5) {
            said.append("At \(b.start.formatted(date: .omitted, time: .shortened)), \(b.title).")
            if let ask = b.asks.first { said.append("Worth asking there: " + sentence(ask.text) + (ask.detail.hasPrefix("For ") ? " " + sentence(String(ask.detail.prefix { $0 != "." })) : "")) }
            else if let own = b.between.first { said.append("Open between you: " + sentence(own.text) + " " + sentence(own.detail)) }
        }
        if briefs.count > 5 { said.append("And \(briefs.count - 5) more after that.") }
        return Chapter(title: "Your meetings today", lines: lines(said))
    }

    static func sentence(_ s: String) -> String {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let last = t.last else { return "" }
        return ".!?".contains(last) ? t : t + "."
    }
}

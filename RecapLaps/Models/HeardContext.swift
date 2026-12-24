import Foundation

/// Finds where a status line's quote was said in its meeting's transcript, and the lines around it (0.9.2).
/// Worked out on the device.
enum HeardContext {
    struct Line: Identifiable, Equatable {
        var id: String
        var at: Date
        var speakers: [String]
        var text: String
        var isHeard: Bool
    }

    /// Every phrase of the meeting in order, with an estimated time (spread evenly across its lap).
    static func phrases(_ m: Meeting) -> [Line] {
        var out: [Line] = []
        for lap in m.laps.sorted(by: { $0.number < $1.number }) {
            let pieces = (lap.pieces?.isEmpty == false ? lap.pieces! : sentences(lap.transcript))
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
            let span = max(0, lap.endedAt.timeIntervalSince(lap.startedAt))
            for (i, p) in pieces.enumerated() {
                let at = lap.startedAt.addingTimeInterval(pieces.count > 1 ? span * Double(i) / Double(pieces.count) : 0)
                out.append(Line(id: "\(lap.id.uuidString)-\(i)", at: at, speakers: lap.speakers ?? [], text: p, isHeard: false))
            }
        }
        return out
    }

    static func sentences(_ text: String) -> [String] {
        var out: [String] = []
        text.enumerateSubstrings(in: text.startIndex..., options: .bySentences) { s, _, _, _ in if let s { out.append(s) } }
        return out.isEmpty && !text.isEmpty ? [text] : out
    }

    private static func words(_ s: String) -> Set<String> {
        Set(s.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init).filter { $0.count > 2 })
    }

    /// The phrase (or two running together) that best holds the heard words; nil when nothing shares enough of them.
    static func find(_ heard: String, in lines: [Line]) -> Int? {
        let want = words(heard)
        guard !want.isEmpty, !lines.isEmpty else { return nil }
        var best: (i: Int, score: Double)?
        for i in lines.indices {
            let one = Double(want.intersection(words(lines[i].text)).count)
            let two = i + 1 < lines.count ? Double(want.intersection(words(lines[i].text + " " + lines[i + 1].text)).count) : one
            let score = max(one, two * 0.95) / Double(want.count)
            if score > (best?.score ?? 0) { best = (i, score) }
        }
        guard let b = best, b.score >= 0.5 else { return nil }
        return b.i
    }

    /// The lines around the heard words: `before` and `after` phrases either side, the heard one marked.
    static func window(_ m: Meeting, heard: String, before: Int = 4, after: Int = 4) -> (lines: [Line], found: Bool) {
        let all = phrases(m)
        guard let i = find(heard, in: all) else { return ([], false) }
        let lo = max(0, i - before), hi = min(all.count - 1, i + after)
        var out = Array(all[lo...hi])
        for k in out.indices where out[k].id == all[i].id { out[k].isHeard = true }
        return (out, true)
    }
}

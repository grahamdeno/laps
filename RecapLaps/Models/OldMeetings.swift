import CryptoKit
import Foundation

// Old meetings from another recorder (0.30, approved 2026-12-27): one file with their words and summaries. Long recordings that were really several
// meetings are split where they went quiet or the calendar has a new one; the user has the last word. All on the device.

struct OldRecording: Codable, Identifiable, Equatable {
    struct Speech: Codable, Equatable {
        /// Seconds from the start, who ("Speaker 1", or a name), and the words.
        var s: Double
        var e: Double
        var w: String
        var t: String
    }
    var id: String
    var title: String
    var start: Date
    var seconds: Double
    var speech: [Speech]
    var summary: String?
}

struct OldMeetingsFile: Codable, Equatable {
    static let kind = "jonas-old-meetings"
    var kind: String
    var version: Int
    var from: String
    var meetings: [OldRecording]

    enum Trouble: Error { case unreadable, empty, newer }

    static func read(_ data: Data) throws -> OldMeetingsFile {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        guard let f = try? d.decode(OldMeetingsFile.self, from: data), f.kind == kind else { throw Trouble.unreadable }
        guard f.version <= 1 else { throw Trouble.newer }
        let good = f.meetings.filter { !$0.speech.isEmpty || !($0.summary ?? "").isEmpty }
        guard !good.isEmpty else { throw Trouble.empty }
        return OldMeetingsFile(kind: f.kind, version: f.version, from: f.from, meetings: good.sorted { $0.start > $1.start })
    }

    static func words(_ t: Error) -> String {
        switch t as? Trouble {
        case .newer: return "This file was made for a newer Jonas. Update the app first."
        case .empty: return "There are no meetings in this file."
        default: return "This isn't a file of old meetings, or it's damaged."
        }
    }
}

/// One recording as one meeting or several.
struct OldPlan: Identifiable, Equatable {
    struct Part: Identifiable, Equatable {
        var id = UUID()
        var title: String
        /// Where it starts and ends in the recording, in seconds.
        var from: Double
        var to: Double
        /// Why it begins here. Empty for the first.
        var why = ""
        /// Left out when it's no meeting: the recorder was still on afterwards, or before anyone came.
        var on = true
    }
    var recording: OldRecording
    var parts: [Part]
    var on = true
    var checked = false
    var id: String { recording.id }
    static let long = 2.0 * 3600
    /// Worth a look before it goes in.
    var toCheck: Bool { parts.count > 1 || recording.seconds > Self.long }
    var meetingCount: Int { on ? parts.filter(\.on).count : 0 }
    /// Fewer words a minute than this, beside a part where people talked, is a room and not a meeting.
    static let hushed = 25.0

    // MARK: Splitting

    private static let farewell = #"\b(bye|goodbye|have a good (one|day|night|weekend|rest)|see (you|ya)|talk (to you )?(soon|later|tomorrow)|thanks,? (everyone|everybody|all|guys|team)|take care)\b"#

    static func plan(_ r: OldRecording, calendar events: [UpcomingMeeting] = []) -> OldPlan {
        let s = r.speech.sorted { $0.s < $1.s }
        let end = max(r.seconds, s.last?.e ?? 0)
        // Something on the calendar that starts within the recording.
        let starts = events.filter { $0.start.timeIntervalSince(r.start) < end - 60 && ($0.end ?? $0.start.addingTimeInterval(1800)) > r.start }.sorted { $0.start < $1.start }
        func named(_ at: Double) -> UpcomingMeeting? {
            starts.filter { abs($0.start.timeIntervalSince(r.start) - at) <= 8 * 60 }.min { abs($0.start.timeIntervalSince(r.start) - at) < abs($1.start.timeIntervalSince(r.start) - at) }
        }
        let own = isJustADate(r.title) ? named(0)?.title ?? r.title : r.title
        var parts = [Part(title: own, from: 0, to: end)]
        for i in s.indices.dropFirst() {
            let gap = s[i].s - s[i - 1].e, at = s[i].s
            let ending = s[max(0, i - 4)..<i].map(\.t).joined(separator: " ").lowercased()
            let bye = ending.range(of: farewell, options: .regularExpression) != nil
            let next = at > 10 * 60 ? named(at) : nil
            guard gap >= 5 * 60 || (gap >= 90 && bye) || (gap >= 30 && next != nil), at - parts[parts.count - 1].from >= 8 * 60, end - at >= 3 * 60 else { continue }
            let quiet = gap >= 90 ? "\(max(1, Int((gap / 60).rounded()))) minutes of quiet" : ""
            let why = next != nil ? "Your calendar has \(next!.title) here" : bye ? quiet + " after a goodbye" : quiet
            parts[parts.count - 1].to = s[i - 1].e
            parts.append(Part(title: next?.title ?? "\(own), part \(parts.count + 1)", from: at, to: end, why: why))
        }
        if parts.count > 1 {
            let pace = parts.map { p in
                Double(s.filter { $0.s >= p.from - 0.5 && $0.s < p.to + 0.5 }.reduce(0) { $0 + $1.t.split(separator: " ").count }) / max((p.to - p.from) / 60, 1)
            }
            if pace.contains(where: { $0 >= hushed * 1.6 }) { for i in parts.indices where pace[i] < hushed { parts[i].on = false } }
        }
        return OldPlan(recording: r, parts: parts)
    }

    /// "2026-12-22 13:01:55" or "12-22 1:01 PM" says nothing about a meeting.
    static func isJustADate(_ t: String) -> Bool { !t.contains { $0.isLetter } || t.range(of: #"^[\d\s:/.\-]+(am|pm)?$"#, options: [.regularExpression, .caseInsensitive]) != nil }

    /// Puts a part back with the one before it.
    mutating func join(_ id: UUID) {
        guard let i = parts.firstIndex(where: { $0.id == id }), i > 0 else { return }
        parts[i - 1].to = parts[i].to
        parts[i - 1].on = parts[i - 1].on || parts[i].on
        parts.remove(at: i)
    }
    mutating func keepWhole() {
        guard let first = parts.first, let last = parts.last else { return }
        parts = [Part(title: first.title, from: first.from, to: last.to)]
    }

    // MARK: Into meetings

    /// The same recording and part always make the same meeting, so opening the file again adds nothing twice.
    static func meetingID(_ recording: String, _ from: Double) -> UUID {
        let h = Array(SHA256.hash(data: Data("old-meeting|\(recording)|\(Int(from))".utf8)))
        return UUID(uuid: (h[0], h[1], h[2], h[3], h[4], h[5], h[6], h[7], h[8], h[9], h[10], h[11], h[12], h[13], h[14], h[15]))
    }

    /// "Speaker 2" is a voice to name later; anything else is a name.
    static func voice(_ w: String) -> String {
        if let r = w.range(of: #"^speaker\s*\d+$"#, options: [.regularExpression, .caseInsensitive]) { return VoiceLabel.unnamed(Int(w[r].filter(\.isNumber)) ?? 1) }
        return w.trimmingCharacters(in: .whitespaces)
    }

    func meetings(from source: String, me: String) -> [Meeting] {
        let kept = parts.filter(\.on)
        return kept.map { p in
            let lines = recording.speech.filter { $0.s >= p.from - 0.5 && $0.s < p.to + 0.5 }
                .map { TranscriptFile.Line(start: $0.s - p.from, end: max($0.e, $0.s) - p.from, who: Self.voice($0.w), text: $0.t) }
            let start = recording.start.addingTimeInterval(p.from)
            var m = TranscriptFile.meeting(lines, title: p.title, startedAt: start, me: me)
            m.id = Self.meetingID(recording.id, p.from)
            m.endedAt = recording.start.addingTimeInterval(max(p.to, p.from + 60))
            let said = (recording.summary ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !said.isEmpty { m.summary = (kept.count > 1 ? "From \(source), about the whole recording:\n\n" : "") + said }
            m.cameFrom = source
            return m
        }
    }
}

enum OldMeetings {
    /// The project a meeting speaks of most, by name; nil when none is said at least three times, or in its title.
    static func project(_ m: Meeting, names: [(project: String, also: [String])]) -> String? {
        let title = Subject.Words(m.title)
        if let t = names.first(where: { n in ([n.project] + n.also).contains { title.name(Subject.key($0)) } }) { return t.project }
        let text = " " + m.laps.map(\.transcript).joined(separator: " ").lowercased() + " " + (m.summary ?? "").lowercased() + " "
        let counts = names.map { n -> (String, Int) in
            (n.project, ([n.project] + n.also).filter { $0.count > 2 }.reduce(0) { sum, x in
                let p = "(?<![a-z0-9])" + NSRegularExpression.escapedPattern(for: x.lowercased()) + "(?![a-z0-9])"
                return sum + ((try? NSRegularExpression(pattern: p))?.numberOfMatches(in: text, range: NSRange(text.startIndex..., in: text)) ?? 0)
            })
        }
        guard let best = counts.max(by: { $0.1 < $1.1 }), best.1 >= 3 else { return nil }
        return best.0
    }
}

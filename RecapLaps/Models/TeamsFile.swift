import CryptoKit
import Foundation

/// A meeting from Teams, as Word or .vtt (0.52, approved 2026-12-29, drawing 41): what was said and by whom, when it was if the file says, and people's photos.
struct TeamsFile: Identifiable {
    /// How its day is known.
    enum When: Equatable {
        case said
        /// From the words: "They said "tomorrow, December 30"".
        case heard(String)
        case byUser
        case unknown
    }
    var id: String
    var title: String
    var start: Date?
    var when: When
    var lines: [TranscriptFile.Line]
    /// By name, as the file has them. Teams draws initials for people without a photo; those are left out.
    var photos: [String: Data] = [:]

    var seconds: Double { max(lines.map(\.end).max() ?? 0, 60) }
    var people: [String] {
        var out: [String] = []
        for l in lines where !l.who.isEmpty && !out.contains(l.who) { out.append(l.who) }
        return out
    }

    /// The same meeting under a slightly different name, or none (0.54): by its name, by the time and a near name, or by what was said.
    func isSame(as m: Meeting, calendar: Calendar = .current) -> Bool {
        guard let start, calendar.isDate(m.startedAt, inSameDayAs: start) else { return false }
        if MeetingLibrary.key(m.title) == MeetingLibrary.key(title) { return true }
        if abs(m.startedAt.timeIntervalSince(start)) < 20 * 60, GapMatch.similar(m.title, title) { return true }
        func plain(_ s: String) -> [Substring] { s.lowercased().split { !$0.isLetter && !$0.isNumber } }
        // Eight words in a row, from a third of the longer lines, are never by chance.
        let said = " " + m.laps.map { plain($0.transcript).joined(separator: " ") }.joined(separator: " ") + " "
        let lines = lines.map { plain($0.text) }.filter { $0.count >= 8 }.prefix(40)
        return lines.count >= 3 && lines.filter { said.contains(" " + $0.prefix(8).joined(separator: " ") + " ") }.count * 3 >= lines.count
    }

    /// Nil when it isn't a transcript.
    static func read(_ data: Data, name: String, now: Date = Date(), calendar: Calendar = .current) -> TeamsFile? {
        let file = (name as NSString).deletingPathExtension.replacingOccurrences(of: "__", with: ": ").replacingOccurrences(of: "_", with: " ").trimmingCharacters(in: .whitespaces)
        var made: TeamsFile
        if let word = DocxFile(data) {
            guard let t = read(word) else { return nil }
            made = t
        } else {
            let lines = TranscriptFile.parse(String(decoding: data, as: UTF8.self))
            guard !lines.isEmpty else { return nil }
            made = TeamsFile(id: "", title: "", start: nil, when: .unknown, lines: lines)
        }
        let named = stamp(made.title.isEmpty ? file : made.title, calendar: calendar)
        made.title = named.title.isEmpty ? "Teams meeting" : named.title
        if made.start == nil, let d = named.start { made.start = d; made.when = .said }
        if made.start == nil, let h = heard(made.lines, now: now, calendar: calendar) { made.start = h.day; made.when = .heard(h.words) }
        // The same words are the same meeting, whatever the file is called.
        let words = made.lines.prefix(40).map { "\(Int($0.start))\($0.who)\($0.text)" }.joined(separator: "|")
        made.id = "teams-" + SHA256.hash(data: Data(words.utf8)).prefix(10).map { String(format: "%02x", $0) }.joined()
        return made
    }

    // MARK: The two ways Teams writes a Word file

    static func read(_ word: DocxFile) -> TeamsFile? {
        let all = word.paragraphs
        if all.contains(where: { $0.text.contains("-->") }) { return timed(all) }
        // "Reyes, Dana (Contractor)   1:28", then what they said, with their picture beside it.
        let head = #"^(.{2,120}?)\s+(\d{1,2}:\d{2}(?::\d{2})?)$"#
        var out: [TranscriptFile.Line] = [], faces: [String: String] = [:], title = "", date: Date?
        for p in all {
            let rows = p.lines.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
            guard let first = rows.first else { continue }
            if let m = first.range(of: head, options: .regularExpression), let t = first[m].split(whereSeparator: \.isWhitespace).last, let at = TranscriptFile.seconds(String(t)), rows.count > 1 || !p.pictures.isEmpty {
                let who = TranscriptFile.name(String(first.dropLast(t.count)).trimmingCharacters(in: .whitespaces))
                if !out.isEmpty { out[out.count - 1].end = max(out[out.count - 1].start, at) }
                out.append(.init(start: at, end: at, who: who, text: rows.dropFirst().joined(separator: " ")))
                if let f = p.pictures.first, faces[who] == nil { faces[who] = f }
            } else if out.isEmpty {
                if first.hasSuffix("started transcription") { continue }
                if let d = written(first) { date = d } else if title.isEmpty { title = first }
            } else if !first.hasSuffix("stopped transcription") {
                // Words that ran on into their own paragraph.
                out[out.count - 1].text += (out[out.count - 1].text.isEmpty ? "" : " ") + rows.joined(separator: " ")
            }
        }
        guard out.contains(where: { !$0.text.isEmpty }) else { return nil }
        if let l = out.last { out[out.count - 1].end = max(l.start + 5, all.compactMap { length($0.text) }.first ?? 0) }
        var photos: [String: Data] = [:]
        for (who, f) in faces { if let d = word.picture(f), PersonPhotos.isPhoto(d) { photos[who] = d } }
        return TeamsFile(id: "", title: title, start: date, when: date == nil ? .unknown : .said, lines: out.filter { !$0.text.isEmpty }, photos: photos)
    }

    /// "00:00:27.490 --> 00:00:27.890", who, and the words, each on its own line.
    private static func timed(_ all: [DocxFile.Paragraph]) -> TeamsFile? {
        var out: [TranscriptFile.Line] = []
        for row in all.flatMap(\.lines).map({ $0.trimmingCharacters(in: .whitespacesAndNewlines) }) where !row.isEmpty {
            if row.contains("-->") {
                let e = row.components(separatedBy: "-->")
                guard e.count == 2, let a = TranscriptFile.seconds(e[0]), let b = TranscriptFile.seconds(e[1]) else { continue }
                out.append(.init(start: a, end: max(a, b), who: "", text: ""))
            } else if !out.isEmpty {
                if out[out.count - 1].who.isEmpty, out[out.count - 1].text.isEmpty { out[out.count - 1].who = TranscriptFile.name(row) } else { out[out.count - 1].text += (out[out.count - 1].text.isEmpty ? "" : " ") + row }
            }
        }
        // A line with one row under its time has no name.
        for i in out.indices where out[i].text.isEmpty { out[i].text = out[i].who; out[i].who = "" }
        let lines = TranscriptFile.sewn(out.filter { !$0.text.isEmpty })
        return lines.isEmpty ? nil : TeamsFile(id: "", title: "", start: nil, when: .unknown, lines: lines)
    }

    // MARK: When it was

    /// "December 28, 2026, 4:03PM": Teams writes this one in universal time.
    static func written(_ s: String) -> Date? {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        let t = s.replacingOccurrences(of: "\u{202F}", with: " ").replacingOccurrences(of: " AM", with: "AM").replacingOccurrences(of: " PM", with: "PM")
        for p in ["MMMM d, yyyy, h:mma", "MMMM d, yyyy h:mma"] { f.dateFormat = p; if let d = f.date(from: t) { return d } }
        return nil
    }

    /// "17m 55s" or "1h 2m 3s".
    static func length(_ s: String) -> Double? {
        guard s.range(of: #"^(\d+h ?)?(\d+m ?)?(\d+s)?$"#, options: .regularExpression) != nil, !s.isEmpty else { return nil }
        var n = 0.0, d = ""
        for c in s { if c.isNumber { d.append(c) } else if let v = Double(d) { n += v * (c == "h" ? 3600 : c == "m" ? 60 : 1); d = "" } }
        return n
    }

    /// "Orion scrum-20261228_110343-Meeting Recording" is Orion scrum, Dec 28 at 11:03.
    static func stamp(_ s: String, calendar: Calendar = .current) -> (title: String, start: Date?) {
        var t = s.replacingOccurrences(of: #"[- ]*Meeting (Recording|Transcript)$"#, with: "", options: [.regularExpression, .caseInsensitive])
        var start: Date?
        if let r = t.range(of: #"[- _]*\d{8}([ _]\d{6})?(UTC)?$"#, options: .regularExpression) {
            let n = t[r].filter(\.isNumber).map { Int(String($0)) ?? 0 }
            func v(_ a: Int, _ b: Int) -> Int { b <= n.count ? n[a..<b].reduce(0) { $0 * 10 + $1 } : 0 }
            var cal = calendar
            if t.hasSuffix("UTC") { cal.timeZone = TimeZone(identifier: "UTC") ?? cal.timeZone }
            if (2000...2100).contains(v(0, 4)), (1...12).contains(v(4, 6)), (1...31).contains(v(6, 8)) {
                start = cal.date(from: DateComponents(year: v(0, 4), month: v(4, 6), day: v(6, 8), hour: n.count == 14 ? v(8, 10) : 9, minute: v(10, 12), second: v(12, 14)))
                t = String(t[..<r.lowerBound])
            }
        }
        return (t.trimmingCharacters(in: CharacterSet(charactersIn: " -_")), start)
    }

    /// "Tomorrow, December 30th" was said on December 29.
    static func heard(_ lines: [TranscriptFile.Line], now: Date, calendar: Calendar) -> (day: Date, words: String)? {
        let months = "january|february|march|april|may|june|july|august|september|october|november|december"
        let p = "\\b(today|tomorrow|yesterday)(?:'s| is|,)* (\(months)) (\\d{1,2})(?:st|nd|rd|th)?\\b"
        guard let re = try? NSRegularExpression(pattern: p, options: .caseInsensitive) else { return nil }
        for l in lines {
            let s = l.text as NSString
            guard let m = re.firstMatch(in: l.text, range: NSRange(location: 0, length: s.length)) else { continue }
            let word = s.substring(with: m.range(at: 1)).lowercased(), month = s.substring(with: m.range(at: 2)).lowercased()
            guard let n = months.split(separator: "|").firstIndex(where: { $0 == month }), let d = Int(s.substring(with: m.range(at: 3))) else { continue }
            let off = word == "tomorrow" ? -1 : word == "yesterday" ? 1 : 0, year = calendar.component(.year, from: now)
            // The latest one that has happened.
            for y in [year + 1, year, year - 1] {
                guard let named = calendar.date(from: DateComponents(year: y, month: n + 1, day: d, hour: 9)), calendar.component(.day, from: named) == d,
                      let day = calendar.date(byAdding: .day, value: off, to: named), calendar.startOfDay(for: day) <= now else { continue }
                return (day, s.substring(with: m.range))
            }
        }
        return nil
    }

    // MARK: Into a recording

    func recording(names: [String: String]) -> OldRecording? {
        guard let start else { return nil }
        return OldRecording(id: id, title: title, start: start, seconds: seconds, speech: lines.map { .init(s: $0.start, e: $0.end, w: names[$0.who] ?? $0.who, t: $0.text) }, summary: nil)
    }
}

/// Someone in the files, and what would happen with them.
struct FoundPerson: Identifiable, Equatable {
    enum Known: Equatable { case me, listed, new, firstOnly }
    var said: String
    var known: Known
    var photo: Data?
    /// Who the user says a first name is.
    var chosen: String?
    var on = true
    var turns: Int
    var sample: String
    var file: String
    var id: String { said }
    var name: String { chosen ?? said }

    /// Everyone in the files, once each: those with photos first, a first name on its own last.
    static func all(_ files: [TeamsFile], listed: [String], me: String) -> [FoundPerson] {
        let keys = Dictionary(listed.map { (PersonName.key($0), $0) }, uniquingKeysWith: { a, _ in a }), mine = PersonName.key(me)
        var out: [FoundPerson] = []
        for f in files {
            for who in f.people where who.range(of: #"^(speaker|voice)\s*\d+$"#, options: [.regularExpression, .caseInsensitive]) == nil {
                let turns = f.lines.filter { $0.who == who }
                if let i = out.firstIndex(where: { PersonName.key($0.said) == PersonName.key(who) }) {
                    out[i].turns += turns.count
                    if out[i].photo == nil { out[i].photo = f.photos[who] }
                    continue
                }
                let k = PersonName.key(who)
                let known: Known = !mine.isEmpty && k == mine ? .me : keys[k] != nil ? .listed : who.contains(" ") ? .new : .firstOnly
                out.append(FoundPerson(said: who, known: known, photo: f.photos[who], turns: turns.count,
                                       sample: turns.map(\.text).filter { $0.count > 24 }.first ?? turns.first?.text ?? "", file: f.title))
            }
        }
        func rank(_ p: FoundPerson) -> Int { p.known == .firstOnly ? 2 : p.photo == nil ? 1 : 0 }
        return out.enumerated().sorted { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }.map(\.element)
    }

    static func choices(_ first: String, _ everyone: [String]) -> [String] {
        let f = first.lowercased()
        return everyone.filter { $0.lowercased().split(separator: " ").first.map(String.init) == f && $0.contains(" ") }
    }
}

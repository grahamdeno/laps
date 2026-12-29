import Foundation

// Who was talking (0.14, approved 2026-12-25). Voices are told apart on this device, from numbers that describe how each one sounds.
// This file is the part with no sound and no models in it: which voice is which, whose line a line is, and a transcript from Teams.

/// A voice in one meeting, as the user sees it: a name, "You", or "Voice 2" until someone names it.
struct MeetingVoice: Codable, Equatable, Identifiable {
    var label: String
    var seconds: Double
    /// Jonas knew it from an earlier meeting.
    var known: Bool? = nil
    var id: String { label }
    var isNamed: Bool { VoiceLabel.isNamed(label) }
}

enum VoiceLabel {
    static let you = "You"
    static func unnamed(_ n: Int) -> String { "Voice \(n)" }
    static func isNamed(_ l: String) -> Bool { l.range(of: "^Voice [0-9]+$", options: .regularExpression) == nil }

    /// How a line's speaker goes to the AI: first name and last initial, like every name.
    static func forTheAI(_ l: String) -> String { l == you ? "Reader" : isNamed(l) ? TeamName.short(l) : l }

    /// A lap's words with who said them in front, when that's known; else its words as they are.
    static func text(_ lap: Lap) -> String {
        guard let said = lap.said, let pieces = lap.pieces, said.count == pieces.count, said.contains(where: { !$0.isEmpty }) else { return lap.transcript }
        return runs(pieces, said).map { ($0.who.isEmpty ? "" : forTheAI($0.who) + ": ") + $0.text }.joined(separator: "\n")
    }

    struct Run: Equatable { var who: String; var text: String; var index: Int }

    /// Pieces said one after another by the same voice, joined.
    static func runs(_ pieces: [String], _ said: [String]) -> [Run] {
        var out: [Run] = []
        for (i, p) in pieces.enumerated() {
            let who = i < said.count ? said[i] : ""
            if let last = out.last, last.who == who { out[out.count - 1].text += " " + p } else { out.append(Run(who: who, text: p, index: i)) }
        }
        return out
    }

    /// Said once with a transcript that has names in it.
    static let note = "(A name before a line is this device's best guess at who spoke; it can be wrong. \"Reader\" is the reader: write \"you\" when they "
        + "own something. \"Voice 2\" is someone not named yet: when you mean them, write it exactly like that.)\n"
}

/// The voices heard so far in a meeting, and which one something belongs to.
struct VoiceBook {
    struct Voice: Equatable {
        var id: Int
        /// The average of what was heard, by how long each part was.
        var sum: [Float]
        var seconds: Double
        var vector: [Float] { VoiceBook.unit(sum) }
    }

    /// How different two voices may be (0 the same, 1 unrelated) and still count as one, in a meeting; to be one for certain; and
    /// to be someone known from another meeting, on another day and perhaps another microphone.
    static let same: Float = 0.7, sure: Float = 0.5, merge: Float = 0.35, known: Float = 0.5, knownLead: Float = 0.08
    /// A voice counts once it has been heard this long.
    static let enough = 1.5

    private(set) var voices: [Voice] = []
    /// Voices found to be one after all: the later one's number and the one it became.
    private var became: [Int: Int] = [:]
    private var next = 1
    /// Voices heard at the same time: two people, however alike they sound.
    private var apart: Set<[Int]> = []

    func resolve(_ id: Int) -> Int {
        var i = id
        while let n = became[i] { i = n }
        return i
    }
    func voice(_ id: Int) -> Voice? { let r = resolve(id); return voices.first { $0.id == r } }

    /// Puts what was heard in one stretch with the voices so far. Two heard side by side are never the same person.
    mutating func place(_ heard: [(vector: [Float], seconds: Double)]) -> [Int?] {
        var out = [Int?](repeating: nil, count: heard.count)
        let units = heard.map { Self.unit($0.vector) }
        var pairs: [(d: Float, h: Int, v: Int)] = []
        for (h, u) in units.enumerated() where !u.isEmpty {
            for (v, voice) in voices.enumerated() { pairs.append((Self.distance(u, voice.vector), h, v)) }
        }
        var takenVoices = Set<Int>()
        for p in pairs.sorted(by: { $0.d < $1.d }) where p.d <= Self.same && out[p.h] == nil && !takenVoices.contains(p.v) {
            out[p.h] = voices[p.v].id
            takenVoices.insert(p.v)
            voices[p.v].seconds += heard[p.h].seconds
            // Only a clear match changes what the voice sounds like.
            if p.d <= Self.sure { voices[p.v].sum = zip(voices[p.v].sum, units[p.h]).map { $0 + $1 * Float(heard[p.h].seconds) } }
        }
        for h in heard.indices where out[h] == nil && !units[h].isEmpty && heard[h].seconds >= Self.enough {
            voices.append(Voice(id: next, sum: units[h].map { $0 * Float(heard[h].seconds) }, seconds: heard[h].seconds))
            out[h] = next
            next += 1
        }
        let here = out.compactMap { $0 }
        for a in here { for b in here where a < b { apart.insert([a, b]) } }
        join()
        return out.map { $0.map(resolve) }
    }

    /// Two that turned out to sound alike become one, the earlier.
    private mutating func join() {
        var i = 0
        while i < voices.count {
            var j = i + 1
            while j < voices.count {
                let pair = [voices[i].id, voices[j].id].sorted()
                if !apart.contains(pair), Self.distance(voices[i].vector, voices[j].vector) <= Self.merge {
                    apart = Set(apart.map { $0.map { $0 == voices[j].id ? voices[i].id : $0 }.sorted() })
                    voices[i].sum = zip(voices[i].sum, voices[j].sum).map(+)
                    voices[i].seconds += voices[j].seconds
                    became[voices[j].id] = voices[i].id
                    voices.remove(at: j)
                } else { j += 1 }
            }
            i += 1
        }
    }

    /// Who a voice is among people the user turned on: clearly the nearest, or nobody.
    static func match(_ vector: [Float], among people: [KnownVoice]) -> String? {
        let ranked = people.map { (name: $0.name, d: distance(vector, $0.vector)) }.sorted { $0.d < $1.d }
        guard let first = ranked.first, first.d <= known else { return nil }
        if ranked.count > 1, ranked[1].d - first.d < knownLead { return nil }
        return first.name
    }

    static func unit(_ v: [Float]) -> [Float] {
        let n = v.reduce(0) { $0 + $1 * $1 }.squareRoot()
        guard n.isFinite, n > 0.0001 else { return [] }
        return v.map { $0 / n }
    }

    /// 0: the same direction; 1: nothing in common.
    static func distance(_ a: [Float], _ b: [Float]) -> Float {
        let x = unit(a), y = unit(b)
        guard !x.isEmpty, x.count == y.count else { return 2 }
        return 1 - zip(x, y).reduce(0) { $0 + $1.0 * $1.1 }
    }
}

/// Someone the user turned on "Know next time" for (KnownVoices.swift keeps them).
struct KnownVoice: Codable, Equatable, Identifiable {
    var name: String
    var vector: [Float]
    var learnedAt: Date
    var id: String { KnowHow.plain(name) }
}

/// A stretch one voice talked, on the meeting's audio clock.
struct VoiceTurn: Equatable, Sendable {
    var start: Double
    var end: Double
    var voice: Int
}

enum VoiceMatch {
    /// The voice that talked the most during a line, when one clearly did.
    static func voice(from start: Double, to end: Double, in turns: [VoiceTurn], resolve: (Int) -> Int) -> Int? {
        var time: [Int: Double] = [:]
        for t in turns where t.end > start && t.start < end { time[resolve(t.voice), default: 0] += min(t.end, end) - max(t.start, start) }
        guard let best = time.max(by: { $0.value != $1.value ? $0.value < $1.value : $0.key > $1.key }) else { return nil }
        return best.value >= min(0.3, (end - start) * 0.3) ? best.key : nil
    }

    /// Which parts of a stretch each of up to three voices talked, from the model's scores for silence, each one, and each two together.
    /// `alone`: frames where only that one talked, which is what describes a voice.
    static func activity(_ scores: [[Float]]) -> (on: [[Bool]], alone: [[Float]]) {
        let sets: [[Int]] = [[], [0], [1], [2], [0, 1], [0, 2], [1, 2]]
        var on = [[Bool]](repeating: [Bool](repeating: false, count: scores.count), count: 3)
        var alone = [[Float]](repeating: [Float](repeating: 0, count: scores.count), count: 3)
        for (f, row) in scores.enumerated() {
            guard let best = row.indices.max(by: { row[$0] < row[$1] }), sets.indices.contains(best) else { continue }
            for s in sets[best] { on[s][f] = true }
            if sets[best].count == 1 { alone[sets[best][0]][f] = 1 }
        }
        return (on, alone)
    }

    /// Frames as stretches in seconds; pauses under half a second don't end one.
    static func stretches(_ on: [Bool], from offset: Double, step: Double) -> [(start: Double, end: Double)] {
        var out: [(start: Double, end: Double)] = []
        var begin: Int?
        for f in 0...on.count {
            let talking = f < on.count && on[f]
            if talking, begin == nil { begin = f }
            if !talking, let b = begin {
                let s = offset + Double(b) * step, e = offset + Double(f) * step
                if let last = out.last, s - last.end < 0.5 { out[out.count - 1].end = e } else { out.append((s, e)) }
                begin = nil
            }
        }
        return out.filter { $0.end - $0.start >= 0.25 }
    }
}

// MARK: Naming a voice

extension Meeting {
    /// Gives a voice a name everywhere in this meeting. "Voice 2" also stands in what the AI wrote, so it's replaced there too; a real
    /// name being corrected isn't, since people talk about each other.
    func namingVoice(_ from: String, _ to: String) -> Meeting {
        let new = to.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !new.isEmpty, new != from else { return self }
        var m = self
        if !VoiceLabel.isNamed(from) {
            m = Self.replacing(from, with: new == VoiceLabel.you ? "You" : TeamName.short(new), in: m) ?? m
            if new == VoiceLabel.you {
                for i in (m.actions ?? []).indices where actions?[i].owner == from { m.actions?[i].owner = "you"; m.actions?[i].mine = true }
            }
        }
        for i in m.laps.indices { m.laps[i].said = laps[i].said?.map { $0 == from ? new : $0 } }
        var list: [MeetingVoice] = []
        for v in voices ?? [] {
            var x = v
            if x.label == from { x.label = new; x.known = nil }
            if let i = list.firstIndex(where: { $0.label == x.label }) { list[i].seconds += x.seconds } else { list.append(x) }
        }
        m.voices = voices == nil ? nil : list
        return m
    }

    /// Replaces a label in every text of the meeting, as a whole word ("Voice 1" isn't "Voice 12").
    private static func replacing(_ label: String, with name: String, in m: Meeting) -> Meeting? {
        let e = JSONEncoder(), d = JSONDecoder()
        guard let data = try? e.encode(m), let text = String(data: data, encoding: .utf8),
              let quoted = try? String(data: e.encode([name]), encoding: .utf8) else { return nil }
        let safe = String(quoted.dropFirst(2).dropLast(2))
        let out = text.replacingOccurrences(of: NSRegularExpression.escapedPattern(for: label) + "(?![0-9])",
                                            with: NSRegularExpression.escapedTemplate(for: safe), options: .regularExpression)
        return try? d.decode(Meeting.self, from: Data(out.utf8))
    }
}

// MARK: A transcript from Teams

/// Reads a transcript saved from Teams (or Zoom) as a .vtt file: times, who, and the words.
enum TranscriptFile {
    struct Line: Equatable { var start: Double; var end: Double; var who: String; var text: String }

    static func parse(_ raw: String) -> [Line] {
        let text = raw.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n").replacingOccurrences(of: "\u{FEFF}", with: "")
        guard text.prefix(200).uppercased().contains("WEBVTT") || text.contains("-->") else { return [] }
        var out: [Line] = []
        for block in text.components(separatedBy: "\n\n") {
            let rows = block.components(separatedBy: "\n")
            guard let t = rows.firstIndex(where: { $0.contains("-->") }) else { continue }
            let ends = rows[t].components(separatedBy: "-->")
            guard ends.count == 2, let a = seconds(ends[0]), let b = seconds(ends[1]) else { continue }
            var who = "", said: [String] = []
            for row in rows[(t + 1)...] {
                var r = row
                if let m = r.range(of: "<v(\\.[^ >]*)? +[^>]+>", options: .regularExpression) {
                    who = r[m].dropFirst().dropLast().split(separator: " ", maxSplits: 1).last.map(String.init) ?? ""
                }
                r = r.replacingOccurrences(of: "<[^>]*>", with: "", options: .regularExpression)
                // Zoom writes "Dana Reyes: words".
                if who.isEmpty, said.isEmpty, let c = r.range(of: ": "), r.distance(from: r.startIndex, to: c.lowerBound) <= 40, r[..<c.lowerBound].split(separator: " ").count <= 4 {
                    who = String(r[..<c.lowerBound])
                    r = String(r[c.upperBound...])
                }
                r = plain(r).trimmingCharacters(in: .whitespaces)
                if !r.isEmpty { said.append(r) }
            }
            guard !said.isEmpty else { continue }
            let line = Line(start: a, end: max(a, b), who: name(who), text: said.joined(separator: " "))
            // One person's sentence often comes in several parts.
            if let last = out.last, last.who == line.who, line.start - last.end < 2, last.text.count < 400 {
                out[out.count - 1].text += " " + line.text
                out[out.count - 1].end = line.end
            } else { out.append(line) }
        }
        return out
    }

    private static func plain(_ s: String) -> String {
        [("&lt;", "<"), ("&gt;", ">"), ("&nbsp;", " "), ("&quot;", "\""), ("&#39;", "'"), ("&amp;", "&")].reduce(s) { $0.replacingOccurrences(of: $1.0, with: $1.1) }
    }

    /// "Reyes, Dana (Contractor)" is Dana Reyes.
    static func name(_ raw: String) -> String {
        let s = plain(raw).replacingOccurrences(of: "\\([^)]*\\)", with: "", options: .regularExpression).trimmingCharacters(in: .whitespaces)
        let parts = s.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        return parts.count == 2 ? "\(given(parts[1])) \(parts[0])" : s
    }

    /// Work directories put more after a first name: "Dana Q CTR ACME HQ" is Dana. A middle initial, "Jr" or "II" goes too, so it matches People.
    private static func given(_ s: String) -> String {
        let words = s.split(separator: " ").map(String.init)
        guard let first = words.first else { return s }
        var out = [first]
        for w in words.dropFirst() {
            let bare = w.trimmingCharacters(in: .punctuationCharacters)
            if bare.count <= 1 || ["jr", "sr"].contains(bare.lowercased()) { continue }
            if bare == bare.uppercased() { break }
            out.append(w)
        }
        return out.joined(separator: " ")
    }

    /// "00:01:02.500" or "01:02.500".
    static func seconds(_ s: String) -> Double? {
        guard let first = s.trimmingCharacters(in: .whitespaces).split(separator: " ").first else { return nil }
        let parts = first.replacingOccurrences(of: ",", with: ".").split(separator: ":").map { Double($0) }
        guard (2...3).contains(parts.count), !parts.contains(nil) else { return nil }
        return parts.compactMap { $0 }.reduce(0) { $0 * 60 + $1 }
    }

    /// How long each person talked, longest first. The user's own name is You.
    static func voices(_ lines: [Line], me: String) -> [MeetingVoice] {
        var out: [MeetingVoice] = []
        for l in lines where !l.who.isEmpty {
            let who = label(l.who, me: me)
            if let i = out.firstIndex(where: { $0.label == who }) { out[i].seconds += l.end - l.start } else { out.append(MeetingVoice(label: who, seconds: l.end - l.start)) }
        }
        return out.sorted { $0.seconds > $1.seconds }
    }

    static func label(_ who: String, me: String) -> String {
        !me.isEmpty && KnowHow.plain(who) == KnowHow.plain(me) ? VoiceLabel.you : who
    }

    /// A meeting that wasn't recorded, from its transcript, in stretches of about ten minutes.
    static func meeting(_ lines: [Line], title: String, startedAt: Date, me: String) -> Meeting {
        var m = Meeting.new(startedAt: startedAt)
        if !title.isEmpty { m.title = title }
        var group: [Line] = []
        func close() {
            guard let first = group.first, let last = group.last else { return }
            var lap = Lap(id: UUID(), number: m.laps.count + 1, startedAt: startedAt.addingTimeInterval(first.start), endedAt: startedAt.addingTimeInterval(last.end),
                          transcript: group.map(\.text).joined(separator: " "))
            lap.pieces = group.map(\.text)
            lap.said = group.map { label($0.who, me: me) }
            m.laps.append(lap)
            group = []
        }
        for l in lines {
            if let f = group.first, l.start - f.start > 600 { close() }
            group.append(l)
        }
        close()
        m.endedAt = startedAt.addingTimeInterval(lines.last?.end ?? 0)
        m.voices = voices(lines, me: me)
        return m
    }

    /// The same meeting recorded here: its briefs, notes and photos stay, and the words and names come from the transcript, each in the
    /// stretch it was said in. Both ran about as long, so a line's place in one gives its place in the other.
    static func joined(_ lines: [Line], to recorded: Meeting, me: String) -> Meeting {
        guard !recorded.laps.isEmpty, let end = lines.map(\.end).max(), end > 0 else { return recorded }
        var m = recorded
        let start = recorded.laps[0].startedAt, length = max((recorded.laps.last?.endedAt ?? start).timeIntervalSince(start), 1)
        var groups = [[Line]](repeating: [], count: m.laps.count)
        for l in lines {
            let at = start.addingTimeInterval(l.start / end * length)
            groups[m.laps.lastIndex { $0.startedAt <= at } ?? 0].append(l)
        }
        for i in m.laps.indices {
            m.laps[i].pieces = groups[i].map(\.text)
            m.laps[i].said = groups[i].map { label($0.who, me: me) }
            m.laps[i].transcript = groups[i].map(\.text).joined(separator: " ")
        }
        m.voices = voices(lines, me: me)
        return m
    }
}

import Foundation

// What earlier meetings say about who a voice could be (0.60, drawing 56 approved 2026-12-30): who usually speaks in this series, and whose work was talked about. Words only: no sound is kept or compared.
// It backs up a clue from the meeting itself, or puts the likeliest name first; it never makes a guess on its own.

struct VoiceHistory: Equatable {
    struct Regular: Equatable { var name: String; var times: Int; var of: Int; var series: String }
    struct Work: Equatable {
        var owner: String
        var text: String
        /// "Orion sync, Dec 2".
        var from: String
        var stems: Set<String>
    }
    var regulars: [Regular] = []
    var work: [Work] = []

    static let window = 60.0 * 86_400, last = 4, mostWork = 300

    /// Only what came before the meeting, so an old one isn't explained by a newer one.
    static func about(_ m: Meeting, in all: [Meeting]) -> VoiceHistory {
        let before = all.filter { $0.id != m.id && $0.startedAt < m.startedAt }.sorted { $0.startedAt > $1.startedAt }
        var out = VoiceHistory()
        if let series = MeetingLibrary.seriesName(m) {
            let key = MeetingLibrary.key(series)
            let same = Array(before.lazy.filter { x in MeetingLibrary.seriesName(x).map(MeetingLibrary.key) == key && (x.voices ?? []).contains { $0.isNamed && $0.label != VoiceLabel.you } }.prefix(last))
            var seen: [String: (name: String, n: Int)] = [:]
            for x in same {
                let here = Dictionary((x.voices ?? []).filter { $0.isNamed && $0.label != VoiceLabel.you }.map { (KnowHow.plain($0.label), $0.label) }, uniquingKeysWith: { a, _ in a })
                for (k, n) in here { seen[k] = (seen[k]?.name ?? n, (seen[k]?.n ?? 0) + 1) }
            }
            let of = same.count
            // Once could be anyone.
            out.regulars = seen.values.filter { $0.n >= 2 }.map { Regular(name: $0.name, times: $0.n, of: of, series: series) }.sorted { $0.times != $1.times ? $0.times > $1.times : $0.name < $1.name }
        }
        for x in before {
            if m.startedAt.timeIntervalSince(x.startedAt) > window || out.work.count >= mostWork { break }
            for a in x.actions ?? [] where !a.isMaybe && !a.isDismissed {
                let owner = a.mine == true ? VoiceLabel.you : (a.owner ?? "").trimmingCharacters(in: .whitespaces)
                guard !owner.isEmpty else { continue }
                var s = stems(a.text)
                owner.lowercased().split(separator: " ").forEach { s.remove(stem(String($0))) }
                guard s.count >= 2 else { continue }
                out.work.append(Work(owner: owner, text: a.text, from: "\(x.title), \(x.startedAt.formatted(.dateTime.month(.abbreviated).day()))", stems: s))
            }
        }
        return out
    }

    // MARK: Whose work it was

    private static let turned = ["sent": "send", "wrote": "write", "written": "write", "built": "build", "done": "do", "did": "do", "ran": "run", "made": "make", "got": "get", "gave": "give", "took": "take", "met": "meet", "found": "find", "chose": "choose", "spoke": "speak", "brought": "bring"]
    /// What people do to anything: two of these in common say nothing.
    private static let plain: Set<String> = ["send", "get", "mak", "ask", "check", "look", "review", "finish", "updat", "writ", "set", "meet", "talk", "tell", "work", "start", "find", "giv", "tak", "team", "week", "today", "tomorrow", "monday", "tuesday", "wednesday", "thursday", "friday"]

    static func stem(_ w: String) -> String {
        var s = turned[w] ?? w
        for e in ["ing", "ed", "es", "s"] where s.count > e.count + 2 && s.hasSuffix(e) { s.removeLast(e.count); break }
        if s.count > 3, s.hasSuffix("e") { s.removeLast() }
        return s
    }
    static func stems(_ t: String) -> Set<String> { Set(GapMatch.words(t).map(stem)) }

    private static let mine: Set<String> = ["i", "i've", "i'm", "i'll", "i'd", "my"]
    private static let others: Set<String> = ["you", "your", "he", "she", "they", "his", "her", "their", "waiting", "wait", "heard", "need", "needs", "asked", "someone", "somebody"]

    /// A sentence where the speaker talks about doing it: "I sent the access request on Monday."
    static func ownWork(_ text: String) -> [(sentence: String, stems: Set<String>)] {
        VoiceGuess.Words.sentences(text).compactMap { s in
            guard !s.hasSuffix("?") else { return nil }
            let w = Set(s.lowercased().replacingOccurrences(of: "\u{2019}", with: "'").split { !$0.isLetter && $0 != "'" }.map(String.init))
            guard !w.isDisjoint(with: mine), w.isDisjoint(with: others) else { return nil }
            return (s, stems(s))
        }
    }

    /// The one it is about, when everything it could be belonged to the same person.
    func work(_ said: Set<String>) -> Work? {
        let hits = work.filter { w in
            let both = w.stems.intersection(said)
            return both.count >= 2 && both.count * 2 >= w.stems.count && !both.isSubset(of: Self.plain)
        }
        guard let first = hits.first else { return nil }
        let who = Self.first(first.owner)
        return hits.allSatisfy { Self.first($0.owner) == who } ? hits.max { $0.stems.intersection(said).count < $1.stems.intersection(said).count } : nil
    }
    private static func first(_ n: String) -> String { n.lowercased().split(separator: " ").first.map(String.init) ?? n }
}

/// A finished meeting with voices nobody has named, for the page that lists them.
struct UnnamedVoices: Identifiable, Equatable {
    var id: UUID
    var title: String
    var date: Date
    var count: Int
    /// The good guesses, by first name.
    var guesses: [String] = []

    var detail: String {
        let n = count == 1 ? "1 voice" : "\(count) voices"
        guard !guesses.isEmpty else { return n + ". No good guess" }
        return n + ". \(NextStep.list(guesses)) \(guesses.count == 1 ? "is a good guess" : "are good guesses")"
    }

    /// Someone heard for only a few seconds isn't worth a question.
    static let heard = 8.0
    static func open(_ m: Meeting) -> [MeetingVoice] { m.endedAt == nil ? [] : (m.voices ?? []).filter { !$0.isNamed && $0.seconds >= heard } }

    /// Those with a good guess first, then the newest.
    static func all(_ meetings: [Meeting], people: [String], me: String, no: (UUID, String) -> Set<String>) -> [UnnamedVoices] {
        meetings.compactMap { m -> UnnamedVoices? in
            let voices = open(m)
            guard !voices.isEmpty else { return nil }
            let lines = m.voiceLines, past = VoiceHistory.about(m, in: meetings)
            let good = voices.compactMap { v -> String? in
                guard let g = VoiceGuess.about(v.label, lines: lines, invited: m.attendees ?? [], people: people, me: me, voices: m.voices ?? [], not: no(m.id, v.label), past: past), g.other == nil else { return nil }
                return g.name == VoiceLabel.you ? "You" : VoiceGuess.first(g.name)
            }
            return UnnamedVoices(id: m.id, title: m.title, date: m.startedAt, count: voices.count, guesses: good)
        }
        .sorted { a, b in a.guesses.isEmpty != b.guesses.isEmpty ? !a.guesses.isEmpty : a.date > b.date }
    }
}

/// Voices without a name in files being brought in, before anything is kept.
enum ImportVoices {
    struct One: Identifiable {
        var id: String
        var voice: MeetingVoice
        var meeting: Meeting
        var place: String
        var guess: VoiceGuess?
        var names: [String]
        var reasons: [String: String]
    }
    /// More at once than this is a chore; the rest can be named later.
    static let most = 6

    static func id(_ f: TeamsFile, _ label: String) -> String { f.id + "|" + label }

    static func all(_ made: [(file: TeamsFile, meeting: Meeting)], kept: [Meeting], people: [String], me: String, no: [UUID: [String: Set<String>]]) -> [One] {
        let every = kept + made.map(\.meeting)
        let out = made.flatMap { x -> [One] in
            let m = x.meeting, open = UnnamedVoices.open(m)
            guard !open.isEmpty else { return [] }
            let past = VoiceHistory.about(m, in: every), lines = m.voiceLines, voices = m.voices ?? []
            return open.map { v in
                let not = no[m.id]?[v.label] ?? []
                let r = VoiceGuess.ranked(v.label, lines: lines, invited: m.attendees ?? [], people: people, me: me, voices: voices, not: not, past: past)
                return One(id: id(x.file, v.label), voice: v, meeting: m, place: "\(m.title), \(m.startedAt.formatted(.dateTime.month(.abbreviated).day()))",
                           guess: VoiceGuess.about(v.label, lines: lines, invited: m.attendees ?? [], people: people, me: me, voices: voices, not: not, past: past), names: r.map(\.name), reasons: VoiceGuess.reasons(r))
            }
        }
        return out.enumerated().sorted { a, b in (a.element.guess == nil) != (b.element.guess == nil) ? a.element.guess != nil : a.offset < b.offset }.map(\.element)
    }
}

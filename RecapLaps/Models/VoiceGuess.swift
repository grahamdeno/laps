import Foundation

// Who a new voice probably is (0.58, drawing 54 approved 2026-12-30). Worked out on the device from what people say to each other; it's only ever asked, never decided.

/// One thing said in a meeting, and by whom.
struct VoiceLine: Equatable {
    var who: String
    var text: String
    /// About when: spread over the stretch it was heard in.
    var at: Date? = nil
}

struct VoiceGuess: Equatable {
    struct Clue: Equatable {
        enum Kind: Equatable { case said, called, thanked, left, work, usual }
        var kind: Kind
        var name: String
        /// Who said the name.
        var by = ""
        var quote = ""
        /// The lines it rests on.
        var lines: [Int] = []
        var asked = true
        /// From an earlier meeting (0.60): the action that was theirs, or how often they speak in this series. `by` says which meeting.
        var earlier = ""

        var weight: Double { kind == .said ? 3 : kind == .thanked || kind == .work ? 1.5 : kind == .usual ? 1 : 2 }
        /// Something in this meeting, not what earlier ones say.
        var isHere: Bool { kind != .work && kind != .usual }
    }

    /// The voice asked about: "Voice 2".
    let label: String
    let name: String
    /// Set when the clues point at two people.
    var other: String?
    /// The clues for it, strongest first, then the other one's.
    var clues: [Clue]

    static func first(_ n: String) -> String { n == VoiceLabel.you ? "you" : MeetingBrief.first(n) }

    var question: String {
        if let other { return name == VoiceLabel.you ? "\(Self.first(other)) or you?" : "\(Self.first(name)) or \(Self.first(other))?" }
        return "Is this \(Self.first(name))?"
    }

    /// Why, in a line. `all`: every kind of clue, for the meeting's page.
    func why(all: Bool = false) -> String {
        if let other, let a = clues.first(where: { $0.name == name }), let b = clues.first(where: { $0.name == other }) { return Self.brief(a) + " " + Self.brief(b) }
        // An earlier meeting that backs it up is worth saying, after what was heard here (0.60).
        if let c = clues.first(where: \.isHere), c.kind != .said, let p = clues.first(where: { !$0.isHere }) { return Self.brief(c) + " " + Self.words(p) }
        var kinds: [Clue] = []
        for c in clues where !kinds.contains(where: { $0.kind == c.kind }) { kinds.append(c) }
        return (all ? kinds.prefix(2) : kinds.prefix(1)).map(Self.words).joined(separator: " ")
    }

    private static func speaker(_ by: String) -> String { by == VoiceLabel.you ? "You" : VoiceLabel.isNamed(by) && !by.isEmpty ? first(by) : "Someone" }
    static func words(_ c: Clue) -> String {
        let n = first(c.name)
        switch c.kind {
        case .said: return "Said \u{201C}\(c.quote)\u{201D}."
        case .called: return "\(speaker(c.by)) \(c.asked ? "asked" : "said") \u{201C}\(c.quote)\u{201D} and this voice answered."
        case .thanked: return "\(speaker(c.by)) thanked \(n) right after this voice."
        case .left: return "Everyone else on the invite has a voice."
        case .work: return "\u{201C}\(short(c.earlier))\u{201D} was \(c.name == VoiceLabel.you ? "your" : n + "\u{2019}s") action in \(c.by)."
        case .usual: return "\(c.name == VoiceLabel.you ? "You" : n) \(c.earlier)."
        }
    }
    private static func short(_ t: String) -> String {
        let w = t.trimmingCharacters(in: CharacterSet(charactersIn: ". ")).split(separator: " ")
        return w.count <= 9 ? w.joined(separator: " ") : w.prefix(9).joined(separator: " ") + "\u{2026}"
    }

    /// Why someone could be it, beside their name when there's no guess: "Spoke in 3 of the last 4 “Orion sync” meetings".
    static func reasons(_ ranked: [(name: String, score: Double, clues: [Clue])]) -> [String: String] {
        var out: [String: String] = [:]
        for r in ranked { if let c = r.clues.first(where: { $0.kind == .usual }) ?? r.clues.first { out[r.name] = c.kind == .usual ? c.earlier.prefix(1).uppercased() + c.earlier.dropFirst() : words(c) } }
        return out
    }
    private static func brief(_ c: Clue) -> String {
        let n = first(c.name)
        switch c.kind {
        case .said: return "Said \u{201C}\(c.quote)\u{201D}."
        case .called: return "\(speaker(c.by)) asked for \(n)."
        case .thanked: return "\(speaker(c.by)) thanked \(n)."
        case .left: return "Only \(n) is left on the invite."
        case .work, .usual: return words(c)
        }
    }

    // MARK: Working it out

    /// What each clue has to add up to before it's asked. One clue is enough only when they say their own name, or when the person is on the invite too.
    private static let enough = 3.0, lead = 1.5, invitedAdds = 1.0

    /// `invited` and `people`: full names. `not`: names the user already said no to for this voice. Nil when there's nothing good to ask.
    static func about(_ label: String, lines: [VoiceLine], invited: [String], people: [String], me: String, voices: [MeetingVoice], not: Set<String> = [], past: VoiceHistory = VoiceHistory()) -> VoiceGuess? {
        guard !VoiceLabel.isNamed(label) else { return nil }
        // Earlier meetings alone never make a guess: something here has to point to them too.
        let r = ranked(label, lines: lines, invited: invited, people: people, me: me, voices: voices, not: not, past: past).filter { $0.clues.contains(where: \.isHere) }
        guard let a = r.first else { return nil }
        if r.count > 1, r[1].score >= 2, a.score - r[1].score < lead {
            return VoiceGuess(label: label, name: a.name, other: r[1].name, clues: a.clues + r[1].clues)
        }
        return a.score >= enough ? VoiceGuess(label: label, name: a.name, clues: a.clues) : nil
    }

    /// Names with a clue for this voice, likeliest first.
    static func ranked(_ label: String, lines: [VoiceLine], invited: [String], people: [String], me: String, voices: [MeetingVoice], not: Set<String> = [], past: VoiceHistory = VoiceHistory()) -> [(name: String, score: Double, clues: [Clue])] {
        let taken = Set(voices.map { KnowHow.plain($0.label) }), meKey = KnowHow.plain(me)
        var open: [Listed] = []
        func add(_ raw: String, _ onInvite: Bool) {
            let n = raw.contains("@") || raw.contains(",") ? PersonName.clean(raw) : raw
            let k = KnowHow.plain(n)
            guard let f = k.split(separator: " ").first.map(String.init), f.count > 1, !open.contains(where: { $0.key == k }) else { return }
            open.append(Listed(name: k == meKey ? VoiceLabel.you : n, key: k, first: f, invited: onInvite))
        }
        invited.forEach { add($0, true) }
        if !meKey.isEmpty { add(me, false) }
        people.forEach { add($0, false) }
        past.regulars.forEach { add($0.name, false) }
        let all = open
        // Two with the same first name: the one on the invite, else nobody can tell.
        func person(_ first: String) -> Listed? {
            let same = all.filter { $0.first == first }
            if same.count < 2 { return same.first }
            let here = same.filter(\.invited)
            return here.count == 1 ? here[0] : nil
        }
        let names = Set(all.map(\.first))
        // Someone who says "Priya, …" isn't Priya.
        var ruledOut = Set<String>(), found: [Clue] = []
        // A word or two in between ("yeah", a cough) doesn't break who answered whom.
        let turns = lines.indices.filter { !(lines[$0].who.isEmpty && Words.count(lines[$0].text) <= 3) }
        for (t, i) in turns.enumerated() {
            let l = lines[i]
            if l.who == label, let own = Words.ownName(l.text, known: names) {
                if let p = person(own.first) { found.append(Clue(kind: .said, name: p.name, by: label, quote: own.quote, lines: [i])) }
                else if !names.contains(own.first), let full = own.full { found.append(Clue(kind: .said, name: full, by: label, quote: own.quote, lines: [i])) }
            }
            if let c = Words.called(l.text, names: names), let p = person(c.first) {
                if l.who == label { ruledOut.insert(p.name) } else if t + 1 < turns.count, !l.who.isEmpty {
                    let n = turns[t + 1]
                    if lines[n].who == label, Words.count(lines[n].text) >= 3 { found.append(Clue(kind: .called, name: p.name, by: l.who, quote: c.quote, lines: [i, n], asked: c.asked)) }
                }
            }
            if let c = Words.thanked(l.text, names: names), let p = person(c.first) {
                if l.who == label { ruledOut.insert(p.name) } else if t > 0, !l.who.isEmpty {
                    let b = turns[t - 1]
                    if lines[b].who == label, Words.count(lines[b].text) >= 3 { found.append(Clue(kind: .thanked, name: p.name, by: l.who, quote: c.quote, lines: [b, i])) }
                }
            }
        }
        // Who's left: everyone else invited has a voice, and this is the only one without a name.
        let here = all.filter { $0.invited }, unheard = here.filter { !taken.contains($0.key) && !($0.name == VoiceLabel.you && taken.contains("you")) && $0.name != VoiceLabel.you }
        if here.count >= 2, unheard.count == 1, voices.filter({ !$0.isNamed }).map(\.label) == [label] { found.append(Clue(kind: .left, name: unheard[0].name)) }

        // What earlier meetings say (0.60).
        for g in past.regulars { if let p = all.first(where: { $0.key == KnowHow.plain(g.name) }) { found.append(Clue(kind: .usual, name: p.name, by: g.series, earlier: "spoke in \(g.times) of the last \(g.of) \u{201C}\(g.series)\u{201D} meetings")) } }
        if !past.work.isEmpty {
            var had = Set<String>()
            for i in lines.indices where lines[i].who == label {
                for s in VoiceHistory.ownWork(lines[i].text) {
                    guard let w = past.work(s.stems) else { continue }
                    let k = KnowHow.plain(w.owner), first = k.split(separator: " ").first.map(String.init) ?? k
                    guard let p = w.owner == VoiceLabel.you ? all.first(where: { $0.name == VoiceLabel.you }) : all.first(where: { $0.key == k }) ?? person(first), had.insert(p.name).inserted else { continue }
                    found.append(Clue(kind: .work, name: p.name, by: w.from, quote: s.sentence, lines: [i], earlier: w.text))
                }
            }
        }

        var out: [(name: String, score: Double, clues: [Clue])] = []
        for c in found where !ruledOut.contains(c.name) && !not.contains(c.name) && !taken.contains(KnowHow.plain(c.name)) {
            if let i = out.firstIndex(where: { $0.name == c.name }) { out[i].clues.append(c) } else { out.append((c.name, 0, [c])) }
        }
        for i in out.indices {
            out[i].clues.sort { $0.isHere != $1.isHere ? $0.isHere : $0.weight > $1.weight }
            out[i].score = out[i].clues.reduce(0) { $0 + $1.weight } + (all.contains { $0.name == out[i].name && ($0.invited || $0.name == VoiceLabel.you) } ? invitedAdds : 0)
        }
        return out.sorted { $0.score != $1.score ? $0.score > $1.score : $0.name < $1.name }
    }

    private struct Listed { let name: String, key: String, first: String, invited: Bool }

    /// The lines behind it, with the ones between when they're close.
    static func proof(_ clues: [Clue], of count: Int) -> [Int] {
        let marked = Set(clues.flatMap(\.lines)).sorted()
        var out: [Int] = []
        for i in marked where i < count {
            if let last = out.last, i - last <= 3 { out += Array((last + 1)..<i) }
            out.append(i)
        }
        return Array(out.prefix(14))
    }

    /// Reads names out of what's said. Speech becomes text with capitals and commas most of the time, not always.
    enum Words {
        /// First names that are also everyday words: they need a comma beside them.
        private static let everyday: Set<String> = ["will", "mark", "may", "grace", "bill", "rob", "art", "hope", "chase", "drew", "sue", "pat", "frank", "rich", "april", "june", "august", "dean", "jack", "grant",
                                                    "faith", "joy", "max", "chance", "miles", "wade", "ray", "guy", "dale", "case", "lane", "reed", "skip", "josh", "don", "gene", "ty", "major", "jay"]
        private static let thanks = ["thanks", "thank you", "thank you so much", "thanks so much", "great", "perfect", "got it", "okay", "ok", "awesome", "good", "appreciate it", "appreciate that", "all right", "alright"]
        private static let over = ["go ahead", "over to you", "you're up", "take it away", "you want to", "do you", "are you", "can you", "could you", "would you", "what do you", "what about you", "how about you", "anything", "your turn"]

        static func count(_ t: String) -> Int { t.split(whereSeparator: \.isWhitespace).count }

        static func sentences(_ t: String) -> [String] {
            var out: [String] = [], now = ""
            for c in t {
                now.append(c)
                if ".?!".contains(c) { out.append(now); now = "" }
            }
            out.append(now)
            return out.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { $0.contains(where: \.isLetter) }
        }
        private static func bare(_ w: Substring) -> String { w.lowercased().replacingOccurrences(of: "\u{2019}", with: "'").trimmingCharacters(in: CharacterSet(charactersIn: ".,?!:;\u{201C}\u{201D}\"")) }

        /// A name spoken to someone: at the start or end of the sentence, or between commas.
        private static func spokenTo(_ s: String, _ names: Set<String>) -> (name: String, at: Int)? {
            let w = s.split(whereSeparator: \.isWhitespace)
            for (i, x) in w.enumerated() {
                let n = bare(x)
                guard names.contains(n), x.first?.isUppercase == true else { continue }
                let after = x.last == ",", before = i > 0 && w[i - 1].last == ",", next = i + 1 < w.count ? bare(w[i + 1]) : "", was = i > 0 ? bare(w[i - 1]) : ""
                // "Ravi, Priya and Kim are coming": a list, nobody's being asked.
                if next == "and" || names.contains(next) || names.contains(was) || was == "and" && i > 1 { continue }
                let last = i == w.count - 1, opens = i == 0 || (i == 1 && ["hey", "hi", "so", "okay", "ok", "and", "alright", "well"].contains(bare(w[0])))
                if everyday.contains(n) { if after && (opens || before) || before && last { return (n, i) } } else if (after && (opens || before)) || before && (last || after) || last && ["you", "about"].contains(was) || opens && startsAsking(next) { return (n, i) }
            }
            return nil
        }
        private static func startsAsking(_ w: String) -> Bool { ["where", "what", "when", "how", "do", "can", "could", "would", "are", "any", "anything", "you", "go", "you're", "your"].contains(w) }

        /// Called on at the end of what someone said: "Priya, where are we?"
        static func called(_ t: String, names: Set<String>) -> (first: String, quote: String, asked: Bool)? {
            let all = sentences(t)
            for (back, s) in all.suffix(2).reversed().enumerated() {
                guard let hit = spokenTo(s, names) else { continue }
                let low = s.lowercased().replacingOccurrences(of: "\u{2019}", with: "'")
                if thanks.contains(where: { low.hasPrefix($0) }), !s.hasSuffix("?") { continue }
                let asks = s.hasSuffix("?") || (back == 1 && all.last?.hasSuffix("?") == true)
                guard asks || over.contains(where: { low.contains($0) }) || count(s) <= 2 else { continue }
                return (hit.name, cut(s, around: hit.at), asks)
            }
            return nil
        }

        /// Thanked in the first words of what someone said: "Thanks, Priya."
        static func thanked(_ t: String, names: Set<String>) -> (first: String, quote: String)? {
            guard let s = sentences(t).first else { return nil }
            let w = s.split(whereSeparator: \.isWhitespace).prefix(6)
            for (i, x) in w.enumerated() where i > 0 && names.contains(bare(x)) && x.first?.isUppercase == true {
                let lead = w.prefix(i).map(bare).joined(separator: " ")
                guard thanks.contains(where: { lead == $0 || lead.hasSuffix(" " + $0) }) else { return nil }
                // "Thanks Will do" isn't thanking Will.
                if everyday.contains(bare(x)), w[w.startIndex + i - 1].last != ",", i != count(s) - 1 { return nil }
                // "Thank you, Priya, can you…" calls on her instead.
                if s.hasSuffix("?") { return nil }
                return (bare(x), w.prefix(i + 1).joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: ",. ")))
            }
            return nil
        }

        /// Their own name: "This is Dana", "Dana here", "My name is Sam". `full`: a name nobody listed, only when it's said outright.
        static func ownName(_ t: String, known: Set<String>) -> (first: String, full: String?, quote: String)? {
            for s in sentences(t).prefix(3) {
                let w = s.split(whereSeparator: \.isWhitespace), low = w.map(bare)
                for i in low.indices {
                    let x = w[i]
                    guard x.first?.isUppercase == true, low[i].count > 1, !low[i].hasSuffix("'s") else { continue }
                    func lead(_ p: [String]) -> Bool { i >= p.count && Array(low[(i - p.count)..<i]) == p }
                    let next = i + 1 < low.count ? low[i + 1] : ""
                    func quote(_ from: Int, _ to: Int) -> String { w[max(0, from)...min(w.count - 1, to)].joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: ",.?! ")) }
                    if lead(["my", "name", "is"]) || lead(["my", "name's"]) {
                        let from = i - (low[i - 1] == "is" ? 3 : 2)
                        return (low[i], quote(i, i).isEmpty ? nil : quote(i, i), quote(from, i))
                    }
                    guard known.contains(low[i]) else { continue }
                    if lead(["this", "is"]), i <= 6, !["she", "he", "they", "who", "she's", "he's", "they're", "she'll", "he'll"].contains(next), !low.prefix(i).contains(where: { ["everyone", "everybody", "meet"].contains($0) }) {
                        return (low[i], nil, quote(i - 2, i))
                    }
                    if lead(["i'm"]) || lead(["i", "am"]), !everyday.contains(low[i]) { return (low[i], nil, quote(i - (low[i - 1] == "i'm" ? 1 : 2), i)) }
                    if next == "here", i <= 3, i + 2 >= low.count || x.last != "," { return (low[i], nil, quote(i, i + 1)) }
                }
            }
            return nil
        }

        /// A few words around the name, enough to know the moment.
        private static func cut(_ s: String, around i: Int) -> String {
            let w = s.split(whereSeparator: \.isWhitespace)
            guard w.count > 9 else { return s }
            let from = max(0, min(i - 1, w.count - 8)), to = min(w.count, from + 8)
            return (from > 0 ? "\u{2026}" : "") + w[from..<to].joined(separator: " ") + (to < w.count ? "\u{2026}" : "")
        }
    }
}

extension Meeting {
    /// Everything said, one line per turn, in order.
    var voiceLines: [VoiceLine] {
        laps.flatMap { l -> [VoiceLine] in
            guard let p = l.pieces, let s = l.said, p.count == s.count else { return [] }
            let total = Double(max(1, p.reduce(0) { $0 + $1.count })), long = l.endedAt.timeIntervalSince(l.startedAt)
            return VoiceLabel.runs(p, s).map { r in
                VoiceLine(who: r.who, text: r.text, at: l.startedAt.addingTimeInterval(long * Double(p.prefix(r.index).reduce(0) { $0 + $1.count }) / total))
            }
        }
    }
}

/// What the user said no to, on this device: the same wrong name isn't offered twice.
enum VoiceNo {
    private static let key = "voiceNo", most = 200
    private static func id(_ m: UUID, _ label: String) -> String { m.uuidString + "|" + label }
    static func names(_ m: UUID, _ label: String) -> Set<String> { Set((UserDefaults.standard.dictionary(forKey: key)?[id(m, label)] as? [String]) ?? []) }
    static func add(_ g: VoiceGuess, _ m: UUID) {
        var all = UserDefaults.standard.dictionary(forKey: key) as? [String: [String]] ?? [:]
        if all.count >= most { all.removeAll() }
        all[id(m, g.label), default: []] += [g.name] + (g.other.map { [$0] } ?? [])
        UserDefaults.standard.set(all, forKey: key)
    }
}

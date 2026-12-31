import Foundation

// From words to British sounds (voice kit R6b, 0.69): misaki 0.7.4's way of saying English, step for step, checked against it in VoiceTextTests. Words come from its own lists; the user's lists win;
// only a word on neither goes to a guess (`WordGuesser`). Where misaki asks spaCy what part of speech a word is ("read", "live", "record"), a small table trained to agree with it answers here.

/// Lines of "key<tab>value", sorted by their bytes and looked up where they lie, so a list of 200,000 words costs next to no memory.
final class SoundList {
    private let bytes: Data
    init(_ d: Data) { bytes = d }

    func value(_ key: String) -> String? {
        let want = Array(key.utf8)
        return bytes.withUnsafeBytes { (b: UnsafeRawBufferPointer) -> String? in
            var lo = 0, hi = b.count
            while lo < hi {
                var a = (lo + hi) / 2
                while a > lo, b[a - 1] != 10 { a -= 1 }
                var i = a, order = 0, n = 0
                while true {
                    let have: Int = i < b.count && b[i] != 9 && b[i] != 10 ? Int(b[i]) : -1, wish: Int = n < want.count ? Int(want[n]) : -1
                    if have != wish { order = wish < have ? -1 : 1; break }
                    if have == -1 { break }
                    i += 1; n += 1
                }
                var end = i
                while end < b.count, b[end] != 10 { end += 1 }
                if order == 0 { return i + 1 <= end ? String(decoding: b[(i + 1)..<end], as: UTF8.self) : "" }
                if order < 0 { hi = a } else { lo = end + 1 }
            }
            return nil
        }
    }
}

/// Says a word that's on no list. One interface, so the way it guesses can be swapped.
protocol WordGuesser { func sounds(of word: String) -> String? }

/// The last resort, always there: the letters, one by one.
struct LetterGuesser: WordGuesser { func sounds(of word: String) -> String? { nil } }

final class VoiceSounds {
    private struct Token {
        var text: String, tag: String, space: String
        var head = true, sounds: String?, before = false
    }
    private struct Next { var vowel: Bool?, to = false }

    private let gold: SoundList, silver: SoundList, splits: SoundList, votes: SoundList
    private let names: [String: String], words: [String: String]
    private let guesser: WordGuesser
    /// Words that were guessed, in the order met.
    private(set) var guessed: [String] = []
    private var kept: [String: String] = [:]

    init(gold: SoundList, silver: SoundList, splits: SoundList, votes: SoundList, words: VoiceWords, guesser: WordGuesser) {
        (self.gold, self.silver, self.splits, self.votes, self.guesser) = (gold, silver, splits, votes, guesser)
        names = words.names
        self.words = Dictionary(words.words.map { ($0.key.lowercased(), $0.value) }) { a, _ in a }
    }

    // MARK: The user's own lists first

    private static let own = Pattern(#"\b([A-Za-z]+(?:'t)?)('s)?\b"#), link = Pattern(#"\[([^\]]+)\]\(([^\)]*)\)"#), gaps = Pattern(#"\s+"#)

    func say(_ sentence: String) -> String {
        if let s = kept[sentence] { return s }
        let t = Self.own.swap(sentence) { m in
            var w = m[1], s = m[2]
            var v = names[w] ?? names[w == w.lowercased() ? Self.capital(w) : w]
            if v == nil, !s.isEmpty, let x = words[(w + s).lowercased()] { v = x; w += s; s = "" }
            guard let v = v ?? words[w.lowercased()] else { return m[0] }
            guard v.hasPrefix("/") else { return v + s }
            var p = v.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            if !s.isEmpty, let last = p.unicodeScalars.last { p += "szʃʒʧʤ".unicodeScalars.contains(last) ? "ɪz" : "ptkfθ".unicodeScalars.contains(last) ? "s" : "z" }
            return "[\(w)\(s)](/\(p)/)"
        }
        let out = Self.gaps.swap(speak(t), " ").trimmingCharacters(in: .whitespacesAndNewlines)
        kept[sentence] = out
        return out
    }

    // MARK: Taking a sentence apart, as spaCy does

    private static let l = "a-zà-öø-ÿ", u = "A-ZÀ-ÖØ-Þ"
    private static let prefix = Pattern(#"^(?:''|§|%|=|—|–|\+(?![0-9])|\.\.+|…|[,:;!?¿¡()\[\]{}<>_#*&'"”“`‘´’‚„»«$£€¥]|[©®°™])"#)
    private static let suffix = Pattern(#"(?:''|…|[,:;!?¿¡()\[\]{}<>_#*&'"”“`‘´’‚„»«]|\.\.+|'s|'S|’s|’S|—|–|[©®°™]|(?<=[0-9])\+|(?<=[0-9])[$£€¥]|(?<=[0-9\#(l)%²\-+…,:;!?()\[\]{}<>_#*&'"”“`‘´’‚„»«])\.|(?<=[\#(u)][\#(u)])\.)$"#)
    private static let infix = Pattern(#"\.\.+|…|[©®°™]|(?<=[0-9])[+\-*^](?=[0-9-])|(?<=[\#(l)'"”“`‘´’‚„»«])\.(?=[\#(u)'"”“`‘´’‚„»«])|(?<=[\#(l)\#(u)]),(?=[\#(l)\#(u)])|(?<=[\#(l)\#(u)])(?:--|---|——|-|–|—|~)(?=[\#(l)\#(u)])|(?<=[\#(l)\#(u)0-9])[:<>=/](?=[\#(l)\#(u)])"#)

    func split(_ word: String) -> [String] {
        func special(_ s: String) -> [String]? { splits.value(s).map { $0.components(separatedBy: " ") } }
        var s = word, front: [String] = [], back: [String] = [], middle: [String]?
        while !s.isEmpty {
            if let x = special(s) { middle = x; break }
            let n = s as NSString, a = Self.prefix.all(s).first?.range.length ?? 0
            if a > 0, a < n.length, special(n.substring(from: a)) != nil { front.append(n.substring(to: a)); s = n.substring(from: a); continue }
            let rest = n.substring(from: a) as NSString, b = Self.suffix.all(rest as String).first?.range.length ?? 0
            if b > 0, b < n.length, special(n.substring(to: n.length - b)) != nil { back.append(n.substring(from: n.length - b)); s = n.substring(to: n.length - b); continue }
            if a == 0, b == 0 { break }
            if a > 0 { front.append(n.substring(to: a)) }
            if b > 0 { back.append(rest.substring(from: rest.length - b)) }
            s = rest.substring(to: rest.length - b)
        }
        if middle == nil, !s.isEmpty {
            let n = s as NSString
            var out: [String] = [], at = 0
            for f in Self.infix.all(s) where f.range.location != at {
                out.append(n.substring(with: NSRange(location: at, length: f.range.location - at)))
                out.append(f[0])
                at = f.range.location + f.range.length
            }
            if at < n.length { out.append(n.substring(from: at)) }
            middle = out
        }
        return front + (middle ?? []) + back.reversed()
    }

    // MARK: Which part of speech

    private static func shape(_ w: String) -> String { w == w.uppercased() && w != w.lowercased() ? (w.count > 1 ? "A" : "I") : w.first?.isUppercase == true ? "C" : "l" }

    func tags(_ w: [String]) -> [String] {
        let low = w.map { $0.lowercased() }
        var one = "^", two = "^", out: [String] = []
        func at(_ i: Int) -> String { i < 0 ? "^" : i >= low.count ? "$" : low[i] }
        for i in w.indices {
            var tag = votes.value("S" + w[i])
            if tag == nil {
                let x = low[i], a = at(i - 1), b = at(i + 1), first = i == 0 || low[i - 1] == "." ? "1" : "0", end = String(b.suffix(3))
                let c = at(i - 2), d = at(i + 2), look = Self.shape(w[i])
                let clues: [String] = ["w\(x)", "s\(x.suffix(3))", "z\(x.suffix(2))", "p\(x.prefix(2))", "h\(look)\(first)", "t\(one)", "u\(one) \(two)", "v\(one) \(x)", "a\(a)", "b\(b)",
                                       "c\(c)", "d\(d)", "e\(end)", "f\(a.suffix(3))", "g\(a) \(x)", "i\(x) \(b)", "j\(one) \(end)"]
                var sum: [String: Int] = [:]
                for c in clues {
                    guard let v = votes.value(c) else { continue }
                    for t in v.split(separator: " ") {
                        guard let e = t.lastIndex(of: "="), let n = Int(t[t.index(after: e)...]) else { continue }
                        sum[String(t[..<e]), default: 0] += n
                    }
                }
                tag = sum.max { ($0.value, $0.key) < ($1.value, $1.key) }?.key ?? "NN"
            }
            out.append(tag ?? "NN")
            (two, one) = (one, tag ?? "NN")
        }
        return out
    }

    // MARK: How a word on the lists is said

    private static func set(_ s: String) -> Set<Unicode.Scalar> { Set(s.unicodeScalars) }
    private static let vowels = set("AIOQWYaiuæɑɒɔəɛɜɪʊʌᵻ"), consonants = set("bdfhjklmnpstvwzðŋɡɹɾʃʒʤʧθ"), diphthongs = set("AIOQWYʤʧ"), stops = set(";:,.!?—…"), points = set(";:,.!?—…\"“”")
    private static let junk = Set("',-._‘’/")
    private static let main = "ˈ", side = "ˌ"

    private static func capital(_ s: String) -> String { s.prefix(1).uppercased() + s.dropFirst().lowercased() }
    private static func has(_ s: String, _ of: Set<Unicode.Scalar>) -> Bool { s.unicodeScalars.contains(where: of.contains) }

    /// Moves each stress mark to just before the vowel it belongs to.
    private static func placed(_ s: String) -> String {
        let p = Array(s.unicodeScalars), marks = set(main + side)
        var at = p.indices.map { Double($0) }
        for i in p.indices where marks.contains(p[i]) { if let j = p[i...].firstIndex(where: vowels.contains) { at[i] = Double(j) - 0.5 } }
        var out = String.UnicodeScalarView()
        for i in p.indices.sorted(by: { (at[$0], p[$0].value) < (at[$1], p[$1].value) }) { out.append(p[i]) }
        return String(out)
    }
    private static func stressed(_ s: String, _ by: Double?) -> String {
        guard let by else { return s }
        let one = s.contains(main), two = s.contains(side)
        if by < -1 { return s.replacingOccurrences(of: main, with: "").replacingOccurrences(of: side, with: "") }
        if by == -1 || (by == 0 || by == -0.5) && one { return s.replacingOccurrences(of: side, with: "").replacingOccurrences(of: main, with: side) }
        if [0, 0.5, 1].contains(by), !one, !two { return has(s, vowels) ? placed(side + s) : s }
        if by >= 1, !one, two { return s.replacingOccurrences(of: side, with: main) }
        if by > 1, !one, !two { return has(s, vowels) ? placed(main + s) : s }
        return s
    }

    /// A word as the list has it, or with its first letter the other way.
    private func listed(_ f: SoundList, _ w: String) -> String? {
        if let v = f.value(w) { return v }
        guard w.unicodeScalars.count >= 2 else { return nil }
        let low = w.lowercased(), cap = Self.capital(w)
        guard low != cap else { return nil }
        return w == cap ? f.value(low) : w == low ? f.value(cap) : nil
    }
    private func spelled(_ w: String) -> String? {
        var s = ""
        for c in w where c.isLetter { guard let x = listed(gold, String(c).uppercased()) else { return nil }; s += x }
        s = Self.stressed(s, 0)
        guard let r = s.range(of: Self.side, options: .backwards) else { return s }
        return s.replacingCharacters(in: r, with: Self.main)
    }
    private static func parent(_ t: String) -> String { t.hasPrefix("VB") ? "VERB" : t.hasPrefix("NN") ? "NOUN" : t.hasPrefix("ADV") || t.hasPrefix("RB") ? "ADV" : t.hasPrefix("ADJ") || t.hasPrefix("JJ") ? "ADJ" : t }
    private static let symbols = ["%": "percent", "&": "and", "+": "plus", "@": "at"]
    private static func plain(_ w: String) -> Bool { w.utf8.allSatisfy { $0 == 39 || $0 == 45 || (65...90).contains($0) || (97...122).contains($0) } }

    private func known(_ w: String) -> Bool {
        if listed(gold, w) != nil || Self.symbols[w] != nil || listed(silver, w) != nil { return true }
        guard !w.isEmpty, w.allSatisfy(\.isLetter), Self.plain(w) else { return false }
        if w.count == 1 || w == w.uppercased() && listed(gold, w.lowercased()) != nil { return true }
        let rest = w.dropFirst()
        return rest == rest.uppercased()
    }
    private func lookup(_ word: String, _ tag: String?, _ stress: Double?, _ next: Next?) -> String? {
        var w = word, name: Bool?
        if w == w.uppercased(), listed(gold, w) == nil { w = w.lowercased(); name = tag == "NNP" }
        var s = listed(gold, w)
        if s == nil, name != true { s = listed(silver, w) }
        if let all = s, all.contains("=") {
            var ways: [String: String] = [:]
            for p in all.split(separator: ";") { let e = p.firstIndex(of: "=") ?? p.endIndex; ways[String(p[..<e])] = String(p[e...].dropFirst()) }
            var t = tag ?? ""
            if let next, next.vowel == nil, ways["None"] != nil { t = "None" } else if ways[t] == nil { t = Self.parent(t) }
            let v = ways[t] ?? ways["DEFAULT"] ?? ""
            s = v.isEmpty ? nil : v
        }
        if s == nil || name == true && s?.contains(Self.main) != true, let x = spelled(w) { return x }
        return s.map { Self.stressed($0, stress) }
    }
    private func special(_ w: String, _ tag: String, _ stress: Double?, _ next: Next) -> String? {
        if tag == "ADD", let x = [".": "dot", "/": "slash"][w] { return lookup(x, nil, -0.5, next) }
        if let x = Self.symbols[w] { return lookup(x, nil, nil, next) }
        if w.trimmingCharacters(in: CharacterSet(charactersIn: ".")).contains("."), w.filter({ $0 != "." }).allSatisfy(\.isLetter), w.components(separatedBy: ".").allSatisfy({ $0.count < 3 }) { return spelled(w) }
        let noun = tag.hasPrefix("NN")
        switch w {
        case "a": return "ɐ"
        case "A" where tag == "DT": return "ɐ"
        case "am", "Am", "AM":
            if noun { return spelled(w) }
            return next.vowel == nil || w != "am" || (stress ?? 0) > 0 ? listed(gold, "am") : "ɐm"
        case "an", "An", "AN": return w == "AN" && noun ? spelled(w) : "ɐn"
        case "I" where tag == "PRP": return Self.side + "I"
        case "by" where Self.parent(tag) == "ADV", "By" where Self.parent(tag) == "ADV", "BY" where Self.parent(tag) == "ADV": return "bˈI"
        case "to", "To", "TO":
            guard w != "TO" || tag == "TO" || tag == "IN" else { return nil }
            return next.vowel == nil ? listed(gold, "to") : next.vowel == true ? "tʊ" : "tə"
        case "the", "The", "THE":
            guard w != "THE" || tag == "DT" else { return nil }
            return next.vowel == true ? "ði" : "ðə"
        case "used", "Used", "USED": return lookupUsed(tag == "VBD" && next.to || tag == "JJ" && next.to)
        default: break
        }
        return tag == "IN" && ["vs", "vs."].contains(w.lowercased()) ? lookup("versus", nil, nil, next) : nil
    }
    private func lookupUsed(_ past: Bool) -> String? {
        for p in (listed(gold, "used") ?? "").split(separator: ";") where p.hasPrefix(past ? "VBD=" : "DEFAULT=") { return String(p[p.index(after: p.firstIndex(of: "=") ?? p.startIndex)...]) }
        return nil
    }

    private static let doubled = Pattern(#"([bcdgklmnprstvxz])\1ing$|cking$"#)
    private func word(_ w: String, _ tag: String, _ stress: Double?, _ next: Next) -> String? {
        if let s = special(w, tag, stress, next) { return s }
        if known(w) { return lookup(w, tag, stress, next) }
        if w.hasSuffix("s'"), known(w.dropLast(2) + "'s") { return lookup(w.dropLast(2) + "'s", tag, stress, next) }
        if w.hasSuffix("'"), known(String(w.dropLast())) { return lookup(String(w.dropLast()), tag, stress, next) }
        func cut(_ n: Int, _ add: String = "") -> String { w.dropLast(n) + add }
        func ends(_ s: String, _ of: String) -> Bool { s.unicodeScalars.last.map { of.unicodeScalars.contains($0) } ?? false }
        // -s
        var stem: String?
        if w.count > 2, w.hasSuffix("s"), !w.hasSuffix("ss"), known(cut(1)) { stem = cut(1) }
        else if w.hasSuffix("'s") || w.count > 4 && w.hasSuffix("es"), known(cut(2)) { stem = cut(2) }
        else if w.count > 4, w.hasSuffix("ies"), known(cut(3, "y")) { stem = cut(3, "y") }
        if let stem, let s = lookup(stem, tag, stress, next), !s.isEmpty { return s + (ends(s, "ptkfθ") ? "s" : ends(s, "szʃʒʧʤ") ? "ɪz" : "z") }
        // -ed
        stem = nil
        if w.hasSuffix("d"), !w.hasSuffix("dd"), known(cut(1)) { stem = cut(1) }
        else if w.hasSuffix("ed"), !w.hasSuffix("eed"), known(cut(2)) { stem = cut(2) }
        if let stem, let s = lookup(stem, tag, stress, next), !s.isEmpty { return s + (ends(s, "pkfθʃsʧ") ? "t" : ends(s, "dt") ? "ɪd" : "d") }
        // -ing
        stem = nil
        if w.hasSuffix("ing"), known(cut(3)) { stem = cut(3) }
        else if w.hasSuffix("ing"), known(cut(3, "e")) { stem = cut(3, "e") }
        else if Self.doubled.has(w), known(cut(4)) { stem = cut(4) }
        if let stem, let s = lookup(stem, tag, stress ?? 0.5, next), !s.isEmpty, !ends(s, "əː") { return s + "ɪŋ" }
        return nil
    }
    private func said(_ t: Token, _ next: Next) -> String? {
        let w = t.text.replacingOccurrences(of: "\u{2018}", with: "'").replacingOccurrences(of: "\u{2019}", with: "'").precomposedStringWithCompatibilityMapping
        let low = w.lowercased(), up = w == w.uppercased(), stress: Double? = w == low ? nil : up ? 2 : 0.5
        if let s = word(w, t.tag, stress, next) { return s }
        guard Self.plain(w), w != low, up || String(w.dropFirst()) == String(w.dropFirst()).lowercased() else { return nil }
        return word(low, t.tag, stress, next)
    }

    // MARK: A whole sentence

    private static let subs = Pattern(#"^['‘’]+|\p{Lu}(?=\p{Lu}\p{Ll})|(?:^-)?(?:\d?[,.]?\d)+|[-_]+|['‘’]{2,}|\p{L}*?(?:['‘’]\p{L})*?\p{Ll}(?=\p{Lu})|\p{L}+(?:['‘’]\p{L})*|[^-_\p{L}'‘’\d]|['‘’]+$"#)
    private static let quotes = ["-LRB-": "(", "-RRB-": ")", "``": "\u{201c}", "\"\"": "\u{201d}", "''": "\u{201d}"]
    private static let pointTags: Set<String> = [".", ",", "-LRB-", "-RRB-", "``", "\"\"", "''", ":", "$", "#", "NFP"]

    private static func merged(_ t: ArraySlice<Token>, fill: Bool) -> Token {
        guard let first = t.first, let last = t.last else { return Token(text: "", tag: "", space: "") }
        var best = first, most = -1, text = "", s: String?
        for x in t {
            let weight = x.text.reduce(0) { $0 + (String($1) == String($1).lowercased() ? 1 : 2) }
            if weight > most { most = weight; best = x }
        }
        for x in t.dropLast() { text += x.text + x.space }
        if fill {
            var all = ""
            for x in t {
                if x.before, let c = all.last, !c.isWhitespace, x.sounds?.isEmpty == false { all += " " }
                all += x.sounds ?? ""
            }
            s = all
        }
        return Token(text: text + last.text, tag: best.tag, space: last.space, head: first.head, sounds: s, before: first.before)
    }

    /// `linked`: with the user's own sounds already put in, as "[word](/sounds/)".
    private func speak(_ linked: String) -> String {
        // The words, and which of them have their own sounds.
        let source = linked as NSString
        var text = "", given: [Int: String] = [:], owner: [Int] = [], at = 0, count = 0
        func add(_ s: String) {
            text += s
            for w in Self.gaps.split(s) where !w.isEmpty { owner += [Int](repeating: count, count: (w as NSString).length); count += 1 }
        }
        for f in Self.link.all(linked) {
            add(source.substring(with: NSRange(location: at, length: f.range.location - at)))
            if f[2].hasPrefix("/") { given[count] = f[2].trimmingCharacters(in: CharacterSet(charactersIn: "/")) }
            text += f[1]
            owner += [Int](repeating: count, count: (f[1] as NSString).length)
            count += 1
            at = f.range.location + f.range.length
        }
        add(source.substring(from: at))
        text = text.trimmingCharacters(in: .whitespaces)

        var tokens: [Token] = []
        for (i, w) in text.components(separatedBy: " ").filter({ !$0.isEmpty }).enumerated() {
            if i > 0, let last = tokens.indices.last { tokens[last].space = " " }
            tokens += split(w).map { Token(text: $0, tag: "", space: "") }
        }
        for (i, t) in tags(tokens.map(\.text)).enumerated() { tokens[i].tag = t }
        if !given.isEmpty {
            var spot = 0, seen: Set<Int> = []
            for i in tokens.indices {
                let n = (tokens[i].text as NSString).length
                if spot < owner.count, let s = given[owner[spot]] {
                    tokens[i].head = seen.insert(owner[spot]).inserted
                    tokens[i].sounds = tokens[i].head ? s : ""
                }
                spot += n
            }
            tokens = tokens.reduce(into: []) { all, t in if !t.head, let l = all.popLast() { all.append(Self.merged([l, t], fill: true)) } else { all.append(t) } }
        }

        // Words that touch are worked out together.
        var groups: [(list: Bool, t: [Token])] = []
        for t in tokens {
            var parts = t.sounds == nil ? Self.subs.all(t.text).map { f in var x = t; x.text = f[0]; x.space = ""; return x } : [t]
            guard !parts.isEmpty else { continue }
            parts[parts.count - 1].space = t.space
            for var p in parts {
                if p.sounds != nil {}
                else if p.tag == "$", ["$", "£", "€"].contains(p.text) { p.sounds = "" }
                else if p.tag == ":", p.text == "-" || p.text == "–" { p.sounds = "—" }
                else if Self.pointTags.contains(p.tag) { p.sounds = Self.quotes[p.tag] ?? String(String.UnicodeScalarView(p.text.unicodeScalars.filter(Self.points.contains))) }
                if p.sounds != nil { groups.append((false, [p])) }
                else if let g = groups.last, g.list, g.t.last?.space == "" { p.head = false; groups[groups.count - 1].t.append(p) }
                else { groups.append((p.space.isEmpty, [p])) }
            }
        }

        // From the end, because how "the" and "to" are said depends on what comes after.
        var next = Next(vowel: nil)
        func after(_ s: String?, _ t: Token) {
            if let c = s?.unicodeScalars.first(where: { Self.vowels.contains($0) || Self.consonants.contains($0) || Self.stops.contains($0) }) { next.vowel = Self.stops.contains(c) ? nil : Self.vowels.contains(c) }
            next.to = ["to", "To"].contains(t.text) || t.text == "TO" && (t.tag == "TO" || t.tag == "IN")
        }
        for g in groups.indices.reversed() {
            if groups[g].t.count == 1 {
                var t = groups[g].t[0]
                if t.sounds == nil { t.sounds = said(t, next) ?? guess(t.text) }
                after(t.sounds, t)
                groups[g].t[0] = t
                continue
            }
            var w = groups[g].t, left = 0, right = w.count, lost = false
            while left < right {
                let whole = w[left..<right].contains { $0.sounds != nil } ? nil : Self.merged(w[left..<right], fill: false)
                if let whole, let s = said(whole, next) {
                    w[left].sounds = s
                    for i in (left + 1)..<max(right, left + 1) { w[i].sounds = "" }
                    after(s, whole)
                    right = left
                    left = 0
                } else if left + 1 < right { left += 1 }
                else {
                    right -= 1
                    if w[right].sounds == nil {
                        if w[right].text.allSatisfy(Self.junk.contains) { w[right].sounds = "" } else { lost = true; break }
                    }
                    left = 0
                }
            }
            if lost {
                let s = guess(Self.merged(w[...], fill: false).text)
                for i in w.indices { w[i].sounds = i == 0 ? s : "" }
            } else { Self.balance(&w) }
            groups[g].t = w
        }
        return groups.map { g in g.t.count == 1 ? (g.t[0].sounds ?? "") + g.t[0].space : { (t: Token) in (t.sounds ?? "") + t.space }(Self.merged(g.t[...], fill: true)) }.joined()
    }

    /// In a joined word, not every part keeps its full stress.
    private static func balance(_ t: inout [Token]) {
        let text = t.dropLast().map { $0.text + $0.space }.joined() + (t.last?.text ?? "")
        let kinds = Set(text.filter { !junk.contains($0) }.map { $0.isLetter ? 0 : $0.isNumber ? 1 : 2 })
        let apart = text.contains(" ") || text.contains("/") || kinds.count > 1
        for i in t.indices {
            if t[i].sounds == nil {
                if i == t.count - 1, let c = t[i].text.unicodeScalars.first, t[i].text.unicodeScalars.count == 1, stops.contains(c) { t[i].sounds = t[i].text }
                else if t[i].text.allSatisfy(junk.contains) { t[i].sounds = "" }
            } else if i > 0 { t[i].before = apart }
        }
        if apart { return }
        var parts = t.indices.compactMap { i -> (main: Bool, weight: Int, i: Int)? in
            guard let s = t[i].sounds, !s.isEmpty else { return nil }
            return (s.contains(main), s.unicodeScalars.reduce(0) { $0 + (diphthongs.contains($1) ? 2 : 1) }, i)
        }
        if parts.count == 2, t[parts[0].i].text.count == 1 { t[parts[1].i].sounds = stressed(t[parts[1].i].sounds ?? "", -0.5); return }
        if parts.count < 2 || parts.filter(\.main).count <= (parts.count + 1) / 2 { return }
        parts.sort { ($0.main ? 1 : 0, $0.weight, $0.i) < ($1.main ? 1 : 0, $1.weight, $1.i) }
        for p in parts.prefix(parts.count / 2) { t[p.i].sounds = stressed(t[p.i].sounds ?? "", -0.5) }
    }

    private func guess(_ w: String) -> String {
        if !guessed.contains(w) { guessed.append(w) }
        return guesser.sounds(of: w) ?? w.compactMap { c in listed(gold, String(c).uppercased()) }.joined(separator: " ")
    }
}

import Foundation

// From a brief's text to words that can be spoken (voice kit R6b, 0.69): the first half of the kit's say.py, step for step, checked against it in VoiceTextTests.
// Every word list comes from Resources/JonasVoice; nothing here knows which voice is speaking.

/// A pattern used the way the kit uses its own.
struct Pattern {
    let rx: NSRegularExpression?
    init(_ p: String, _ o: NSRegularExpression.Options = []) {
        // Every pattern is written here or built from escaped words, so one that can't be read is a mistake in the code, caught by the tests.
        rx = try? NSRegularExpression(pattern: p, options: o)
    }
    /// The found text and its groups; a group that wasn't there is nil.
    struct Found { let groups: [String?]; let range: NSRange; subscript(_ i: Int) -> String { i < groups.count ? groups[i] ?? "" : "" } }

    func all(_ s: String) -> [Found] {
        let n = s as NSString
        return (rx?.matches(in: s, range: NSRange(location: 0, length: n.length)) ?? []).map { m in
            Found(groups: (0..<m.numberOfRanges).map { let r = m.range(at: $0); return r.location == NSNotFound ? nil : n.substring(with: r) }, range: m.range)
        }
    }
    func has(_ s: String) -> Bool { rx?.firstMatch(in: s, range: NSRange(location: 0, length: (s as NSString).length)) != nil }
    func swap(_ s: String, _ by: (Found) -> String) -> String {
        let n = s as NSString
        var out = "", at = 0
        for f in all(s) {
            out += n.substring(with: NSRange(location: at, length: f.range.location - at)) + by(f)
            at = f.range.location + f.range.length
        }
        return out + n.substring(from: at)
    }
    func swap(_ s: String, _ with: String) -> String { swap(s) { _ in with } }
    func split(_ s: String) -> [String] {
        let n = s as NSString
        var out: [String] = [], at = 0
        for f in all(s) { out.append(n.substring(with: NSRange(location: at, length: f.range.location - at))); at = f.range.location + f.range.length }
        out.append(n.substring(from: at))
        return out
    }
    static func escaped(_ s: String) -> String { NSRegularExpression.escapedPattern(for: s) }
}

/// How things are written before they're said, and how some words are said (Resources/JonasVoice/words.json). Lists keep their order: it matters.
struct VoiceWords: Codable, Equatable {
    var twelve: String
    var midnight: String
    var sayAmPm: Bool
    var monthFirst: Bool
    var questionAsStatement: Bool
    var openingPhrases: [String]
    var greetings: [String]
    var badNews: [String]
    var abbreviations: [[String]]
    var symbols: [[String]]
    /// Between slashes: exact sounds. Without: said as if it were spelled this way.
    var words: [String: String]
    var names: [String: String]
}

/// Numbers as British words, the way the kit's num2words says them, without its commas.
enum NumberWords {
    private static let low = ["zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve", "thirteen", "fourteen", "fifteen", "sixteen", "seventeen", "eighteen", "nineteen"]
    private static let tens = ["", "", "twenty", "thirty", "forty", "fifty", "sixty", "seventy", "eighty", "ninety"]
    private static let big: [(Int, String)] = [(1_000_000_000_000_000_000, "quintillion"), (1_000_000_000_000_000, "quadrillion"), (1_000_000_000_000, "trillion"), (1_000_000_000, "billion"), (1_000_000, "million"), (1000, "thousand"), (100, "hundred")]
    private static let ordinals = ["one": "first", "two": "second", "three": "third", "five": "fifth", "eight": "eighth", "nine": "ninth", "twelve": "twelfth"]

    static func cardinal(_ n: Int) -> String {
        if n < 20 { return low[max(0, n)] }
        if n < 100 { return tens[n / 10] + (n % 10 == 0 ? "" : "-" + low[n % 10]) }
        for (size, name) in big where n >= size {
            let rest = n % size
            return cardinal(n / size) + " " + name + (rest == 0 ? "" : rest < 100 ? " and " + cardinal(rest) : " " + cardinal(rest))
        }
        return ""
    }
    static func ordinal(_ n: Int) -> String {
        let all = cardinal(n), cut = all.lastIndex { $0 == " " || $0 == "-" }.map { all.index(after: $0) } ?? all.startIndex
        let last = String(all[cut...])
        let said = ordinals[last] ?? (last.hasSuffix("y") ? last.dropLast() + "ieth" : last + "th")
        return all[..<cut] + said
    }
    static func year(_ n: Int) -> String {
        let high = n / 100, rest = n % 100
        if high == 0 || high % 10 == 0 && rest < 10 || high >= 100 { return cardinal(n) }
        return cardinal(high) + " " + (rest == 0 ? "hundred" : rest < 10 ? "oh-" + low[rest] : cardinal(rest))
    }
}

struct VoiceWriting {
    let w: VoiceWords

    private static let months = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"]
    private static let days = [["Mon", "Monday"], ["Tue", "Tuesday"], ["Tues", "Tuesday"], ["Wed", "Wednesday"], ["Thu", "Thursday"], ["Thurs", "Thursday"], ["Fri", "Friday"], ["Sat", "Saturday"], ["Sun", "Sunday"]]
    /// The last dot of "p.m." stays when it also ends the sentence.
    private static let ampm = #"[ap]m\b|[ap]\.m\b(?:\.(?!\s+[A-Z]|\s*$))?"#
    private static let mon = months.filter { $0 != "May" }.map { "\($0.prefix(3))(?:\($0.dropFirst(3)))?" }.joined(separator: "|") + "|May|Sept"

    /// A number too long to count is said a digit at a time.
    private func num(_ s: String) -> String { Int(s).map(NumberWords.cardinal) ?? digits(s) }
    private func digits(_ s: String) -> String { s.compactMap { $0.wholeNumberValue }.map(NumberWords.cardinal).joined(separator: " ") }
    private func ordinal(_ s: String) -> String { Int(s).map(NumberWords.ordinal) ?? digits(s) }
    private func year(_ s: String) -> String { Int(s).map(NumberWords.year) ?? digits(s) }
    private func figure(_ raw: String) -> String {
        let s = raw.replacingOccurrences(of: ",", with: ""), parts = s.components(separatedBy: ".")
        if parts.count == 2 { return num(parts[0].isEmpty ? "0" : parts[0]) + " point " + digits(parts[1]) }
        return parts.count == 1 ? num(s) : parts.filter { !$0.isEmpty }.map(num).joined(separator: " point ")
    }
    private func clock(_ hour: String, _ minute: String, _ half: String) -> String? {
        guard let h = Int(hour), let m = Int(minute.isEmpty ? "0" : minute), h <= 23, m <= 59 else { return nil }
        let ap = half.lowercased().replacingOccurrences(of: ".", with: "")
        if m == 0, h == 12, ap != "am" { return w.twelve }
        if m == 0, h == 0 || h == 12 && ap == "am" { return w.midnight }
        var s = NumberWords.cardinal(h % 12 == 0 ? 12 : h % 12)
        s += m == 0 ? " o'clock" : m < 10 ? " oh-" + NumberWords.cardinal(m) : (m < 20 || m % 10 == 0 ? "-" : " ") + NumberWords.cardinal(m)
        if !ap.isEmpty, w.sayAmPm { s += ap == "am" ? " in the morning" : h % 12 < 6 ? " in the afternoon" : " in the evening" }
        return s
    }
    private func full(_ s: String) -> String { Self.months.first { $0.hasPrefix(s.prefix(3)) } ?? s }

    /// Built once: the lists it rests on don't change while the app runs.
    private struct Kept {
        let list = Pattern(#"^\s*(?:[-*\u2022]|\d+[.)])\s+(.*?)[.;,]?\s*$"#, .anchorsMatchLines)
        let aside = Pattern(#"\s*\(([^)]*)\)"#)
        let time = Pattern(#"\b(\d{1,2}):(\d\d)(?:\s*(\#(VoiceWriting.ampm)))?"#, .caseInsensitive)
        let hour = Pattern(#"\b(\d{1,2})\s*(\#(VoiceWriting.ampm))"#, .caseInsensitive)
        let date = Pattern(#"\b(\#(VoiceWriting.mon))\.?\s+(\d{1,2})(?:st|nd|rd|th)?(?:,?\s+(\d{4}))?\b"#)
        let slash = Pattern(#"\b(\d{1,2})/(\d{1,2})(?:/\d{2,4})?\b"#)
        let month = Pattern(#"\b(\#(VoiceWriting.mon))\b\.?(?=[\s,.])"#)
        let anyDay = Pattern(#"\b(Mon|Tues?|Wed|Thurs?|Fri)\b"#)
        let day = Pattern(#"\b(\#(VoiceWriting.days.map { $0[0] }.joined(separator: "|")))\b\.?(?=[\s,.])(?!\s*$)"#)
        let andOr = Pattern(#"\band/or\b"#), times = Pattern(#"(\d)x\b"#)
        let money = Pattern(#"([$\u00a3\u20ac])\s?([\d,]*\d(?:\.\d+)?)(?:\s*(k|K|M|million|thousand|billion)\b)?"#)
        let percent = Pattern(#"([\d,.]*\d)\s*%"#), range = Pattern(#"\b(\d+)\s*[-\u2013]\s*(\d+)\b"#), ticket = Pattern(#"\b([A-Z]{2,5})-(\d+)\b"#)
        let nth = Pattern(#"\b(\d+)(st|nd|rd|th)\b"#), version = Pattern(#"\b\d+(?:\.\d+){2,}\b"#), year = Pattern(#"\b(?:19|20)\d\d\b"#), number = Pattern(#"\d[\d,]*(?:\.\d+)?"#)
        let dash = Pattern(#"\s*[\u2014\u2013]\s*|\s+-\s+"#), either = Pattern(#"(\w)\s*/\s*(\w)"#)
        let have = Pattern(#"\b(you|we|they|I)'ve(?=\s+(?:only |just |still |also )?(?:a|an|the|no|some|any|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve|one|several|many|few|another|nothing|plenty|time|until|your|his|her|their|our|enough|more)\b)"#, .caseInsensitive)
        let marks = Pattern(#"[*_`<>\[\]{}|\\^]"#), spaces = Pattern(#"[ \t]+"#), before = Pattern(#"\s+([,.])"#), commas = Pattern(#",\s*,+"#), dots = Pattern(#"[,.]*\."#)
        let paragraph = Pattern(#"\n\s*\n"#), line = Pattern(#"\s*\n\s*"#), end = Pattern(#"(?<=\.)\s+"#), word = Pattern(#"\w"#)
    }
    private static let k = Kept()

    /// A brief as the app keeps it, made ready for `clean`: no Markdown, and a line that just stops gets its full stop, so two lines are never said as one.
    static func plain(_ brief: String) -> String {
        let edges = CharacterSet(charactersIn: " \t#"), closers: Set<Character> = ["\"", "'", "\u{2019}", "\u{201d}", ")", "*", "_", "`"], stops: Set<Character> = [".", "!", "?", ":", ";", ",", "\u{2026}"]
        var out: [String] = []
        for line in brief.replacingOccurrences(of: "\r", with: "").components(separatedBy: "\n") {
            let t = line.trimmingCharacters(in: edges).replacingOccurrences(of: "**", with: "")
            guard let last = t.last(where: { !closers.contains($0) }) else { out.append(""); continue }
            out.append(stops.contains(last) ? t : t + ".")
        }
        return out.joined(separator: "\n")
    }

    func clean(_ raw: String) -> String {
        let k = Self.k
        var t = raw
        for (a, b) in [("\u{2019}", "'"), ("\u{2018}", "'"), ("\u{201c}", ""), ("\u{201d}", ""), ("\"", ""), ("\r", "")] { t = t.replacingOccurrences(of: a, with: b) }
        t = k.list.swap(t) { $0[1] + "." } // list lines become sentences
        t = k.aside.swap(t) { ", \($0[1])," }
        t = k.time.swap(t) { clock($0[1], $0[2], $0[3]) ?? $0[0] }
        t = k.hour.swap(t) { clock($0[1], "0", $0[2]) ?? $0[0] }
        t = k.date.swap(t) { full($0[1]) + " " + ordinal($0[2]) + ($0[3].isEmpty ? "" : ", " + year($0[3])) }
        t = k.slash.swap(t) { m in
            guard let a = Int(m[1]), let b = Int(m[2]) else { return m[0] }
            let (month, day) = w.monthFirst ? (a, b) : (b, a)
            return (1...12).contains(month) && (1...31).contains(day) ? Self.months[month - 1] + " " + NumberWords.ordinal(day) : m[0]
        }
        t = k.month.swap(t) { full($0[1]) }
        if k.anyDay.has(t) { t = k.day.swap(t) { m in Self.days.first { $0[0] == m[1] }?[1] ?? m[0] } }
        t = k.andOr.swap(t, "or")
        t = k.times.swap(t) { $0[1] + " times" }
        for a in w.abbreviations.enumerated().sorted(by: { ($1.element[0].count, $0.offset) < ($0.element[0].count, $1.offset) }).map(\.element) {
            t = Pattern(#"(?<![\w])"# + Pattern.escaped(a[0]) + #"(?![\w])"#).swap(t, a[1])
        }
        let sizes = ["k": " thousand", "K": " thousand", "M": " million"], coins = ["$": " dollars", "\u{a3}": " pounds", "\u{20ac}": " euros"]
        t = k.money.swap(t) { figure($0[2]) + ($0[3].isEmpty ? "" : sizes[$0[3]] ?? " " + $0[3]) + (coins[$0[1]] ?? "") }
        t = k.percent.swap(t) { figure($0[1]) + " percent" }
        t = k.range.swap(t) { num($0[1]) + " to " + num($0[2]) }
        t = k.ticket.swap(t) { m in
            let d = Array(m[2])
            return m[1] + " " + (d.count == 3 && d[1] != "0" ? num(String(d[0])) + " " + num(String(d[1...])) : num(m[2]))
        }
        for s in w.symbols { t = t.replacingOccurrences(of: s[0], with: " \(s[1]) ") }
        t = k.nth.swap(t) { ordinal($0[1]) }
        t = k.version.swap(t) { $0[0].components(separatedBy: ".").map(num).joined(separator: " point ") }
        t = k.year.swap(t) { year($0[0]) }
        t = k.number.swap(t) { m in
            var s = m[0]
            while s.hasSuffix(",") { s.removeLast() }
            return figure(s) + (m[0].hasSuffix(",") ? "," : "")
        }
        t = k.dash.swap(t, ", ")
        t = k.either.swap(t) { $0[1] + " or " + $0[2] }
        for (a, b) in [("!", "."), (";", "."), (":", ","), ("\u{2026}", ".")] { t = t.replacingOccurrences(of: a, with: b) }
        if w.questionAsStatement { t = t.replacingOccurrences(of: "?", with: ".") }
        // "you've three meetings" is said "you have three meetings"; "you've finished" stays
        t = k.have.swap(t) { $0[1] + " have" }
        let who = #"(?:you|there|it|we|they|he|she|I|the|a|an|your|nothing|nobody|no|everything|one|two|three|this|that|(?-i:[A-Z][a-z]+))\b"#
        for p in w.openingPhrases {
            t = Pattern(#"(^|[.]\s+|\n\s*)("# + Pattern.escaped(p) + #")\s+(?="# + who + #")(?!\S+(?:\s+\S+){0,2},)"#, .caseInsensitive).swap(t) { "\($0[1])\($0[2]), " }
        }
        t = k.marks.swap(t, "")
        t = k.spaces.swap(t, " ")
        t = k.before.swap(t) { $0[1] }
        t = k.commas.swap(t, ",")
        t = k.dots.swap(t, ".")
        return k.paragraph.split(t).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }.joined(separator: "\n\n")
    }

    func sentences(_ paragraph: String) -> [String] {
        let k = Self.k
        return k.end.split(k.line.swap(paragraph, " ")).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter(k.word.has).map { s in
            guard !s.hasSuffix(".") else { return s }
            var x = s
            while x.hasSuffix(",") { x.removeLast() }
            return x + "."
        }
    }
}

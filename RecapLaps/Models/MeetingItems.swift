import Foundation

// Note this (0.53, drawing 42, approved 2026-12-29): the items a meeting goes through (a change board's requests, a standup's tickets), which one is being
// talked about, and the note written for each. Worked out on the device; only writing a note goes to the AI.

/// One item on a meeting's agenda. Kept with the meeting (`Meeting.items`).
struct MeetingItem: Codable, Identifiable, Equatable {
    var id = UUID()
    /// "CR-12", when it has one.
    var number: String? = nil
    var title: String = ""
    /// When it was talked about.
    var talked: [Talk]? = nil
    var note: ItemNote? = nil

    /// A stretch of the meeting: its times, and where it starts and ends in the words heard.
    struct Talk: Codable, Equatable {
        var from: Date
        var lap: Int
        var piece: Int
        var to: Date? = nil
        var toLap: Int? = nil
        var toPiece: Int? = nil
    }

    var name: String { [number ?? "", title].filter { !$0.isEmpty }.joined(separator: ", ") }
    var short: String { number ?? title }
    /// Minutes it was talked about; nil when it never came up.
    func minutes(until end: Date) -> Int? {
        guard let t = talked, !t.isEmpty else { return nil }
        return max(1, Int((t.reduce(0) { $0 + max(0, ($1.to ?? end).timeIntervalSince($1.from)) } / 60).rounded()))
    }
}

/// The note for one item: what was decided first, then a few short lines, ready to paste into its ticket.
struct ItemNote: Codable, Equatable {
    var decision: String
    var lines: [String] = []
    /// What the note needs and nobody said, as a question.
    var missing: String? = nil
    /// It needed a decision and none was heard.
    var undecided: Bool? = nil
    /// Words that were said, when they're in the transcript, and who said them.
    var heard: String? = nil
    var who: String? = nil
    var at: Date = Date()
    /// The user tapped Keep it.
    var kept: Bool? = nil

    var isUndecided: Bool { undecided == true }

    /// "Change board, Dec 29", the decision, then the lines.
    func text(_ meeting: String, _ day: Date) -> String {
        ([Self.stamp(meeting, day), decision] + lines.map { "- " + $0 }).joined(separator: "\n")
    }
    static func stamp(_ meeting: String, _ day: Date) -> String { "\(meeting), \(day.formatted(.dateTime.month(.abbreviated).day()))" }
}

extension Meeting {
    /// What the meeting is on now.
    var currentItem: MeetingItem? { (items ?? []).first { $0.talked?.last.map { $0.to == nil } ?? false } }

    /// Every item with its note, ready to paste or email. Those without one are listed at the end.
    var itemNotesText: String {
        let list = items ?? []
        let written = list.compactMap { i in i.note.map { "\(i.name)\n\($0.text(title, startedAt))" } }
        let none = list.filter { $0.note == nil }.map(\.name)
        return (written + (none.isEmpty ? [] : ["No note: " + none.joined(separator: "; ")])).joined(separator: "\n\n")
    }

    /// The words heard while an item was talked about. `now`: what's been heard since the last lap closed.
    func words(about item: MeetingItem, now: [String] = []) -> [String] {
        var all = laps.sorted { $0.number < $1.number }.map { ($0.number, $0.threadPieces) }
        if !now.isEmpty { all.append(((all.last?.0 ?? 0) + 1, now)) }
        return (item.talked ?? []).flatMap { t in
            all.flatMap { n, pieces -> [String] in
                guard n >= t.lap, n <= (t.toLap ?? .max) else { return [] }
                let a = n == t.lap ? min(t.piece, pieces.count) : 0
                let b = n == t.toLap ? min(t.toPiece ?? pieces.count, pieces.count) : pieces.count
                return a < b ? Array(pieces[a..<b]) : []
            }
        }
    }
}

/// An agenda from words: the invite, something pasted, or what the AI read in a photo.
enum AgendaText {
    static let most = 40

    /// Lines with a number ("CR-12 Move the database") win; else a list's lines; else each short line.
    static func items(_ raw: String) -> [MeetingItem] {
        let lines = GivenPrompt.noAddresses(raw).components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        let numbered = lines.filter { number(in: $0) != nil }
        let listed = lines.filter { $0.range(of: bullet, options: .regularExpression) != nil }
        let use = !numbered.isEmpty ? numbered : listed.count > 1 ? listed : lines.filter { $0.count <= 100 }
        var out: [MeetingItem] = []
        for l in use where out.count < most {
            guard let i = item(l), !out.contains(where: { same($0, i) }) else { continue }
            out.append(i)
        }
        return out
    }

    /// From a calendar invite: only when it lists at least two numbers, so its ordinary words aren't taken for an agenda.
    static func fromInvite(_ agenda: String?) -> [MeetingItem] {
        let found = items(agenda ?? "").filter { $0.number != nil }
        return found.count > 1 ? found : []
    }

    static func item(_ line: String) -> MeetingItem? {
        var s = line.replacingOccurrences(of: bullet, with: "", options: .regularExpression)
        var num: String?
        if let r = number(in: s) {
            num = s[r].uppercased().replacingOccurrences(of: #"\s+"#, with: "-", options: .regularExpression)
            // Words before the number stay in front: "Vote on CR-12 move the database".
            let before = s[..<r.lowerBound].trimmingCharacters(in: edges), after = s[r.upperBound...].trimmingCharacters(in: edges)
            s = [before, after].filter { !$0.isEmpty }.joined(separator: " ")
        }
        s = String(s.trimmingCharacters(in: edges).prefix(120))
        return num == nil && s.isEmpty ? nil : MeetingItem(number: num, title: s)
    }

    private static let bullet = #"^\s*([-*\u{2022}\u{25E6}\u{2013}]|\(?\d{1,2}[.)])\s+"#
    private static let edges = CharacterSet(charactersIn: " \t:;,.|-\u{2013}\u{2014}[]()#")
    /// Letters, a dash and digits, or capitals and digits: "CR-12", "CR 12", "CHG0012". Not "Dec 29" or "Phase 2".
    private static func number(in s: String) -> Range<String.Index>? {
        s.range(of: #"\b[A-Za-z][A-Za-z0-9]{1,9}-\d{1,7}\b"#, options: .regularExpression)
            ?? s.range(of: #"\b(?!FY|PI|IL|Q[1-4]\b|SP|ID\b|AM\b|PM\b)[A-Z]{2,8} ?\d{1,8}\b"#, options: .regularExpression)
    }

    static func same(_ a: MeetingItem, _ b: MeetingItem) -> Bool {
        if let x = a.number, let y = b.number { return x.lowercased() == y.lowercased() }
        return !a.title.isEmpty && MeetingLibrary.key(a.title) == MeetingLibrary.key(b.title)
    }

    /// A changed list over the one there: an item that stays keeps its note and times, and one with a note or talk is never dropped.
    static func merged(_ new: [MeetingItem], over old: [MeetingItem]) -> [MeetingItem] {
        var out = new.map { n -> MeetingItem in
            guard let was = old.first(where: { $0.id == n.id }) ?? old.first(where: { same($0, n) }) else { return n }
            var i = was
            i.number = n.number
            i.title = n.title
            return i
        }
        out += old.filter { o in (o.note != nil || o.talked != nil) && !out.contains { $0.id == o.id } }
        return out
    }
}

/// Which item the talk is on: by the number said ("CR 12", "change request twelve") or most of its title's words.
struct AgendaFollow {
    /// A number mentioned once in passing; said again soon, it's the one.
    private var hint: (id: UUID, at: Date)?

    /// The item the meeting just turned to, or nil when nothing changed. A list being read out, or a passing mention, changes nothing.
    mutating func turn(to fresh: String, before: String = "", items: [MeetingItem], current: UUID?, now: Date = Date()) -> UUID? {
        guard !items.isEmpty, !fresh.isEmpty else { return nil }
        let said = Self.digits(fresh), window = Self.digits(before + " " + fresh)
        let hits = items.enumerated().compactMap { n, i -> (id: UUID, number: Bool, words: Double, count: Int)? in
            // The fresh words must be what brings it up; the ones before only help.
            let num = Self.saysNumber(i, at: n + 1, in: window) && (Self.saysNumber(i, at: n + 1, in: said) || !Self.saysNumber(i, at: n + 1, in: Self.digits(before)))
            let want = GapMatch.words(i.title)
            let got = want.intersection(GapMatch.words(window)).count, new = want.intersection(GapMatch.words(said)).count
            let share = want.isEmpty || new == 0 ? 0 : Double(got) / Double(want.count)
            return num || (share >= 0.75 && got >= 2) ? (i.id, num, share, got) : nil
        }.filter { $0.id != current }
        guard hits.count == 1, let h = hits.first else { return nil }
        let turning = window.range(of: Self.turns, options: .regularExpression) != nil
        let again = hint.map { $0.id == h.id && now.timeIntervalSince($0.at) < 90 } ?? false
        if current == nil || turning || again || (h.number && h.words > 0) || (h.words >= 0.75 && h.count >= 3) {
            hint = nil
            return h.id
        }
        hint = (h.id, now)
        return nil
    }

    private static let turns = #"\b(next|move on|moving on|on to|onto|let'?s (go|talk|look|start|do)|up is|turn(ing)? to|start(ing)? with|now for|moving to|move to)\b"#

    static func saysNumber(_ i: MeetingItem, at place: Int, in text: String) -> Bool {
        func has(_ p: String) -> Bool { text.range(of: p, options: .regularExpression) != nil }
        guard let n = i.number?.lowercased() else { return has(#"\b(item|number) "# + "\(place)" + #"\b"#) }
        let digits = String(n.reversed().prefix { $0.isNumber }.reversed())
        guard !digits.isEmpty else { return has(#"\b"# + NSRegularExpression.escapedPattern(for: n) + #"\b"#) }
        let bare = String(digits.drop { $0 == "0" })
        let letters = n.dropLast(digits.count).filter(\.isLetter).map { NSRegularExpression.escapedPattern(for: String($0)) }.joined(separator: #"[\s.]*"#)
        let end = "0*\(bare)(?![0-9])"
        return (!letters.isEmpty && has(#"(?<![a-z0-9])"# + letters + #"[\s.-]*"# + end)) || has(#"\b(ticket|request|change|number|story|issue|task)\s+"# + end)
            || (bare.count > 2 && has("(?<![0-9])" + end))
    }

    /// Lowercase, with spoken numbers as digits: "change request forty one" is "change request 41".
    static func digits(_ s: String) -> String {
        let words = s.lowercased().replacingOccurrences(of: #"(?<=[a-z])-(?=[a-z])"#, with: " ", options: .regularExpression).split(separator: " ", omittingEmptySubsequences: true).map(String.init)
        var out: [String] = []
        var i = 0
        while i < words.count {
            let w = words[i].trimmingCharacters(in: .punctuationCharacters)
            if let t = tens[w] {
                if i + 1 < words.count, let o = ones[words[i + 1].trimmingCharacters(in: .punctuationCharacters)], o < 10 { out.append("\(t + o)"); i += 2; continue }
                out.append("\(t)")
            } else if let o = ones[w] { out.append("\(o)") } else { out.append(words[i]) }
            i += 1
        }
        return out.joined(separator: " ")
    }
    private static let ones: [String: Int] = Dictionary(uniqueKeysWithValues: ["one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve",
        "thirteen", "fourteen", "fifteen", "sixteen", "seventeen", "eighteen", "nineteen"].enumerated().map { ($1, $0 + 1) })
    private static let tens: [String: Int] = ["twenty": 20, "thirty": 30, "forty": 40, "fifty": 50, "sixty": 60, "seventy": 70, "eighty": 80, "ninety": 90]

    /// A number not on the list, said the way the list's are ("CR 19" beside CR-12). Nil otherwise.
    static func newNumber(in fresh: String, items: [MeetingItem]) -> String? {
        let text = digits(fresh)
        for p in Set(items.compactMap { $0.number.flatMap { n in n.lastIndex(of: "-").map { String(n[..<$0]) } } }) where p.allSatisfy(\.isLetter) {
            let letters = p.lowercased().map(String.init).joined(separator: #"[\s.]*"#)
            guard let r = text.range(of: #"(?<![a-z0-9])"# + letters + #"[\s.-]*\d{1,7}(?![0-9])"#, options: .regularExpression) else { continue }
            let n = p + "-" + String(text[r].reversed().prefix { $0.isNumber }.reversed())
            if !items.contains(where: { $0.number?.lowercased() == n.lowercased() }) { return n }
        }
        return nil
    }
}

extension Array where Element == MeetingItem {
    /// The meeting is on this item from here. The one before closes.
    mutating func start(_ id: UUID, at now: Date, lap: Int, piece: Int) {
        close(at: now, lap: lap, piece: piece, except: id)
        guard let i = firstIndex(where: { $0.id == id }), self[i].talked?.last.map({ $0.to != nil }) ?? true else { return }
        self[i].talked = (self[i].talked ?? []) + [.init(from: now, lap: lap, piece: piece)]
    }

    mutating func close(at now: Date, lap: Int, piece: Int, except: UUID? = nil) {
        for i in indices where self[i].id != except {
            guard let last = self[i].talked?.last, last.to == nil, let n = self[i].talked?.count else { continue }
            self[i].talked?[n - 1].to = now
            self[i].talked?[n - 1].toLap = lap
            self[i].talked?[n - 1].toPiece = piece
        }
    }

    /// He had the wrong item: its note and its latest talk belong to another.
    mutating func move(_ from: UUID, to: UUID) {
        guard from != to, let a = firstIndex(where: { $0.id == from }), let b = firstIndex(where: { $0.id == to }) else { return }
        if let n = self[a].note { self[b].note = n; self[a].note = nil }
        if let t = self[a].talked?.popLast() { self[b].talked = (self[b].talked ?? []) + [t] }
        if self[a].talked?.isEmpty == true { self[a].talked = nil }
    }
}

/// Agendas given before a meeting starts, on this device, until it does. Read by the meeting's own time and name.
enum Agendas {
    private static let key = "agendasAhead"
    private static func all() -> [String: Data] { (UserDefaults.standard.dictionary(forKey: key) as? [String: Data]) ?? [:] }
    static func items(_ id: String) -> [MeetingItem] { all()[id].flatMap { try? JSONDecoder().decode([MeetingItem].self, from: $0) } ?? [] }
    /// The one for a meeting by this name around now: the calendar's start isn't when recording began.
    static func near(_ title: String, now: Date = Date()) -> [MeetingItem] {
        let k = MeetingLibrary.key(title) + "|"
        let ids = all().keys.filter { $0.hasPrefix(k) }.compactMap { id in Double(id.dropFirst(k.count)).map { (id, abs($0 - now.timeIntervalSince1970)) } }
        return ids.filter { $0.1 < 3600 }.min { $0.1 < $1.1 }.map { items($0.0) } ?? []
    }
    static func set(_ items: [MeetingItem], _ id: String, now: Date = Date()) {
        // Yesterday's are done with.
        var kept = all().filter { k, _ in (k.split(separator: "|").last.flatMap { Double($0) } ?? 0) > now.timeIntervalSince1970 - 86_400 }
        kept[id] = items.isEmpty ? nil : try? JSONEncoder().encode(items)
        UserDefaults.standard.set(kept, forKey: key)
    }
}

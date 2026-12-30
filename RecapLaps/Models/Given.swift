import Foundation

/// Something the user gave Jonas to read like a meeting (0.52): an email, a photo, a file or pasted words. It's kept as a record beside the meetings
/// (`Meeting.given`), so its summary, changes, sources and Undo work the way a meeting's do. An older version shows it as a meeting.
struct Given: Codable, Equatable {
    enum Kind: String, Codable {
        case email, photo, file, words
        /// A kind a later version adds is read as words instead of failing the record.
        init(from d: Decoder) throws { self = Kind(rawValue: (try? d.singleValueContainer().decode(String.self)) ?? "") ?? .words }

        var symbol: String { switch self { case .email: return "envelope"; case .photo: return "photo"; case .file: return "doc"; case .words: return "text.alignleft" } }
        var word: String { switch self { case .email: return "email"; case .photo: return "photo"; case .file: return "file"; case .words: return "note" } }
    }

    /// A word that couldn't be read. It stands in the text as [?1], [?2] until the user says what it is.
    struct Unsure: Codable, Equatable, Identifiable {
        var id: Int
        var near: String
        var guesses: [String]
        var mark: String { "[?\(id)]" }
    }

    var kind: Kind
    /// Who sent or wrote it, when it says.
    var from: String?
    /// What the user added when giving it.
    var note: String?
    var unsure: [Unsure]?
    /// The user said it in their own words; there's no original (0.62). Optional; older files load.
    var told: Bool? = nil
    /// The action or line on a project's page it goes with (0.62). Optional; older files load.
    var about: About? = nil
    struct About: Codable, Equatable { var id: UUID; var title: String; var project: String? }

    /// Not read yet: the words are still to come from a picture or a file, or the AI hasn't seen it.
    var waiting: Bool?

    var isWaiting: Bool { waiting == true }
    var asks: [Unsure] { unsure ?? [] }

    /// "Email from Ravi", "Call": something told, by how it came.
    static func logged(_ how: String?, from: String?) -> String {
        let what = how == "email" ? "Email" : how == "call" ? "Call" : how == "chat" ? "Chat" : "Conversation"
        return from.map { "\(what) \(how == "email" ? "from" : "with") \(MeetingBrief.first($0))" } ?? what
    }

    /// "Ravi’s email", "Whiteboard photo": a short name from what it says.
    static func title(kind: Kind, from: String?, named: String?) -> String {
        if kind == .email, let f = from.map(MeetingBrief.first), !f.isEmpty { return f + (f.hasSuffix("s") ? "\u{2019} email" : "\u{2019}s email") }
        if let n = named?.trimmingCharacters(in: .whitespacesAndNewlines), !n.isEmpty { return String(n.prefix(60)) }
        switch kind { case .email: return "An email"; case .photo: return "A photo"; case .file: return "A file"; case .words: return "A note" }
    }

    /// Puts the user's word where the mark stood. Nil leaves "(can't be read)".
    static func settle(_ text: String, _ u: Unsure, as word: String?) -> String {
        text.replacingOccurrences(of: u.mark, with: word.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.flatMap { $0.isEmpty ? nil : $0 } ?? "(can't be read)")
    }
}

/// One thing that happened to an item: something given or told, or where it was heard.
struct Happened: Identifiable, Equatable { var id: String; var title: String; var under: String; var at: Date; var meeting: UUID? }

/// What it seems to go with (0.62): an open action sharing the most words, and more so when the writer has it.
enum GoesWith {
    static func best(_ text: String, from: String?, among list: [(id: UUID, text: String, owner: String?)], most: Int = 3) -> [UUID] {
        let words = GapMatch.words(text), sender = from.map(KnowHow.plain) ?? ""
        return list.compactMap { a -> (UUID, Double)? in
            let mine = GapMatch.words(a.text)
            guard !mine.isEmpty else { return nil }
            let shared = mine.intersection(words).count
            let share = Double(shared) / Double(mine.count), has = !sender.isEmpty && KnowHow.plain(a.owner ?? "") == sender
            // Two words in common and a third of them all, or one when it's theirs.
            guard shared > 1 && share >= 0.34 || has && shared > 0 else { return nil }
            return (a.id, share + (has ? 0.5 : 0))
        }
        .sorted { $0.1 > $1.1 }.prefix(most).map(\.0)
    }
}

/// What's about to be given, before the user taps Read it. Nothing is saved or sent until then.
struct GiveDraft: Identifiable, Equatable {
    struct File: Equatable { var name: String; var kind: MeetingFile.Kind; var data: Data }
    let id = UUID()
    var text = ""
    var photos: [Data] = []
    var files: [File] = []
    var email: EmailText?
    var project: String?
    /// The item it goes with, when it's about one (0.62).
    var about: Given.About?
    var note = ""
    /// What to tell the user when only part of it is read.
    var cut: String?

    var isEmpty: Bool { text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && photos.isEmpty && files.isEmpty }
    var kind: Given.Kind { email != nil ? .email : !photos.isEmpty ? .photo : !files.isEmpty ? .file : .words }

    /// What it is, in one line under the title.
    var line: String {
        switch kind {
        case .email: return "Email" + (email?.from.map { " from \($0)" } ?? "")
        case .photo: return photos.count == 1 ? "A photo" : "\(photos.count) photos"
        case .file: return files.first?.name ?? "A file"
        case .words: return "\(text.split(whereSeparator: \.isWhitespace).count) words"
        }
    }

    static let longest = 60_000

    /// Pasted words: an email when they start the way a copied one does.
    static func words(_ s: String) -> GiveDraft {
        var d = GiveDraft()
        d.email = EmailText.pasted(s)
        d.text = String((d.email?.body ?? s).trimmingCharacters(in: .whitespacesAndNewlines).prefix(longest))
        return d
    }

    /// The project it seems to be about: named in it, or nil. The user sees it before anything is sent.
    func likely(_ names: [(project: String, also: [String])]) -> String? {
        let hay = [email?.subject, files.first?.name, text].compactMap { $0 }.joined(separator: "\n")
        let counts = names.map { n -> (String, Int) in
            (n.project, ([n.project] + n.also).filter { $0.count > 2 }.reduce(0) { sum, x in
                let p = "(?i)(?<![a-z0-9])" + NSRegularExpression.escapedPattern(for: x) + "(?![a-z0-9])"
                return sum + ((try? NSRegularExpression(pattern: p))?.numberOfMatches(in: hay, range: NSRange(hay.startIndex..., in: hay)) ?? 0)
            })
        }.filter { $0.1 > 0 }.sorted { $0.1 > $1.1 }
        guard let best = counts.first, counts.count == 1 || best.1 > counts[1].1 else { return nil }
        return best.0
    }
}

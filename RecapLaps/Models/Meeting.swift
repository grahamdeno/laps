import Foundation

/// One stretch of the meeting, from one tap of Lap to the next.
struct Lap: Codable, Identifiable, Equatable {
    var id: UUID
    /// 1-based, in the order the laps were taken.
    var number: Int
    var startedAt: Date
    var endedAt: Date
    /// What the speech recognizer heard during this lap.
    var transcript: String
    /// Claude's plain-language brief, once it arrives.
    var brief: String?
    /// Why the brief is missing, when it failed.
    var briefError: String?
    /// Who was talking, when the user tagged it (names from the people list). From 0.1.3.
    var speakers: [String]?
    /// The lap's transcript in the phrases it was heard in, for the thread view. From 0.1.3.
    var pieces: [String]?
    /// Notes the user typed during this lap. Claude reads them as context. From 0.1.3.
    var notes: [String]?
    /// The structured brief (Understand and Catch up). From 0.1.4; `brief` keeps a plain-text copy.
    var briefData: BriefData?
    /// Photos the user took during this lap. They go with this lap's brief. From 0.4.
    var photos: [MeetingPhoto]?
    /// Who said each of `pieces`, in the same order: a name, "You", "Voice 2", or empty when it isn't clear. From 0.14.
    var said: [String]? = nil
}

/// A question the user asked Claude during a meeting, answered from the meeting so far (and, if chosen, past
/// meetings on the same topics). The answer uses the brief's shape: `what` is the answer. From 0.4.
struct LiveAsk: Codable, Identifiable, Equatable {
    var id: UUID
    var askedAt: Date
    var question: String
    var answer: BriefData?
    var error: String?
    /// Titles of the past meetings that went with the question.
    var pastTitles: [String]?
    /// The earlier question this one follows up, so the answer reads the discussion so far (0.8.5).
    var followUpOf: UUID? = nil
    /// Changes to the user's records this answer proposed, and what became of each (0.9.6).
    var changes: [ChatChange]? = nil
}

/// A PDF or text file added during a meeting (0.9.2). The file is kept beside the meetings (synced with them when
/// sync is on, `FileStore`), goes to Claude with the next brief, and can be asked about.
struct MeetingFile: Codable, Identifiable, Equatable {
    /// A kind a later version adds reads as `.other` instead of failing the whole meeting (data review 0.9.2 #6).
    enum Kind: String, Codable {
        case pdf, text, other
        init(from decoder: Decoder) throws {
            self = Kind(rawValue: (try? decoder.singleValueContainer().decode(String.self)) ?? "") ?? .other
        }
    }
    var id: UUID
    var name: String
    var kind: Kind
    var addedAt: Date
    /// Claude has had it with a brief.
    var seen: Bool?
    /// The kept file's extension, stored so a later kind still finds its file.
    var fileExt: String? = nil
    var ext: String { fileExt ?? (kind == .pdf ? "pdf" : kind == .text ? "txt" : "bin") }
}

/// A photo taken during a meeting (a whiteboard, a slide, a sprint board). The image file stays on the device
/// that took it; the name and description Claude gives it sync with the meeting. From 0.4.
struct MeetingPhoto: Codable, Identifiable, Equatable {
    var id: UUID
    /// 1-based within the meeting: "Photo 2".
    var number: Int
    var takenAt: Date
    /// Two to four words from Claude, once it has seen the photo.
    var name: String?
    /// What it shows that matters, from Claude.
    var about: String?
    var topic: String?

    var label: String { name.map { "Photo \(number) (\($0))" } ?? "Photo \(number)" }
}

/// A brief that covers several laps together (Re-brief).
struct Rebrief: Codable, Identifiable, Equatable {
    var id: UUID
    var createdAt: Date
    var fromLap: Int
    var toLap: Int
    var text: String?
    var error: String?
    /// The structured brief. From 0.1.4.
    var briefData: BriefData?
    /// What the user asked for, such as "Last 5 min" or "Whole meeting". From 0.1.4.
    var scopeLabel: String?

    var label: String {
        if let scopeLabel { return scopeLabel }
        return fromLap == toLap ? "Lap \(fromLap) again" : "Laps \(fromLap) to \(toLap)"
    }
}

/// A brief in two modes, written by Claude in one call so switching modes is instant.
struct BriefData: Codable, Equatable {
    struct Fact: Codable, Equatable { var label: String; var value: String }
    struct Term: Codable, Equatable { var term: String; var meaning: String }

    // Understand: what the topic is, where it stands, how the reader can add value.
    var what: String
    var stands: String
    var value: [String]
    var terms: [Term]
    /// Only when someone asked the reader, by name or role, to do something.
    var askedOfYou: String?

    // Catch up: what happened.
    var headline: String
    var facts: [Fact]
    var why: String
    var worthAsking: String?

    // From 0.4, all optional so older briefs load.
    /// One to three short topic names, reused across the meeting when the subject is the same.
    var topics: [String]? = nil
    /// Questions the reader could ask now.
    var questions: [String]? = nil
    /// Earlier questions this part answered (copied from the open list).
    var answered: [String]? = nil
    /// The earlier topic this part returns to, when it does.
    var backTo: String? = nil
    /// For a "now" brief after a long gap: what the reader missed since the last brief (0.6).
    var away: String? = nil
    /// What Claude saw in photos it was shown for the first time.
    var photos: [PhotoNote]? = nil

    struct PhotoNote: Codable, Equatable { var number: Int; var name: String; var about: String; var topic: String? }

    /// Plain text for search, sharing and older screens.
    var plainText: String {
        var out = "What this is: \(what)\nWhere it stands: \(stands)"
        if !value.isEmpty { out += "\nHow you can add value:\n" + value.map { "- \($0)" }.joined(separator: "\n") }
        if let askedOfYou { out += "\nAsked of you: \(askedOfYou)" }
        if !terms.isEmpty { out += "\nTerms: " + terms.map { "\($0.term): \($0.meaning)" }.joined(separator: "; ") }
        return out
    }
}

struct Meeting: Codable, Identifiable, Equatable {
    static let currentSchema = 1

    var schemaVersion: Int
    var id: UUID
    var title: String
    var startedAt: Date
    var endedAt: Date?
    var laps: [Lap]
    var rebriefs: [Rebrief]
    /// Short plain-language summary, written by Claude after the meeting ends.
    /// Later meetings use it as background.
    var summary: String?
    /// Hidden from the main list but kept as background and in search. From 0.1.3.
    var archived: Bool?
    /// When the user deleted it. Kept in Recently Deleted for 30 days, then removed. From 0.1.3.
    var deletedAt: Date?
    /// Action items Claude found when writing the summary. From 0.1.3.
    var actions: [ActionItem]?
    /// Decisions, open questions, risks and projects. From 0.3.
    var record: MeetingRecord?
    /// Summaries as they were before being written again, newest last, at most 5. From 0.8.3.
    var earlierSummaries: [SummaryVersion]?
    /// Names on the calendar invite. Kept in full on the device and in Drive exports; go to the AI only as first name
    /// and last initial, and only with the Settings switch on (0.9.5). From 0.3.
    var attendees: [String]?
    /// The calendar invite's description, already without links, phone numbers and meeting IDs. From 0.9.5.
    var agenda: String?
    /// Suggested questions the user marked as asked. From 0.4.
    var askedQuestions: [String]?
    /// Questions the user asked Claude while recording, with the answers. From 0.4.
    var liveAsks: [LiveAsk]?
    /// The project this meeting is about, chosen by the user or accepted from a suggestion. From 0.9.2.
    var project: String?
    /// Earlier open questions and actions answered in this meeting (by a brief or a tap). From 0.9.2.
    var answeredOpen: [String]?
    /// "How you can add value" lines the user saved to raise later. From 0.9.2.
    var savedForLater: [String]?
    /// PDFs and text files the user added during the meeting (photos stay in `Lap.photos`). From 0.9.2.
    var files: [MeetingFile]?
    /// The voices heard, for naming them (Voices.swift). From 0.14.
    var voices: [MeetingVoice]? = nil
    /// Another recorder it was brought in from ("Plaud"). From 0.30.
    var cameFrom: String? = nil
    /// Not a meeting: it only holds one action the user added by themselves, on no project (0.33). One file for each, so two devices adding
    /// at the same time never write over each other. Left out of every list of meetings; an older version shows it as a meeting with that one action.
    var own: Bool? = nil
    /// Not a meeting: an email, photo, file or words the user gave Jonas to read like one (0.52). Optional; older files load.
    var given: Given? = nil
    /// The items on its agenda, when each was talked about, and the note written for it (0.53). Optional; older files load.
    var items: [MeetingItem]? = nil
    /// What kind each decision in the record is, who and why, and what replaced it (0.55, approved 2026-12-29). Optional; older files load.
    var decided: [DecisionNote]? = nil
    /// What the user wrapped up with, and what changed after (0.66). Optional; older files load.
    var wrap: WrapUp? = nil

    /// What was decided and still stands: one the user said is no longer true is kept with the settled lines, and the record keeps its words (0.36).
    var standingDecisions: [String] {
        guard let all = record?.decisions else { return [] }
        // One a later decision replaced, or that isn't one, doesn't stand either (0.55).
        let gone = Set((answeredOpen ?? []).map(MeetingLibrary.key) + (decided ?? []).filter { $0.replacedBy != nil || $0.kind == .not }.map(\.key))
        guard !gone.isEmpty else { return all }
        return all.filter { !gone.contains(MeetingLibrary.key($0)) }
    }
    var isOwn: Bool { own == true }
    var isArchived: Bool { archived ?? false }
    var isDeleted: Bool { deletedAt != nil }

    static func new(startedAt: Date = Date()) -> Meeting {
        Meeting(schemaVersion: currentSchema,
                id: UUID(),
                title: defaultTitle(for: startedAt),
                startedAt: startedAt,
                endedAt: nil,
                laps: [],
                rebriefs: [],
                summary: nil)
    }

    /// Holds one action of the user's own.
    static func holding(_ a: ActionItem, at: Date = Date()) -> Meeting {
        var m = new(startedAt: at)
        m.title = "Added by you"
        m.endedAt = at
        m.actions = [a]
        m.own = true
        return m
    }

    static func defaultTitle(for date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "MMM d, h:mm a"
        return "Meeting, \(f.string(from: date))"
    }

    var allTranscript: String {
        laps.map(\.transcript).joined(separator: "\n")
    }
}

/// Something someone agreed to do, found in the meeting summary.
struct ActionItem: Codable, Identifiable, Equatable {
    var id: UUID
    var text: String
    var done: Bool
    /// Who owes it, as said in the meeting. From 0.3.
    var owner: String? = nil
    /// When it's due, in the meeting's words ("Friday"). From 0.3.
    var due: String? = nil
    /// Owed by the reader. From 0.3.
    var mine: Bool? = nil
    /// "maybe" when Claude listed it as an idea or suggestion nobody took on; nil is a clear action. From 0.8.3.
    var kind: String? = nil
    /// Why the user said it isn't an action: "discussion", "duplicate" or "vague". From 0.8.3.
    var dismissed: String? = nil
    /// Claude's wording before the user edited it. From 0.8.3.
    var originalText: String? = nil
    /// Claude's size estimate in its words: "quick", "half day" or "days". From 0.8.4.
    var size: String? = nil
    /// The project the user put it on (0.9.2: meetings cover several projects and actions got
    /// mixed up). Nil: its meeting's projects.
    var project: String? = nil
    /// The functional area whose work it is: the AI's reading, or the user's correction. From 0.10.
    var area: String? = nil
    /// The day it was marked done (0.39, approved 2026-12-28), for reports. Nil on one finished before, and on one that's open.
    var doneAt: Date? = nil

    var isMaybe: Bool { kind == "maybe" }

    /// The projects it counts toward: the one the user chose, else its meeting's.
    func projects(in meeting: Meeting) -> [String] {
        if let p = project?.trimmingCharacters(in: .whitespacesAndNewlines), !p.isEmpty {
            return [MeetingLibrary.aliases[MeetingLibrary.key(p)] ?? p]
        }
        return MeetingLibrary.projects(of: meeting)
    }

    func counts(toward project: String, in meeting: Meeting) -> Bool {
        let k = MeetingLibrary.key(MeetingLibrary.aliases[MeetingLibrary.key(project)] ?? project)
        return projects(in: meeting).contains { MeetingLibrary.key($0) == k }
    }
    var isDismissed: Bool { dismissed != nil }

    /// Undoes one change: each field it changed goes back, unless something later changed that field again (0.9.6).
    mutating func takeOut(_ after: ActionItem, before: ActionItem) {
        func back<V: Equatable>(_ field: WritableKeyPath<ActionItem, V>, _ item: inout ActionItem) {
            if after[keyPath: field] != before[keyPath: field], item[keyPath: field] == after[keyPath: field] {
                item[keyPath: field] = before[keyPath: field]
            }
        }
        back(\.text, &self)
        back(\.done, &self)
        back(\.doneAt, &self)
        back(\.owner, &self)
        back(\.due, &self)
        back(\.mine, &self)
        back(\.area, &self)
        back(\.kind, &self)
        back(\.dismissed, &self)
        back(\.originalText, &self)
        back(\.size, &self)
        back(\.project, &self)
    }
}

/// A summary as it was before it was written again (0.8.3), so a rewrite can be undone.
struct SummaryVersion: Codable, Equatable, Identifiable {
    var id: UUID = UUID()
    var writtenBefore: Date
    var summary: String
    var record: MeetingRecord?
    var actions: [ActionItem]?
}

/// What a meeting settled and left open, written by Claude with the summary. From 0.3.
struct MeetingRecord: Codable, Equatable {
    var decisions: [String] = []
    var openQuestions: [String] = []
    var risks: [String] = []
    /// Projects from the team's words, like ORION or BEACON.
    var projects: [String] = []
    /// What it's remembered by, like "The week the cutover moved" (0.84, approved 2027-01-01). Nil in older meetings.
    var known: String? = nil
}

/// Someone who comes up in meetings, so briefs can say who said what.
struct Person: Codable, Identifiable, Equatable, Hashable {
    /// The name they go by, "Rob Hale", which is what's shown and said everywhere.
    var name: String
    var role: String
    /// Other ways they're written: the official name on an invite, a first name, how the transcript hears it (0.63.3). Nil in older files.
    var also: [String]? = nil
    /// What the user calls them for short, when it isn't the first name and last initial: "Mac" (0.63.3).
    var called: String? = nil
    var id: String { name.lowercased() }
    /// "Rob H.", or what the user calls them.
    var short: String { called ?? TeamName.short(name) }
    /// Every other way they're written.
    var others: [String] { (called.map { [$0] } ?? []) + (also ?? []) }
}

/// A term the team uses, with its plain meaning. Shared across meetings.
struct GlossaryTerm: Codable, Identifiable, Equatable, Hashable {
    var term: String
    var meaning: String
    /// Where Claude met it, like "Sprint review, Dec 22", when Claude added it. From 0.2.1.
    var addedFrom: String? = nil
    /// The user confirmed or edited the meaning. From 0.2.1.
    var checked: Bool? = nil
    var id: String { term.lowercased() }
    /// Added by Claude and not yet confirmed.
    var needsCheck: Bool { addedFrom != nil && checked != true }
    /// Added by the user, or confirmed by them: always sent with a call (0.9.1).
    var isConfirmed: Bool { addedFrom == nil || checked == true }
}

/// Which glossary terms matter (0.9.1): Claude's terms are trusted by default; a call sends the
/// confirmed terms plus those heard in what it sends; only a term heard in 3 or more meetings is worth a look.
enum GlossaryFocus {
    /// The words of a text, lowercased, for whole-word checks ("PI" isn't found in "pipeline").
    static func words(_ text: String) -> Set<String> {
        Set(text.lowercased().split { !($0.isLetter || $0.isNumber || $0 == "-" || $0 == "/" || $0 == "&") }.map(String.init))
    }

    /// Whether a term appears in a text: a one-word term by whole word, a longer one as a phrase.
    static func mentions(_ term: String, words: Set<String>, text: String) -> Bool {
        let t = term.lowercased().trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return false }
        return t.contains(" ") ? text.contains(t) : words.contains(t)
    }

    /// The terms a call needs: confirmed ones, and Claude's that appear in the text being sent.
    static func relevant(_ terms: [GlossaryTerm], in text: String) -> [GlossaryTerm] {
        let lower = text.lowercased()
        let w = words(lower)
        return terms.filter { $0.isConfirmed || mentions($0.term, words: w, text: lower) }
    }

    /// Claude's unconfirmed terms heard in at least `meetings` of the meetings, most-heard first.
    static func worthALook(_ terms: [GlossaryTerm], meetings: [Meeting], atLeast: Int = 3) -> [GlossaryTerm] {
        let open = terms.filter(\.needsCheck)
        guard !open.isEmpty else { return [] }
        let texts = meetings.map { m -> (Set<String>, String) in
            let t = ([m.summary ?? ""] + m.laps.map(\.transcript)).joined(separator: " ").lowercased()
            return (words(t), t)
        }
        let counted = open.map { term in (term, texts.filter { mentions(term.term, words: $0.0, text: $0.1) }.count) }
        return counted.filter { $0.1 >= atLeast }.sorted { $0.1 > $1.1 }.map(\.0)
    }
}

/// Filtering for the glossary screen.
enum GlossaryList {
    /// `toCheck`: the terms worth a look (0.9.1); nil means every unconfirmed term Claude added.
    static func filter(_ terms: [GlossaryTerm], query: String, toCheckOnly: Bool, byClaudeOnly: Bool,
                       toCheck: Set<String>? = nil) -> [GlossaryTerm] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        return terms
            .filter { t in !toCheckOnly || (toCheck.map { $0.contains(t.id) } ?? t.needsCheck) }
            .filter { !byClaudeOnly || $0.addedFrom != nil }
            .filter { q.isEmpty || $0.term.lowercased().contains(q) || $0.meaning.lowercased().contains(q) }
            .sorted { $0.term.localizedCaseInsensitiveCompare($1.term) == .orderedAscending }
    }
}

/// Plain text copy of a meeting, for sharing.
enum MeetingExport {
    /// A clean Markdown document for Claude or notes.
    static func markdown(_ m: Meeting) -> String {
        let date = m.startedAt.formatted(date: .long, time: .shortened)
        var out = "# \(m.title)\n\n\(date)\n"
        if let s = m.summary, !s.isEmpty { out += "\n## Summary\n\n\(s)\n" }
        let actions = m.actions ?? []
        if !actions.isEmpty {
            out += "\n## Action items\n\n"
            for a in actions { out += "- [\(a.done ? "x" : " ")] \(a.text)\n" }
        }
        if (m.items ?? []).contains(where: { $0.note != nil }) { out += "\n## Notes for each item\n\n\(m.itemNotesText)\n" }
        for lap in m.laps {
            out += "\n## Lap \(lap.number)"
            if let who = lap.speakers, !who.isEmpty { out += " (\(who.joined(separator: ", ")))" }
            out += "\n\n"
            if let b = lap.brief { out += "\(b)\n\n" }
            out += "**What was said:** \(lap.transcript)\n"
        }
        for r in m.rebriefs {
            if let t = r.text { out += "\n## Re-brief, \(r.label)\n\n\(t)\n" }
        }
        return out
    }

    static func text(_ m: Meeting) -> String {
        var out = "\(m.title)\n"
        if let s = m.summary, !s.isEmpty { out += "\nSUMMARY\n\(s)\n" }
        for lap in m.laps {
            out += "\nLAP \(lap.number)\n"
            if let b = lap.brief { out += "Brief:\n\(b)\n" }
            out += "What was said:\n\(lap.transcript)\n"
        }
        for r in m.rebriefs {
            if let t = r.text { out += "\nRE-BRIEF, \(r.label.uppercased())\n\(t)\n" }
        }
        return out
    }
}

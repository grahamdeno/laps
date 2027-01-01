import Combine
import CoreGraphics
import Foundation
import UniformTypeIdentifiers


/// Runs one live meeting: listening, laps, briefs and the summary at the end.
@MainActor
final class MeetingSession: ObservableObject {
    @Published private(set) var meeting: Meeting
    /// Laps and re-briefs waiting on Claude.
    @Published private(set) var working: Set<UUID> = [] {
        didSet { refreshActivity() }
    }
    @Published var notice: String?
    private var saidHeadphones = false
    @Published private(set) var isListening = false
    /// The user ended it on their other device (0.31).
    @Published private(set) var endedElsewhere = false

    let transcriber = LiveTranscriber()
    let store: MeetingStore
    private var lapStartedAt = Date()
    /// True while a lap is closing, so a second tap can't split it.
    @Published private(set) var closingLap = false
    /// Notes typed during the current lap; they join the lap when it closes.
    @Published private(set) var pendingNotes: [String] = []
    /// Who the user tapped as speaking since the last brief (0.9.2); goes on the lap when it closes.
    @Published private(set) var pendingSpeakers: [String] = []
    /// Quiet bookmarks at natural turns, while the meeting is live (never stored). From 0.6.
    @Published private(set) var bookmarks: [Bookmark] = []
    /// The latest time the reader's name or role was heard, with the sentence (0.6: detected here, not in the
    /// screen, so it also works while the app is in the background).
    struct NameCue: Equatable { var quote: String; var at: Date }
    @Published private(set) var nameCue: NameCue?
    private var seenPieces = 0
    private var lastPieceAt: Date?
    private var pieceWatch: AnyCancellable?
    /// Where a stretch brief starts inside its first lap, by re-brief id (live only).
    private var stretchStart: [UUID: Int] = [:]

    /// Photos taken during the current lap; they go with the next brief. From 0.4.
    @Published private(set) var pendingPhotos: [MeetingPhoto] = []
    /// The lap Brief me just closed, while Undo is still offered.
    @Published private(set) var undoableLapID: UUID?
    /// Parts of the project context the user dropped for this meeting (0.9.2).
    @Published var contextOff: Set<MeetingFocus.Part> = []
    /// The project suggested from the first briefs, when the meeting has none yet (0.9.2).
    @Published private(set) var suggestedProject: String?
    /// Words from an undone lap, put back at the start of the next one.
    private var carryPieces: [String] = []
    private var briefTasks: [UUID: Task<Void, Never>] = [:]
    private var undoTimer: Task<Void, Never>?

    // MARK: Who is talking (0.14)
    /// Where each lap's phrases sit on the audio clock, for naming them as voices become clear. Live only.
    private var times: [UUID: [TimedText?]] = [:]
    private var carryTimes: [TimedText?] = []
    /// What each voice is called in this meeting: the user's word, or someone Jonas knows.
    private var voiceNames: [Int: String] = [:]
    private var knownHere: Set<Int> = []
    private var voiceNumbers: [Int: Int] = [:]
    private var voiceWatch: AnyCancellable?
    /// Voices the user said Later to.
    @Published private(set) var askLater: Set<String> = []
    /// Who a voice without a name probably is (0.58). Asked, never set by itself.
    @Published private(set) var guess: VoiceGuess?
    /// What was just named, for Undo.
    @Published private(set) var named: (text: String, undo: () -> Void)?

    /// How far back a brief reaches.
    enum Scope: Equatable {
        case minutes(Int)
        case whole
        var label: String {
            switch self {
            case .minutes(let m): return "Last \(m) min"
            case .whole: return "Whole meeting"
            }
        }
    }

    /// Title from a calendar reminder, used instead of the default when the meeting starts.
    private var plannedTitle: String?

    init(store: MeetingStore, title: String? = nil) {
        plannedTitle = title
        self.store = store
        self.meeting = Meeting.new()
    }

    /// What has been heard since the last lap.
    var currentLapText: String {
        [transcriber.settled, transcriber.draft].filter { !$0.isEmpty }.joined(separator: " ")
    }

    /// Adds a note to the current lap.
    /// Saves (or unsaves) a "How you can add value" line to raise later (0.9.2).
    func toggleSaved(_ text: String) {
        var list = meeting.savedForLater ?? []
        if list.contains(text) { list.removeAll { $0 == text } } else { list.append(text); Platform.announce("Saved to Still open") }
        meeting.savedForLater = list.isEmpty ? nil : list
        persist()
    }

    // MARK: Speakers (0.9.2)

    /// Faces for the live screen: the meeting's invitees (matched to the people list), who has been in earlier ones of the same name, then everyone on the people list.
    /// Until 0.73 it stopped at 8, so in a big meeting whoever was talking often couldn't be picked.
    var speakerChoices: [String] {
        let heard = meeting.laps.flatMap { $0.speakers ?? [] } + pendingSpeakers
        let k = "\(meeting.title)|\((meeting.attendees ?? []).count)|\(heard.count)|\(store.people.count)|\(store.meetings.count)"
        if let c = speakerCache, c.key == k { return c.names }
        let name = MeetingLibrary.key(meeting.title)
        let before = store.keptMeetings.filter { $0.id != meeting.id && MeetingLibrary.key($0.title) == name }.sorted { $0.startedAt > $1.startedAt }.prefix(6)
        let usual = before.flatMap { m in m.laps.flatMap { $0.speakers ?? [] } + (m.attendees ?? []) }
        let me = AppSettings.userName
        let names = MeetingFocus.speakerChoices(attendees: meeting.attendees ?? [], people: store.people, heard: heard + usual).filter { me.isEmpty || $0 != me }
        speakerCache = (k, names)
        return names
    }
    private var speakerCache: (key: String, names: [String])?

    /// Who's talking now: goes with the next brief so commitments get the right owner.
    func tagSpeaker(_ name: String) {
        if pendingSpeakers.contains(name) { pendingSpeakers.removeAll { $0 == name } } else { pendingSpeakers.append(name) }
    }

    /// Makes a note the user's own action, at once, so it shows in Actions during the meeting (0.9.2).
    func makeAction(fromNote note: String) {
        let text = Self.noteWords(note)
        guard !text.isEmpty, !(meeting.actions ?? []).contains(where: { MeetingFocus.sameText($0.text, text) }) else { return }
        let owner = AppSettings.userName.isEmpty ? "You" : AppSettings.userName
        meeting.actions = (meeting.actions ?? []) + [ActionItem(id: UUID(), text: text, done: false, owner: owner, mine: true, kind: "action")]
        persist()
        Platform.announce("Added to your actions")
    }

    /// A note without the time in front of it.
    nonisolated static func noteWords(_ note: String) -> String {
        note.replacingOccurrences(of: "^\\d{1,2}:\\d{2}\\s*·\\s*", with: "", options: .regularExpression).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Notes already made into actions.
    func madeActions(_ notes: [String]) -> [String] {
        let have = (meeting.actions ?? []).map(\.text)
        return notes.filter { n in have.contains { MeetingFocus.sameText($0, Self.noteWords(n)) } }
    }

    // MARK: From the user's other device (0.31)

    /// A thumb on a brief or an answer. Nil takes it back.
    func rate(_ id: UUID, _ up: Bool?) {
        let ask = (meeting.liveAsks ?? []).first { $0.id == id }
        guard let data = ask?.answer ?? meeting.laps.first(where: { $0.id == id })?.briefData ?? meeting.rebriefs.first(where: { $0.id == id })?.briefData else { return }
        store.setThumb(up, kind: ask == nil ? "brief" : "answer", target: id.uuidString, text: data.plainText, project: meeting.project, meetingID: meeting.id, quiet: true)
    }

    /// A brief or an answer that failed, tried again.
    func tryAgain(_ id: UUID) {
        if meeting.laps.contains(where: { $0.id == id }) { brief(lapID: id) }
        else if meeting.rebriefs.contains(where: { $0.id == id }) { runRebrief(id: id) }
        else { runAsk(id: id) }
    }

    /// Ended on the other device, which goes through what changed; this one goes back to Today.
    func endFromAfar() async {
        await end()
        endedElsewhere = true
    }

    func addNote(_ text: String) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        pendingNotes.append(t)
    }

    var nextLapNumber: Int { meeting.laps.count + 1 }

    /// Drops a bookmark when a new phrase follows a pause or a turn phrase (0.6).
    private func noteSettled(_ pieces: [String]) {
        if pieces.count < seenPieces { seenPieces = 0 }   // a new lap started
        let now = Date()
        for i in seenPieces..<pieces.count {
            if Bookmarks.shouldMark(piece: pieces[i], now: now, lastPieceAt: lastPieceAt, lastMarkAt: bookmarks.last?.at) {
                bookmarks.append(Bookmark(at: now, lap: nextLapNumber, piece: i + carryPieces.count,
                                          words: Bookmarks.words(pieces[i])))
            }
            lastPieceAt = now
        }
        let fresh = pieces.count > seenPieces ? pieces[seenPieces...].joined(separator: " ") : ""
        let before = seenPieces > 0 && seenPieces <= pieces.count ? pieces[seenPieces - 1] : ""
        let first = seenPieces + carryPieces.count
        seenPieces = pieces.count
        checkName(in: fresh, before: before)
        followAgenda(fresh, before: before, piece: first)
    }

    private func checkName(in fresh: String, before: String) {
        guard SpeakUpCue.onName, !fresh.isEmpty else { return }
        if let last = nameCue, Date().timeIntervalSince(last.at) < 45 { return }
        // A little of the piece before too, so a name split across two pieces still matches.
        let window = String(before.suffix(40)) + " " + fresh
        guard let quote = SpeakUpCue.match(in: window, words: SpeakUpCue.words()) else { return }
        nameCue = NameCue(quote: quote, at: Date())
        refreshActivity()
        if Platform.isAway { SpeakUpCue.notify(quote: quote) }
    }

    // MARK: Note this (0.53)

    /// The item whose note was asked for last, and whether it's still being written.
    @Published private(set) var noteOn: UUID?
    @Published private(set) var noteWriting = false
    @Published private(set) var noteProblem: String?
    private var follow = AgendaFollow()
    private var agendaWatch: AnyCancellable?
    private var agendaTaken: Date?

    /// Takes the agenda given ahead for this meeting, once for each change to it. What was written or fixed here stays.
    private func takeAgenda(_ title: String) {
        guard isListening, meeting.endedAt == nil, let a = store.agendaAhead(title, near: meeting.startedAt), a.updatedAt > agendaTaken ?? .distantPast else { return }
        agendaTaken = a.updatedAt
        // Fixed on this meeting's own screen since: that's the later word.
        if let here = agendaFixed, here > a.updatedAt { return }
        guard !a.items.isEmpty || meeting.items != nil else { return }
        let merged = AgendaText.merged(a.items, over: meeting.items ?? [])
        meeting.items = merged.isEmpty ? nil : merged
        persist()
    }
    private var agendaFixed: Date?

    /// Everything heard since the last lap, in phrases.
    private var piecesNow: [String] { carryPieces + transcriber.settledPieces + [transcriber.draft].filter { !$0.isEmpty } }

    /// Turns to the item being talked about when its number or its title comes up.
    private func followAgenda(_ fresh: String, before: String, piece: Int) {
        guard var items = meeting.items, !items.isEmpty, !fresh.isEmpty else { return }
        let was = meeting.currentItem?.id
        var next = follow.turn(to: fresh, before: before, items: items, current: was)
        if next == nil, let n = AgendaFollow.newNumber(in: fresh, items: items), items.count < AgendaText.most {
            let new = MeetingItem(number: n)
            items.append(new)
            // Only the new one, so a list of numbers read out doesn't move it.
            next = follow.turn(to: fresh, before: before, items: [new], current: was)
            if next == nil { return }
        }
        guard let next else { return }
        items.start(next, at: Date(), lap: nextLapNumber, piece: piece)
        meeting.items = items
        persist()
    }

    /// The user says what it's on.
    func setItem(_ id: UUID) {
        guard var items = meeting.items, items.contains(where: { $0.id == id }) else { return }
        items.start(id, at: Date(), lap: nextLapNumber, piece: carryPieces.count + transcriber.settledPieces.count)
        meeting.items = items
        persist()
    }

    /// One they name themselves: "CR-19" or a few words.
    func setItem(named line: String) {
        guard let new = AgendaText.item(line) else { return }
        let there = meeting.items?.first { AgendaText.same($0, new) }
        if there == nil { meeting.items = (meeting.items ?? []) + [new] }
        setItem(there?.id ?? new.id)
    }

    func setAgenda(_ items: [MeetingItem]) {
        agendaFixed = Date()
        let merged = AgendaText.merged(items, over: meeting.items ?? [])
        meeting.items = merged.isEmpty ? nil : merged
        persist()
    }

    /// Writes the note for what's being talked about, without closing the lap or stopping anything. `another`: the open one, said another way.
    func noteThis(another: UUID? = nil) {
        guard !noteWriting else { return }
        let it = meeting.items?.first { $0.id == another } ?? (another == nil ? meeting.currentItem : nil)
        noteProblem = nil
        noteOn = it?.id
        guard let client = ClaudeClient.current() else { noteProblem = ClaudeError.noKey.userMessage; return }
        let now = piecesNow
        guard let request = NotePrompt.request(meeting, item: it, sure: another != nil, now: now, instead: another == nil ? nil : it?.note, past: contextPast(), glossary: store.glossary, people: store.people)
        else { noteProblem = "Nothing heard yet to write about."; return }
        let said = meeting.allTranscript + " " + now.joined(separator: " ")
        noteWriting = true
        Task {
            do {
                if let r = NotePrompt.parse(try await client.send(request, job: .note, meeting: meeting.id), said: said) { self.landed(r, thought: it?.id, sure: another != nil) }
                else { self.noteProblem = "The note couldn't be written. Try again." }
            } catch { self.noteProblem = ClaudeClient.message(for: error) }
            self.noteWriting = false
        }
    }

    private func landed(_ r: NotePrompt.Reply, thought: UUID?, sure: Bool) {
        // The meeting ended while it was being written: the note goes to its page.
        let live = meeting.endedAt == nil
        var items = (live ? meeting : store.meeting(meeting.id) ?? meeting).items ?? []
        let was = items
        let id = NotePrompt.place(r, in: &items, thought: thought, sure: sure)
        noteOn = id
        guard live else { store.changeItems(meeting.id, "Wrote the note") { $0 = items }; return }
        // It named the item: that's what the meeting is on.
        if id != thought, meeting.currentItem?.id == thought { items.start(id, at: Date(), lap: nextLapNumber, piece: carryPieces.count + transcriber.settledPieces.count) }
        meeting.items = items
        persist()
        // One already kept can be put back.
        if let before = was.first(where: { $0.id == id })?.note, before.kept == true { UndoCenter.shared.record("Wrote the note again") { [weak self] in self?.setNote(id, before) } }
    }

    /// Changed, kept, or a question settled.
    func setNote(_ id: UUID, _ note: ItemNote?) {
        guard meeting.endedAt == nil else {
            store.changeItems(meeting.id, "Changed the note") { items in if let i = items.firstIndex(where: { $0.id == id }) { items[i].note = note } }
            return
        }
        guard let i = meeting.items?.firstIndex(where: { $0.id == id }) else { return }
        meeting.items?[i].note = note
        persist()
    }

    /// The note was for another item.
    func moveNote(_ from: UUID, to: UUID) {
        guard var items = meeting.items, items.contains(where: { $0.id == to }) else { return }
        items.move(from, to: to)
        meeting.items = items
        noteOn = to
        persist()
    }

    /// Where to slide back to: the latest turns, your last brief and the start, newest first (0.6).
    enum Stop: Equatable, Identifiable {
        case mark(Bookmark)
        case lastBrief(Date)
        case whole(Date)
        var id: String {
            switch self {
            case .mark(let b): return b.id.uuidString
            case .lastBrief: return "last"
            case .whole: return "whole"
            }
        }
        var at: Date {
            switch self {
            case .mark(let b): return b.at
            case .lastBrief(let d), .whole(let d): return d
            }
        }
    }

    var stops: [Stop] {
        var s: [Stop] = bookmarks.suffix(6).reversed().map { .mark($0) }
        if !meeting.laps.isEmpty { s.append(.lastBrief(lastBriefAt)) }
        s.sort { $0.at > $1.at }
        s.append(.whole(meeting.startedAt))
        return s
    }

    /// One brief from a stop to now. Closes the current lap first, without its own brief.
    func brief(from stop: Stop) async {
        let lastBefore = meeting.laps.count
        if !currentLapText.isEmpty || !carryPieces.isEmpty { await lap(briefIt: false) }
        guard !meeting.laps.isEmpty else { notice = "Nothing heard yet."; return }
        var fromLap = 1, piece = 0
        let f = DateFormatter()
        f.dateFormat = "h:mm"
        var label = "Whole meeting"
        switch stop {
        case .whole: break
        case .lastBrief(let d):
            fromLap = min(lastBefore + 1, meeting.laps.count)
            label = "Since your last brief, \(f.string(from: d))"
        case .mark(let b):
            fromLap = min(b.lap, meeting.laps.count)
            piece = b.lap <= meeting.laps.count ? b.piece : 0
            label = "From \(f.string(from: b.at))"
        }
        var r = Rebrief(id: UUID(), createdAt: Date(), fromLap: fromLap, toLap: meeting.laps.count, text: nil, error: nil)
        r.scopeLabel = label
        meeting.rebriefs.append(r)
        if piece > 0 { stretchStart[r.id] = piece }
        persist()
        runRebrief(id: r.id)
    }

    /// Keeps the Lock Screen and Dynamic Island in step: writing, the latest headline, a name heard (0.7).
    func refreshActivity() {
        let latest = (meeting.laps.compactMap { l in l.briefData.map { (l.endedAt, $0.headline) } }
                      + meeting.rebriefs.compactMap { r in r.briefData.map { (r.createdAt, $0.headline) } })
            .max { $0.0 < $1.0 }?.1
        let done = meeting.laps.filter { $0.briefData != nil }.count + meeting.rebriefs.filter { $0.briefData != nil }.count
        LiveActivityController.update(listening: isListening, briefs: done, headline: latest,
                                      nameHeardAt: nameCue?.at, writing: !working.isEmpty)
    }

    /// When the last lap closed (or the meeting started), for the quiet nudge.
    var lastBriefAt: Date { meeting.laps.last?.endedAt ?? meeting.startedAt }

    /// Saves a photo; it goes with the next brief. Returns false when the data isn't an image.
    @discardableResult
    func addPhoto(_ data: Data) -> Bool {
        let id = UUID()
        guard PhotoStore.save(data, id: id, meetingID: meeting.id) else { return false }
        let number = MeetingTopics.photos(meeting).count + pendingPhotos.count + 1
        pendingPhotos.append(MeetingPhoto(id: id, number: number, takenAt: Date()))
        return true
    }

    /// A file added during the meeting (0.9.2): an image becomes a photo; a PDF or text file is kept with the
    /// meeting and goes with the next brief. Returns false when it can't be read or is too big.
    @discardableResult
    func addFile(name: String, type: String, data: Data) -> Bool {
        // What the bytes are decides, not the name (Fable 0.9.2 #12).
        let kind: MeetingFile.Kind
        var note = "The AI reads it with the next brief."
        var data = data, name = name
        // Word and Excel are kept as their words (0.63.1).
        if let o = OfficeText.read(data) {
            guard !o.words.isEmpty else { notice = "That \(o.what) has no words in it."; return false }
            let words = GivenPrompt.noAddresses(o.words)
            if words.count > BriefPrompt.longestText { note = "It's long: the AI reads the first part of it with the next brief." }
            data = Data(words.utf8)
            name = ((name as NSString).deletingPathExtension.isEmpty ? o.what : (name as NSString).deletingPathExtension) + ".txt"
        }
        if data.starts(with: Data("%PDF".utf8)) {
            if let problem = Self.pdfProblem(data) { notice = problem; return false }
            kind = .pdf
            if data.count > BriefPrompt.maxPDFBytes { note = "It's kept with the meeting; it's too big to send to the AI." }
        } else if (UTType(type) ?? UTType(filenameExtension: (name as NSString).pathExtension))?.conforms(to: .image) == true
                    || PhotoStore.scaledJPEG(data, maxPixels: 64) != nil {
            if addPhoto(data) { return true }
            notice = "That picture can't be read here."
            return false
        } else if String(data: data, encoding: .utf8) != nil {
            kind = .text
        } else {
            notice = "That file can't be read here. PDFs, Word, Excel, pictures and plain text work; save PowerPoint as PDF."
            return false
        }
        var f = MeetingFile(id: UUID(), name: name.isEmpty ? (kind == .pdf ? "Document.pdf" : "Note.txt") : name, kind: kind, addedAt: Date())
        f.fileExt = kind == .pdf ? "pdf" : "txt"
        guard FileStore.save(data, file: f, meetingID: meeting.id) else {
            notice = "That file is too big to keep (32 MB at most)."
            return false
        }
        meeting.files = (meeting.files ?? []) + [f]
        persist()
        Platform.announce("\(f.name) added. \(note)")
        return true
    }

    /// Why a PDF can't go to Claude: locked, unreadable or over 100 pages (the API's limits).
    nonisolated static func pdfProblem(_ data: Data) -> String? {
        guard let provider = CGDataProvider(data: data as CFData), let doc = CGPDFDocument(provider) else {
            return "That PDF can't be opened."
        }
        if doc.isEncrypted && !doc.isUnlocked { return "That PDF is locked with a password. Save an unlocked copy and add that." }
        if doc.numberOfPages > 100 { return "That PDF has more than 100 pages. Add the part that matters (save those pages as a new PDF)." }
        return nil
    }

    /// Asks Claude a question about the meeting so far, without stopping the recording or closing the lap.
    /// With `includePast`, past meetings on the same topics go with it.
    func ask(_ question: String, includePast: Bool, followUpOf: UUID? = nil) {
        let q = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        let related = includePast ? relatedPast() : []
        let a = LiveAsk(id: UUID(), askedAt: Date(), question: q, answer: nil, error: nil,
                        pastTitles: related.isEmpty ? nil : related.map(\.title), followUpOf: followUpOf)
        meeting.liveAsks = (meeting.liveAsks ?? []) + [a]
        persist()
        runAsk(id: a.id)
    }

    /// Past meetings that share this meeting's topics or projects.
    func relatedPast() -> [Meeting] {
        // The project's own meetings first (0.9.2: Ask "This project"), then those on the same topics.
        let topical = MeetingTopics.relatedPast(meeting, in: store.pastMeetings(excluding: meeting.id, limit: 60))
        guard let p = focusProject else { return topical }
        let mine = store.pastMeetings(excluding: meeting.id, limit: 60).filter { MeetingFocus.isAbout($0, project: p) }.prefix(5)
        return Array(mine) + topical.filter { t in !mine.contains { $0.id == t.id } }.prefix(max(0, 5 - mine.count))
    }

    func runAsk(id: UUID) {
        guard let i = meeting.liveAsks?.firstIndex(where: { $0.id == id }), let a = meeting.liveAsks?[i] else { return }
        guard let client = ClaudeClient.current() else {
            meeting.liveAsks?[i].error = ClaudeError.noKey.userMessage
            persist()
            return
        }
        meeting.liveAsks?[i].error = nil
        let titles = Set(a.pastTitles ?? [])
        let related = titles.isEmpty ? [] : relatedPast().filter { titles.contains($0.title) }
        guard let request = BriefPrompt.liveAsk(meeting: meeting, justNow: currentLapText,
                                                question: Self.withEarlier(a, in: meeting.liveAsks ?? []),
                                                related: related,
                                                past: contextPast(),
                                                glossary: store.glossary, people: store.people) else {
            meeting.liveAsks?[i].error = "Nothing heard yet to ask about."
            persist()
            return
        }
        working.insert(id)
        Task {
            var data: BriefData?
            var failure: String?
            var changes: [ChatChange] = []
            do {
                let reply = ChatProposal.split(try await client.send(request, job: .ask, meeting: meeting.id))
                data = Self.structured(reply.text)
                // Not this meeting's own actions: it's still being recorded. No adding either (0.9.6).
                let found = ChatProposal.changes(reply.raw, in: self.store.liveRecords(self.meeting))
                // An action he asks for is added to this meeting, with Undo (0.76): there's nothing to confirm that he didn't just say.
                changes = found.changes.map { $0.known == .addAction ? self.addAsked($0) : $0 }
                if let answered = data, !found.problems.isEmpty {
                    let said: [String] = [answered.stands] + found.problems
                    data?.stands = said.filter { !$0.isEmpty }.joined(separator: " ")
                }
                if let data { self.learn(data.terms.map { GlossaryTerm(term: $0.term, meaning: $0.meaning) }) }
            } catch {
                failure = ClaudeClient.message(for: error)
            }
            if let j = self.meeting.liveAsks?.firstIndex(where: { $0.id == id }) {
                self.meeting.liveAsks?[j].changes = changes.isEmpty ? nil : changes
                if let data { self.applyPhotoNotes(data.photos); self.meeting.liveAsks?[j].answer = data }
                self.meeting.liveAsks?[j].error = failure
            }
            self.working.remove(id)
            self.persist()
        }
    }

    private func addAsked(_ change: ChatChange) -> ChatChange {
        var c = change
        c.at = Date()
        guard !(meeting.actions ?? []).contains(where: { MeetingFocus.sameText($0.text, c.item) }) else { c.state = "failed"; c.note = "It\u{2019}s already in this meeting\u{2019}s actions."; return c }
        let mine = c.owner == nil
        let a = ActionItem(id: UUID(), text: c.item, done: false, owner: c.owner ?? (AppSettings.userName.isEmpty ? "You" : AppSettings.userName), due: c.was, mine: mine, kind: "action", project: c.project)
        // Once the meeting has ended its file is the store's to change.
        if meeting.endedAt == nil { meeting.actions = (meeting.actions ?? []) + [a] } else {
            let id = meeting.id
            guard var m = store.meeting(id) else { c.state = "failed"; c.note = "It couldn\u{2019}t be added."; return c }
            m.actions = (m.actions ?? []) + [a]
            store.save(m)
        }
        UndoCenter.shared.record("Added: \(c.item)") { [weak self] in
            guard let self else { return }
            if self.meeting.endedAt == nil { self.meeting.actions?.removeAll { $0.id == a.id }; self.persist() }
            else if var m = self.store.meeting(self.meeting.id) { m.actions?.removeAll { $0.id == a.id }; self.store.save(m) }
            var back = c; back.state = "undone"; self.keepChange(back)
        }
        c.state = "done"
        Platform.announce("Added to the actions")
        return c
    }

    /// Keeps what became of a change proposed during the meeting (0.9.6). Once the meeting has ended its file is the
    /// store's to change, so an Undo later never puts back this session's older copy.
    func keepChange(_ c: ChatChange) {
        guard meeting.endedAt == nil else { store.keepChange(c); return }
        for (i, a) in (meeting.liveAsks ?? []).enumerated() {
            guard let j = a.changes?.firstIndex(where: { $0.id == c.id }) else { continue }
            meeting.liveAsks?[i].changes?[j] = c
            persist()
            return
        }
    }

    /// A follow-up carries the questions and answers it follows, oldest first, up to five (0.8.5).
    nonisolated static func withEarlier(_ a: LiveAsk, in asks: [LiveAsk]) -> String {
        var chain: [LiveAsk] = []
        var next = a.followUpOf
        while let id = next, chain.count < 5, let prev = asks.first(where: { $0.id == id }) {
            chain.insert(prev, at: 0)
            next = prev.followUpOf
        }
        guard !chain.isEmpty else { return a.question }
        let earlier: String = chain.map { p -> String in
            let answer: String = p.answer?.plainText ?? "(no answer)"
            let changes: [String] = (p.changes ?? []).map(\.forTheAI)
            return (["Q: \(p.question)", "A: \(answer)"] + changes).joined(separator: "\n")
        }.joined(separator: "\n\n")
        return "EARLIER IN THIS DISCUSSION (oldest first):\n\(earlier)\n\nFOLLOW-UP QUESTION: \(a.question)"
    }

    /// Marks a suggested question as asked, or not.
    func setAsked(_ question: String, _ asked: Bool, recordUndo: Bool = true) {
        let k = MeetingTopics.key(question)
        var list = (meeting.askedQuestions ?? []).filter { MeetingTopics.key($0) != k }
        if asked { list.append(question) }
        meeting.askedQuestions = list.isEmpty ? nil : list
        persist()
        if recordUndo {
            UndoCenter.shared.record(asked ? "Marked asked" : "Marked not asked") { [weak self] in
                self?.setAsked(question, !asked, recordUndo: false)
            }
        }
    }

    /// Fills in what Claude saw in the photos it was shown.
    private func applyPhotoNotes(_ notes: [BriefData.PhotoNote]?) {
        guard let notes, !notes.isEmpty else { return }
        for li in meeting.laps.indices {
            guard var photos = meeting.laps[li].photos else { continue }
            for pi in photos.indices {
                if let n = notes.first(where: { $0.number == photos[pi].number }) {
                    photos[pi].name = n.name
                    photos[pi].about = n.about.isEmpty ? nil : n.about
                    photos[pi].topic = n.topic
                }
            }
            meeting.laps[li].photos = photos
        }
    }

    func start() async -> Bool {
        if Demo.isOn {
            // Screenshot run: a sample meeting, no microphone, no Claude.
            meeting = Demo.liveMeeting()
            bookmarks = Demo.bookmarks(meeting)
            lapStartedAt = meeting.laps.last?.endedAt ?? Date()
            isListening = true
            transcriber.showDemo(Demo.heard)
            noteOn = meeting.currentItem?.id
            if Demo.screen.hasPrefix("p-guess") { pretendVoices(); if Demo.screen == "p-guess-yes", let g = guess { sayYes(g, g.name); namedMark = nil } }
            if Demo.screen == "p-note-after" { meeting.endedAt = Date(); store.save(meeting) }
            return true
        }
        guard await LiveTranscriber.requestMicrophone() else {
            notice = "Jonas needs the microphone. Turn it on in Settings, Privacy, Microphone."
            return false
        }
        transcriber.contextualStrings = store.glossary.map(\.term)
        TubeDrums.beforeRecording()
        do {
            try await transcriber.start()
        } catch {
            notice = error.localizedDescription
            return false
        }
        meeting.startedAt = Date()
        let now = CalendarReminders.shared.currentMeeting()
        let calendarTitle = plannedTitle ?? now?.title
        // A series the user renamed starts with their short name (0.8.2).
        meeting.title = calendarTitle.map { store.seriesName(forCalendarTitle: $0) ?? $0 } ?? Meeting.defaultTitle(for: meeting.startedAt)
        if let now, now.title == calendarTitle {
            if !now.attendees.isEmpty { meeting.attendees = now.attendees }
            meeting.agenda = now.agenda
            // The agenda given ahead, else the numbers the invite lists (0.53).
            let items = AgendaText.fromInvite(now.agenda)
            if !items.isEmpty { meeting.items = items }
            // Given on any device, also when it arrives through iCloud or is changed there after recording began.
            let title = now.title
            agendaWatch = store.$agendas.sink { [weak self] _ in Task { @MainActor in self?.takeAgenda(title) } }
        }
        lapStartedAt = meeting.startedAt
        isListening = true
        Task { await SpeakUpCue.askPermissionIfNeeded() }
        LiveActivityController.start(title: meeting.title, startedAt: meeting.startedAt)
        pieceWatch = transcriber.$settledPieces.sink { [weak self] pieces in
            Task { @MainActor in self?.noteSettled(pieces) }
        }
        voiceWatch = transcriber.$heard.sink { [weak self] h in
            Task { @MainActor in self?.placeVoices(h) }
        }
        ActiveMeeting.shared.session = self
        Platform.keepAwake(true)
        persist()
        return true
    }

    /// Closes the current lap and asks Claude for its brief. Undo is offered for a few seconds.
    @discardableResult
    func lap(briefIt: Bool = true) async -> Bool {
        guard isListening, !closingLap else { return false }
        askedAt = Date()
        closingLap = true
        let pieces = await transcriber.closeLap()
        closingLap = false
        guard !pieces.isEmpty || !pendingNotes.isEmpty || !carryPieces.isEmpty else {
            if briefIt { notice = "Nothing heard since the last brief." }
            return false
        }
        let id = closeLap(pieces: pieces, briefIt: briefIt)
        if briefIt { offerUndo(id) }
        return true
    }

    private func offerUndo(_ id: UUID) {
        undoableLapID = id
        undoTimer?.cancel()
        undoTimer = Task {
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            if !Task.isCancelled, self.undoableLapID == id { self.undoableLapID = nil }
        }
    }

    /// Takes back the lap Brief me just closed: its words rejoin the current lap and its brief is dropped.
    func undoLap() {
        guard let id = undoableLapID, let last = meeting.laps.last, last.id == id else { return }
        briefTasks[id]?.cancel()
        briefTasks[id] = nil
        working.remove(id)
        drafting[id] = nil
        carryPieces = last.threadPieces + carryPieces
        carryTimes = (times.removeValue(forKey: last.id) ?? last.threadPieces.map { _ in nil }) + carryTimes
        pendingNotes = (last.notes ?? []) + pendingNotes
        pendingPhotos = (last.photos ?? []) + pendingPhotos
        lapStartedAt = last.startedAt
        meeting.laps.removeLast()
        undoableLapID = nil
        persist()
    }

    @discardableResult
    private func closeLap(pieces: [String], briefIt: Bool = true) -> UUID {
        let clock: [TimedText?] = transcriber.closedTimes.count == pieces.count ? transcriber.closedTimes : pieces.map { _ in nil }
        let lapTimes = carryTimes + clock
        carryTimes = []
        let pieces = carryPieces + pieces
        carryPieces = []
        let now = Date()
        var lap = Lap(id: UUID(), number: nextLapNumber, startedAt: lapStartedAt, endedAt: now,
                      transcript: pieces.joined(separator: " "), brief: nil, briefError: nil)
        lap.pieces = pieces
        lap.notes = pendingNotes.isEmpty ? nil : pendingNotes
        pendingNotes = []
        if !pendingSpeakers.isEmpty {
            lap.speakers = Array(Set((lap.speakers ?? []) + pendingSpeakers)).sorted()
            pendingSpeakers = []
        }
        lap.photos = pendingPhotos.isEmpty ? nil : pendingPhotos
        pendingPhotos = []
        if lapTimes.count == pieces.count { times[lap.id] = lapTimes; lap.said = said(lapTimes) }
        meeting.laps.append(lap)
        lapStartedAt = now
        persist()
        if briefIt { brief(lapID: lap.id) }
        return lap.id
    }

    func brief(lapID: UUID) {
        guard let i = meeting.laps.firstIndex(where: { $0.id == lapID }) else { return }
        guard let client = ClaudeClient.current() else {
            meeting.laps[i].briefError = ClaudeError.noKey.userMessage
            persist()
            return
        }
        meeting.laps[i].briefError = nil
        let lap = meeting.laps[i]
        let recent = Bookmarks.nowStart(pieceCount: lap.threadPieces.count, start: lap.startedAt, end: lap.endedAt,
                                        marks: bookmarks.filter { $0.lap == lap.number })
        let sentFiles = BriefPrompt.unsentFileIDs(meeting)
        guard let request = BriefPrompt.lapBrief(meeting: meeting, lapNumber: lap.number,
                                                 past: contextPast(),
                                                 glossary: store.glossary, people: store.people, recentFrom: recent) else { return }
        working.insert(lapID)
        briefTasks[lapID] = Task {
            var data: BriefData?
            var failure: String?
            var rejected = false
            do {
                data = Self.structured(try await self.written(request, by: client, for: lapID))
                if let data { self.learn(data.terms.map { GlossaryTerm(term: $0.term, meaning: $0.meaning) }) }
            } catch {
                failure = ClaudeClient.message(for: error)
                rejected = Self.rejectedRequest(error)
            }
            guard !Task.isCancelled else { return }
            if let j = self.meeting.laps.firstIndex(where: { $0.id == lapID }) {
                if let data {
                    self.applyPhotoNotes(data.photos)
                    let n = self.meeting.laps[j].number
                    if let t = data.topics?.last {
                        for k in self.bookmarks.indices where self.bookmarks[k].lap == n && self.bookmarks[k].topic == nil {
                            self.bookmarks[k].topic = t
                        }
                    }
                    self.meeting.laps[j].briefData = data
                    self.meeting.laps[j].brief = data.plainText
                    self.markFilesSent(sentFiles, failed: false)
                    self.afterBrief(data)
                    self.readAloud(data.what)
                }
                if rejected { self.markFilesSent(sentFiles, failed: true) }
                self.meeting.laps[j].briefError = failure
            }
            self.working.remove(lapID)
            self.drafting[lapID] = nil
            self.briefTasks[lapID] = nil
            self.persist()
        }
    }

    /// Reads a brief aloud, or says once per meeting that headphones are needed (0.9.5).
    private func readAloud(_ text: String) {
        #if os(iOS)
        if ReadAloudNote.needsHeadphones(on: AppSettings.speakBriefs, headphones: BriefSpeaker.headphonesConnected, alreadySaid: saidHeadphones) {
            if notice == nil {
                notice = ReadAloudNote.headphones
                saidHeadphones = true
            }
        }
        #endif
        BriefSpeaker.shared.speakIfWanted(text)
    }

    @MainActor private final class Draft { var text = ""; var first: Date?; var shownAt = Date.distantPast }

    /// The brief as it's being written, shown before it's finished (0.62.1).
    /// `tapped`: when the user asked, so what came before the call counts too.
    private func written(_ request: BriefRequest, by client: ClaudeClient, for id: UUID) async throws -> String {
        let start = askedAt ?? Date(), sent = Date()
        askedAt = nil
        let d = Draft()
        let reply = try await client.send(request, meeting: meeting.id) { [weak self] new in
            guard let self else { return }
            if d.first == nil { d.first = Date() }
            d.text += new
            // A few times a second is as fast as anyone reads.
            guard Date().timeIntervalSince(d.shownAt) > 0.3 else { return }
            d.shownAt = Date()
            // Once the first part is whole: the headline never types itself under the reader's eyes.
            if let b = BriefJSON.parse(d.text), !b.what.isEmpty, !b.stands.isEmpty { self.drafting[id] = b }
        }
        let now = Date(), size = request.instructions.count + request.background.count + request.meetingSoFar.count + request.ask.count
        BriefPace.add(BriefPace(at: now, sent: sent.timeIntervalSince(start), first: (d.first ?? now).timeIntervalSince(start), done: now.timeIntervalSince(start), size: size, model: client.model))
        return reply
    }

    /// Reads Claude's reply as a structured brief; falls back to plain text so something always shows.
    nonisolated static func structured(_ reply: String) -> BriefData {
        if let data = BriefJSON.parse(reply) { return data }
        return BriefJSON.fallback(BriefParser.parse(reply).brief)
    }

    /// One brief over the last few minutes or the whole meeting. Closes the current lap first, without its own brief.
    func brief(scope: Scope) async {
        if !currentLapText.isEmpty || !carryPieces.isEmpty { await lap(briefIt: false) }
        guard !meeting.laps.isEmpty else {
            notice = "Nothing heard yet."
            return
        }
        let range: ClosedRange<Int>
        switch scope {
        case .whole:
            range = 1...meeting.laps.count
        case .minutes(let m):
            range = Self.lapRange(laps: meeting.laps, since: Date().addingTimeInterval(-Double(m) * 60))
        }
        var r = Rebrief(id: UUID(), createdAt: Date(), fromLap: range.lowerBound, toLap: range.upperBound,
                        text: nil, error: nil)
        r.scopeLabel = scope.label
        meeting.rebriefs.append(r)
        persist()
        runRebrief(id: r.id)
    }

    /// Laps that ended after `since`, always including at least the latest lap.
    nonisolated static func lapRange(laps: [Lap], since: Date) -> ClosedRange<Int> {
        let last = laps.map(\.number).max() ?? 1
        let first = laps.filter { $0.endedAt >= since }.map(\.number).min() ?? last
        return first...last
    }

    /// One brief over the last `lastN` laps. Closes the current lap first if anything was heard.
    func rebrief(lastN: Int) async {
        if !currentLapText.isEmpty { await lap() }
        guard let range = BriefPrompt.lapRange(lapCount: meeting.laps.count, lastN: lastN) else {
            notice = "Take a lap first."
            return
        }
        let r = Rebrief(id: UUID(), createdAt: Date(), fromLap: range.lowerBound, toLap: range.upperBound,
                        text: nil, error: nil)
        meeting.rebriefs.append(r)
        persist()
        runRebrief(id: r.id)
    }

    func runRebrief(id: UUID) {
        guard let i = meeting.rebriefs.firstIndex(where: { $0.id == id }) else { return }
        guard let client = ClaudeClient.current() else {
            meeting.rebriefs[i].error = ClaudeError.noKey.userMessage
            persist()
            return
        }
        let r = meeting.rebriefs[i]
        meeting.rebriefs[i].error = nil
        let sentFiles = BriefPrompt.unsentFileIDs(meeting)
        guard let request = BriefPrompt.rebrief(meeting: meeting, range: r.fromLap...r.toLap, startPiece: stretchStart[id] ?? 0,
                                                past: contextPast(),
                                                glossary: store.glossary, people: store.people) else { return }
        working.insert(id)
        Task {
            var data: BriefData?
            var failure: String?
            var rejected = false
            do {
                data = Self.structured(try await self.written(request, by: client, for: id))
                if let data { self.learn(data.terms.map { GlossaryTerm(term: $0.term, meaning: $0.meaning) }) }
            } catch {
                failure = ClaudeClient.message(for: error)
                rejected = Self.rejectedRequest(error)
            }
            if let j = self.meeting.rebriefs.firstIndex(where: { $0.id == id }) {
                if let data {
                    self.applyPhotoNotes(data.photos)
                    self.meeting.rebriefs[j].briefData = data
                    self.meeting.rebriefs[j].text = data.plainText
                    self.markFilesSent(sentFiles, failed: false)
                    self.readAloud(data.what)
                }
                if rejected { self.markFilesSent(sentFiles, failed: true) }
                self.meeting.rebriefs[j].error = failure
            }
            self.drafting[id] = nil
            self.working.remove(id)
            self.persist()
        }
    }

    // MARK: Mistaken starts (0.8.1)

    /// For this long after Start, End reads Discard: one tap and the recording is gone.
    nonisolated static let discardWindow: TimeInterval = 30
    /// A recording shorter than this with no brief, Ask or re-brief is put aside without a summary when it ends.
    nonisolated static let tinyLength: TimeInterval = 120

    private var discarded = false
    // MARK: The wrap-up (0.66)

    @Published private(set) var wrapping = false
    @Published private(set) var wrapProblem: String?
    /// The user looked at the wrap-up in this meeting: from then on it keeps itself current. Until then nothing is sent for it.
    @Published private(set) var wrapWanted = false
    private var wrapSent = 0
    private var wrapAgain = false

    /// Everything heard, with what came in since the last brief.
    private var allWords: String { (meeting.laps.map(\.transcript) + [currentLapText]).filter { !$0.isEmpty }.joined(separator: " ") }

    /// Opened: brought up to date, and kept that way.
    func openWrap() {
        let first = !wrapWanted
        wrapWanted = true
        if first || wrapStale(after: 60) { Task { await updateWrap() } }
    }

    private func wrapStale(after seconds: TimeInterval) -> Bool { Date().timeIntervalSince(meeting.wrap?.updatedAt ?? .distantPast) > seconds && allWords.count > wrapSent + 80 }

    /// Every half minute while recording: after five minutes, when enough was said to matter.
    func keepWrapCurrent() {
        guard wrapWanted, isListening, !wrapping, !Features.paused, wrapStale(after: 290), allWords.count > wrapSent + 600 else { return }
        Task { await updateWrap() }
    }

    /// The last words go in first, then everything after this is marked.
    func wrapUpNow() async {
        wrapWanted = true
        await updateWrap()
        guard wrapProblem == nil else { return }
        if meeting.wrap?.wrappedAt == nil { meeting.wrap?.wrappedAt = Date() }
        persist()
    }

    func updateWrap() async {
        guard !wrapping else { wrapAgain = true; return }
        let all = allWords, new = WrapPrompt.since(wrapSent, in: all).trimmingCharacters(in: .whitespacesAndNewlines)
        var wrap = meeting.wrap ?? WrapUp()
        guard !new.isEmpty else {
            if wrap.isEmpty { wrapProblem = "Nothing heard yet." } else { wrapProblem = nil }
            return
        }
        guard let client = ClaudeClient.current() else { wrapProblem = ClaudeError.noKey.userMessage; return }
        wrapping = true
        wrapProblem = nil
        let refs = wrap.lines.map(\.id), everyone = store.everyone.map { Person(name: $0, role: "") }, me = AppSettings.userName
        let request = WrapPrompt.request(meeting, wrap: wrap, new: new, notes: meeting.laps.flatMap { $0.notes ?? [] } + pendingNotes, names: Array(Set((meeting.attendees ?? []) + store.everyone)).sorted(), glossary: store.glossary)
        do {
            guard var heard = WrapPrompt.parse(try await client.send(request, job: .note, meeting: meeting.id)) else { throw ClaudeError.badResponse }
            // Full names; a first name two people share stays a first name.
            for i in heard.lines.indices {
                guard let o = heard.lines[i].owner else { continue }
                heard.lines[i].owner = ["you", "me", "the reader"].contains(o.lowercased()) ? (me.isEmpty ? "You" : me) : MeetingFocus.matchPerson(o, people: everyone)?.name ?? o
            }
            // The user may have fixed a line while it was being written.
            wrap = meeting.wrap ?? wrap
            wrap.take(heard, refs: refs, at: Date())
            wrap.updatedAt = Date()
            meeting.wrap = wrap
            wrapSent = all.count
            persist()
        } catch { wrapProblem = ClaudeClient.message(for: error) }
        wrapping = false
        if wrapAgain { wrapAgain = false; await updateWrap() }
    }

    func fixWrap(_ id: UUID, text: String, owner: String?, due: String?, kind: WrapUp.Kind) {
        meeting.wrap?.fix(id, text: text, owner: owner, due: due, kind: kind, at: Date())
        persist()
    }
    func dropWrap(_ id: UUID) {
        guard let i = meeting.wrap?.lines.firstIndex(where: { $0.id == id }) else { return }
        if meeting.wrap?.wrappedAt != nil { meeting.wrap?.lines[i].goneAt = Date(); meeting.wrap?.lines[i].fixed = true } else { meeting.wrap?.lines.remove(at: i) }
        persist()
    }

    /// Briefs still being written, and when the last one was asked for.
    @Published private(set) var drafting: [UUID: BriefData] = [:]
    private var askedAt: Date?

    /// True during the first seconds after Start, before anything was sent: no lap closed, no brief or Ask under
    /// way (Fable review #4: a brief already sent made "nothing sent" untrue).
    func inDiscardWindow(now: Date = Date()) -> Bool {
        isListening && !Demo.isOn && now.timeIntervalSince(meeting.startedAt) < Self.discardWindow
            && meeting.laps.isEmpty && working.isEmpty && !noteWriting && pendingNotes.isEmpty && !Self.hasBriefs(meeting)
    }

    /// A brief, re-brief, Ask, note or photo: signs the recording was a real meeting (notes and photos, Fable #12).
    nonisolated static func hasBriefs(_ m: Meeting) -> Bool {
        m.laps.contains { $0.brief != nil || $0.briefData != nil || !($0.notes ?? []).isEmpty || !($0.photos ?? []).isEmpty }
            || !m.rebriefs.isEmpty || !(m.liveAsks ?? []).isEmpty
            || (m.items ?? []).contains { $0.note != nil } || !(m.files ?? []).isEmpty || !(m.savedForLater ?? []).isEmpty || !(m.actions ?? []).isEmpty
    }

    /// Too short and untouched to be a real meeting: no summary, kept in Recently Deleted, and Home offers Undo.
    nonisolated static func isTiny(_ m: Meeting) -> Bool {
        ((m.endedAt ?? Date()).timeIntervalSince(m.startedAt)) < tinyLength && !hasBriefs(m)
    }

    private func stopListening(throwAway: Bool = false) async -> [String] {
        let rest = await transcriber.stop(throwAway: throwAway)
        isListening = false
        if ActiveMeeting.shared.session === self { ActiveMeeting.shared.session = nil }
        LiveActivityController.end()
        Platform.keepAwake(false)
        return rest
    }

    /// Throws the recording away: nothing kept, nothing sent to Claude.
    func discard() async {
        guard isListening else { return }
        discarded = true
        BriefPrompt.live[meeting.id] = nil
        for t in briefTasks.values { t.cancel() }
        briefTasks = [:]
        for p in pendingPhotos { PhotoStore.delete(p.id) }
        pendingPhotos = []
        _ = await stopListening(throwAway: true)
        store.delete(meeting.id)
        DeviceLink.shared.finish(self, kept: nil)
    }

    /// Stops listening, keeps what was heard as a last lap, and writes the summary.
    func end() async {
        guard isListening else { return }
        let rest = await stopListening()
        TubeDrums.play(.end)
        placeVoices(transcriber.heard)
        if !rest.isEmpty || !pendingNotes.isEmpty || !carryPieces.isEmpty { closeLap(pieces: rest) }
        keepVoices()
        meeting.endedAt = Date()
        meeting.items?.close(at: Date(), lap: meeting.laps.count, piece: meeting.laps.last?.threadPieces.count ?? 0)
        persist()
        if meeting.laps.isEmpty && !Self.hasBriefs(meeting) {
            store.delete(meeting.id) // nothing was heard or added; don't keep an empty meeting
            DeviceLink.shared.finish(self, kept: nil)
            return
        }
        if Self.isTiny(meeting) {
            // Most likely a mistaken start: no summary, nothing sent. Home shows Undo for a few seconds.
            store.softDelete(meeting.id)
            store.recentlyPutAside = meeting.id
            DeviceLink.shared.finish(self, kept: nil)
            return
        }
        DeviceLink.shared.finish(self, kept: meeting.id)
        SummaryQueue.add(meeting.id)
        SummaryQueue.resume(store: store)
    }

    /// Report gaps from the status pages of projects this meeting seems to be about (0.8).
    var projectGaps: [(project: String, gaps: [String])] {
        StatusBook.related(meeting, projects: store.projects, past: store.keptMeetings)
            .filter { !$0.openGaps.isEmpty }.map { (project: $0.name, gaps: $0.openGaps) }
    }

    /// Puts names on everything said so far, as voices become clear.
    private func placeVoices(_ h: VoiceFollower.Heard?) {
        guard let h, !discarded, meeting.endedAt == nil else { return }
        if AppSettings.knowVoices {
            for v in h.book.voices where v.seconds >= 4 && voiceNames[v.id] == nil {
                if let n = VoiceBook.match(v.vector, among: KnownVoices.shared.people), !voiceNames.values.contains(n) {
                    voiceNames[v.id] = n
                    knownHere.insert(v.id)
                }
            }
        }
        // Two voices that turned out to be one keep the name either had.
        for (id, n) in voiceNames where h.book.resolve(id) != id {
            voiceNames[id] = nil
            if voiceNames[h.book.resolve(id)] == nil { voiceNames[h.book.resolve(id)] = n }
        }
        relabel(h)
        lookForNames()
    }

    private func relabel(_ h: VoiceFollower.Heard) {
        var changed = false
        for i in meeting.laps.indices {
            guard let t = times[meeting.laps[i].id] else { continue }
            let now = said(t)
            if now != meeting.laps[i].said { meeting.laps[i].said = now; changed = true }
        }
        var list: [MeetingVoice] = []
        for v in h.book.voices.sorted(by: { $0.id < $1.id }) where v.seconds >= 3 {
            let l = label(v.id)
            if let i = list.firstIndex(where: { $0.label == l }) { list[i].seconds += v.seconds } else {
                list.append(MeetingVoice(label: l, seconds: v.seconds.rounded(), known: knownHere.contains(v.id) ? true : nil))
            }
        }
        let mine = h.mine.reduce(0) { $0 + $1.end - $1.start }
        if mine >= 3, !list.contains(where: { $0.label == VoiceLabel.you }) { list.insert(MeetingVoice(label: VoiceLabel.you, seconds: mine.rounded()), at: 0) }
        let next = list.isEmpty ? nil : list
        // Seconds alone aren't worth a save each time.
        let names = next?.map(\.label) != meeting.voices?.map(\.label)
        meeting.voices = next
        if changed || names { persist() }
    }

    private func label(_ id: Int) -> String {
        if let n = voiceNames[id] { return n }
        if voiceNumbers[id] == nil { voiceNumbers[id] = (voiceNumbers.values.max() ?? 0) + 1 }
        return VoiceLabel.unnamed(voiceNumbers[id] ?? 1)
    }

    /// Who said each phrase, as far as it's clear.
    private func said(_ t: [TimedText?]) -> [String]? {
        guard let h = transcriber.heard, !h.turns.isEmpty || !h.mine.isEmpty else { return nil }
        let out = t.map { p -> String in
            guard let p else { return "" }
            let mine = h.mine.reduce(0) { $0 + max(0, min($1.end, p.end) - max($1.start, p.start)) }
            if mine > (p.end - p.start) * 0.5 { return VoiceLabel.you }
            return VoiceMatch.voice(from: p.start, to: p.end, in: h.turns, resolve: h.book.resolve).map(label) ?? ""
        }
        return out.contains { !$0.isEmpty } ? out : nil
    }

    /// The last few things said and by whom, for the live screen.
    var talking: [VoiceLabel.Run] {
        guard let now = said(transcriber.settledTimes), now.count == transcriber.settledPieces.count else {
            guard let l = meeting.laps.last, let s = l.said, let p = l.pieces, transcriber.settledPieces.isEmpty else { return [] }
            return VoiceLabel.runs(p, s).suffix(4)
        }
        return VoiceLabel.runs(transcriber.settledPieces, now).suffix(4)
    }

    /// A voice worth asking about: heard for a while, no name yet.
    var unnamedVoice: MeetingVoice? {
        (meeting.voices ?? []).first { !$0.isNamed && $0.seconds >= 8 && !askLater.contains($0.label) }
    }

    /// Who it could be: invited or listed, and not already one of the voices.
    var voiceChoices: [String] {
        let taken = Set((meeting.voices ?? []).map { KnowHow.plain($0.label) })
        let me = KnowHow.plain(AppSettings.userName)
        let others = speakerChoices.filter { !taken.contains(KnowHow.plain($0)) && KnowHow.plain($0) != me }
        return (taken.contains("you") ? [] : [VoiceLabel.you]) + others
    }

    func askAboutVoiceLater(_ label: String) { askLater.insert(label); lookForNames() }

    // MARK: Who it probably is (0.58)

    /// Everything said so far and by whom, also what isn't in a lap yet.
    private var voiceLines: [VoiceLine] {
        var out = meeting.voiceLines
        if let now = said(transcriber.settledTimes), now.count == transcriber.settledPieces.count {
            out += VoiceLabel.runs(transcriber.settledPieces, now).map { VoiceLine(who: $0.who, text: $0.text) }
        }
        return out
    }

    private func guessed(_ label: String, _ lines: [VoiceLine]) -> VoiceGuess? {
        VoiceGuess.about(label, lines: lines, invited: meeting.attendees ?? [], people: store.people.map(\.name), me: store.myFullName,
                         voices: meeting.voices ?? [], not: VoiceNo.names(meeting.id, label), past: past)
    }

    /// What earlier meetings say about who could be here (0.60), worked out again when the title changes.
    private var pastKept: (key: String, past: VoiceHistory)?
    private var past: VoiceHistory {
        let key = meeting.title
        if let have = pastKept, have.key == key { return have.past }
        let made = VoiceHistory.about(meeting, in: store.keptMeetings)
        pastKept = (key, made)
        return made
    }

    private func lookForNames() {
        let open = (meeting.voices ?? []).filter { !$0.isNamed && $0.seconds >= 3 && !askLater.contains($0.label) }
        guard !open.isEmpty else { if guess != nil { guess = nil }; return }
        let lines = voiceLines
        // The one being asked about stays while it still holds.
        let next = open.sorted { a, b in a.label == guess?.label && b.label != guess?.label }.lazy.compactMap { self.guessed($0.label, lines) }.first
        if next != guess { guess = next }
    }

    /// Yes: the voice gets the name on everything it said, with Undo.
    func sayYes(_ g: VoiceGuess, _ name: String) {
        let before = meeting, ids = (transcriber.heard?.book.voices ?? []).filter { label($0.id) == g.label }.map(\.id)
        let lines = voiceLines.filter { $0.who == g.label }.count
        nameVoice(g.label, name)
        guess = nil
        lookForNames()
        let who = VoiceGuess.first(name)
        let mark = UUID()
        namedMark = mark
        named = ("That\u{2019}s \(who). \(lines == 1 ? "1 line" : "\(lines) lines") named", { [weak self] in self?.takeBack(g, name, ids, before) })
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 8_000_000_000)
            if self?.namedMark == mark { self?.named = nil }
        }
    }
    private var namedMark: UUID?

    private func takeBack(_ g: VoiceGuess, _ name: String, _ ids: [Int], _ before: Meeting) {
        named = nil
        for i in ids { voiceNames[i] = nil }
        // What the AI wrote before the name went in, as it was; anything written since stays.
        for i in meeting.laps.indices {
            guard let l = before.laps.first(where: { $0.id == meeting.laps[i].id }) else { continue }
            meeting.laps[i].said = l.said
            if l.briefData != nil || l.brief != nil { meeting.laps[i].briefData = l.briefData; meeting.laps[i].brief = l.brief }
        }
        for i in meeting.rebriefs.indices { if let r = before.rebriefs.first(where: { $0.id == meeting.rebriefs[i].id }), r.briefData != nil || r.text != nil { meeting.rebriefs[i] = r } }
        for i in (meeting.liveAsks ?? []).indices { if let a = before.liveAsks?.first(where: { $0.id == meeting.liveAsks?[i].id }), a.answer != nil { meeting.liveAsks?[i] = a } }
        meeting.voices = before.voices
        if let h = transcriber.heard { relabel(h) }
        persist()
        lookForNames()
        Platform.announce("Taken back")
    }

    /// No: that name isn't offered for this voice again.
    func sayNo(_ g: VoiceGuess) {
        VoiceNo.add(g, meeting.id)
        guess = nil
        lookForNames()
    }

    /// Why the first one is first, when earlier meetings say so: "Kim spoke in 3 of the last 4 “Orion sync” meetings."
    func reason(for label: String) -> String? {
        let r = VoiceGuess.ranked(label, lines: voiceLines, invited: meeting.attendees ?? [], people: store.people.map(\.name), me: store.myFullName, voices: meeting.voices ?? [], not: VoiceNo.names(meeting.id, label), past: past)
        guard let top = r.first, choices(for: label).first == top.name, let c = top.clues.first(where: { !$0.isHere }) else { return nil }
        return VoiceGuess.words(c)
    }

    /// Likeliest first: names with a clue, then the invite, then the people list.
    func choices(for label: String) -> [String] {
        let no = VoiceNo.names(meeting.id, label), all = voiceChoices.filter { !no.contains($0) }
        let likely = VoiceGuess.ranked(label, lines: voiceLines, invited: meeting.attendees ?? [], people: store.people.map(\.name), me: store.myFullName, voices: meeting.voices ?? [], not: no, past: past).map(\.name)
        // Someone from earlier meetings can be neither invited nor in People (0.60).
        let firsts = likely
        // "You" only leads when something points to it.
        return firsts + all.filter { !firsts.contains($0) && $0 != VoiceLabel.you } + (firsts.contains(VoiceLabel.you) || !all.contains(VoiceLabel.you) ? [] : [VoiceLabel.you])
    }

    /// Something it said, to know the voice by.
    func lastSaid(by label: String) -> String? {
        voiceLines.last { $0.who == label && VoiceGuess.Words.count($0.text) >= 3 }.map { LiveMeetingView.tail($0.text, words: 14) }
    }

    /// Sample data for the pictures.
    func pretendVoices() { lookForNames() }

    /// The user says whose voice it is.
    func nameVoice(_ from: String, _ to: String) {
        let h = transcriber.heard
        guard h != nil || Demo.isOn else { return }
        let n = to.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !n.isEmpty, n != from else { return }
        for v in h?.book.voices ?? [] where label(v.id) == from { voiceNames[v.id] = n; knownHere.remove(v.id) }
        meeting = meeting.namingVoice(from, n)
        if let h { relabel(h) }
        persist()
        Platform.announce("That's \(n)")
    }

    /// What each voice sounded like, until the app closes, so one can be turned on when it's named afterwards.
    private func keepVoices() {
        guard let h = transcriber.heard else { return }
        relabel(h)
        VoiceMemory.shared.keep(Dictionary(h.book.voices.filter { $0.seconds >= 8 }.map { (label($0.id), $0.vector) }, uniquingKeysWith: { a, _ in a }), for: meeting.id)
    }

    /// Tags who was talking in a lap. Later briefs and the summary use the names.
    func tagSpeakers(lapID: UUID, speakers: [String]) {
        guard let i = meeting.laps.firstIndex(where: { $0.id == lapID }) else { return }
        meeting.laps[i].speakers = speakers.isEmpty ? nil : speakers
        persist()
    }

    /// Renames the meeting. An empty name puts back the default.
    func rename(_ title: String) {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        meeting.title = t.isEmpty ? Meeting.defaultTitle(for: meeting.startedAt) : t
        persist()
    }

    /// It's this one on the calendar (0.62.1): its name, who's invited and what the invite says, as if it had been found at the start.
    func use(_ m: UpcomingMeeting) {
        let invite = CalendarReminders.shared.invite(for: m)
        meeting.title = store.seriesName(forCalendarTitle: m.title) ?? m.title
        let people = invite?.attendees ?? m.attendees
        if !people.isEmpty { meeting.attendees = people }
        if let a = invite?.agenda { meeting.agenda = a }
        let items = AgendaText.fromInvite(invite?.agenda)
        if (meeting.items ?? []).isEmpty, !items.isEmpty { meeting.items = items }
        persist()
    }
    var isUnnamed: Bool { meeting.title == Meeting.defaultTitle(for: meeting.startedAt) }

    /// Saves this meeting, keeping what was changed elsewhere meanwhile: the summary, title and actions the
    /// Summarizer wrote, archive or delete, and speaker tags made on the meeting's page.
    // MARK: Project and context (0.9.2)

    /// The meeting's project: chosen, or worked out from its title, series and topics.
    /// The project and what's still open on it, worked out once per change rather than on every transcript update
    /// (Fable 0.9.2 #3): the key covers this meeting's project, title, briefs and saved lines, and the store's size.
    private var focusCache: (key: String, project: String?, open: [MeetingFocus.OpenItem])?
    private var focusKey: String {
        "\(meeting.project ?? "")|\(aboutNone)|\(meeting.title)|\(meeting.laps.count)|\(meeting.rebriefs.count)|"
            + "\((meeting.savedForLater ?? []).count)|\(store.meetings.count)|\(store.projects.count)|\(store.projects.map(\.updatedAt).max()?.timeIntervalSince1970 ?? 0)"
    }
    private func focusComputed() -> (project: String?, open: [MeetingFocus.OpenItem]) {
        let k = focusKey
        if let c = focusCache, c.key == k { return (c.project, c.open) }
        let p = aboutNone ? nil : MeetingFocus.project(meeting, projects: store.projects, past: store.keptMeetings)
        let open: [MeetingFocus.OpenItem]
        if let p {
            open = MeetingFocus.stillOpen(project: p, page: store.project(named: p), meetings: store.keptMeetings, excluding: meeting.id)
        } else {
            // No project yet: what was saved in this meeting still shows.
            open = (meeting.savedForLater ?? []).map { MeetingFocus.OpenItem(kind: .saved, text: $0, since: meeting.startedAt) }
        }
        focusCache = (k, p, open)
        return (p, open)
    }

    var focusProject: String? { focusComputed().project }

    var focusPage: ProjectStatus? { focusProject.flatMap { store.project(named: $0) } }

    var focusActions: [(meeting: Meeting, item: ActionItem)] {
        focusProject.map { MeetingFocus.openActions(project: $0, meetings: store.keptMeetings) } ?? []
    }

    var focusJira: [JiraItem] {
        guard let p = focusProject, let key = store.jiraProject(forPage: p) else { return [] }
        return store.jira.items.filter { $0.project == key && !$0.isDone && ($0.isInitiative || $0.isEpic || $0.sprint != nil) }
    }

    /// Past meetings that go with briefs: this series, then this project, then the most recent. Also refreshes the
    /// project text and still-open list the brief builders read (BriefPrompt.live).
    func contextPast() -> [Meeting] {
        let p = focusProject
        // The user's standing notes that fit the title, the topics so far and what was just said (0.10).
        let lately = [meeting.title, MeetingTopics.topicsSoFar(meeting).joined(separator: " . ")] + meeting.laps.suffix(6).map(\.transcript)
        let standing = store.standingText(about: lately.joined(separator: " . "), projects: p.map { [$0] } ?? [])
        BriefPrompt.live[meeting.id] = BriefPrompt.LiveContext(
            focus: (coversAll ? MeetingFocus.allText(store.followedPages) : "") + MeetingFocus.focusText(project: p, page: focusPage, actions: focusActions, jira: focusJira, off: contextOff) + store.projectOrderText + standing + store.learned.styleText("brief") + store.learned.correctionsText(meeting.id),
            stillOpen: Array(stillOpen.filter { $0.kind == .question }.map(\.text).prefix(12)),
            changeable: contextOff.contains(.actions) ? "" : MeetingFocus.changeable(focusActions.filter { $0.meeting.id != meeting.id }))
        return MeetingFocus.past(for: meeting, project: p, all: store.meetings, limit: AppSettings.pastMeetingCount,
                                 useSeries: !contextOff.contains(.series))
    }

    /// The line on the live screen saying what goes with briefs.
    var contextLine: String {
        // Only what actually goes: past meetings with a summary, and none when past meetings are turned off.
        let series = AppSettings.pastMeetingCount == 0 ? 0 : MeetingLibrary.seriesName(meeting).map { s in
            store.keptMeetings.filter {
                $0.id != meeting.id && !($0.summary ?? "").isEmpty
                    && MeetingLibrary.seriesName($0).map(MeetingLibrary.key) == MeetingLibrary.key(s)
            }.prefix(min(3, AppSettings.pastMeetingCount)).count
        } ?? 0
        return MeetingFocus.usedLine(project: focusProject, seriesCount: series, page: focusPage,
                                     actions: focusActions.count, jira: focusJira.count, off: contextOff)
    }

    /// Still open on the meeting's project, with those answered in this meeting last.
    var stillOpen: [MeetingFocus.OpenItem] { focusComputed().open }

    /// Who could answer something still open: whoever covers its area on the meeting's project.
    func canAnswer(_ item: MeetingFocus.OpenItem) -> String? {
        let page = focusPage
        guard let area = store.knowHow.area(for: item.text, tagged: page?.gapAreas[MeetingLibrary.key(item.text)]) else { return nil }
        return store.whoCanAnswer(item.text, in: area, on: page.map { [$0.name] } ?? []).first?.name
    }

    func isAnswered(_ item: MeetingFocus.OpenItem) -> Bool {
        (meeting.answeredOpen ?? []).contains { MeetingLibrary.key($0) == MeetingLibrary.key(item.text) }
    }

    func setAnswered(_ item: MeetingFocus.OpenItem, _ on: Bool) {
        var list = meeting.answeredOpen ?? []
        list.removeAll { MeetingLibrary.key($0) == MeetingLibrary.key(item.text) }
        if on { list.append(item.text) }
        meeting.answeredOpen = list.isEmpty ? nil : list
        persist()
    }

    /// "No project" was chosen: it isn't guessed again from the name, so a meeting about all of them isn't read as one (0.73). For this recording only; nothing new is saved.
    private var aboutNone: Bool { choseNone || coversAll }
    private var choseNone = false
    /// All projects (0.76): chosen here, or the last time a meeting of this name was.
    var coversAll: Bool { meeting.project == nil && (allHere ?? store.work.isOn(Self.allKey(meeting.title), usually: false)) }
    private var allHere: Bool?
    private static func allKey(_ title: String) -> String { "allprojects:" + MeetingLibrary.key(title) }

    /// Names the meeting's project (and the meeting, if it has no name yet).
    func setProject(_ name: String?) {
        let t = name?.trimmingCharacters(in: .whitespacesAndNewlines)
        // Remembered for this regular meeting, either way; not for one that has no name of its own.
        let all = t == MeetingFocus.allProjects, key = Self.allKey(meeting.title)
        if meeting.title != Meeting.defaultTitle(for: meeting.startedAt), all != store.work.isOn(key, usually: false) { store.changeWork { $0.set(key, all) } }
        allHere = all
        if all {
            meeting.project = nil
            choseNone = false
            suggestedProject = nil
            suggestionDismissed = true
            persist()
            return
        }
        meeting.project = (t?.isEmpty ?? true) ? nil : t
        choseNone = meeting.project == nil
        if choseNone { suggestionDismissed = true }
        if let t, !t.isEmpty, meeting.title == Meeting.defaultTitle(for: meeting.startedAt) { meeting.title = t }
        suggestedProject = nil
        persist()
    }

    func dismissSuggestion() { suggestedProject = nil; suggestionDismissed = true }
    private var suggestionDismissed = false

    /// After a brief: suggest a project if there isn't one, and mark still-open items it answered.
    private func afterBrief(_ data: BriefData) {
        if meeting.project == nil, !coversAll, !suggestionDismissed, suggestedProject == nil {
            suggestedProject = MeetingFocus.suggestion(meeting, projects: store.projects, past: store.keptMeetings)
                ?? (MeetingFocus.project(meeting, projects: store.projects, past: store.keptMeetings))
        }
        if let answered = data.answered, !answered.isEmpty {
            for i in MeetingFocus.answeredBy(answered, in: stillOpen) where !isAnswered(i) {
                var list = meeting.answeredOpen ?? []
                list.append(i.text)
                meeting.answeredOpen = list
            }
        }
    }

    /// Claude refused the request itself (400: a document it can't read), not a network or busy error: only then is a
    /// file set aside; offline or busy, it waits for the next brief (data review 0.9.2 #5).
    /// The stored list wins by id (ticks, edits, Claude's summary actions); actions only the session has are added.
    nonisolated static func mergeActions(stored: [ActionItem]?, session: [ActionItem]?) -> [ActionItem]? {
        guard let kept = stored else { return session }
        return kept + (session ?? []).filter { a in !kept.contains { $0.id == a.id } }
    }

    /// Actions the user made from notes stay; Claude's are added unless they say the same thing.
    nonisolated static func keepMade(_ made: [ActionItem], adding claude: [ActionItem]) -> [ActionItem] {
        made + claude.filter { new in !made.contains { MeetingFocus.sameText($0.text, new.text) } }
    }

    nonisolated static func rejectedRequest(_ error: Error) -> Bool {
        if case ClaudeError.http(let status, _) = error { return status == 400 || status == 413 }
        return false
    }

    /// Files that went with a brief: on success they've been read; on failure they're set aside so the next brief
    /// isn't stuck on them (Fable 0.9.2 #2). Files added while the brief was in flight still go with the next one.
    private func markFilesSent(_ ids: [UUID], failed: Bool) {
        guard !ids.isEmpty, var files = meeting.files else { return }
        var names: [String] = []
        for i in files.indices where ids.contains(files[i].id) && files[i].seen != true {
            files[i].seen = true
            names.append(files[i].name)
        }
        meeting.files = files
        if failed, !names.isEmpty {
            notice = "The AI couldn't read \(names.joined(separator: ", ")). It's kept with the meeting; try the brief again without it."
        }
    }

    #if DEBUG
    /// Tests only: as if a meeting were recording, without the microphone.
    func pretendListening() { isListening = true }
    #endif

    private func persist() {
        // A discarded recording never comes back, even if a brief lands afterwards (Fable review #4).
        guard !discarded else { return }
        if let stored = store.meeting(meeting.id) {
            if meeting.summary == nil, let summary = stored.summary {
                meeting.summary = summary
                if meeting.title == Meeting.defaultTitle(for: meeting.startedAt) { meeting.title = stored.title }
            }
            // Store wins by id: ticks, edits and Claude's summary actions are never written over (Fable 0.9.2 #1).
            if stored.actions != nil { meeting.actions = Self.mergeActions(stored: stored.actions, session: meeting.actions) }
            // A receipt written after the meeting ended is never put back to a waiting card (0.9.6).
            for i in (meeting.liveAsks ?? []).indices {
                guard let id = meeting.liveAsks?[i].id, let kept = stored.liveAsks?.first(where: { $0.id == id }) else { continue }
                meeting.liveAsks?[i].changes = ChatChange.merge(meeting.liveAsks?[i].changes, kept.changes)
            }
            meeting.archived = stored.archived
            meeting.deletedAt = stored.deletedAt
            // Once it has ended, voices are named on the meeting's own page, and words can come from a Teams transcript (0.14).
            if meeting.endedAt != nil, stored.endedAt != nil {
                meeting.voices = stored.voices
                meeting.items = stored.items
                meeting.summary = stored.summary ?? meeting.summary
                meeting.record = stored.record ?? meeting.record
                for i in meeting.laps.indices {
                    guard let l = stored.laps.first(where: { $0.id == meeting.laps[i].id }) else { continue }
                    meeting.laps[i].said = l.said; meeting.laps[i].pieces = l.pieces; meeting.laps[i].transcript = l.transcript
                }
            }
            for i in meeting.laps.indices where meeting.laps[i].speakers == nil {
                meeting.laps[i].speakers = stored.laps.first(where: { $0.id == meeting.laps[i].id })?.speakers
            }
        }
        store.save(meeting)
    }

    private func learn(_ terms: [GlossaryTerm]) {
        guard !terms.isEmpty else { return }
        let f = DateFormatter()
        f.dateFormat = "MMM d"
        let from = "\(meeting.title), \(f.string(from: meeting.startedAt))"
        store.addTerms(terms.map { var t = $0; t.addedFrom = from; return t })
        transcriber.contextualStrings = store.glossary.map(\.term)
    }
}

/// Writes a meeting's title and summary. Used at the end of a meeting and from a past meeting's page.
enum Summarizer {
    /// Project names already in use: status pages first, then past summaries, most used first (at most 20).
    @MainActor
    static func knownProjects(_ store: MeetingStore, except id: UUID) -> [String] {
        var counts: [String: (name: String, n: Int)] = [:]
        for p in store.projects where !store.knowHow.isTeam(p) { counts[MeetingLibrary.key(p.name)] = (p.name, 1000) }
        for m in store.keptMeetings where m.id != id {
            for name in m.record?.projects ?? [] {
                let k = MeetingLibrary.key(name)
                counts[k] = (counts[k]?.name ?? name, (counts[k]?.n ?? 0) + 1)
            }
        }
        return counts.values.sorted { $0.n > $1.n }.prefix(20).map(\.name)
    }

    /// An answer with no text or one the app couldn't read: worth one more try with another model.
    /// The reader's position on each project this meeting seems to be about, for the summary (0.9.2).
    @MainActor
    static func positions(for meeting: Meeting, store: MeetingStore) -> String {
        var pages = StatusBook.related(meeting, projects: store.projects, past: store.keptMeetings)
        if let p = meeting.project, let page = store.project(named: p), !pages.contains(where: { $0.id == page.id }) { pages.insert(page, at: 0) }
        return pages.prefix(3).map(\.positionText).filter { !$0.isEmpty }.joined(separator: "\n")
    }

    static func worthRetrying(_ e: ClaudeError) -> Bool {
        switch e {
        case .badResponse, .noText: return true
        default: return false
        }
    }

    @MainActor
    static func summarize(meetingID: UUID, store: MeetingStore, foldStatus: Bool = true, quietly: Bool = false) async -> String? {
        // A series that's for a whole team stays that way (0.44).
        store.takeSeriesTeam(meetingID)
        guard let meeting = store.meeting(meetingID) else { return nil }
        let team = store.wholeTeam(meeting.project)
        let about = (meeting.project.map { [$0] } ?? []) + MeetingLibrary.projects(of: meeting)
        let own = Array(store.knowHow.notes(about: meeting.title + " " + meeting.laps.map(\.transcript).joined(separator: " "), projects: about).prefix(30))
        // The user's saved answers go numbered with the notes, so a meeting that says otherwise is caught (0.10).
        let pages = StatusBook.related(meeting, projects: store.projects, past: store.keptMeetings).map(\.name) + about
        let answers = store.answers(on: Set(pages.map(ProjectStatus.key))).prefix(10)
        let notes = own + answers.map { a in StandingNote(text: "\(a.gap.text) \(a.gap.answer ?? "")", scope: .project, about: a.project) }
        let org = store.knowHow.orgText
        let standing = (org.isEmpty ? "" : "\n" + org + KnowHow.areaRule + (team.map { WholeTeam.summaryRule($0.name) } ?? KnowHow.teamRule)) + (notes.isEmpty ? "" : "\n" + KnowHow.text(notes) + KnowHow.differsRule)
            + (store.projectOrderText.isEmpty ? "" : store.projectOrderText + ProjectOrder.heardRule)
            + store.learned.styleText("summary") + store.learned.correctionsText(meetingID) + (meeting.wrap?.forTheSummary ?? "")
        guard let request = BriefPrompt.summary(meeting: meeting, glossary: store.glossary, people: store.people,
                                                knownProjects: Self.knownProjects(store, except: meetingID),
                                                chosenProject: meeting.project,
                                                positions: Self.positions(for: meeting, store: store) + standing)
        else { return nil }
        guard let client = ClaudeClient.current(deep: true) else { return ClaudeError.noKey.userMessage }
        do {
            let reply: String
            do {
                reply = try await client.send(request, job: .summary, meeting: meetingID)
            } catch let e as ClaudeError where Self.worthRetrying(e) {
                // The summary model answered with no text: try once more with the brief model (0.8.1).
                guard let fallback = ClaudeClient.current() else { throw e }
                var roomier = request
                roomier.maxTokens *= 2
                reply = try await ClaudeClient(apiKey: fallback.apiKey, model: BriefModel.standard.rawValue).send(roomier, job: .summary, meeting: meetingID)
            }
            let order = ProjectOrder.takeHeard(reply)
            let read = KnowHow.takeDiffers(order.reply)
            let parsed = BriefParser.parseSummary(read.reply)
            // Re-read: briefs may have landed while the summary was being written.
            guard var latest = store.meeting(meetingID) else { return nil }
            // Keep the summary being replaced, so a rewrite can be undone (0.8.3).
            let firstSummary = latest.summary == nil
            let replaced = latest.summary.map { SummaryVersion(writtenBefore: Date(), summary: $0, record: latest.record, actions: latest.actions) }
            if let replaced {
                latest.earlierSummaries = Array(((latest.earlierSummaries ?? []) + [replaced]).suffix(5))
            }
            latest.summary = parsed.summary
            // Claude names the meeting only if nobody else did (no calendar name, no rename).
            if let t = parsed.title, latest.title == Meeting.defaultTitle(for: latest.startedAt) { latest.title = t }
            // Actions the user made from notes during the meeting stay, and Claude's are added (0.9.2).
            if latest.actions == nil || (latest.actions ?? []).isEmpty || firstSummary {
                let made = latest.actions ?? []
                let me = AppSettings.userName.lowercased()
                let firstName = me.split(separator: " ").first.map(String.init) ?? me
                let userName = AppSettings.userName.isEmpty ? "You" : AppSettings.userName
                let people = store.people
                let pairs: [(item: (owner: String?, text: String, due: String?, size: String?, area: String?, project: String?), maybe: Bool)] = parsed.actionItems.map { (item: $0, maybe: false) }
                    + parsed.maybeItems.map { (item: $0, maybe: true) }
                var claude: [ActionItem] = []
                for (a, maybe) in pairs {
                    // A one-on-one's "other speaker" is the other invitee, filled in here (0.9.5).
                    let unnamed = MeetingInvite.isOtherSpeaker(a.owner)
                    let said = MeetingInvite.otherSpeaker(a.owner, attendees: latest.attendees ?? [], me: AppSettings.userName) ?? (unnamed ? nil : a.owner)
                    let isYou = a.owner?.lowercased() == "you"
                    let mine: Bool? = a.owner.map { o in isYou || (!me.isEmpty && o.lowercased().hasPrefix(firstName)) || SharedOwner.includes(AppSettings.userName, in: o, people: people) }
                    let owner: String? = isYou ? userName : said.map { MeetingFocus.matchPerson($0, people: people)?.name ?? $0 }
                    claude.append(ActionItem(id: UUID(), text: a.text, done: false, owner: owner,
                                             due: a.due, mine: mine, kind: maybe ? "maybe" : nil, size: a.size,
                                             project: team.map { WholeTeam.place(a.text, said: a.project, projects: store.products, team: $0.name) },
                                             area: store.knowHow.area(named: a.area)?.name))
                }
                // What was read out and corrected wins over what the summary heard (0.66).
                if let w = latest.wrap { claude = w.settle(claude, isMe: { store.isMe($0) }) }
                latest.actions = MeetingSession.keepMade(made, adding: claude)
            }
            latest.record = parsed.record
            store.save(latest)
            if firstSummary { store.recordOrderHeard(order.found, meeting: latest) }
            store.recordDiffers(read.found.filter { $0.note <= own.count }, among: own, meeting: latest)
            store.recordAnswerDiffers(read.found.compactMap { f in answers.indices.contains(f.note - own.count - 1) ? (answers[f.note - own.count - 1], f.said) : nil }, meeting: latest)
            if let replaced, !quietly {
                UndoCenter.shared.record("Wrote the summary of \(latest.title) again") { [store] in
                    store.restoreSummary(meetingID: meetingID, version: replaced.id)
                }
            }
            SummaryQueue.remove(meetingID)
            DueReminders.refresh(store.keptMeetings)
            GoogleDrive.shared.exportIfOn(latest, store: store)
            // Fold the record into each project's status page (0.8). One call per project, after the summary.
            if foldStatus {
                Task {
                    await StatusUpdater.update(meetingID: meetingID, store: store, withTranscripts: true)
                    // Then what can be started from it, once per meeting (0.38).
                    if firstSummary { await Starter.shared.afterMeeting(meetingID, store: store) }
                    // And what it changed that Jira doesn't show (0.45).
                    if firstSummary { await JiraFixer.shared.listen(store) }
                    // Then what it answered of what the user wanted to know and, late in the day, everything together (0.49).
                    if firstSummary { await DayWorker.shared.afterMeeting(meetingID, store: store) }
                    // And what kind each decision is, and what it replaces (0.55).
                    await DecisionSorter.shared.sort([meetingID], store: store)
                }
            }
            return nil
        } catch {
            return ClaudeClient.message(for: error)
        }
    }
}

/// Summaries cut off by the old length limit (before 0.8.1). PROJECTS is the record's last line, so a summary with
/// no record or no projects was most likely cut off. Each is offered once: a meeting rewritten here that truly has
/// no project is not offered again (device-only list). Oldest first.
enum SummaryRepair {
    private static let key = "summaryRepairDone"

    static var done: Set<String> { Set(UserDefaults.standard.stringArray(forKey: key) ?? []) }
    static func markDone(_ id: UUID) {
        UserDefaults.standard.set(Array(done.union([id.uuidString])), forKey: key)
    }

    static func candidates(_ meetings: [Meeting], done: Set<String> = SummaryRepair.done) -> [UUID] {
        meetings.filter { m in
            // One brought in from another recorder keeps that recorder's summary until the user has it read.
            guard m.summary != nil, !m.laps.isEmpty, m.endedAt != nil, m.cameFrom == nil else { return false }
            // More than 3 projects: written before 0.8.2, when tools and topics were listed as projects.
            if (m.record?.projects.count ?? 0) > 3 { return true }
            guard !done.contains(m.id.uuidString) else { return false }
            return (m.record?.projects ?? []).isEmpty
        }
        .sorted { $0.startedAt < $1.startedAt }
        .map(\.id)
    }
}

/// Summaries owed by this device: added when a meeting ends, removed when its summary is saved. If the app was
/// closed before Claude answered, the next launch (or return to the app) writes them. Device-only, so two devices
/// never both write the same summary. From 0.4.
enum SummaryQueue {
    private static let key = "pendingSummaries"
    /// Give up on a summary after this long (the user can still tap Write the summary).
    static let maxAge: TimeInterval = 14 * 24 * 3600

    static var ids: [UUID] {
        (UserDefaults.standard.stringArray(forKey: key) ?? []).compactMap(UUID.init(uuidString:))
    }
    static func add(_ id: UUID) {
        var l = ids.map(\.uuidString)
        if !l.contains(id.uuidString) { l.append(id.uuidString) }
        UserDefaults.standard.set(l, forKey: key)
    }
    static func remove(_ id: UUID) {
        UserDefaults.standard.set(ids.filter { $0 != id }.map(\.uuidString), forKey: key)
    }

    @MainActor private static var running = Set<UUID>()

    /// Writes any summaries still owed. Safe to call often: a meeting already summarized, deleted or too old
    /// leaves the queue; one already being written is skipped.
    @MainActor
    static func resume(store: MeetingStore, now: Date = Date()) {
        for id in ids where !running.contains(id) {
            guard let m = store.meeting(id), !m.isDeleted, m.summary == nil, !m.laps.isEmpty,
                  m.given != nil || now.timeIntervalSince(m.endedAt ?? m.startedAt) < maxAge else { remove(id); continue }
            guard m.endedAt != nil, ClaudeClient.current() != nil else { continue }
            running.insert(id)
            Task {
                SummaryState.shared.failed[id] = nil
                // Something given to Jonas is read first; a word he can't read waits for the user (0.52).
                let read = await GivenReader.shared.read(id, store: store)
                SummaryState.shared.failed[id] = read.ready ? await Summarizer.summarize(meetingID: id, store: store) : read.trouble
                running.remove(id)
            }
        }
    }
}

/// The meeting that is listening right now, so Siri, Back Tap and the Action button can take a lap.
@MainActor
final class ActiveMeeting {
    static let shared = ActiveMeeting()
    weak var session: MeetingSession?
}

/// Why a summary couldn't be written, for the screen waiting on it (0.12: it used to go on saying "Writing"). In memory only;
/// the queue still tries again when the app opens or comes back.
@MainActor
final class SummaryState: ObservableObject {
    static let shared = SummaryState()
    @Published var failed: [UUID: String] = [:]
    /// Meetings whose projects are being updated right now.
    @Published var folding: Set<UUID> = []
}

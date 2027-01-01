import Combine
import Foundation

/// Meetings, the glossary and the people list, as JSON files: in Application Support/Meetings, or in the user's
/// private iCloud container when sync is on (see CloudSync). A damaged file is skipped, never deleted.
/// Split by what it looks after (0.33): this file holds the state, reading and writing; the rest is in `MeetingStore+….swift` beside it. Nothing outside these
/// files sets the store's own lists: use its functions, which save and record Undo.
@MainActor
final class MeetingStore: ObservableObject {
    @Published var meetings: [Meeting] = [] { didSet { noticedMade = nil } }
    @Published var glossary: [GlossaryTerm] = []
    @Published var people: [Person] = [] { didSet { noticedMade = nil; if people != oldValue { GoesBy.set(people) } } }
    /// Short names for long calendar titles (0.8.2): key(calendar title) -> the user's name for the series.
    @Published var seriesNames: [String: String] = [:]
    /// The user's order for open actions: list, payoff and effort (0.8.4, ranking.json).
    @Published var ranking = RankFile()
    /// Discussions with the meetings, newest first (0.8.5, discussions.json).
    @Published var discussions: [Discussion] = []
    /// The user's Jira, from their export, with the changes they've made in the app (0.9, jira.json).
    @Published var jira = JiraBook()
    var jiraReadable = true
    /// discussions.json exists but couldn't be read (mid-sync or damaged): never written over until it reads (Fable).
    var discussionsReadable = true
    /// Discussions saved while the file was still in iCloud, merged back after the next load (Fable).
    var unsavedDiscussions: [Discussion] = []
    /// A very short recording just put aside when it ended (0.8.1); Home offers Undo.
    @Published var recentlyPutAside: UUID?
    /// Project status pages (0.8).
    @Published var projects: [ProjectStatus] = [] {
        didSet { Self.publishAliases(projects); noticedMade = nil }
    }

    /// Standing notes, addresses and who handles what (0.10, knowhow.json).
    @Published var knowHow = KnowHow() {
        didSet { noticedMade = nil; MeetingLibrary.teams = Set(knowHow.areas.map { MeetingLibrary.key($0.name) }) }
    }
    /// The user's maps: their organization and how work runs (0.15, maps.json).
    @Published var mapBook = MapBook()
    var mapsReadable = true
    /// Thumbs, corrections and what was kept (0.18, learned.json).
    @Published var learned = LearnedBook()
    var learnedReadable = true
    /// Slides, stories and practice (0.21, made.json).
    @Published var made = MadeBook()
    var madeReadable = true
    /// Jobs, what was done without asking, and how new features are doing (0.22, jobs.json).
    @Published var work = WorkBook() { didSet { Features.keep(work) } }
    var workReadable = true
    /// Triage answers, rules and PI plans (0.23, triage.json).
    @Published var triage = TriageBook()
    var triageReadable = true
    /// What belongs together, how it's linked, how each date is known, and what Jira is owed (0.70, threads.json).
    @Published var threads = ThreadBook()
    var threadsReadable = true
    /// False while knowhow.json is there but can't be read, so it's never written over.
    var knowHowReadable = true
    var noticedMade: [Noticed]?
    /// Who seems to cover what, worked out again only when something it comes from changes.
    var noticed: [Noticed] {
        if let noticedMade { return noticedMade }
        let made = Noticed.find(meetings: meetings, knowHow: knowHow, me: AppSettings.userName, people: people)
        noticedMade = made
        return made
    }
    /// Agendas given before their meetings (0.53), one file each.
    @Published var agendas: [AgendaAhead] = []
    /// Asked once after the user gives someone an area's work: is that who to go to next time? (0.10; memory only)
    @Published var coverQuestion: CoverQuestion?
    /// A status sentence a moved date made old, with new words to use (0.33; memory only).
    @Published var oldStatus: OldStatus?

    /// Tells the library which names fold into which page, so Home's project list shrinks after a merge (0.8.2).
    nonisolated static func publishAliases(_ pages: [ProjectStatus]) {
        var map: [String: String] = [:]
        for p in pages { for a in p.aliases { map[MeetingLibrary.key(a)] = p.name } }
        MeetingLibrary.aliases = map
        MeetingLibrary.notProjects = Set(UserDefaults.standard.stringArray(forKey: notProjectsKey) ?? [])
    }
    nonisolated static let notProjectsKey = "notProjects"
    /// False until projects.json is read, so nothing writes the file over pages not yet loaded.
    var projectsLoaded = false
    /// Meetings deleted for good before the projects were loaded; forgotten once they are.
    var pendingForget: [UUID] = []
    /// Pages to carry over from a previous folder once this folder's projects.json can be read.
    var pendingCarry: [ProjectStatus] = []
    /// Pages deleted on this device, so the merge with the file doesn't bring them back.
    var deletedProjectIDs: Set<String> = []
    /// False while projects.json exists but can't be read yet: status updates wait (Fable re-check #3).
    var projectsReady: Bool { projectsLoaded }
    /// True while a file of ours is still in iCloud, or can't be read right now: what's in memory isn't everything, so
    /// the documents in Drive wait (0.9.9). A damaged file doesn't count: waiting wouldn't bring it.
    var stillArriving = false
    /// False when the people list or glossary exists but couldn't be understood, so "none" isn't written for them.
    var teamReadable = true
    /// True while Rebuild projects runs: the pages are cleared and only partly back.
    var rebuildingProjects = false

    /// Deleted meetings stay this long in Recently Deleted.
    static let keepDeletedFor: TimeInterval = 30 * 24 * 3600

    var directory: URL

    // MARK: Worked out once per change (0.32)

    /// Goes up before anything the store holds changes.
    var revision = 0
    var counting: AnyCancellable?
    var worked: [String: Any] = [:]
    var workedFor = ""

    /// What several places on a page, or several pages, ask for between two changes is worked out once. It's worked out again after any change here, each minute
    /// (late, today and "in 5 minutes" move on), and when a setting it can rest on changes. `key` holds everything else the answer depends on.
    func once<T>(_ key: String, _ make: () -> T) -> T {
        func stamp() -> String { "\(revision)|\(Int(Date().timeIntervalSince1970 / 60))|\(ActionLearning.version)|\(MeetingLibrary.notProjects.count)|\(AppSettings.userName)" }
        let now = stamp(), was = revision
        if now != workedFor { worked = [:]; workedFor = now }
        if let have = worked[key] as? T { return have }
        let made = make()
        if workedFor == now, revision == was { worked[key] = made }
        return made
    }

    // MARK: What's on disk (0.32)

    /// A file as it was when this device last read or wrote it.
    struct FileMark: Equatable { var size: Int; var changed: Date }
    /// Meeting files whose content is what's in memory, by name.
    var marks: [String: FileMark] = [:]
    /// Every file of ours after the last load, so news from iCloud about this device's own save isn't read all over again.
    var lastSeen: [String: FileMark] = [:]

    static func mark(_ url: URL) -> FileMark? {
        var u = url
        u.removeAllCachedResourceValues()
        guard let v = try? u.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey]), let s = v.fileSize, let d = v.contentModificationDate else { return nil }
        return FileMark(size: s, changed: d)
    }

    /// After a write of this device's own. When the size isn't what was written, something else got there first: it's read at the next load.
    func wroteFile(_ url: URL, _ data: Data) {
        let name = url.lastPathComponent
        let now = Self.mark(url)
        let mine = now?.size == data.count ? now : nil
        if name.hasPrefix("meeting-") { marks[name] = mine }
        lastSeen[name] = mine
    }

    /// Our files now: the JSON files, and which attachments have notes.
    func filesNow() -> [String: FileMark] {
        var out: [String: FileMark] = [:]
        for f in (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey])) ?? [] where f.pathExtension == "json" || f.pathExtension == "icloud" {
            out[f.lastPathComponent] = Self.mark(f) ?? FileMark(size: -1, changed: .distantPast)
        }
        let notes = directory.appendingPathComponent("Attachments", isDirectory: true)
        for n in (try? FileManager.default.contentsOfDirectory(atPath: notes.path)) ?? [] where n.hasSuffix(".meta.json") { out["Attachments/" + n] = FileMark(size: 0, changed: .distantPast) }
        return out
    }

    /// Whether another device, or iCloud, changed anything since the last load. Anything unsure counts as yes.
    var hasNews: Bool {
        guard projectsLoaded, !stillArriving, unsaved.isEmpty, unsavedDiscussions.isEmpty, pendingForget.isEmpty, pendingCarry.isEmpty, !lastSeen.isEmpty else { return true }
        let now = filesNow()
        guard !now.keys.contains(where: { $0.hasSuffix(".icloud") }), now == lastSeen else { return true }
        return [rankingURL, discussionsURL, jiraURL, knowHowURL, mapsURL, learnedURL, madeURL, workURL, triageURL, threadsURL, projectsURL].contains { !SyncConflicts.waiting($0).isEmpty }
    }

    /// Each shared file as this device last read or wrote it (0.9.5). When the file on disk is no longer this, another
    /// device changed it, and a save merges instead of replacing.
    var seen: [String: Data] = [:]
    /// Shared files with changes in memory that couldn't be written yet (the file was in iCloud or unreadable). The
    /// next load merges them in instead of dropping them.
    var unsaved: Set<String> = []

    nonisolated static func defaultDirectory() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("Meetings", isDirectory: true)
    }

    var lookCache: (key: String, terms: [GlossaryTerm])?
    var nudgeCache: (key: String, nudges: [JiraNudge])?
    /// The last merge, delete, confirm-all or rebuild.
    @Published var pagesUndo: PagesChange?
    /// Changes already taken back, so the same one in Recent changes does nothing.
    var undonePages: Set<UUID> = []

    init(directory: URL = MeetingStore.defaultDirectory()) {
        self.directory = directory
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        PhotoStore.attachments = directory.appendingPathComponent("Attachments", isDirectory: true)
        counting = objectWillChange.sink { [weak self] _ in self?.revision += 1 }
        load()
        GoesBy.set(people)
        // A copy from an earlier folder switch that waited on iCloud downloads (data review 0.9.2 #4).
        if let from = UserDefaults.standard.string(forKey: Self.attachmentsPendingKey) {
            let to = self.directory
            Self.attachmentQueue.async { MeetingStore.copyAttachments(from: URL(fileURLWithPath: from, isDirectory: true), to: to) }
        }
    }
    nonisolated static let attachmentsPendingKey = "attachmentsPendingFrom"
    /// One copy at a time, off the main thread; a coordinated read may wait on an iCloud download (Fable review).
    nonisolated static let attachmentQueue = DispatchQueue(label: "recaplaps.attachments", qos: .utility)

    var glossaryURL: URL { directory.appendingPathComponent("glossary.json") }
    var peopleURL: URL { directory.appendingPathComponent("people.json") }
    var projectsURL: URL { directory.appendingPathComponent("projects.json") }
    var seriesURL: URL { directory.appendingPathComponent("series.json") }
    var rankingURL: URL { directory.appendingPathComponent("ranking.json") }
    var discussionsURL: URL { directory.appendingPathComponent("discussions.json") }
    var jiraURL: URL { directory.appendingPathComponent("jira.json") }
    var knowHowURL: URL { directory.appendingPathComponent("knowhow.json") }
    var mapsURL: URL { directory.appendingPathComponent("maps.json") }
    var learnedURL: URL { directory.appendingPathComponent("learned.json") }
    var madeURL: URL { directory.appendingPathComponent("made.json") }
    var workURL: URL { directory.appendingPathComponent("jobs.json") }
    var triageURL: URL { directory.appendingPathComponent("triage.json") }
    var threadsURL: URL { directory.appendingPathComponent("threads.json") }

    func url(for id: UUID) -> URL {
        directory.appendingPathComponent("meeting-\(id.uuidString).json")
    }

    static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        return e
    }()

    static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()

    func load() {
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        var loaded: [Meeting] = [], read: [String: FileMark] = [:]
        let have = Dictionary(meetings.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        // iCloud keeps files it hasn't downloaded yet as ".name.icloud" placeholders: ask for them, show them later.
        var arriving = false
        for file in files where file.lastPathComponent.hasPrefix(".") && file.pathExtension == "icloud" {
            var name = String(file.lastPathComponent.dropFirst())
            name.removeLast(".icloud".count)
            if name.hasPrefix("meeting-") || name.hasPrefix("agenda-") || ["people.json", "glossary.json", "projects.json", "jira.json", "knowhow.json", "maps.json", "learned.json", "made.json", "jobs.json", "triage.json", "threads.json"].contains(name) { arriving = true }
            try? FileManager.default.startDownloadingUbiquitousItem(at: directory.appendingPathComponent(name))
        }
        for file in files where file.lastPathComponent.hasPrefix("meeting-") && file.pathExtension == "json" {
            // One this device just wrote, or already read, isn't read again: a few months of transcripts take long enough to feel (0.32).
            let name = file.lastPathComponent, mark = Self.mark(file)
            if let mark, marks[name] == mark, let id = UUID(uuidString: String(name.dropFirst(8).dropLast(5))), let m = have[id] { loaded.append(m); read[name] = mark; continue }
            guard let data = try? Data(contentsOf: file) else { arriving = true; continue }
            guard let m = try? Self.decoder.decode(Meeting.self, from: data) else { continue } // damaged: skip, keep the file
            loaded.append(m.readingOwners(me: AppSettings.userName, people: people))
            // Only when the file held still while it was read.
            if let mark, mark.size == data.count, Self.mark(file) == mark { read[name] = mark }
        }
        marks = read
        let sorted = loaded.sorted { $0.startedAt > $1.startedAt }
        if sorted != meetings { meetings = sorted }
        purgeExpired()
        reconcileAttachments(folderFiles: files)
        // Photos still in the old place move beside the meetings in the background (data review 0.9.2 #8).
        if let dir = PhotoStore.attachments {
            let photoIDs = meetings.flatMap { $0.laps.flatMap { ($0.photos ?? []).map(\.id) } }
            Task.detached(priority: .utility) { PhotoStore.moveLegacy(photoIDs, to: dir) }
        }
        var teamRead = true
        if let data = try? Data(contentsOf: peopleURL) {
            if let list = try? Self.decoder.decode([Person].self, from: data) { people = list } else { teamRead = false }
        } else if FileManager.default.fileExists(atPath: peopleURL.path) { arriving = true }
        if let data = try? Data(contentsOf: glossaryURL) {
            if let terms = try? Self.decoder.decode([GlossaryTerm].self, from: data) { glossary = terms } else { teamRead = false }
        } else if FileManager.default.fileExists(atPath: glossaryURL.path) { arriving = true }
        teamReadable = teamRead
        stillArriving = arriving
        if let data = try? Data(contentsOf: seriesURL),
           let map = try? Self.decoder.decode([String: String].self, from: data) {
            seriesNames = map
        }
        if let data = try? Data(contentsOf: rankingURL),
           let r = try? Self.decoder.decode(RankFile.self, from: data) {
            var now = r
            // A change that couldn't be saved earlier goes back in; with nothing to compare with, only a newer one.
            if unsaved.contains("ranking"), seen["ranking"] != nil || ranking.updatedAt > r.updatedAt {
                now = RankFile.merge(mine: SyncMerge.asStored(ranking), theirs: r,
                                     base: seen["ranking"].flatMap { try? Self.decoder.decode(RankFile.self, from: $0) })
            }
            seen["ranking"] = data
            let (merged, read) = SyncConflicts.fold(SyncConflicts.waiting(rankingURL), into: now,
                                                    decode: { try? Self.decoder.decode(RankFile.self, from: $0) },
                                                    merge: { RankFile.merge(mine: $0, theirs: $1, base: nil) })
            ranking = merged
            if merged == r { unsaved.remove("ranking"); SyncConflicts.settle(read) }
            else if writeRanking() { SyncConflicts.settle(read) }
        }
        // Discussions: each read on its own, so one damaged entry doesn't lose the rest (0.8.5).
        let discussionFile = FileManager.default.fileExists(atPath: discussionsURL.path)
            || FileManager.default.fileExists(atPath: directory.appendingPathComponent(".discussions.json.icloud").path)
        if let data = try? Data(contentsOf: discussionsURL), let list = Self.decodeDiscussions(data) {
            let stored = Self.newestFirst(list)
            discussionsReadable = true
            seen["discussions"] = data
            let (merged, read) = SyncConflicts.fold(SyncConflicts.waiting(discussionsURL), into: stored,
                                                    decode: Self.decodeDiscussions, merge: Self.mergeDiscussions)
            discussions = merged
            if merged == stored || writeDiscussions() { SyncConflicts.settle(read) }
        } else {
            discussionsReadable = !discussionFile
        }
        let jiraFile = FileManager.default.fileExists(atPath: jiraURL.path)
            || FileManager.default.fileExists(atPath: directory.appendingPathComponent(".jira.json.icloud").path)
        if let data = try? Data(contentsOf: jiraURL), let b = try? Self.decoder.decode(JiraBook.self, from: data) {
            var now = b
            if unsaved.contains("jira"), seen["jira"] != nil || jira.lastChanged > b.lastChanged {
                now = JiraBook.merge(mine: SyncMerge.asStored(jira), theirs: b,
                                     base: seen["jira"].flatMap { try? Self.decoder.decode(JiraBook.self, from: $0) })
            }
            jiraReadable = true
            seen["jira"] = data
            let (merged, read) = SyncConflicts.fold(SyncConflicts.waiting(jiraURL), into: now,
                                                    decode: { try? Self.decoder.decode(JiraBook.self, from: $0) },
                                                    merge: { JiraBook.merge(mine: $0, theirs: $1, base: nil) })
            jira = merged
            if merged == b { unsaved.remove("jira"); SyncConflicts.settle(read) }
            else if writeJira() { SyncConflicts.settle(read) }
        } else {
            jiraReadable = !jiraFile
        }
        loadKnowHow()
        loadMaps()
        loadLearned()
        loadMade()
        loadWork()
        loadTriage()
        loadThreads()
        UsageLog.shared.read(directory)
        loadAgendas(files)
        PersonPhotos.shared.refresh(people)
        if !unsavedDiscussions.isEmpty, discussionsReadable {
            discussions = Self.mergeDiscussions(discussions, unsavedDiscussions)
            unsavedDiscussions = []
            writeDiscussions()
        }
        // Read once, so what's shown and what `seen` remembers are the same bytes.
        let pageData = try? Data(contentsOf: projectsURL)
        let pagesRead = pageData.map { Self.readPages($0, at: projectsURL, keepCopyIfDamaged: true) } ?? Self.readProjects(at: projectsURL)
        switch pagesRead {
        case .pages(let list):
            var now = list
            if projectsLoaded, unsaved.contains("projects") {
                now = Self.mergedPages(mine: SyncMerge.asStored(projects), onDisk: list.filter { !deletedProjectIDs.contains($0.id) },
                                       base: seen["projects"].flatMap(Self.decodePages))
            }
            seen["projects"] = pageData
            let url = projectsURL
            let (merged, read) = SyncConflicts.fold(SyncConflicts.waiting(projectsURL), into: now, decode: { data in
                // A line this version can't read is kept in a copy before that version is let go.
                if case .pages(let p) = Self.readPages(data, at: url, keepCopyIfDamaged: true) { return p }
                return nil
            }, merge: { Self.mergedPages(mine: $0, onDisk: $1) })
            projects = merged
            projectsLoaded = true
            // A page made again under a deleted page's name is a page again.
            deletedProjectIDs.subtract(merged.map(\.id))
            if merged == list { unsaved.remove("projects"); SyncConflicts.settle(read) }
            else if writeProjects() { SyncConflicts.settle(read) }
            for id in pendingForget { forgetInProjects(id) }
            pendingForget = []
            // Pages from the old folder that couldn't be carried over while this file was unreadable (re-check #3).
            let carry = pendingCarry
            pendingCarry = []
            carryOver(carry)
        case .notYetReadable:
            // In iCloud but not downloaded, or unreadable right now: keep what we have and write nothing until a
            // later load reads it (Fable review #1). CloudSync reloads when the file arrives.
            try? FileManager.default.startDownloadingUbiquitousItem(at: projectsURL)
        }
        Self.removeOldDamagedCopies(in: directory)
        lastSeen = filesNow()
    }

    enum ProjectsRead: Equatable {
        /// Read (or no file yet: an empty list).
        case pages([ProjectStatus])
        /// The file exists, or iCloud has it, but it can't be read now. Nothing may be written over it.
        case notYetReadable
    }

    /// Reads projects.json one page at a time. A page or line that can't be read is skipped; if anything was
    /// skipped, the file is first copied to projects-damaged-<content hash>.json (one copy per content, so repeated
    /// loads don't pile up copies), and the next save never loses it (data review, 0.8.1; Fable review #2, #3).
    nonisolated static func readProjects(at url: URL, keepCopyIfDamaged: Bool = false) -> ProjectsRead {
        let fm = FileManager.default
        let placeholder = url.deletingLastPathComponent().appendingPathComponent(".\(url.lastPathComponent).icloud")
        guard fm.fileExists(atPath: url.path) else {
            return fm.fileExists(atPath: placeholder.path) ? .notYetReadable : .pages([])
        }
        guard let data = try? Data(contentsOf: url) else { return .notYetReadable }
        return readPages(data, at: url, keepCopyIfDamaged: keepCopyIfDamaged)
    }

    /// The same for data already read from `url`.
    nonisolated static func readPages(_ data: Data, at url: URL, keepCopyIfDamaged: Bool) -> ProjectsRead {
        let fm = FileManager.default
        let pages = try? decoder.decode([Lossy<ProjectStatus>].self, from: data)
        let kept = (pages ?? []).compactMap(\.value)
        let skipped = pages == nil || kept.count < (pages?.count ?? 0) || linesSkipped(raw: data, kept: kept)
        let copy = url.deletingLastPathComponent().appendingPathComponent("projects-damaged-\(contentHash(data)).json")
        if keepCopyIfDamaged, skipped, !fm.fileExists(atPath: copy.path) {
            try? data.write(to: copy, options: .atomic)
            // A copy keeps its source's date; date it now so the 30-day cleanup counts from the copy (Fable re-check #2).
            try? fm.setAttributes([.modificationDate: Date()], ofItemAtPath: copy.path)
        }
        // A file nothing could be read from is treated as empty only once a copy of it is safely kept.
        if pages == nil { return fm.fileExists(atPath: copy.path) ? .pages([]) : .notYetReadable }
        return .pages(kept)
    }

    /// True when a page lost an item or proposal it couldn't read (an unknown kind or action).
    nonisolated static func linesSkipped(raw: Data, kept: [ProjectStatus]) -> Bool {
        guard let list = (try? JSONSerialization.jsonObject(with: raw)) as? [[String: Any]] else { return false }
        for page in list {
            guard let name = page["name"] as? String, let k = kept.first(where: { $0.name == name }) else { continue }
            if ((page["items"] as? [Any])?.count ?? 0) > k.items.count { return true }
            if ((page["proposals"] as? [Any])?.count ?? 0) > k.proposals.count { return true }
        }
        return false
    }

    /// A short stable name for a file's content (FNV-1a, 64-bit).
    nonisolated static func contentHash(_ data: Data) -> String {
        var h: UInt64 = 0xcbf29ce484222325
        for b in data { h ^= UInt64(b); h = h &* 0x100000001b3 }
        return String(h, radix: 16)
    }

    /// Damaged copies older than 30 days are removed, so old quotes don't stay forever (Fable review #5).
    nonisolated static func removeOldDamagedCopies(in dir: URL, now: Date = Date()) {
        let fm = FileManager.default
        let files = (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        for f in files where f.lastPathComponent.contains("-damaged-") {
            let d = (try? f.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? now
            if now.timeIntervalSince(d) > keepDeletedFor { try? fm.removeItem(at: f) }
        }
    }

    /// Switches to another folder (iCloud on or off), first copying in any file that is missing there or older
    /// there, and merging the glossary and people lists. Nothing is deleted from either folder.
    func use(_ newDirectory: URL) {
        guard newDirectory.standardizedFileURL != directory.standardizedFileURL else { return }
        try? FileManager.default.createDirectory(at: newDirectory, withIntermediateDirectories: true)
        let oldGlossary = glossary, oldPeople = people, oldProjects = projects, oldSeries = seriesNames
        let oldRanking = ranking
        let oldDiscussions = discussions, oldAgendas = agendas
        let oldJira = jira
        let oldKnowHow = knowHow, oldMaps = mapBook, oldLearned = learned, oldMade = made, oldWork = work, oldTriage = triage, oldThreads = threads
        Self.copyNewer(from: directory, to: newDirectory)
        // Off the main thread: there can be many photos (Fable 0.9.2 #15).
        let from = directory, to = newDirectory
        Self.attachmentQueue.async { MeetingStore.copyAttachments(from: from, to: to) }
        // Switch only if every meeting made it across; otherwise stay where the meetings are.
        guard Self.hasAllMeetings(of: directory, in: newDirectory) else { return }
        directory = newDirectory
        seen = [:]
        marks = [:]
        lastSeen = [:]
        unsaved = []
        unsavedDiscussions = []
        // Nothing is shown or written for pages until the new folder's file is read.
        projects = []
        projectsLoaded = false
        deletedProjectIDs = []
        pendingCarry = oldProjects
        PhotoStore.attachments = newDirectory.appendingPathComponent("Attachments", isDirectory: true)
        ranking = RankFile() // so the comparison below sees what the new folder holds (Fable #2)
        discussions = []
        discussionsReadable = true
        jira = JiraBook()
        jiraReadable = true
        knowHow = KnowHow()
        knowHowReadable = true
        mapBook = MapBook()
        mapsReadable = true
        learned = LearnedBook()
        learnedReadable = true
        made = MadeBook()
        madeReadable = true
        work = WorkBook()
        workReadable = true
        triage = TriageBook()
        triageReadable = true
        threads = ThreadBook()
        threadsReadable = true
        agendas = []
        load()
        carryAgendas(oldAgendas)
        if !oldGlossary.isEmpty { importTerms(oldGlossary) }
        if !oldPeople.isEmpty { importPeople(oldPeople) }
        // Keep the newer copy of each project page; never drop one.
        if !oldSeries.isEmpty {
            seriesNames.merge(oldSeries) { mine, _ in mine }
            writeSeries()
        }
        // A ranking or Jira changed here more recently joins what the new folder holds, never replaces it (0.9.5:
        // every launch starts in the device's folder, so a tap before iCloud answers used to win over iCloud's file).
        // An older one is left out: it could bring back what was taken away since.
        if oldRanking.updatedAt > ranking.updatedAt {
            ranking = RankFile.merge(mine: SyncMerge.asStored(oldRanking), theirs: ranking, base: nil)
            writeRanking()
        }
        if !oldJira.isEmpty || !oldJira.changes.isEmpty, jira.isEmpty || oldJira.lastChanged > jira.lastChanged {
            jira = jira.isEmpty && jira.changes.isEmpty ? oldJira : JiraBook.merge(mine: SyncMerge.asStored(oldJira), theirs: jira, base: nil)
            writeJira()
        }
        // Notes, addresses and answers: both folders' join, like Jira's.
        if !oldKnowHow.isEmpty, knowHow.isEmpty || oldKnowHow.updatedAt > knowHow.updatedAt {
            knowHow = knowHow.isEmpty ? oldKnowHow : KnowHow.merge(mine: SyncMerge.asStored(oldKnowHow), theirs: knowHow, base: nil)
            writeKnowHow()
        }
        if !oldMaps.maps.isEmpty, mapBook.maps.isEmpty || oldMaps.updatedAt > mapBook.updatedAt {
            mapBook = mapBook.maps.isEmpty ? oldMaps : MapBook.merge(mine: SyncMerge.asStored(oldMaps), theirs: mapBook, base: nil)
            writeMaps()
        }
        if !oldLearned.isEmpty, learned.isEmpty || oldLearned.updatedAt > learned.updatedAt {
            learned = learned.isEmpty ? oldLearned : LearnedBook.merge(mine: SyncMerge.asStored(oldLearned), theirs: learned, base: nil)
            writeLearned()
        }
        if !oldMade.isEmpty, made.isEmpty || oldMade.updatedAt > made.updatedAt {
            made = made.isEmpty ? oldMade : MadeBook.merge(mine: SyncMerge.asStored(oldMade), theirs: made, base: nil)
            writeMade()
        }
        if !oldWork.isEmpty, work.isEmpty || oldWork.updatedAt > work.updatedAt {
            work = work.isEmpty ? oldWork : WorkBook.merge(mine: SyncMerge.asStored(oldWork), theirs: work, base: nil)
            writeWork()
        }
        if !oldTriage.isEmpty, triage.isEmpty || oldTriage.updatedAt > triage.updatedAt {
            triage = triage.isEmpty ? oldTriage : TriageBook.merge(mine: SyncMerge.asStored(oldTriage), theirs: triage, base: nil)
            writeTriage()
        }
        if !oldThreads.isEmpty, threads.isEmpty || oldThreads.updatedAt > threads.updatedAt {
            threads = threads.isEmpty ? oldThreads : ThreadBook.merge(mine: SyncMerge.asStored(oldThreads), theirs: threads, base: nil)
            writeThreads()
        }
        // Discussions: the newer copy of each, none dropped (0.8.5).
        let merged = Self.mergeDiscussions(discussions, oldDiscussions)
        if merged != discussions {
            discussions = merged
            writeDiscussions()
        }
        // Pages were carried over in load(), or wait in pendingCarry until the file can be read.
    }

    /// Pages from the folder used before: one changed there more recently joins the page here; a new one is added.
    func carryOver(_ pages: [ProjectStatus]) {
        for p in pages where (project(named: p.name)?.updatedAt ?? .distantPast) < p.updatedAt {
            if let have = projects.first(where: { $0.id == p.id }) {
                saveProject(.merge(mine: SyncMerge.asStored(p), theirs: have, base: nil))
            } else if let into = project(named: p.name) {
                saveProject(into.taking(p, since: nil)) // merged into that page since
            } else {
                saveProject(p)
            }
        }
    }

    /// Whether every meeting file in `source` also exists in `target` (or is on its way there from iCloud).
    nonisolated static func hasAllMeetings(of source: URL, in target: URL) -> Bool {
        let fm = FileManager.default
        let files = (try? fm.contentsOfDirectory(atPath: source.path)) ?? []
        return files.filter { $0.hasPrefix("meeting-") && $0.hasSuffix(".json") }.allSatisfy { name in
            fm.fileExists(atPath: target.appendingPathComponent(name).path)
                || fm.fileExists(atPath: target.appendingPathComponent(".\(name).icloud").path)
        }
    }

    /// Photos and files beside the meetings (0.9.2): any missing at the target are copied; nothing is deleted.
    /// Ones still in iCloud (".name.icloud" placeholders) are asked for and copied on a later switch.
    nonisolated static func copyAttachments(from source: URL, to target: URL) {
        let fm = FileManager.default
        let src = source.appendingPathComponent("Attachments", isDirectory: true)
        let dst = target.appendingPathComponent("Attachments", isDirectory: true)
        guard src.standardizedFileURL != dst.standardizedFileURL else {
            if UserDefaults.standard.string(forKey: attachmentsPendingKey) == source.path {
                UserDefaults.standard.removeObject(forKey: attachmentsPendingKey)
            }
            return
        }
        try? fm.createDirectory(at: dst, withIntermediateDirectories: true)
        var left = 0
        for file in (try? fm.contentsOfDirectory(at: src, includingPropertiesForKeys: nil)) ?? [] {
            var name = file.lastPathComponent
            let placeholder = name.hasPrefix(".")
            if placeholder {
                guard name.hasSuffix(".icloud") else { continue }
                name = String(name.dropFirst().dropLast(".icloud".count))
            }
            let to = dst.appendingPathComponent(name)
            guard !fm.fileExists(atPath: to.path), !fm.fileExists(atPath: dst.appendingPathComponent(".\(name).icloud").path) else { continue }
            // A coordinated read downloads a file still in iCloud and waits for it (data review 0.9.2 #4).
            var error: NSError?
            var copied = false
            NSFileCoordinator().coordinate(readingItemAt: src.appendingPathComponent(name), options: [], error: &error) { u in
                copied = (try? fm.copyItem(at: u, to: to)) != nil
            }
            if !copied { left += 1 }
        }
        // Anything that couldn't come across is tried again at the next launch, until nothing is left.
        if left > 0 { UserDefaults.standard.set(source.path, forKey: attachmentsPendingKey) }
        else if UserDefaults.standard.string(forKey: attachmentsPendingKey) == source.path {
            UserDefaults.standard.removeObject(forKey: attachmentsPendingKey)
        }
    }

    /// Puts a file back on its meeting when an older version saved the meeting without it: only when the meeting's
    /// file was saved well after the file was added and still lacks it, so a device holding an older copy of the
    /// meeting never writes it over a newer one. Nothing is ever deleted here: a file whose meeting isn't found may
    /// belong to a meeting not downloaded or not readable yet (Fable review). Skipped while any meeting is still
    /// only an iCloud placeholder (data review 0.9.2 #1).
    func reconcileAttachments(folderFiles: [URL]) {
        guard !folderFiles.contains(where: { $0.lastPathComponent.hasPrefix(".meeting-") && $0.pathExtension == "icloud" }) else { return }
        let dir = directory.appendingPathComponent("Attachments", isDirectory: true)
        let notes = AttachmentMeta.all(in: dir)
        guard !notes.isEmpty else { return }
        let ids = Set(meetings.map(\.id))
        for (id, note) in notes {
            if ids.contains(note.meeting) {
                let saved = (try? url(for: note.meeting).resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
                guard note.kind != "photo", var m = meeting(note.meeting), !(m.files ?? []).contains(where: { $0.id == id }),
                      let saved, saved > note.addedAt.addingTimeInterval(600),
                      FileManager.default.fileExists(atPath: dir.appendingPathComponent("\(id.uuidString).\(note.ext)").path) else { continue }
                var f = MeetingFile(id: id, name: note.name ?? "File", kind: MeetingFile.Kind(rawValue: note.kind) ?? .other,
                                    addedAt: note.addedAt, seen: true)
                f.fileExt = note.ext
                m.files = ((m.files ?? []) + [f]).sorted { $0.addedAt < $1.addedAt }
                save(m)
            }
        }
    }

    nonisolated static func copyNewer(from source: URL, to target: URL) {
        let fm = FileManager.default
        let files = (try? fm.contentsOfDirectory(at: source, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        for file in files where file.lastPathComponent.hasPrefix("meeting-") && file.pathExtension == "json" {
            let dest = target.appendingPathComponent(file.lastPathComponent)
            let srcDate = (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
            if fm.fileExists(atPath: dest.path) {
                let destDate = (try? dest.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
                guard srcDate > destDate else { continue }
                try? fm.removeItem(at: dest)
            }
            try? fm.copyItem(at: file, to: dest)
        }
    }

    /// Whether the meeting's file holds what's in memory (0.9.6: a receipt is given only for what's saved).
    func isSaved(_ id: UUID) -> Bool {
        guard let m = meeting(id), let want = try? Self.encoder.encode(m) else { return false }
        return (try? Data(contentsOf: url(for: id))) == want
    }

    /// Whether every change to the project pages is in their file.
    var projectsSaved: Bool { projectsLoaded && !unsaved.contains("projects") }
    var jiraSaved: Bool { !unsaved.contains("jira") }

    /// Many at once (0.30), so the lists are put in order and shown one time. One that's here already keeps what the user did to it.
    func saveNew(_ list: [Meeting]) -> [UUID] {
        let have = Set(meetings.map(\.id))
        let new = list.filter { !have.contains($0.id) }
        for m in new { if let data = try? Self.encoder.encode(m) { UndoJournal.shared.willWrite(url(for: m.id), data); try? data.write(to: url(for: m.id), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]); wroteFile(url(for: m.id), data) } }
        meetings = (meetings + new).sorted { $0.startedAt > $1.startedAt }
        return new.map(\.id)
    }

    func save(_ meeting: Meeting) {
        if let data = try? Self.encoder.encode(meeting) {
            UndoJournal.shared.willWrite(url(for: meeting.id), data)
            try? data.write(to: url(for: meeting.id), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            wroteFile(url(for: meeting.id), data)
        }
        if let i = meetings.firstIndex(where: { $0.id == meeting.id }) {
            meetings[i] = meeting
        } else {
            meetings.insert(meeting, at: 0)
        }
        meetings.sort { $0.startedAt > $1.startedAt }
    }

    func delete(_ id: UUID) {
        // Its photos go too (Fable review #9: they were kept on the device after a meeting was deleted for good).
        for p in meeting(id)?.laps.flatMap({ $0.photos ?? [] }) ?? [] { PhotoStore.delete(p.id) }
        for f in meeting(id)?.files ?? [] { FileStore.delete(f.id, ext: f.ext) }
        try? FileManager.default.removeItem(at: url(for: id))
        marks[url(for: id).lastPathComponent] = nil
        lastSeen[url(for: id).lastPathComponent] = nil
        meetings.removeAll { $0.id == id }
        if projectsLoaded { forgetInProjects(id) } else { pendingForget.append(id) }
        forgetInKnowHow(id)
        changeLearned { $0.forget(id) }
        changeWork { $0.forget(id) }
        for x in meetings where (x.decided ?? []).contains(where: { $0.replacedBy?.meeting == id || $0.ask?.meeting == id }) {
            var m = x
            for i in (m.decided ?? []).indices { if m.decided?[i].replacedBy?.meeting == id { m.decided?[i].replacedBy = nil }; if m.decided?[i].ask?.meeting == id { m.decided?[i].ask = nil } }
            save(m)
        }
        if ranking.heard.contains(where: { $0.meetingID == id }) { var r = ranking; r.heard.removeAll { $0.meetingID == id }; saveRankingQuietly(r) }
        UndoJournal.shared.forget(id)
    }

    /// Takes a change from before a restart out of the files it touched, all of them or none (0.32). The files are read again the way another device's
    /// changes are, so nothing in memory is written over.
    func putBack(_ ops: [KeptUndo.Op]) -> Bool {
        guard unsaved.isEmpty, unsavedDiscussions.isEmpty,
              let files = KeptUndo.undo(ops, files: { try? Data(contentsOf: directory.appendingPathComponent($0)) }) else { return false }
        // A meeting or the pages must still read as what they are.
        for (name, data) in files {
            if name.hasPrefix("meeting-"), (try? Self.decoder.decode(Meeting.self, from: data)) == nil { return false }
            if name == "projects.json", Self.decodePages(data) == nil { return false }
        }
        let was = files.keys.reduce(into: [String: Data]()) { $0[$1] = try? Data(contentsOf: directory.appendingPathComponent($1)) }
        for (name, data) in files {
            let url = directory.appendingPathComponent(name)
            guard (try? data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])) != nil else {
                for (n, d) in was { try? d.write(to: directory.appendingPathComponent(n), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]) }
                return false
            }
        }
        // A page that comes back counts as a project again.
        if files["projects.json"] != nil { deletedProjectIDs = [] }
        load()
        let names = Set(UserDefaults.standard.stringArray(forKey: Self.notProjectsKey) ?? []).subtracting(projects.map { MeetingLibrary.key($0.name) })
        UserDefaults.standard.set(Array(names), forKey: Self.notProjectsKey)
        Self.publishAliases(projects)
        // An action that isn't done after all leaves today's list of what got done.
        let open = Set(meetings.flatMap { $0.actions ?? [] }.filter { !$0.done }.map(\.id))
        for id in DoneLog.since(.distantPast) where open.contains(id) { DoneLog.set(id, false) }
        DueReminders.refresh(keptMeetings)
        return true
    }

    /// Takes a meeting's quotes and title out of every status page (it was deleted for good).
    func forgetInProjects(_ id: UUID) {
        for p in projects where p.meetingIDs.contains(id) || p.proposals.contains(where: { $0.meetingID == id }) {
            saveProject(StatusBook.forget(id, in: p))
        }
    }

    func meeting(_ id: UUID) -> Meeting? {
        meetings.first { $0.id == id }
    }

    // MARK: Lists, delete, archive

    /// The main list: not deleted, not archived.
    var activeMeetings: [Meeting] { meetings.filter { !$0.isDeleted && !$0.isArchived && !$0.isOwn } }
    var archivedMeetings: [Meeting] { meetings.filter { !$0.isDeleted && $0.isArchived } }
    var deletedMeetings: [Meeting] {
        meetings.filter { $0.isDeleted && !$0.isOwn }.sorted { ($0.deletedAt ?? .distantPast) > ($1.deletedAt ?? .distantPast) }
    }
    /// Everything not deleted, for search, Ask and action items.
    var keptMeetings: [Meeting] { meetings.filter { !$0.isDeleted } }

    /// Moves a meeting to Recently Deleted. Undo with `restore`.
    func softDelete(_ id: UUID, at date: Date = Date()) {
        guard var m = meeting(id) else { return }
        m.deletedAt = date
        save(m)
    }

    func restore(_ id: UUID) {
        guard var m = meeting(id) else { return }
        m.deletedAt = nil
        save(m)
    }

    /// The most recent kept meeting with this name and a summary, for "Last time in …" on the home screen.
    func lastMeeting(named title: String) -> Meeting? {
        let t = title.lowercased()
        return keptMeetings
            .filter { $0.title.lowercased() == t && $0.summary != nil }
            .max { $0.startedAt < $1.startedAt }
    }

    // MARK: Series names (0.8.2)

    /// The user's short name for a calendar title, if they gave one.
    func seriesName(forCalendarTitle title: String) -> String? {
        seriesNames[MeetingLibrary.key(title)]
    }

    /// Renames a series: every meeting in it takes the new name (anything after " · " is kept), and later meetings
    /// from the same calendar title start with it. Giving two series the same name joins them.
    func renameSeries(_ old: String, to new: String) {
        let n = new.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !n.isEmpty, MeetingLibrary.key(n) != MeetingLibrary.key(old) else { return }
        // Undo puts back every title and the name list exactly as they were (0.8.3; a join can't be pulled apart
        // any other way).
        let titlesBefore = Dictionary(uniqueKeysWithValues: meetings.map { ($0.id, $0.title) })
        let namesBefore = seriesNames
        defer {
            UndoCenter.shared.record("Renamed series to \(n)") { [weak self] in
                guard let self else { return }
                for m in self.meetings where titlesBefore[m.id] != nil && titlesBefore[m.id] != m.title {
                    var back = m; back.title = titlesBefore[m.id]!; self.save(back)
                }
                self.seriesNames = namesBefore
                self.writeSeries()
            }
        }
        let oldKey = MeetingLibrary.key(old)
        for m in meetings where MeetingLibrary.seriesName(m).map(MeetingLibrary.key) == oldKey {
            var copy = m
            let rest = m.title.components(separatedBy: " · ").dropFirst()
            copy.title = ([n] + rest).joined(separator: " · ")
            save(copy)
        }
        // Calendar titles that already pointed at the old name now point at the new one; the old name too.
        for (k, v) in seriesNames where MeetingLibrary.key(v) == oldKey { seriesNames[k] = n }
        seriesNames[oldKey] = n
        seriesNames.removeValue(forKey: MeetingLibrary.key(n))
        writeSeries()
    }

}

enum MeetingSearch {
    /// Every word in the query must appear somewhere in the meeting (case-insensitive).
    static func matches(_ meetings: [Meeting], query: String) -> [Meeting] {
        let words = query.lowercased().split(whereSeparator: { $0.isWhitespace }).map(String.init)
        guard !words.isEmpty else { return [] }
        return meetings.filter { m in
            let hay = haystack(m)
            return words.allSatisfy { hay.contains($0) }
        }
        .sorted { $0.startedAt > $1.startedAt }
    }

    static func haystack(_ m: Meeting) -> String {
        // Who was invited and what it was about count too (0.55).
        var parts: [String] = [m.title, m.summary ?? ""]
        parts += m.attendees ?? []
        for v in m.voices ?? [] where v.isNamed { parts.append(v.label) }
        parts += MeetingLibrary.projects(of: m)
        for lap in m.laps { parts += [lap.brief ?? "", lap.transcript, (lap.speakers ?? []).joined(separator: " ")] }
        for r in m.rebriefs { parts.append(r.text ?? "") }
        for a in m.actions ?? [] { parts.append(a.text) }
        return parts.joined(separator: " ").lowercased()
    }
}

enum Glossary {
    /// Reads pasted lines like "API: Application Programming Interface". Lines without a colon are skipped.
    /// Splits on the first colon; bullets and bold marks are removed.
    static func parse(_ text: String) -> [GlossaryTerm] {
        var out: [GlossaryTerm] = []
        for raw in text.components(separatedBy: .newlines) {
            var line = raw.trimmingCharacters(in: .whitespaces)
            while let first = line.first, "-*•".contains(first) {
                line = String(line.dropFirst()).trimmingCharacters(in: .whitespaces)
            }
            line = line.replacingOccurrences(of: "**", with: "")
            guard let colon = line.firstIndex(of: ":") else { continue }
            let term = line[..<colon].trimmingCharacters(in: .whitespaces)
            let meaning = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            guard !term.isEmpty, term.count <= 60, !meaning.isEmpty else { continue }
            out.append(GlossaryTerm(term: term, meaning: meaning))
        }
        return merged([], adding: out)
    }

    /// Adds terms not already present (case-insensitive). Existing meanings win.
    static func merged(_ existing: [GlossaryTerm], adding new: [GlossaryTerm]) -> [GlossaryTerm] {
        var seen = Set<String>()
        var out: [GlossaryTerm] = []
        for t in existing + new {
            let term = t.term.trimmingCharacters(in: .whitespacesAndNewlines)
            let meaning = t.meaning.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !term.isEmpty, !seen.contains(term.lowercased()) else { continue }
            seen.insert(term.lowercased())
            var kept = t
            kept.term = term
            kept.meaning = meaning
            out.append(kept)
        }
        return out
    }
}

import Combine
import Foundation

/// Meetings, the glossary and the people list, as JSON files: in Application Support/Meetings, or in the user's
/// private iCloud container when sync is on (see CloudSync). A damaged file is skipped, never deleted.
@MainActor
final class MeetingStore: ObservableObject {
    @Published private(set) var meetings: [Meeting] = [] { didSet { noticedMade = nil } }
    @Published private(set) var glossary: [GlossaryTerm] = []
    @Published private(set) var people: [Person] = [] { didSet { noticedMade = nil } }
    /// Short names for long calendar titles (0.8.2): key(calendar title) -> the user's name for the series.
    @Published private(set) var seriesNames: [String: String] = [:]
    /// The user's order for open actions: list, payoff and effort (0.8.4, ranking.json).
    @Published private(set) var ranking = RankFile()
    /// Discussions with the meetings, newest first (0.8.5, discussions.json).
    @Published private(set) var discussions: [Discussion] = []
    /// The user's Jira, from their export, with the changes they've made in the app (0.9, jira.json).
    @Published private(set) var jira = JiraBook()
    private var jiraReadable = true
    /// discussions.json exists but couldn't be read (mid-sync or damaged): never written over until it reads (Fable).
    private var discussionsReadable = true
    /// Discussions saved while the file was still in iCloud, merged back after the next load (Fable).
    private var unsavedDiscussions: [Discussion] = []
    /// A very short recording just put aside when it ended (0.8.1); Home offers Undo.
    @Published var recentlyPutAside: UUID?
    /// Project status pages (0.8).
    @Published private(set) var projects: [ProjectStatus] = [] {
        didSet { Self.publishAliases(projects); noticedMade = nil }
    }

    /// Standing notes, addresses and who handles what (0.10, knowhow.json).
    @Published private(set) var knowHow = KnowHow() { didSet { noticedMade = nil } }
    /// The user's maps: their organization and how work runs (0.15, maps.json).
    @Published private(set) var mapBook = MapBook()
    private var mapsReadable = true
    /// Thumbs, corrections and what was kept (0.18, learned.json).
    @Published private(set) var learned = LearnedBook()
    private var learnedReadable = true
    /// Slides, stories and practice (0.21, made.json).
    @Published private(set) var made = MadeBook()
    private var madeReadable = true
    /// Jobs, what was done without asking, and how new features are doing (0.22, jobs.json).
    @Published private(set) var work = WorkBook() { didSet { Features.keep(work) } }
    private var workReadable = true
    /// Triage answers, rules and PI plans (0.23, triage.json).
    @Published private(set) var triage = TriageBook()
    private var triageReadable = true
    /// False while knowhow.json is there but can't be read, so it's never written over.
    private var knowHowReadable = true
    private var noticedMade: [Noticed]?
    /// Who seems to cover what, worked out again only when something it comes from changes.
    var noticed: [Noticed] {
        if let noticedMade { return noticedMade }
        let made = Noticed.find(meetings: meetings, knowHow: knowHow, me: AppSettings.userName, people: people)
        noticedMade = made
        return made
    }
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
    private var projectsLoaded = false
    /// Meetings deleted for good before the projects were loaded; forgotten once they are.
    private var pendingForget: [UUID] = []
    /// Pages to carry over from a previous folder once this folder's projects.json can be read.
    private var pendingCarry: [ProjectStatus] = []
    /// Pages deleted on this device, so the merge with the file doesn't bring them back.
    private var deletedProjectIDs: Set<String> = []
    /// False while projects.json exists but can't be read yet: status updates wait (Fable re-check #3).
    var projectsReady: Bool { projectsLoaded }
    /// True while a file of ours is still in iCloud, or can't be read right now: what's in memory isn't everything, so
    /// the documents in Drive wait (0.9.9). A damaged file doesn't count: waiting wouldn't bring it.
    private(set) var stillArriving = false
    /// False when the people list or glossary exists but couldn't be understood, so "none" isn't written for them.
    private(set) var teamReadable = true
    /// True while Rebuild projects runs: the pages are cleared and only partly back.
    var rebuildingProjects = false

    /// Deleted meetings stay this long in Recently Deleted.
    static let keepDeletedFor: TimeInterval = 30 * 24 * 3600

    private(set) var directory: URL

    // MARK: Worked out once per change (0.32)

    /// Goes up before anything the store holds changes.
    private(set) var revision = 0
    private var counting: AnyCancellable?
    private var worked: [String: Any] = [:]
    private var workedFor = ""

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
    private var marks: [String: FileMark] = [:]
    /// Every file of ours after the last load, so news from iCloud about this device's own save isn't read all over again.
    private var lastSeen: [String: FileMark] = [:]

    private static func mark(_ url: URL) -> FileMark? {
        var u = url
        u.removeAllCachedResourceValues()
        guard let v = try? u.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey]), let s = v.fileSize, let d = v.contentModificationDate else { return nil }
        return FileMark(size: s, changed: d)
    }

    /// After a write of this device's own. When the size isn't what was written, something else got there first: it's read at the next load.
    private func wroteFile(_ url: URL, _ data: Data) {
        let name = url.lastPathComponent
        let now = Self.mark(url)
        let mine = now?.size == data.count ? now : nil
        if name.hasPrefix("meeting-") { marks[name] = mine }
        lastSeen[name] = mine
    }

    /// Our files now: the JSON files, and which attachments have notes.
    private func filesNow() -> [String: FileMark] {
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
        return [rankingURL, discussionsURL, jiraURL, knowHowURL, mapsURL, learnedURL, madeURL, workURL, triageURL, projectsURL].contains { !SyncConflicts.waiting($0).isEmpty }
    }

    /// Each shared file as this device last read or wrote it (0.9.5). When the file on disk is no longer this, another
    /// device changed it, and a save merges instead of replacing.
    private var seen: [String: Data] = [:]
    /// Shared files with changes in memory that couldn't be written yet (the file was in iCloud or unreadable). The
    /// next load merges them in instead of dropping them.
    private var unsaved: Set<String> = []

    nonisolated static func defaultDirectory() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("Meetings", isDirectory: true)
    }

    init(directory: URL = MeetingStore.defaultDirectory()) {
        self.directory = directory
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        PhotoStore.attachments = directory.appendingPathComponent("Attachments", isDirectory: true)
        counting = objectWillChange.sink { [weak self] _ in self?.revision += 1 }
        load()
        // A copy from an earlier folder switch that waited on iCloud downloads (data review 0.9.2 #4).
        if let from = UserDefaults.standard.string(forKey: Self.attachmentsPendingKey) {
            let to = self.directory
            Self.attachmentQueue.async { MeetingStore.copyAttachments(from: URL(fileURLWithPath: from, isDirectory: true), to: to) }
        }
    }
    nonisolated static let attachmentsPendingKey = "attachmentsPendingFrom"
    /// One copy at a time, off the main thread; a coordinated read may wait on an iCloud download (Fable review).
    nonisolated static let attachmentQueue = DispatchQueue(label: "recaplaps.attachments", qos: .utility)

    private var glossaryURL: URL { directory.appendingPathComponent("glossary.json") }
    private var peopleURL: URL { directory.appendingPathComponent("people.json") }
    private var projectsURL: URL { directory.appendingPathComponent("projects.json") }
    private var seriesURL: URL { directory.appendingPathComponent("series.json") }
    private var rankingURL: URL { directory.appendingPathComponent("ranking.json") }
    private var discussionsURL: URL { directory.appendingPathComponent("discussions.json") }
    private var jiraURL: URL { directory.appendingPathComponent("jira.json") }
    private var knowHowURL: URL { directory.appendingPathComponent("knowhow.json") }
    private var mapsURL: URL { directory.appendingPathComponent("maps.json") }
    private var learnedURL: URL { directory.appendingPathComponent("learned.json") }
    private var madeURL: URL { directory.appendingPathComponent("made.json") }
    private var workURL: URL { directory.appendingPathComponent("jobs.json") }
    private var triageURL: URL { directory.appendingPathComponent("triage.json") }

    private func url(for id: UUID) -> URL {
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
            if name.hasPrefix("meeting-") || ["people.json", "glossary.json", "projects.json", "jira.json", "knowhow.json", "maps.json", "learned.json", "made.json", "jobs.json", "triage.json"].contains(name) { arriving = true }
            try? FileManager.default.startDownloadingUbiquitousItem(at: directory.appendingPathComponent(name))
        }
        for file in files where file.lastPathComponent.hasPrefix("meeting-") && file.pathExtension == "json" {
            // One this device just wrote, or already read, isn't read again: a few months of transcripts take long enough to feel (0.32).
            let name = file.lastPathComponent, mark = Self.mark(file)
            if let mark, marks[name] == mark, let id = UUID(uuidString: String(name.dropFirst(8).dropLast(5))), let m = have[id] { loaded.append(m); read[name] = mark; continue }
            guard let data = try? Data(contentsOf: file) else { arriving = true; continue }
            guard let m = try? Self.decoder.decode(Meeting.self, from: data) else { continue } // damaged: skip, keep the file
            loaded.append(m)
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
        let oldDiscussions = discussions
        let oldJira = jira
        let oldKnowHow = knowHow, oldMaps = mapBook, oldLearned = learned, oldMade = made, oldWork = work, oldTriage = triage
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
        load()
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
        // Discussions: the newer copy of each, none dropped (0.8.5).
        let merged = Self.mergeDiscussions(discussions, oldDiscussions)
        if merged != discussions {
            discussions = merged
            writeDiscussions()
        }
        // Pages were carried over in load(), or wait in pendingCarry until the file can be read.
    }

    /// Pages from the folder used before: one changed there more recently joins the page here; a new one is added.
    private func carryOver(_ pages: [ProjectStatus]) {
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
    private func reconcileAttachments(folderFiles: [URL]) {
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
    private func forgetInProjects(_ id: UUID) {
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

    // MARK: Discussions (0.8.5)

    private var lookCache: (key: String, terms: [GlossaryTerm])?
    private var nudgeCache: (key: String, nudges: [JiraNudge])?

    /// Jira items the Inbox asks about (0.9.5). Worked out once per change, on the device.
    var jiraNudges: [JiraNudge] {
        guard !jira.isEmpty else { return [] }
        let day = Calendar.current.startOfDay(for: Date()).timeIntervalSince1970
        let key = "\(jira.updatedAt?.timeIntervalSince1970 ?? 0)-\(jira.importedAt?.timeIntervalSince1970 ?? 0)-\(jira.items.count)-\(jira.snoozed.count)-\(projects.count)-\(projects.map(\.updatedAt).max()?.timeIntervalSince1970 ?? 0)-\(day)"
        if let c = nudgeCache, c.key == key { return c.nudges }
        let n = JiraNudge.build(jira, pages: projects)
        nudgeCache = (key, n)
        return n
    }

    /// Claude's terms heard in 3 or more meetings that the user hasn't confirmed (0.9.1). Worked out once per change.
    var termsWorthALook: [GlossaryTerm] {
        let kept = keptMeetings
        let key = "\(glossary.count)-\(glossary.filter(\.needsCheck).map(\.id).joined(separator: ","))-\(kept.count)-\(kept.map { $0.laps.count }.reduce(0, +))"
        if let c = lookCache, c.key == key { return c.terms }
        let t = GlossaryFocus.worthALook(glossary, meetings: kept)
        lookCache = (key, t)
        return t
    }

    /// Discussions started from Ask, plus any action chat whose action no longer exists (a rewritten summary or a
    /// deleted meeting), so it can still be read and deleted. Chats about a live action live with it. 0.9.1.
    var askDiscussions: [Discussion] {
        let live = Set(keptMeetings.flatMap { ($0.actions ?? []).map(\.id) })
        return discussions.filter { d in d.actionID.map { !live.contains($0) } ?? true }
    }

    /// Adds or replaces a discussion; keeps the newest 200 Ask discussions and the newest 200 action chats, so one
    /// never pushes out the other (Fable, 0.9.1).
    func saveDiscussion(_ d: Discussion) {
        var d = d
        d.updatedAt = Date()
        // The open screen may hold a copy from before another device's question arrived: keep that question too.
        if let have = discussions.first(where: { $0.id == d.id }) { d = Discussion.merge(d, have) }
        var list = discussions.filter { $0.id != d.id }
        list.insert(d, at: 0)
        let ask = list.filter { $0.actionID == nil }.prefix(200)
        let chats = list.filter { $0.actionID != nil }.prefix(200)
        discussions = (Array(ask) + Array(chats)).sorted { $0.updatedAt > $1.updatedAt }
        writeDiscussions()
    }

    func deleteDiscussion(_ id: UUID) {
        guard let d = discussions.first(where: { $0.id == id }) else { return }
        discussions.removeAll { $0.id == id }
        writeDiscussions()
        UndoCenter.shared.record("Deleted a discussion") { [weak self] in
            guard let self else { return }
            self.discussions = Self.mergeDiscussions(self.discussions, [d])
            self.writeDiscussions()
        }
    }

    /// Both lists, newest first. A discussion in both keeps the questions and answers of each (0.9.5).
    nonisolated static func mergeDiscussions(_ a: [Discussion], _ b: [Discussion]) -> [Discussion] {
        var byID: [UUID: Discussion] = [:]
        for d in a + b { byID[d.id] = byID[d.id].map { Discussion.merge($0, d) } ?? d }
        return newestFirst(Array(byID.values))
    }

    nonisolated static func newestFirst(_ list: [Discussion]) -> [Discussion] {
        list.sorted { ($0.updatedAt, $0.id.uuidString) > ($1.updatedAt, $1.id.uuidString) }
    }

    nonisolated static func decodeDiscussions(_ data: Data) -> [Discussion]? {
        (try? decoder.decode([Lossy<Discussion>].self, from: data))?.compactMap(\.value)
    }

    /// A shared file compared with what this device last read or wrote (0.9.5).
    private enum Disk {
        case same, missing, changed(Data)
        /// There, or on its way from iCloud, but it can't be read now: never written over.
        case unreadable
    }

    private func onDisk(_ name: String, _ url: URL) -> Disk {
        let fm = FileManager.default
        guard fm.fileExists(atPath: url.path) else {
            return fm.fileExists(atPath: directory.appendingPathComponent(".\(url.lastPathComponent).icloud").path) ? .unreadable : .missing
        }
        guard let data = try? Data(contentsOf: url) else { return .unreadable }
        return data == seen[name] ? .same : .changed(data)
    }

    /// Marks a file whose latest changes are only in memory, and asks iCloud for it.
    private func notSaved(_ name: String, _ url: URL) -> Bool {
        unsaved.insert(name)
        try? FileManager.default.startDownloadingUbiquitousItem(at: url)
        return false
    }

    /// Keeps a copy of a file that can't be understood before it's replaced. False when the copy couldn't be made.
    private func keptDamaged(_ name: String, _ data: Data) -> Bool {
        let copy = directory.appendingPathComponent("\(name)-damaged-\(Self.contentHash(data)).json")
        return FileManager.default.fileExists(atPath: copy.path) || (try? data.write(to: copy, options: .atomic)) != nil
    }

    /// Writes a shared file and remembers what it now holds. False when it couldn't be written.
    @discardableResult
    private func writeShared<T: Encodable>(_ value: T, _ name: String, _ url: URL) -> Bool {
        guard let data = try? Self.encoder.encode(value) else { unsaved.insert(name); return false }
        UndoJournal.shared.willWrite(url, data)
        guard (try? data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])) != nil else {
            unsaved.insert(name)
            return false
        }
        seen[name] = data
        unsaved.remove(name)
        wroteFile(url, data)
        return true
    }

    @discardableResult
    private func writeDiscussions() -> Bool {
        let placeholder = FileManager.default.fileExists(atPath: directory.appendingPathComponent(".discussions.json.icloud").path)
        /// Keeps what was saved, so the next load can merge it back in (nothing asked or paid for is lost).
        func later() -> Bool {
            unsavedDiscussions = Self.mergeDiscussions(unsavedDiscussions, discussions)
            try? FileManager.default.startDownloadingUbiquitousItem(at: discussionsURL)
            return false
        }
        guard discussionsReadable, !placeholder else { return later() }
        switch onDisk("discussions", discussionsURL) {
        case .same, .missing: break
        case .unreadable:
            discussionsReadable = false
            return later()
        case .changed(let disk):
            guard let theirs = Self.decodeDiscussions(disk) else {
                discussionsReadable = false
                return later()
            }
            discussions = Self.newestFirst(SyncMerge.list(SyncMerge.asStored(discussions), theirs, seen["discussions"].flatMap(Self.decodeDiscussions),
                                                          preferMine: true, key: { $0.id }, both: { m, t, _ in Discussion.merge(m, t) }))
        }
        return writeShared(discussions, "discussions", discussionsURL) || later()
    }

    // MARK: How the team works (0.10)

    private func loadKnowHow() {
        let there = FileManager.default.fileExists(atPath: knowHowURL.path)
            || FileManager.default.fileExists(atPath: directory.appendingPathComponent(".knowhow.json.icloud").path)
        guard let data = try? Data(contentsOf: knowHowURL), let k = try? Self.decoder.decode(KnowHow.self, from: data) else {
            knowHowReadable = !there
            return
        }
        var now = k
        if unsaved.contains("knowhow") {
            now = KnowHow.merge(mine: SyncMerge.asStored(knowHow), theirs: k,
                                base: seen["knowhow"].flatMap { try? Self.decoder.decode(KnowHow.self, from: $0) })
        }
        knowHowReadable = true
        seen["knowhow"] = data
        let (merged, read) = SyncConflicts.fold(SyncConflicts.waiting(knowHowURL), into: now,
                                                decode: { try? Self.decoder.decode(KnowHow.self, from: $0) },
                                                merge: { KnowHow.merge(mine: $0, theirs: $1, base: nil) })
        knowHow = merged
        if merged == k { unsaved.remove("knowhow"); SyncConflicts.settle(read) }
        else if writeKnowHow() { SyncConflicts.settle(read) }
    }

    @discardableResult
    private func writeKnowHow() -> Bool {
        let placeholder = FileManager.default.fileExists(atPath: directory.appendingPathComponent(".knowhow.json.icloud").path)
        guard knowHowReadable, !placeholder else { return notSaved("knowhow", knowHowURL) }
        switch onDisk("knowhow", knowHowURL) {
        case .same, .missing: break
        case .unreadable:
            knowHowReadable = false
            return notSaved("knowhow", knowHowURL)
        case .changed(let disk):
            guard let theirs = try? Self.decoder.decode(KnowHow.self, from: disk) else {
                knowHowReadable = false
                return notSaved("knowhow", knowHowURL)
            }
            knowHow = KnowHow.merge(mine: SyncMerge.asStored(knowHow), theirs: theirs,
                                    base: seen["knowhow"].flatMap { try? Self.decoder.decode(KnowHow.self, from: $0) })
        }
        return writeShared(knowHow, "knowhow", knowHowURL)
    }

    /// A change is only in memory: the file is still coming from iCloud, or can't be read.
    var knowHowWaiting: Bool { unsaved.contains("knowhow") }

    /// Changes notes, addresses or answers and saves. Undo is each caller's own: it takes out only its own change.
    func changeKnowHow(_ change: (inout KnowHow) -> Void) {
        var k = knowHow
        change(&k)
        guard k != knowHow else { return }
        k.updatedAt = Date()
        knowHow = k
        writeKnowHow()
    }

    /// A meeting deleted for good takes the notes on its actions and what was said in it with it. A note the user made
    /// wider than that meeting stays.
    private func forgetInKnowHow(_ id: UUID) {
        changeKnowHow { k in
            k.notes.removeAll { $0.scope == .action && $0.meetingID == id }
            for i in k.notes.indices {
                k.notes[i].differs.removeAll { $0.meetingID == id }
                if k.notes[i].meetingID == id { k.notes[i].meetingID = nil }
            }
        }
    }

    // MARK: Maps (0.15)

    private func loadMaps() {
        let there = FileManager.default.fileExists(atPath: mapsURL.path)
            || FileManager.default.fileExists(atPath: directory.appendingPathComponent(".maps.json.icloud").path)
        guard let data = try? Data(contentsOf: mapsURL), let k = try? Self.decoder.decode(MapBook.self, from: data) else {
            mapsReadable = !there
            return
        }
        var now = k
        if unsaved.contains("maps") {
            now = MapBook.merge(mine: SyncMerge.asStored(mapBook), theirs: k,
                                base: seen["maps"].flatMap { try? Self.decoder.decode(MapBook.self, from: $0) })
        }
        mapsReadable = true
        seen["maps"] = data
        let (merged, read) = SyncConflicts.fold(SyncConflicts.waiting(mapsURL), into: now,
                                                decode: { try? Self.decoder.decode(MapBook.self, from: $0) },
                                                merge: { MapBook.merge(mine: $0, theirs: $1, base: nil) })
        mapBook = merged
        if merged == k { unsaved.remove("maps"); SyncConflicts.settle(read) }
        else if writeMaps() { SyncConflicts.settle(read) }
    }

    @discardableResult
    private func writeMaps() -> Bool {
        let placeholder = FileManager.default.fileExists(atPath: directory.appendingPathComponent(".maps.json.icloud").path)
        guard mapsReadable, !placeholder else { return notSaved("maps", mapsURL) }
        switch onDisk("maps", mapsURL) {
        case .same, .missing: break
        case .unreadable:
            mapsReadable = false
            return notSaved("maps", mapsURL)
        case .changed(let disk):
            guard let theirs = try? Self.decoder.decode(MapBook.self, from: disk) else {
                mapsReadable = false
                return notSaved("maps", mapsURL)
            }
            mapBook = MapBook.merge(mine: SyncMerge.asStored(mapBook), theirs: theirs,
                                    base: seen["maps"].flatMap { try? Self.decoder.decode(MapBook.self, from: $0) })
        }
        return writeShared(mapBook, "maps", mapsURL)
    }

    func changeMaps(_ change: (inout MapBook) -> Void) {
        var b = mapBook
        change(&b)
        guard b != mapBook else { return }
        b.updatedAt = Date()
        mapBook = b
        writeMaps()
    }

    // MARK: What Jonas has learned (0.18)

    private func loadLearned() {
        let there = FileManager.default.fileExists(atPath: learnedURL.path)
            || FileManager.default.fileExists(atPath: directory.appendingPathComponent(".learned.json.icloud").path)
        guard let data = try? Data(contentsOf: learnedURL), let k = try? Self.decoder.decode(LearnedBook.self, from: data) else {
            learnedReadable = !there
            return
        }
        var now = k
        if unsaved.contains("learned") {
            now = LearnedBook.merge(mine: SyncMerge.asStored(learned), theirs: k,
                                base: seen["learned"].flatMap { try? Self.decoder.decode(LearnedBook.self, from: $0) })
        }
        learnedReadable = true
        seen["learned"] = data
        let (merged, read) = SyncConflicts.fold(SyncConflicts.waiting(learnedURL), into: now,
                                                decode: { try? Self.decoder.decode(LearnedBook.self, from: $0) },
                                                merge: { LearnedBook.merge(mine: $0, theirs: $1, base: nil) })
        learned = merged
        if merged == k { unsaved.remove("learned"); SyncConflicts.settle(read) }
        else if writeLearned() { SyncConflicts.settle(read) }
    }

    @discardableResult
    private func writeLearned() -> Bool {
        let placeholder = FileManager.default.fileExists(atPath: directory.appendingPathComponent(".learned.json.icloud").path)
        guard learnedReadable, !placeholder else { return notSaved("learned", learnedURL) }
        switch onDisk("learned", learnedURL) {
        case .same, .missing: break
        case .unreadable:
            learnedReadable = false
            return notSaved("learned", learnedURL)
        case .changed(let disk):
            guard let theirs = try? Self.decoder.decode(LearnedBook.self, from: disk) else {
                learnedReadable = false
                return notSaved("learned", learnedURL)
            }
            learned = LearnedBook.merge(mine: SyncMerge.asStored(learned), theirs: theirs,
                                    base: seen["learned"].flatMap { try? Self.decoder.decode(LearnedBook.self, from: $0) })
        }
        return writeShared(learned, "learned", learnedURL)
    }

    func changeLearned(_ change: (inout LearnedBook) -> Void) {
        var b = learned
        change(&b)
        guard b != learned else { return }
        b.updatedAt = Date()
        learned = b.trimmed()
        writeLearned()
    }

    // MARK: What Jonas made (0.21)

    private func loadMade() {
        let there = FileManager.default.fileExists(atPath: madeURL.path)
            || FileManager.default.fileExists(atPath: directory.appendingPathComponent(".made.json.icloud").path)
        guard let data = try? Data(contentsOf: madeURL), let k = try? Self.decoder.decode(MadeBook.self, from: data) else {
            madeReadable = !there
            return
        }
        var now = k
        if unsaved.contains("made") {
            now = MadeBook.merge(mine: SyncMerge.asStored(made), theirs: k,
                                base: seen["made"].flatMap { try? Self.decoder.decode(MadeBook.self, from: $0) })
        }
        madeReadable = true
        seen["made"] = data
        let (merged, read) = SyncConflicts.fold(SyncConflicts.waiting(madeURL), into: now,
                                                decode: { try? Self.decoder.decode(MadeBook.self, from: $0) },
                                                merge: { MadeBook.merge(mine: $0, theirs: $1, base: nil) })
        made = merged
        if merged == k { unsaved.remove("made"); SyncConflicts.settle(read) }
        else if writeMade() { SyncConflicts.settle(read) }
    }

    @discardableResult
    private func writeMade() -> Bool {
        let placeholder = FileManager.default.fileExists(atPath: directory.appendingPathComponent(".made.json.icloud").path)
        guard madeReadable, !placeholder else { return notSaved("made", madeURL) }
        switch onDisk("made", madeURL) {
        case .same, .missing: break
        case .unreadable:
            madeReadable = false
            return notSaved("made", madeURL)
        case .changed(let disk):
            guard let theirs = try? Self.decoder.decode(MadeBook.self, from: disk) else {
                madeReadable = false
                return notSaved("made", madeURL)
            }
            made = MadeBook.merge(mine: SyncMerge.asStored(made), theirs: theirs,
                                    base: seen["made"].flatMap { try? Self.decoder.decode(MadeBook.self, from: $0) })
        }
        return writeShared(made, "made", madeURL)
    }

    func changeMade(_ change: (inout MadeBook) -> Void) {
        var b = made
        change(&b)
        guard b != made else { return }
        b.updatedAt = Date()
        made = b.trimmed()
        writeMade()
    }

    // MARK: Triage and the PI plan (0.23)

    private func loadTriage() {
        let there = FileManager.default.fileExists(atPath: triageURL.path)
            || FileManager.default.fileExists(atPath: directory.appendingPathComponent(".triage.json.icloud").path)
        guard let data = try? Data(contentsOf: triageURL), let k = try? Self.decoder.decode(TriageBook.self, from: data) else {
            triageReadable = !there
            return
        }
        var now = k
        if unsaved.contains("triage") {
            now = TriageBook.merge(mine: SyncMerge.asStored(triage), theirs: k,
                                base: seen["triage"].flatMap { try? Self.decoder.decode(TriageBook.self, from: $0) })
        }
        triageReadable = true
        seen["triage"] = data
        let (merged, read) = SyncConflicts.fold(SyncConflicts.waiting(triageURL), into: now,
                                                decode: { try? Self.decoder.decode(TriageBook.self, from: $0) },
                                                merge: { TriageBook.merge(mine: $0, theirs: $1, base: nil) })
        triage = merged
        if merged == k { unsaved.remove("triage"); SyncConflicts.settle(read) }
        else if writeTriage() { SyncConflicts.settle(read) }
    }

    @discardableResult
    private func writeTriage() -> Bool {
        let placeholder = FileManager.default.fileExists(atPath: directory.appendingPathComponent(".triage.json.icloud").path)
        guard triageReadable, !placeholder else { return notSaved("triage", triageURL) }
        switch onDisk("triage", triageURL) {
        case .same, .missing: break
        case .unreadable:
            triageReadable = false
            return notSaved("triage", triageURL)
        case .changed(let disk):
            guard let theirs = try? Self.decoder.decode(TriageBook.self, from: disk) else {
                triageReadable = false
                return notSaved("triage", triageURL)
            }
            triage = TriageBook.merge(mine: SyncMerge.asStored(triage), theirs: theirs,
                                    base: seen["triage"].flatMap { try? Self.decoder.decode(TriageBook.self, from: $0) })
        }
        return writeShared(triage, "triage", triageURL)
    }

    func changeTriage(_ change: (inout TriageBook) -> Void) {
        var b = triage
        change(&b)
        guard b != triage else { return }
        b.updatedAt = Date()
        triage = b.trimmed()
        writeTriage()
    }

    // MARK: Jobs and new features (0.22)

    private func loadWork() {
        let there = FileManager.default.fileExists(atPath: workURL.path)
            || FileManager.default.fileExists(atPath: directory.appendingPathComponent(".jobs.json.icloud").path)
        guard let data = try? Data(contentsOf: workURL), let k = try? Self.decoder.decode(WorkBook.self, from: data) else {
            workReadable = !there
            return
        }
        var now = k
        if unsaved.contains("jobs") {
            now = WorkBook.merge(mine: SyncMerge.asStored(work), theirs: k,
                                base: seen["jobs"].flatMap { try? Self.decoder.decode(WorkBook.self, from: $0) })
        }
        workReadable = true
        seen["jobs"] = data
        let (merged, read) = SyncConflicts.fold(SyncConflicts.waiting(workURL), into: now,
                                                decode: { try? Self.decoder.decode(WorkBook.self, from: $0) },
                                                merge: { WorkBook.merge(mine: $0, theirs: $1, base: nil) })
        work = merged
        if merged == k { unsaved.remove("jobs"); SyncConflicts.settle(read) }
        else if writeWork() { SyncConflicts.settle(read) }
    }

    @discardableResult
    private func writeWork() -> Bool {
        let placeholder = FileManager.default.fileExists(atPath: directory.appendingPathComponent(".jobs.json.icloud").path)
        guard workReadable, !placeholder else { return notSaved("jobs", workURL) }
        switch onDisk("jobs", workURL) {
        case .same, .missing: break
        case .unreadable:
            workReadable = false
            return notSaved("jobs", workURL)
        case .changed(let disk):
            guard let theirs = try? Self.decoder.decode(WorkBook.self, from: disk) else {
                workReadable = false
                return notSaved("jobs", workURL)
            }
            work = WorkBook.merge(mine: SyncMerge.asStored(work), theirs: theirs,
                                    base: seen["jobs"].flatMap { try? Self.decoder.decode(WorkBook.self, from: $0) })
        }
        return writeShared(work, "jobs", workURL)
    }

    func changeWork(_ change: (inout WorkBook) -> Void) {
        var b = work
        change(&b)
        guard b != work else { return }
        b.updatedAt = Date()
        work = b.trimmed()
        writeWork()
    }

    /// Everything `LivingDocs.more` is written from has been read (0.23).
    var workFilesReady: Bool { workReadable && triageReadable && madeReadable && mapsReadable }
    /// jobs.json was read, or isn't there.
    var workReady: Bool { workReadable }

    // MARK: Jira (0.9)

    /// Changes the Jira book and records how to put it back.
    /// Whether Jira can be changed now: not while jira.json is still in iCloud or can't be read (a change then
    /// would live only in memory and be lost at the next load). Fable, 0.9 review.
    var jiraChangeable: Bool {
        jiraReadable && !FileManager.default.fileExists(atPath: directory.appendingPathComponent(".jira.json.icloud").path)
    }

    func changeJira(_ label: String, _ change: (inout JiraBook) -> Void) {
        guard jiraChangeable else {
            try? FileManager.default.startDownloadingUbiquitousItem(at: jiraURL)
            Platform.announce("Jira is still coming down from iCloud. Try again in a moment.")
            return
        }
        let before = jira
        var b = jira
        change(&b)
        guard b != before else { return }
        b.updatedAt = Date()
        jira = b
        writeJira()
        // This device's own change, not what the save may have merged in: Undo writes the whole earlier book, so
        // it must refuse once another device's work is in there (0.9.5 data review).
        let after = b
        // Undo puts back the whole book, so only while nothing has changed since (Recent changes can undo out of
        // order; a later import or another device's change must not be rolled back with it). Fable, 0.9 review.
        UndoCenter.shared.record(label) { [weak self] in
            guard let self else { return }
            // Compared as stored (a reload rounds the dates) and without the book's own bookkeeping, which undoing a
            // later change moves on.
            func content(_ j: JiraBook) -> JiraBook {
                var x = SyncMerge.asStored(j)
                x.updatedAt = nil
                x.nextNew = 0
                return x
            }
            guard content(self.jira) == content(after) else {
                Platform.announce("Can't undo that: your Jira has changed since.")
                return
            }
            var back = before
            back.nextNew = max(before.nextNew, self.jira.nextNew) // a NEW-n is never used twice
            back.updatedAt = Date()
            self.jira = back
            self.writeJira()
        }
    }

    /// Puts each epic under one Initiative in one change (one Undo), and puts the advice off. From advice.
    func jiraLinkAll(_ keys: [String], to parent: String, why: String, snooze: String?) {
        guard jira.item(parent) != nil else { return }
        changeJira("Linked \(keys.count) under \(parent)") { b in
            for k in keys { Self.jiraSet(&b, k, ["Parent Link": parent], why: why) }
            if let id = snooze, !b.snoozed.contains(id) { b.snoozed.append(id) }
        }
    }

    @discardableResult
    private func writeJira() -> Bool {
        let placeholder = FileManager.default.fileExists(atPath: directory.appendingPathComponent(".jira.json.icloud").path)
        guard jiraReadable, !placeholder else { return notSaved("jira", jiraURL) }
        switch onDisk("jira", jiraURL) {
        case .same, .missing: break
        case .unreadable:
            jiraReadable = false
            return notSaved("jira", jiraURL)
        case .changed(let disk):
            guard let theirs = try? Self.decoder.decode(JiraBook.self, from: disk) else {
                jiraReadable = false
                return notSaved("jira", jiraURL)
            }
            jira = JiraBook.merge(mine: SyncMerge.asStored(jira), theirs: theirs,
                                  base: seen["jira"].flatMap { try? Self.decoder.decode(JiraBook.self, from: $0) })
        }
        return writeShared(jira, "jira", jiraURL)
    }

    /// Takes in a Jira export. Returns what changed since the last one.
    @discardableResult
    func importJira(_ items: [JiraItem], source: String) -> JiraDiff {
        var diff = JiraDiff()
        changeJira("Imported \(source)") { diff = $0.take(items, source: source) }
        return diff
    }

    /// Changes fields of an item ("Summary", "Description", "Component/s", "Acceptance Criteria", "Parent Link",
    /// "Epic Link"). On an existing item each change goes to the change list; a proposed item just changes.
    func jiraUpdate(_ key: String, _ fields: [String: String], why: String) throws {
        guard jira.item(key) != nil else { throw JiraToolError.notFound(key) }
        if let c = fields["Component/s"], !jira.components.isEmpty, !JiraBook.componentList(c).allSatisfy(jira.components.contains) {
            throw JiraToolError.badComponent(jira.components)
        }
        for f in ["Parent Link", "Epic Link"] { if let p = fields[f], !p.isEmpty, jira.item(p) == nil { throw JiraToolError.notFound(p) } }
        changeJira("Changed \(key)") { b in Self.jiraSet(&b, key, fields, why: why) }
    }

    /// One item's fields; on an existing item each change goes to the change list ("Now" stays what Jira has).
    static func jiraSet(_ b: inout JiraBook, _ key: String, _ fields: [String: String], why: String) {
        guard let i = b.items.firstIndex(where: { $0.key == key }) else { return }
        for (field, value) in fields.sorted(by: { $0.key < $1.key }) {
            let item = b.items[i]
            let from: String
            switch field {
            case "Summary": from = item.summary
            case "Description": from = item.description
            case "Component/s": from = item.components.joined(separator: ", ")
            case "Acceptance Criteria": from = item.acceptance
            case "Parent Link", "Epic Link": from = item.parent ?? ""
            case "Priority": from = item.priority ?? ""
            case "Assignee": from = item.assignee ?? ""
            case "Status": from = item.status
            case "PI": from = item.pi ?? ""
            case JiraBook.targetEnd: from = JiraBook.dayText(item.targetEnd)
            default: continue
            }
            guard from != value else { continue }
            let earlier = b.changes.first { $0.kind == .update && $0.key == key && $0.field == field }
            let change = JiraChange(kind: .update, key: key, field: field, from: earlier?.from ?? from, to: value, why: why)
            JiraBook.apply(change, to: &b.items[i])
            if !item.proposed {
                b.changes.removeAll { $0.kind == .update && $0.key == key && $0.field == field }
                if change.from != value { b.changes.append(change) }
            }
        }
    }

    /// Proposes a new item: shown as Proposed, goes to the import file.
    @discardableResult
    func jiraCreate(project: String, type: String, summary: String, description: String = "", component: String? = nil,
                    parent: String? = nil, acceptance: String = "") throws -> String {
        if let p = parent, jira.item(p) == nil { throw JiraToolError.notFound(p) }
        var key = ""
        changeJira("Proposed \(type.lowercased())") { b in
            key = "NEW-\(b.nextNew)"
            b.nextNew += 1
            var it = JiraItem(key: key, summary: summary, type: type, status: "Proposed")
            it.description = description
            it.components = component.map { [$0] } ?? []
            it.parent = parent
            it.acceptance = acceptance
            it.proposed = true
            if it.isEpic { it.epicName = summary }
            // A proposed key's project is the target project, not "NEW".
            it.projectKey = project
            b.items.append(it)
            b.changes.append(JiraChange(kind: .create, key: key, field: project, to: summary))
        }
        return key
    }

    func jiraLink(_ from: String, _ relation: String, _ to: String) throws {
        guard jira.item(from) != nil else { throw JiraToolError.notFound(from) }
        guard jira.item(to) != nil else { throw JiraToolError.notFound(to) }
        changeJira("Linked \(from)") { b in
            if let i = b.items.firstIndex(where: { $0.key == from }) { b.items[i].links.append(JiraLink(relation: relation, key: to)) }
            b.changes.append(JiraChange(kind: .link, key: from, field: "Issue link", to: "\(relation) \(to)"))
        }
    }

    /// Takes a change off the list and puts the item back as it was.
    func jiraUndoChange(_ id: UUID) {
        changeJira("Took back a change") { b in
            guard let c = b.changes.first(where: { $0.id == id }) else { return }
            b.changes.removeAll { $0.id == id }
            switch c.kind {
            case .create:
                // The proposal and every proposal under it, at any depth.
                var gone: Set<String> = [c.key]
                while true {
                    let more = b.items.filter { $0.proposed && $0.parent.map(gone.contains) == true && !gone.contains($0.key) }.map(\.key)
                    if more.isEmpty { break }
                    gone.formUnion(more)
                }
                b.items.removeAll { gone.contains($0.key) }
                b.changes.removeAll { gone.contains($0.key) }
                // Existing items moved under it go back where they were.
                for p in b.changes.filter({ $0.kind == .update && ["Parent Link", "Epic Link"].contains($0.field) && gone.contains($0.to) }) {
                    b.changes.removeAll { $0.id == p.id }
                    if let i = b.items.firstIndex(where: { $0.key == p.key }) {
                        JiraBook.apply(JiraChange(kind: .update, key: p.key, field: p.field, to: p.from), to: &b.items[i])
                    }
                }
                // And links to it.
                for l in b.changes.filter({ $0.kind == .link && gone.contains(JiraBook.link(from: $0)?.key ?? "") }) {
                    b.changes.removeAll { $0.id == l.id }
                    if let i = b.items.firstIndex(where: { $0.key == l.key }), let link = JiraBook.link(from: l),
                       let j = b.items[i].links.lastIndex(of: link) { b.items[i].links.remove(at: j) }
                }
            case .update:
                if let i = b.items.firstIndex(where: { $0.key == c.key }) {
                    JiraBook.apply(JiraChange(kind: .update, key: c.key, field: c.field, to: c.from), to: &b.items[i])
                }
            case .link:
                if let i = b.items.firstIndex(where: { $0.key == c.key }), let link = JiraBook.link(from: c),
                   let j = b.items[i].links.lastIndex(of: link) { b.items[i].links.remove(at: j) }
            }
        }
    }

    /// Marks the list as emailed (0.30): not a change anyone would undo.
    func markJiraSent(_ now: Date) {
        guard jiraChangeable else { return }
        for i in jira.changes.indices where jira.changes[i].sentAt == nil { jira.changes[i].sentAt = now }
        jira.updatedAt = now
        writeJira()
    }

    func jiraSnooze(_ id: String) { changeJira("Not now") { if !$0.snoozed.contains(id) { $0.snoozed.append(id) } } }

    func jiraSetEmptyProjects(_ keys: [String]) {
        changeJira("Changed Jira projects") { $0.emptyProjects = keys.map { $0.uppercased() }.filter { !$0.isEmpty } }
    }

    /// One Initiative, three outcome epics and a first story, all placeholders for the team to rename.
    func jiraSkeleton(_ project: String) {
        guard let ini = try? jiraCreate(project: project, type: "Initiative", summary: "[Team to name] \(project) first release",
                                        description: "Placeholder for the team to rename and describe.") else { return }
        for (n, t) in ["Set up the environment and access", "Deliver the first working version", "Run and support it"].enumerated() {
            guard let e = try? jiraCreate(project: project, type: "Epic", summary: t, description: "Outcome epic; the team adds the detail.",
                                          parent: ini) else { continue }
            if n == 0 {
                _ = try? jiraCreate(project: project, type: "Story", summary: "Agree who needs access, and to what", parent: e,
                                    acceptance: "[ ] The people who need access, and the access each needs, are listed on the story.\n[ ] The environment's owner has agreed the list.")
            }
        }
    }

    // MARK: Inbox (0.8.5)

    /// Marks Inbox items as decided (kept in ranking.json so iPad and Mac agree). Undoable.
    func decide(_ ids: [UUID], label: String) {
        if label.hasPrefix("Done") { TubeDrums.play(.done) }
        if label.hasPrefix("Kept") || label.hasPrefix("Done") { judged(kept: ids.count) }
        changeRanking(label) { r in
            for id in ids where !r.decided.contains(id) { r.decided.append(id) }
            if r.decided.count > 2000 { r.decided.removeFirst(r.decided.count - 2000) }
        }
    }

    /// What the user kept when a meeting ended (0.12). Kept ones are decided, so the Inbox doesn't ask again; dropped ones are
    /// marked as not actions instead of being removed, so they can be brought back. One Undo for all of it.
    func keepActions(_ meetingID: UUID, dropping dropped: Set<UUID>, only: Set<UUID>? = nil) {
        guard var m = meeting(meetingID), let before = m.actions else { return }
        let here = before.map(\.id).filter { only?.contains($0) ?? true }
        let drop = Set(here).intersection(dropped)
        if !drop.isEmpty {
            for i in before.indices where drop.contains(before[i].id) { m.actions?[i].dismissed = "dropped" }
            save(m)
        }
        let fresh = before.filter { here.contains($0.id) && !drop.contains($0.id) && !$0.isMaybe && !ranking.decided.contains($0.id) }.map(\.id)
        guard !drop.isEmpty || !fresh.isEmpty else { return }
        var r = ranking
        r.decided.append(contentsOf: fresh)
        saveRankingQuietly(r)
        judged(kept: fresh.count, not: drop.count)
        DueReminders.refresh(keptMeetings)
        UndoCenter.shared.record(drop.isEmpty ? "Kept \(fresh.count == 1 ? "1 action" : "\(fresh.count) actions")" : "Kept \(fresh.count), dropped \(drop.count)") { [weak self] in
            guard let self else { return }
            if var back = self.meeting(meetingID) {
                for i in (back.actions ?? []).indices where back.actions?[i].dismissed == "dropped" && drop.contains(back.actions?[i].id ?? UUID()) { back.actions?[i].dismissed = nil }
                self.save(back)
            }
            var q = self.ranking
            q.decided.removeAll { fresh.contains($0) }
            self.saveRankingQuietly(q)
        }
    }

    /// An action that belongs to no project and came from no meeting (0.33): it used to be put under the latest meeting, related or not.
    func addOwnAction(_ text: String) -> (meetingID: UUID, actionID: UUID) {
        let a = ActionItem(id: UUID(), text: text, done: false, owner: "you", due: nil, mine: true, kind: "action")
        let m = Meeting.holding(a)
        save(m)
        DueReminders.refresh(keptMeetings)
        UndoCenter.shared.record(UndoWords.named("Added an action", text)) { [weak self] in self?.softDelete(m.id) }
        return (m.id, a.id)
    }

    /// Adds an action from a discussion to a meeting's actions, as the reader's own. Undoable.
    func addAction(_ text: String, to meetingID: UUID) {
        guard var m = meetings.first(where: { $0.id == meetingID }) else { return }
        let item = ActionItem(id: UUID(), text: text, done: false, owner: "you", due: nil, mine: true, kind: "action")
        m.actions = (m.actions ?? []) + [item]
        save(m)
        DueReminders.refresh(keptMeetings)
        UndoCenter.shared.record(UndoWords.named("Added an action", text)) { [weak self] in
            guard let self, var back = self.meetings.first(where: { $0.id == meetingID }) else { return }
            back.actions?.removeAll { $0.id == item.id }
            self.save(back)
        }
    }

    /// Adds a question to a project's "report can't say yet" list. Undoable.
    func addQuestion(_ text: String, toProject name: String) {
        guard let page = project(named: name) else { return }
        var s = page
        guard !s.gaps.contains(where: { MeetingTopics.key($0) == MeetingTopics.key(text) }) else { return }
        s.gaps.append(text)
        changeProject("Added a question to \(page.name)", from: page, to: s)
    }

    // MARK: Ranking (0.8.4)

    /// Changes the user's order. Every change can be undone; the file is only written once the user has ranked.
    func changeRanking(_ label: String, _ change: (inout RankFile) -> Void) {
        let before = ranking
        var r = ranking
        change(&r)
        guard r != before else { return }
        r.touch(since: before)
        ranking = r
        writeRanking()
        let after = r
        // Undo puts back only the axes this change touched and nothing changed since (Fable #12), so undoing an
        // older entry from Recent changes doesn't wipe later ranking.
        UndoCenter.shared.record(label) { [weak self] in
            guard let self else { return }
            var now = self.ranking
            if after.list != before.list, now.list == after.list { now.list = before.list }
            if after.payoff != before.payoff, now.payoff == after.payoff { now.payoff = before.payoff }
            if after.effort != before.effort, now.effort == after.effort { now.effort = before.effort }
            // Decisions one by one, so another device's (or a later one) stay.
            let added = Set(after.decided).subtracting(before.decided)
            now.decided.removeAll { added.contains($0) }
            guard now != self.ranking else { return }
            now.touch(since: self.ranking)
            self.ranking = now
            self.writeRanking()
        }
    }

    /// Saves the order file without an Undo entry of its own, for a change that has one already (0.12).
    private func saveRankingQuietly(_ next: RankFile) {
        guard next != ranking else { return }
        var r = next
        if r.decided.count > 2000 { r.decided.removeFirst(r.decided.count - 2000) }
        r.touch(since: ranking)
        ranking = r
        writeRanking()
    }

    /// ranking.json is in iCloud but not downloaded yet: don't write over it (Fable #14).
    private var rankingIsPlaceholder: Bool {
        FileManager.default.fileExists(atPath: directory.appendingPathComponent(".ranking.json.icloud").path)
    }

    @discardableResult
    private func writeRanking() -> Bool {
        guard !rankingIsPlaceholder else { return notSaved("ranking", rankingURL) }
        switch onDisk("ranking", rankingURL) {
        case .same, .missing: break
        case .unreadable: return notSaved("ranking", rankingURL)
        case .changed(let disk):
            if let theirs = try? Self.decoder.decode(RankFile.self, from: disk) {
                ranking = RankFile.merge(mine: SyncMerge.asStored(ranking), theirs: theirs,
                                         base: seen["ranking"].flatMap { try? Self.decoder.decode(RankFile.self, from: $0) })
            } else if !keptDamaged("ranking", disk) {
                return notSaved("ranking", rankingURL)
            }
        }
        return writeShared(ranking, "ranking", rankingURL)
    }

    private func writeSeries() {
        if let data = try? Self.encoder.encode(seriesNames) {
            UndoJournal.shared.willWrite(seriesURL, data)
            try? data.write(to: seriesURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            wroteFile(seriesURL, data)
        }
    }

    /// Renames a meeting. An empty name puts back the default.
    func rename(_ id: UUID, to title: String) {
        guard var m = meeting(id) else { return }
        let old = m.title
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        m.title = t.isEmpty ? Meeting.defaultTitle(for: m.startedAt) : t
        guard m.title != old else { return }
        save(m)
        UndoCenter.shared.record("Renamed to \(m.title)") { [weak self] in
            guard var back = self?.meeting(id) else { return }
            back.title = old
            self?.save(back)
        }
    }

    func setArchived(_ id: UUID, _ archived: Bool) {
        guard var m = meeting(id) else { return }
        m.archived = archived ? true : nil
        save(m)
        UndoCenter.shared.record(archived ? "Archived \(m.title)" : "Moved \(m.title) back") { [weak self] in
            guard var back = self?.meeting(id) else { return }
            back.archived = archived ? nil : true
            self?.save(back)
        }
    }

    /// Removes meetings deleted more than 30 days ago.
    func purgeExpired(now: Date = Date()) {
        for m in meetings {
            if let d = m.deletedAt, now.timeIntervalSince(d) > Self.keepDeletedFor { delete(m.id) }
        }
    }

    func setAction(meetingID: UUID, actionID: UUID, done: Bool) {
        var unlearned = 0
        updateAction(meetingID: meetingID, actionID: actionID, label: done ? "Marked done" : "Marked not done") { a in
            // A Maybe that turned out real: forget lessons like it, so similar items show under Actions again.
            if done, ActionLearning.showsAsMaybe(a) { unlearned = ActionLearning.unlearn(like: a.text); a.kind = "action" }
            a.done = done
            DoneLog.set(a.id, done)
        }
        if unlearned > 0 { Platform.announce("Similar items will show under Actions again") }
    }

    /// Puts back an earlier summary (with its record and actions); the current one becomes an earlier version.
    func restoreSummary(meetingID: UUID, version: UUID) {
        guard var m = meeting(meetingID), let v = m.earlierSummaries?.first(where: { $0.id == version }) else { return }
        var earlier = (m.earlierSummaries ?? []).filter { $0.id != version }
        if let now = m.summary { earlier.append(SummaryVersion(writtenBefore: Date(), summary: now, record: m.record, actions: m.actions)) }
        m.earlierSummaries = Array(earlier.suffix(5))
        m.summary = v.summary
        m.record = v.record
        m.actions = v.actions
        save(m)
    }

    /// Changes one action item and records how to put it back (0.8.3).
    func updateAction(meetingID: UUID, actionID: UUID, label: String, offer: Bool = true, _ change: (inout ActionItem) -> Void) {
        guard var m = meeting(meetingID), var actions = m.actions,
              let i = actions.firstIndex(where: { $0.id == actionID }) else { return }
        let before = actions[i]
        change(&actions[i])
        let after = actions[i]
        guard after != before else { return }
        m.actions = actions
        save(m)
        DueReminders.refresh(keptMeetings)
        // A word swapped for another, or an idea nobody owns put under Maybe, is worth noticing when it keeps happening (0.18).
        if before.text != after.text { learnWords(actionID, from: before.text, to: after.text, project: after.projects(in: m).first, meetingID: meetingID) }
        if !before.isMaybe, after.isMaybe, (after.owner ?? "").trimmingCharacters(in: .whitespaces).isEmpty, after.mine != true {
            learn(Correction(kind: .maybe, place: actionID, project: after.projects(in: m).first, meetingID: meetingID))
        }
        UndoCenter.shared.record(UndoWords.named(label, after.text)) { [weak self] in
            guard var back = self?.meeting(meetingID), var list = back.actions,
                  let j = list.firstIndex(where: { $0.id == actionID }) else { return }
            if before.dismissed == nil, after.dismissed == "discussion", list[j].dismissed == "discussion" {
                ActionLearning.remove(list[j].text)
            }
            // Only this change comes out: one made since (another receipt in the same chat) stays true (0.9.6).
            list[j].takeOut(after, before: before)
            back.actions = list
            self?.save(back)
        }
        // Someone else's work changed: offer to tell them, beside Undo (0.31).
        guard offer, let who = after.owner, after.mine != true, !after.done, !after.isDismissed, !after.isMaybe, !isMe(who) else { return }
        let project = after.projects(in: m).first ?? m.title
        if KnowHow.plain(who) != KnowHow.plain(before.owner ?? "") { UndoCenter.shared.offer(.given(after.text, who: who, project: project, risk: false)) }
        else if after.due != before.due, let to = ActionDue.date(from: after.due, meetingDate: m.startedAt) {
            UndoCenter.shared.offer(.moved(Tell.thing(after.text), from: ActionDue.date(from: before.due, meetingDate: m.startedAt), to: to, who: who, project: project))
        }
    }

    /// Not an action. Only "just discussion" teaches the sorting; nothing is ever hidden from Claude's list.
    func dismissAction(meetingID: UUID, actionID: UUID, reason: String) {
        var text = ""
        updateAction(meetingID: meetingID, actionID: actionID, label: reason == "done" ? "Marked done" : "Not an action") { a in
            text = a.text
            if reason == "done" { a.done = true } else { a.dismissed = reason }
        }
        if reason != "done" { judged(not: 1) }
        if reason == "discussion", !text.isEmpty { ActionLearning.learn(notAnAction: text) }
    }

    func tagSpeakers(meetingID: UUID, lapID: UUID, speakers: [String]) {
        guard var m = meeting(meetingID), let i = m.laps.firstIndex(where: { $0.id == lapID }) else { return }
        m.laps[i].speakers = speakers.isEmpty ? nil : speakers
        save(m)
    }

    /// Meetings whose title, summary, briefs or transcript contain the words, most recent first.
    func search(_ query: String) -> [Meeting] {
        MeetingSearch.matches(keptMeetings.filter { !$0.isOwn }, query: query)
    }

    /// Ended meetings with a summary, most recent first, for use as background. Archived ones count; deleted don't.
    func pastMeetings(excluding id: UUID?, limit: Int) -> [Meeting] {
        guard limit > 0 else { return [] }
        return meetings
            .filter { $0.id != id && !$0.isDeleted && $0.endedAt != nil && !($0.summary ?? "").isEmpty }
            .sorted { $0.startedAt > $1.startedAt }
            .prefix(limit)
            .map { $0 }
    }

    // MARK: Glossary

    /// A change the user made to the glossary, with Undo (0.8.3).
    func changeGlossary(_ label: String, _ terms: [GlossaryTerm]) {
        let before = glossary
        setGlossary(terms)
        UndoCenter.shared.record(label) { [weak self] in self?.setGlossary(before) }
    }

    /// A change the user made to the people list, with Undo (0.8.3).
    func changePeople(_ label: String, _ list: [Person]) {
        let before = people
        setPeople(list)
        UndoCenter.shared.record(label) { [weak self] in self?.setPeople(before) }
    }

    func setGlossary(_ terms: [GlossaryTerm]) {
        glossary = Glossary.merged([], adding: terms)
        if let data = try? Self.encoder.encode(glossary) {
            UndoJournal.shared.willWrite(glossaryURL, data)
            try? data.write(to: glossaryURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            wroteFile(glossaryURL, data)
        }
    }

    /// Saves one term from the glossary screen, replacing the one it was edited from.
    func saveTerm(_ term: GlossaryTerm, replacing original: GlossaryTerm?) {
        var list = glossary.filter { $0.id != original?.id && $0.id != term.id }
        list.append(term)
        changeGlossary(original == nil ? "Added \(term.term)" : "Saved \(term.term)", list)
    }

    func addTerms(_ terms: [GlossaryTerm]) {
        guard !terms.isEmpty else { return }
        setGlossary(Glossary.merged(glossary, adding: terms))
    }

    // MARK: People

    func setPeople(_ list: [Person]) {
        var seen = Set<String>()
        people = list.compactMap { p in
            let name = p.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty, !seen.contains(name.lowercased()) else { return nil }
            seen.insert(name.lowercased())
            return Person(name: name, role: p.role.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        if let data = try? Self.encoder.encode(people) {
            UndoJournal.shared.willWrite(peopleURL, data)
            try? data.write(to: peopleURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            wroteFile(peopleURL, data)
        }
    }

    // MARK: Project status (0.8)

    /// Each page once. A page both hold merges line by line (0.9.5: the newer copy used to replace the other); pages
    /// only on disk are kept, unless `base` shows this device removed them. When a page was merged into another on one
    /// device, what the other device changed on it since goes into that page.
    nonisolated static func mergedPages(mine: [ProjectStatus], onDisk: [ProjectStatus], base: [ProjectStatus]? = nil) -> [ProjectStatus] {
        var out = mine
        // Pages both hold come first, so their other names are current before names are matched.
        for d in onDisk {
            if let i = out.firstIndex(where: { $0.id == d.id }), out[i] != d {
                out[i] = ProjectStatus.merge(mine: out[i], theirs: d, base: base?.first { $0.id == d.id })
            }
        }
        for d in onDisk where !out.contains(where: { $0.id == d.id }) {
            let was = base?.first { $0.id == d.id }
            if was == d { continue } // removed or merged here, unchanged there
            if let i = out.firstIndex(where: { $0.matches(d.name) }) { out[i] = out[i].taking(d, since: was) }
            else { out.append(d) }
        }
        // Merged into another page on the other device. A page simply missing there stays: a damaged file reads short.
        for p in mine where !onDisk.contains(where: { $0.id == p.id }) {
            guard let was = base?.first(where: { $0.id == p.id }),
                  let into = onDisk.first(where: { $0.matches(p.name) }),
                  let i = out.firstIndex(where: { $0.id == into.id }) else { continue }
            if p != was { out[i] = out[i].taking(p, since: was) }
            out.removeAll { $0.id == p.id }
        }
        return out
    }

    nonisolated static func decodePages(_ data: Data) -> [ProjectStatus]? {
        (try? decoder.decode([Lossy<ProjectStatus>].self, from: data))?.compactMap(\.value)
    }

    func project(named name: String) -> ProjectStatus? {
        projects.first { $0.matches(name) }
    }

    /// Saves one page. Every change marks the page as changed now, so a folder switch or another device keeps it.
    func saveProject(_ page: ProjectStatus, touch: Bool = true) {
        // Each date, owner and wording that changes is remembered (0.18).
        var p = ItemHistory.recorded(page, since: projects.first { $0.id == page.id })
        if touch { p.updatedAt = max(Date(), p.updatedAt) }
        deletedProjectIDs.remove(p.id)
        if let i = projects.firstIndex(where: { $0.id == p.id }) { projects[i] = p } else { projects.append(p) }
        writeProjects()
    }

    // MARK: Undo for page changes (0.8.2)

    /// A change to several pages: how they were before and after it. `after` nil: a rebuild, undone as a whole.
    struct PagesChange {
        let id = UUID()
        let label: String
        let before: [ProjectStatus]
        let after: [ProjectStatus]?
    }

    /// The last merge, delete, confirm-all or rebuild.
    @Published private(set) var pagesUndo: PagesChange?
    /// Changes already taken back, so the same one in Recent changes does nothing.
    private var undonePages: Set<UUID> = []

    private func recordPages(_ label: String, before: [ProjectStatus], after: [ProjectStatus]?) {
        let c = PagesChange(label: label, before: before, after: after)
        pagesUndo = c
        UndoCenter.shared.record(label) { [weak self] in self?.undoPages(c) }
    }

    /// Takes back one change to the pages and leaves everything that came after it (0.9.5).
    func undoPages(_ change: PagesChange? = nil) {
        guard let u = change ?? pagesUndo, undonePages.insert(u.id).inserted else { return }
        let now = projects
        var target: [ProjectStatus]
        if let after = u.after {
            target = Self.pagesPutBack(before: u.before, after: after, now: now)
        } else {
            // Undoing a rebuild swaps the whole set: the rebuilt pages are kept in a file first.
            keepPagesAside("projects-before-undo")
            target = u.before
        }
        for i in target.indices where !now.contains(target[i]) { target[i].updatedAt = max(Date(), target[i].updatedAt) }
        // Names brought back by Undo count as projects again.
        let names = Set(UserDefaults.standard.stringArray(forKey: Self.notProjectsKey) ?? []).subtracting(target.map { MeetingLibrary.key($0.name) })
        UserDefaults.standard.set(Array(names), forKey: Self.notProjectsKey)
        let ids = Set(target.map(\.id))
        deletedProjectIDs = deletedProjectIDs.union(now.map(\.id)).subtracting(ids)
        projects = target
        if pagesUndo?.id == u.id { pagesUndo = nil }
        writeProjects()
    }

    /// The pages now, with one earlier change taken out: its own effect goes, whatever changed since stays.
    nonisolated static func pagesPutBack(before: [ProjectStatus], after: [ProjectStatus], now: [ProjectStatus]) -> [ProjectStatus] {
        var out: [ProjectStatus] = []
        for n in now {
            let b = before.first { $0.id == n.id }, a = after.first { $0.id == n.id }
            if let b, let a {
                out.append(b.sameContent(as: a) ? n : n.takingOut(from: b, to: a))
            } else if let b {
                out.append(ProjectStatus.merge(mine: SyncMerge.asStored(b), theirs: SyncMerge.asStored(n), base: nil)) // removed, then made again
            } else if let a, n.sameContent(as: a) {
                continue // the change made it
            } else {
                out.append(n) // came later
            }
        }
        return out + before.filter { b in !now.contains { $0.id == b.id } && !after.contains { $0.id == b.id } }
    }

    /// Saves a change the user made to one page and records how to take it back without touching later changes.
    func changeProject(_ label: String, from before: ProjectStatus, to changed: ProjectStatus) {
        // With its history, so Undo takes the same thing out (0.18).
        let after = ItemHistory.recorded(changed, since: before)
        saveProject(after)
        UndoCenter.shared.record(label) { [weak self] in
            guard let self, let now = self.projects.first(where: { $0.id == before.id }) else { return }
            self.saveProject(now.takingOut(from: before, to: after))
        }
    }

    /// Several waiting changes on one page confirmed at once. `lines`: the ones the user was looking at, so one that
    /// arrived meanwhile isn't confirmed unseen (0.9.8). A line can stand for the same point from several meetings (0.9.9).
    func confirmLines(_ page: ProjectStatus, _ lines: [ChangeLines.Line]) {
        guard !lines.isEmpty else { return }
        let s = lines.reduce(page) { StatusBook.confirm($1, in: $0) }
        let before = projects
        recordPages("Confirmed \(lines.count) \(lines.count == 1 ? "change" : "changes") on \(page.name)", before: before,
                    after: before.map { $0.id == s.id ? s : $0 })
        saveProject(s)
        judged(kept: lines.count)
    }

    /// Puts risks on the project they belong to, as one change with one Undo (0.10).
    func moveRisks(_ ids: [UUID], from: String, to: String) {
        guard let a = project(named: from), let b = project(named: to), a.id != b.id else { return }
        let moved = StatusBook.move(Set(ids), from: a, to: b, at: Date())
        guard moved.from != a else { return }
        let before = projects
        recordPages("Moved a risk to \(b.name)", before: before,
                    after: before.map { $0.id == a.id ? moved.from : $0.id == b.id ? moved.to : $0 })
        // Where it goes is saved first, so it's never on neither page.
        saveProject(moved.to)
        saveProject(moved.from)
        Platform.announce("Moved to \(b.name)")
    }

    /// Writes the pages as they are now to a file of their own.
    @discardableResult
    private func keepPagesAside(_ name: String) -> URL {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyyMMdd-HHmmss"
        let copy = directory.appendingPathComponent("\(name)-\(f.string(from: Date())).json")
        if let data = try? Self.encoder.encode(projects) { try? data.write(to: copy, options: .atomic) }
        return copy
    }

    /// Copies projects.json aside, then clears every page (Rebuild, 0.8.2). Returns the copy, for Undo.
    @discardableResult
    func resetProjects() -> URL? {
        recordPages("Rebuilt projects from scratch", before: projects, after: nil)
        let copy = keepPagesAside("projects-before-rebuild")
        deletedProjectIDs.formUnion(projects.map(\.id))
        projects = []
        writeProjects()
        return FileManager.default.fileExists(atPath: copy.path) ? copy : nil
    }

    /// Puts back pages saved by resetProjects or kept before a change (Undo).
    func restoreProjects(from url: URL) {
        guard let data = try? Data(contentsOf: url),
              let pages = try? Self.decoder.decode([ProjectStatus].self, from: data) else { return }
        deletedProjectIDs = []
        projects = []
        for var p in pages { p.updatedAt = Date(); projects.append(p) }
        writeProjects()
    }

    /// Removes a status page the user doesn't want (a tool or topic listed as a project before 0.8.2). Its meetings
    /// stay; a later summary naming it again would start a new page.
    func deleteProject(_ name: String, remember: Bool = true) {
        guard let p = project(named: name) else { return }
        if remember {
            recordPages("Deleted the \(p.name) page", before: projects, after: projects.filter { $0.id != p.id })
            // A page the user deletes isn't a project: it leaves Home's list too (this device; Undo brings it back).
            var names = Set(UserDefaults.standard.stringArray(forKey: Self.notProjectsKey) ?? [])
            names.insert(MeetingLibrary.key(p.name))
            UserDefaults.standard.set(Array(names), forKey: Self.notProjectsKey)
        }
        projects.removeAll { $0.id == p.id }
        deletedProjectIDs.insert(p.id)
        writeProjects()
    }

    /// After summaries are rewritten: pages no meeting names any more and with nothing confirmed were made from a tool
    /// or topic listed as a project; they go (0.8.2). Returns how many.
    @discardableResult
    func removeOrphanPages() -> Int {
        let named = Set(keptMeetings.flatMap { MeetingLibrary.projects(of: $0) }.map(MeetingLibrary.key))
        let orphans = projects.filter { p in
            !([p.name] + p.aliases).contains { named.contains(MeetingLibrary.key($0)) } && !p.items.contains(where: \.confirmed)
        }
        if !orphans.isEmpty {
            let gone = Set(orphans.map(\.id))
            recordPages(orphans.count == 1 ? "Removed 1 page no meeting names" : "Removed \(orphans.count) pages no meeting names",
                        before: projects, after: projects.filter { !gone.contains($0.id) })
        }
        for p in orphans { deleteProject(p.name, remember: false) }
        return orphans.count
    }

    /// Folds one project's page into another: the other name becomes an alias, lines and meetings join. From 0.8.
    func mergeProject(_ from: String, into to: String) {
        guard var target = project(named: to), let source = project(named: from), source.id != target.id else { return }
        let before = projects
        target.aliases = Array(Set(target.aliases + [source.name] + source.aliases)).sorted()
        target.items += source.items.filter { it in !target.items.contains { ProjectStatus.key($0.text) == ProjectStatus.key(it.text) } }
        target.proposals += source.proposals
        target.gaps = Array((target.gaps + source.gaps).prefix(3))
        target.meetingIDs = Array(Set(target.meetingIDs + source.meetingIDs))
        target.needs = ProjectStatus.joined(target.needs, source.needs)
        if (target.lead ?? "").isEmpty, let l = source.lead, !l.isEmpty { target.lead = l }
        // The user's own words and choices come along (0.9.2, 0.9.3), and a status they set is never replaced.
        target.position += source.position.filter { n in !target.position.contains { $0.id == n.id } }
        target.gapStates += source.gapStates.filter { g in !target.gapStates.contains { $0.key == g.key } }
        // A risk moved between the two is back on one page; one moved to a third stays moved.
        target.movedAway = (target.movedAway + source.movedAway).filter { m in !target.items.contains { $0.id == m.id } }
        if source.updatedAt > target.updatedAt, target.levelSetByUser != true {
            target.level = source.level; target.note = source.note; target.updatedAt = source.updatedAt
            if source.levelSetByUser == true { target.levelSetByUser = true; target.levelReason = source.levelReason }
        }
        recordPages("Merged \(source.name) into \(target.name)", before: before,
                    after: before.filter { $0.id != source.id }.map { $0.id == target.id ? target : $0 })
        projects.removeAll { $0.id == source.id }
        saveProject(target)
    }

    /// A project the user named (0.13). `heardAs`: what meetings call it, kept so they land here.
    func addProject(_ name: String, heardAs: String? = nil) {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard projectsLoaded, !n.isEmpty, project(named: n) == nil else { return }
        var p = ProjectStatus(name: n, updatedAt: Date())
        if let h = heardAs, !p.matches(h) { p.aliases = [h] }
        saveProject(p)
        UndoCenter.shared.record("Added \(n)") { [weak self] in
            // What meetings have added to it since goes too: it was only asked for by this tap.
            guard let self, let now = self.project(named: n) else { return }
            self.deleteProject(now.name, remember: false)
        }
    }

    /// A name the AI heard is another project's (0.13).
    func addName(_ heard: String, to name: String) {
        guard let p = project(named: name), project(named: heard) == nil else { return }
        var after = p
        after.aliases.append(heard)
        changeProject("\(heard) is part of \(p.name)", from: p, to: after)
    }

    /// A name the AI heard isn't a project (0.13; this device, as when a page is deleted).
    func notAProject(_ heard: String) {
        func set(_ on: Bool) {
            var names = Set(UserDefaults.standard.stringArray(forKey: Self.notProjectsKey) ?? [])
            if on { names.insert(MeetingLibrary.key(heard)) } else { names.remove(MeetingLibrary.key(heard)) }
            UserDefaults.standard.set(Array(names), forKey: Self.notProjectsKey)
            objectWillChange.send()
            Self.publishAliases(projects)
        }
        set(true)
        UndoCenter.shared.record("\(heard) isn't a project") { set(false) }
    }

    /// Names meetings use that aren't one of the user's projects or areas yet, most heard first.
    var newProjectNames: [(name: String, meetings: Int)] { once("newProjectNames") { workOutNewNames() } }
    private func workOutNewNames() -> [(name: String, meetings: Int)] {
        var out: [String: (name: String, meetings: Int)] = [:]
        for m in keptMeetings {
            for n in MeetingLibrary.projects(of: m) where project(named: n) == nil && knowHow.area(named: n) == nil {
                let k = MeetingLibrary.key(n)
                out[k] = (out[k]?.name ?? n, (out[k]?.meetings ?? 0) + 1)
            }
        }
        return out.values.sorted { $0.meetings != $1.meetings ? $0.meetings > $1.meetings : $0.name < $1.name }
    }

    /// Whether a name can be given to a project: not empty, and not another project's.
    func canRename(_ name: String, to new: String) -> Bool {
        let n = new.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let p = project(named: name), !n.isEmpty, n != p.name else { return false }
        return project(named: n).map { $0.id == p.id } ?? true
    }

    /// Gives a project another name (0.13). The old one is kept, so earlier meetings, actions and Jira still find it, and later
    /// meetings that use it land here. Who covers it and notes on it follow. One Undo.
    func renameProject(_ name: String, to new: String) {
        guard projectsLoaded, canRename(name, to: new), let was = project(named: name) else { return }
        let n = new.trimmingCharacters(in: .whitespacesAndNewlines)
        let before = projects
        let now = StatusBook.renamed(was, to: n)
        let change = PagesChange(label: "Renamed \(was.name) to \(n)", before: before, after: before.map { $0.id == was.id ? now : $0 })
        let old = ([was.name] + was.aliases).map(ProjectStatus.key)
        let covers = knowHow.covers, notes = knowHow.notes
        if now.id != was.id { deletedProjectIDs.insert(was.id) }
        deletedProjectIDs.remove(now.id)
        projects = change.after ?? before
        writeProjects()
        changeKnowHow { k in
            for i in k.covers.indices { if let p = k.covers[i].project, old.contains(ProjectStatus.key(p)) { k.covers[i].project = n } }
            for i in k.notes.indices where k.notes[i].scope == .project { if let a = k.notes[i].about, old.contains(ProjectStatus.key(a)) { k.notes[i].about = n } }
        }
        UndoCenter.shared.record(change.label) { [weak self] in
            self?.undoPages(change)
            self?.changeKnowHow { k in
                for c in covers where c.project.map({ old.contains(ProjectStatus.key($0)) }) == true {
                    var moved = c
                    moved.project = n
                    if let i = k.covers.firstIndex(of: moved) { k.covers[i] = c }
                }
                for q in notes { if let i = k.notes.firstIndex(where: { $0.id == q.id }), k.notes[i].about == n, q.about != n { k.notes[i].about = q.about } }
            }
        }
        Platform.announce(change.label)
    }

    /// A team listed as a project gives its work to the products it's for, as that functional area (0.13). One Undo for the pages,
    /// the actions and the area.
    func moveTeam(_ name: String, lines: [TeamMove.Line], main: String, area: String) {
        guard projectsLoaded, let team = project(named: name) else { return }
        let before = projects
        let after = TeamMove.pages(before, moving: team, lines: lines, main: main, area: area, now: Date())
        guard after != before else { return }
        let change = PagesChange(label: "Moved \(team.name) into \(main)", before: before, after: after)
        UndoCenter.shared.together(change.label) {
            addArea(area)
            deletedProjectIDs.formUnion(before.map(\.id).filter { id in !after.contains { $0.id == id } })
            deletedProjectIDs.subtract(after.map(\.id))
            projects = after
            writeProjects()
            UndoCenter.shared.record(change.label) { [weak self] in self?.undoPages(change) }
            for l in lines {
                guard let m = l.meetingID else { continue }
                let to: String
                if case .project(let p) = l.goal { to = p } else { to = area }
                updateAction(meetingID: m, actionID: l.id, label: "Moved to \(to)") { a in
                    a.project = to
                    if a.area == nil { a.area = area }
                }
            }
        }
        Platform.announce(change.label)
    }

    /// Writes the pages, first taking in any page another device saved more recently (iCloud brings the whole file,
    /// so writing only what this device holds would drop the other device's changes). Data review, 0.8.1.
    @discardableResult
    private func writeProjects() -> Bool {
        guard projectsLoaded else { return false }
        switch onDisk("projects", projectsURL) {
        case .same, .missing: break
        case .unreadable: return notSaved("projects", projectsURL)
        case .changed(let data):
            guard case .pages(let list) = Self.readPages(data, at: projectsURL, keepCopyIfDamaged: true) else {
                return notSaved("projects", projectsURL)
            }
            projects = Self.mergedPages(mine: SyncMerge.asStored(projects), onDisk: list.filter { !deletedProjectIDs.contains($0.id) },
                                        base: seen["projects"].flatMap(Self.decodePages))
        }
        return writeShared(projects, "projects", projectsURL)
    }

    /// Adds people; a pasted role replaces the old one for the same name.
    func importPeople(_ list: [Person]) {
        setPeople(list + people)
    }

    /// Adds pasted terms. A pasted meaning replaces an existing one for the same term.
    func importTerms(_ terms: [GlossaryTerm]) {
        guard !terms.isEmpty else { return }
        setGlossary(Glossary.merged(terms, adding: glossary))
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
        var parts = [m.title, m.summary ?? ""]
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

import Foundation

// One big tidy-up, done outside the app (0.63.2, asked for 2026-12-30): everything is exported once, sorted, and what changed is brought back. The file that comes back has how
// things were at the export and how they should be, so only differences are applied and anything done since stays. A full copy is kept first. To be taken out again when it's done.

struct CleanupFile: Codable, Equatable {
    /// A meeting without its transcript, briefs, photos, voices or files.
    struct Slim: Codable, Equatable {
        var id: UUID
        var title: String
        var startedAt: Date
        var project: String?
        var cameFrom: String?
        var given: String?
        var attendees: [String]?
        var summary: String?
        var record: MeetingRecord?
        var actions: [ActionItem]?
        var notes: [String]?

        init(_ m: Meeting) {
            id = m.id; title = m.title; startedAt = m.startedAt; project = m.project; cameFrom = m.isOwn ? "own action" : m.cameFrom; given = m.given?.kind.rawValue
            attendees = m.attendees?.map(PersonName.clean); summary = m.summary; record = m.record; actions = m.actions
            let n = m.laps.flatMap { $0.notes ?? [] }
            notes = n.isEmpty ? nil : n
        }
    }
    struct Ticket: Codable, Equatable { var key: String; var type: String; var summary: String; var status: String; var assignee: String?; var sprint: String?; var parent: String?; var targetEnd: Date? }

    var version = 1
    var id = UUID()
    var madeAt = Date()
    var me = ""
    var pages: [ProjectStatus]
    var meetings: [Slim]
    var people: [Person]
    /// Without addresses.
    var know: KnowHow
    var jira: [Ticket]? = nil
    var glossary: [GlossaryTerm]? = nil
}

/// What comes back.
struct CleanupChanges: Codable {
    /// In plain words, shown before anything is applied.
    var note: String?
    var base: CleanupFile
    var clean: CleanupFile
    /// Names that were joined, the old one first, so a photo saved under the old one goes along (0.63.3).
    var names: [Joined]? = nil
    struct Joined: Codable, Equatable { var from: String; var to: String }
}

enum Cleanup {
    /// No email address leaves the app, wherever one was written.
    static func noAddresses(_ json: Data) -> Data {
        let s = String(decoding: json, as: UTF8.self)
        return Data(s.replacingOccurrences(of: #"[A-Za-z0-9._%+-]+@[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+"#, with: "(address)", options: .regularExpression).utf8)
    }

    struct Count: Identifiable, Equatable { var id: String { name }; var name: String; var was: Int; var now: Int }

    /// Open lines on each page, and open actions, before and after.
    static func counts(_ c: CleanupChanges) -> [Count] {
        func open(_ f: CleanupFile, _ id: String) -> Int { f.pages.first { $0.id == id }?.items.filter { !$0.closed && $0.kind != .decision }.count ?? 0 }
        func actions(_ f: CleanupFile) -> Int { f.meetings.flatMap { $0.actions ?? [] }.filter { !$0.done && !$0.isDismissed && !$0.isMaybe }.count }
        func ideas(_ f: CleanupFile) -> Int { f.meetings.flatMap { $0.actions ?? [] }.filter { !$0.done && !$0.isDismissed && $0.isMaybe }.count }
        var out: [Count] = []
        for p in c.base.pages + c.clean.pages.filter({ n in !c.base.pages.contains { $0.id == n.id } }) {
            let a = Count(name: p.name, was: open(c.base, p.id), now: open(c.clean, p.id))
            if a.was != a.now { out.append(a) }
        }
        out.sort { $0.was != $1.was ? $0.was > $1.was : $0.name < $1.name }
        out.append(Count(name: "Open actions", was: actions(c.base), now: actions(c.clean)))
        out.append(Count(name: "Ideas nobody took on", was: ideas(c.base), now: ideas(c.clean)))
        out.append(Count(name: "People", was: c.base.people.count, now: c.clean.people.count))
        out.append(Count(name: "Email addresses added", was: 0, now: c.clean.know.contacts.filter { n in !c.base.know.contacts.contains { $0.id == n.id } }.count))
        return out.filter { $0.was != $0.now }
    }

    /// The pages after the changes. Each line on its own: one that changed since the export keeps what it is now where both changed it.
    static func pages(_ now: [ProjectStatus], base: [ProjectStatus], clean: [ProjectStatus], at time: Date) -> [ProjectStatus] {
        var out: [ProjectStatus] = []
        for n in now {
            let b = base.first { $0.id == n.id }
            guard var c = clean.first(where: { $0.id == n.id }) else {
                // Taken out by the cleanup, unless something was added to it since.
                if let b, n.sameContent(as: b) { continue }
                out.append(n); continue
            }
            guard let b, !c.sameContent(as: b) else { out.append(n); continue }
            c.updatedAt = b.updatedAt
            var merged = ProjectStatus.merge(mine: SyncMerge.asStored(c), theirs: SyncMerge.asStored(n), base: SyncMerge.asStored(b))
            merged.updatedAt = max(time, n.updatedAt)
            out.append(merged)
        }
        for c in clean where !base.contains(where: { $0.id == c.id }) && !now.contains(where: { $0.id == c.id }) { out.append(c) }
        return out
    }

    /// Addresses to add or put under the right name (0.63.3). An export has none, so what comes back only adds; one the user typed keeps its name.
    static func contacts(_ now: [Contact], base: [Contact], clean: [Contact]) -> [Contact] {
        let was = Dictionary(base.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a }), want = Dictionary(clean.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var out: [Contact] = []
        for c in now {
            guard let w = want[c.id] else {
                if was[c.id] == nil || was[c.id] != c { out.append(c) }
                continue
            }
            out.append(was[c.id] == nil && c.byUser ? c : was[c.id] == nil || was[c.id] == c ? w : c)
        }
        for c in clean where was[c.id] == nil && !now.contains(where: { $0.id == c.id }) { out.append(c) }
        return out
    }

    /// One meeting's title, project, record and actions. Nil: nothing to change.
    static func meeting(_ m: Meeting, base: CleanupFile.Slim, clean: CleanupFile.Slim) -> Meeting? {
        guard base != clean else { return nil }
        var out = m
        if m.title == base.title { out.title = clean.title }
        if m.project == base.project { out.project = clean.project }
        if m.record == base.record { out.record = clean.record }
        if base.actions != clean.actions {
            let mine = clean.actions ?? [], theirs = SyncMerge.asStored(m.actions ?? []), was = base.actions ?? []
            // Changed since the export: what's in the app stays.
            let list = SyncMerge.list(mine, theirs, was, preferMine: true, key: { $0.id }, both: { c, n, b in SyncMerge.pick(c, n, b, preferMine: false) { $0 } })
            out.actions = list.isEmpty ? m.actions.map { _ in [] } : list
        }
        return out == m ? nil : out
    }
}

@MainActor
extension MeetingStore {
    /// Everything the cleanup needs, as it is now. `full` keeps addresses, for the safety copy on this device.
    func cleanupFile(full: Bool = false) -> CleanupFile {
        var know = knowHow
        if !full { know.contacts = [] }
        return CleanupFile(me: AppSettings.userName, pages: projects.map(SyncMerge.asStored), meetings: keptMeetings.map { SyncMerge.asStored(CleanupFile.Slim($0)) }, people: people, know: SyncMerge.asStored(know),
                           jira: full ? nil : jira.items.map { .init(key: $0.key, type: $0.type, summary: $0.summary, status: $0.status, assignee: $0.assignee, sprint: $0.sprint, parent: $0.parent, targetEnd: $0.targetEnd) },
                           glossary: full ? nil : glossary)
    }

    private static var cleanupFolder: URL {
        let u = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Cleanup")
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }
    private static var undoURL: URL { cleanupFolder.appendingPathComponent("put-back.json") }

    /// The file to share. Written fresh each time.
    func exportCleanup() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Jonas export.json")
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        try Cleanup.noAddresses(try e.encode(cleanupFile())).write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        return url
    }

    func readCleanup(_ data: Data) throws -> CleanupChanges {
        let c = try Self.decoder.decode(CleanupChanges.self, from: data)
        guard c.base.version == 1, c.clean.version == 1, !c.base.meetings.isEmpty || !c.base.pages.isEmpty else { throw CocoaError(.fileReadCorruptFile) }
        return c
    }

    var canPutCleanupBack: Bool { FileManager.default.fileExists(atPath: Self.undoURL.path) }

    /// Applies it. How everything was before and after is kept first, so it can all be put back, even after the app was closed.
    func applyCleanup(_ c: CleanupChanges) throws {
        let before = cleanupFile(full: true)
        // Only photos that will move are moved back.
        let back = (c.names ?? []).filter { PersonPhotos.shared.has($0.from) && !PersonPhotos.shared.has($0.to) }.map { CleanupChanges.Joined(from: $0.to, to: $0.from) }
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        // Nothing is touched before the copy is safely written.
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyyMMdd-HHmmss"
        try e.encode(before).write(to: Self.cleanupFolder.appendingPathComponent("before-\(f.string(from: Date())).json"), options: .atomic)
        // Written before the changes too: a stop half way can still be put back.
        try e.encode(CleanupChanges(note: nil, base: c.clean, clean: before, names: back)).write(to: Self.undoURL, options: .atomic)
        putCleanup(c)
        try? e.encode(CleanupChanges(note: nil, base: cleanupFile(full: true), clean: before, names: back)).write(to: Self.undoURL, options: .atomic)
    }

    func putCleanupBack() throws {
        let c = try Self.decoder.decode(CleanupChanges.self, from: Data(contentsOf: Self.undoURL))
        putCleanup(c)
        try? FileManager.default.removeItem(at: Self.undoURL)
    }

    private func putCleanup(_ c: CleanupChanges) {
        let now = Date()
        let target = Cleanup.pages(projects, base: c.base.pages, clean: c.clean.pages, at: now)
        if target != projects {
            let ids = Set(target.map(\.id))
            deletedProjectIDs = deletedProjectIDs.union(projects.map(\.id)).subtracting(ids)
            projects = target
            writeProjects()
        }
        let base = Dictionary(c.base.meetings.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        for s in c.clean.meetings {
            guard let b = base[s.id], let m = meeting(s.id), let new = Cleanup.meeting(m, base: b, clean: s) else { continue }
            save(new)
        }
        if c.base.people != c.clean.people {
            setPeople(SyncMerge.list(c.clean.people, people, c.base.people, preferMine: true, key: { $0.id }, both: { m, t, b in SyncMerge.pick(m, t, b, preferMine: false) { $0 } }))
        }
        if c.base.know != c.clean.know {
            changeKnowHow { k in
                var mine = c.clean.know, was = c.base.know
                let addresses = Cleanup.contacts(k.contacts, base: c.base.know.contacts, clean: c.clean.know.contacts)
                mine.contacts = addresses; was.contacts = addresses; k.contacts = addresses
                mine.updatedAt = now
                k = KnowHow.merge(mine: mine, theirs: k, base: was)
            }
        }
        for n in c.names ?? [] { PersonPhotos.shared.rename(n.from, to: n.to) }
        DueReminders.refresh(keptMeetings)
        objectWillChange.send()
    }
}

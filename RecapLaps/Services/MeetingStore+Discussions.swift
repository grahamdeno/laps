import Foundation

/// What was asked, and the files both devices share.
@MainActor
extension MeetingStore {
    // MARK: Discussions (0.8.5)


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
        let kept = Set((Array(ask) + Array(chats)).map(\.id))
        for d in list where !kept.contains(d.id) { TalkFiles.left(d) }
        discussions = (Array(ask) + Array(chats)).sorted { $0.updatedAt > $1.updatedAt }
        writeDiscussions()
    }

    func deleteDiscussion(_ id: UUID) {
        guard let d = discussions.first(where: { $0.id == id }) else { return }
        discussions.removeAll { $0.id == id }
        TalkFiles.left(d)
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
    enum Disk {
        case same, missing, changed(Data)
        /// There, or on its way from iCloud, but it can't be read now: never written over.
        case unreadable
    }

    func onDisk(_ name: String, _ url: URL) -> Disk {
        let fm = FileManager.default
        guard fm.fileExists(atPath: url.path) else {
            return fm.fileExists(atPath: directory.appendingPathComponent(".\(url.lastPathComponent).icloud").path) ? .unreadable : .missing
        }
        guard let data = try? Data(contentsOf: url) else { return .unreadable }
        return data == seen[name] ? .same : .changed(data)
    }

    /// Marks a file whose latest changes are only in memory, and asks iCloud for it.
    func notSaved(_ name: String, _ url: URL) -> Bool {
        unsaved.insert(name)
        try? FileManager.default.startDownloadingUbiquitousItem(at: url)
        return false
    }

    /// Keeps a copy of a file that can't be understood before it's replaced. False when the copy couldn't be made.
    func keptDamaged(_ name: String, _ data: Data) -> Bool {
        let copy = directory.appendingPathComponent("\(name)-damaged-\(Self.contentHash(data)).json")
        return FileManager.default.fileExists(atPath: copy.path) || (try? data.write(to: copy, options: .atomic)) != nil
    }

    /// Writes a shared file and remembers what it now holds. False when it couldn't be written.
    @discardableResult
    func writeShared<T: Encodable>(_ value: T, _ name: String, _ url: URL) -> Bool {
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
    func writeDiscussions() -> Bool {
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
}

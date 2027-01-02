import Foundation

/// How the team works, maps, what was learned, what was made, triage and jobs: one file each, read, merged and written the same way.
@MainActor
extension MeetingStore {
    // MARK: How the team works (0.10)

    func loadKnowHow() {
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
    func writeKnowHow() -> Bool {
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
    func forgetInKnowHow(_ id: UUID) {
        changeKnowHow { k in
            k.notes.removeAll { $0.scope == .action && $0.meetingID == id }
            for i in k.notes.indices {
                k.notes[i].differs.removeAll { $0.meetingID == id }
                if k.notes[i].meetingID == id { k.notes[i].meetingID = nil }
            }
        }
    }

    // MARK: Maps (0.15)

    func loadMaps() {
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
    func writeMaps() -> Bool {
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

    func loadLearned() {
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
    func writeLearned() -> Bool {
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

    func loadMade() {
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
    func writeMade() -> Bool {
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

    func loadTriage() {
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
    func writeTriage() -> Bool {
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

    // MARK: Threads (0.70)

    func loadThreads() {
        let there = FileManager.default.fileExists(atPath: threadsURL.path)
            || FileManager.default.fileExists(atPath: directory.appendingPathComponent(".threads.json.icloud").path)
        guard let data = try? Data(contentsOf: threadsURL), let k = try? Self.decoder.decode(ThreadBook.self, from: data) else {
            threadsReadable = !there
            return
        }
        var now = k
        if unsaved.contains("threads") {
            now = ThreadBook.merge(mine: SyncMerge.asStored(threads), theirs: k,
                                base: seen["threads"].flatMap { try? Self.decoder.decode(ThreadBook.self, from: $0) })
        }
        threadsReadable = true
        seen["threads"] = data
        let (merged, read) = SyncConflicts.fold(SyncConflicts.waiting(threadsURL), into: now,
                                                decode: { try? Self.decoder.decode(ThreadBook.self, from: $0) },
                                                merge: { ThreadBook.merge(mine: $0, theirs: $1, base: nil) })
        threads = merged
        if merged == k { unsaved.remove("threads"); SyncConflicts.settle(read) }
        else if writeThreads() { SyncConflicts.settle(read) }
    }

    @discardableResult
    func writeThreads() -> Bool {
        let placeholder = FileManager.default.fileExists(atPath: directory.appendingPathComponent(".threads.json.icloud").path)
        guard threadsReadable, !placeholder else { return notSaved("threads", threadsURL) }
        switch onDisk("threads", threadsURL) {
        case .same, .missing: break
        case .unreadable:
            threadsReadable = false
            return notSaved("threads", threadsURL)
        case .changed(let disk):
            guard let theirs = try? Self.decoder.decode(ThreadBook.self, from: disk) else {
                threadsReadable = false
                return notSaved("threads", threadsURL)
            }
            threads = ThreadBook.merge(mine: SyncMerge.asStored(threads), theirs: theirs,
                                    base: seen["threads"].flatMap { try? Self.decoder.decode(ThreadBook.self, from: $0) })
        }
        return writeShared(threads, "threads", threadsURL)
    }

    func changeThreads(_ change: (inout ThreadBook) -> Void) {
        var b = threads
        change(&b)
        guard b != threads else { return }
        b.updatedAt = Date()
        threads = b
        writeThreads()
    }

    /// The same, as something the user can undo.
    func changeThreads(_ label: String, _ change: (inout ThreadBook) -> Void) {
        let before = threads
        changeThreads(change)
        let after = threads
        guard after != before else { return }
        UndoCenter.shared.record(label) { [weak self] in
            guard let self else { return }
            // A reload rounds dates to whole seconds, so everything is compared as it's stored.
            let now = SyncMerge.asStored(self.threads)
            self.changeThreads { $0 = now.takingOut(from: SyncMerge.asStored(before), to: SyncMerge.asStored(after)) }
        }
    }

    // MARK: Jobs and new features (0.22)

    func loadWork() {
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
        shareName()
        shareAnswers()
    }

    @discardableResult
    func writeWork() -> Bool {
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
}

import Foundation

/// The glossary, people and project pages, and taking a change to a page back.
@MainActor
extension MeetingStore {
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
            var other = Set([name.lowercased()])
            let also = (p.also ?? []).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty && other.insert($0.lowercased()).inserted }
            let called = p.called?.trimmingCharacters(in: .whitespacesAndNewlines)
            return Person(name: name, role: p.role.trimmingCharacters(in: .whitespacesAndNewlines), also: also.isEmpty ? nil : also, called: called?.isEmpty == false ? called : nil)
        }
        if let data = try? Self.encoder.encode(people) {
            UndoJournal.shared.willWrite(peopleURL, data)
            try? data.write(to: peopleURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            wroteFile(peopleURL, data)
        }
        PersonPhotos.shared.refresh(people)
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


    func recordPages(_ label: String, before: [ProjectStatus], after: [ProjectStatus]?) {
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
    private static func lineWords(_ k: ProjectStatus.Kind?) -> String {
        switch k { case .milestone: return "a milestone"; case .ask: return "an ask"; case .decision: return "a decision"; default: return "a risk" }
    }

    /// A question that belongs to another project (0.43). It takes its answer along, and the page it leaves doesn't ask it again.
    func moveQuestion(_ text: String, from: String, to: String) {
        makeTeamPage(to)
        guard var a = project(named: from), var b = project(named: to), a.id != b.id, a.gaps.contains(text) else { return }
        let key = MeetingLibrary.key(text), before = projects, state = a.gapState(text)
        a.gaps.removeAll { $0 == text }
        a.gapStates.removeAll { $0.key == key }
        a.gapStates.append(.init(key: key, text: text, state: .notNeeded, answer: nil, at: Date()))
        if !b.gaps.contains(where: { MeetingLibrary.key($0) == key }) { b.gaps.append(text) }
        b.gapStates.removeAll { $0.key == key }
        if let state { b.gapStates.append(state) }
        recordPages("Moved a question to \(b.name)", before: before, after: before.map { $0.id == a.id ? a : $0.id == b.id ? b : $0 })
        saveProject(b)
        saveProject(a)
        Platform.announce("Moved to \(b.name)")
    }

    func moveRisks(_ ids: [UUID], from: String, to: String) {
        makeTeamPage(to)
        guard let a = project(named: from), let b = project(named: to), a.id != b.id else { return }
        let moved = StatusBook.move(Set(ids), from: a, to: b, at: Date())
        guard moved.from != a else { return }
        let before = projects
        recordPages("Moved \(Self.lineWords(a.items.first { ids.contains($0.id) }?.kind)) to \(b.name)", before: before,
                    after: before.map { $0.id == a.id ? moved.from : $0.id == b.id ? moved.to : $0 })
        // Where it goes is saved first, so it's never on neither page.
        saveProject(moved.to)
        saveProject(moved.from)
        Platform.announce("Moved to \(b.name)")
    }

    /// Writes the pages as they are now to a file of their own.
    @discardableResult
    func keepPagesAside(_ name: String) -> URL {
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
    func workOutNewNames() -> [(name: String, meetings: Int)] {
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
    func writeProjects() -> Bool {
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

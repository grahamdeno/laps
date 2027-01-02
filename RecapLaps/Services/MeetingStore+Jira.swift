import Foundation

/// The user’s Jira, from their export, and the changes made to it here.
@MainActor
extension MeetingStore {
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
                // Answers worked out since, and meetings looked at, are no change of the user's (0.45).
                x.fixes = []
                x.heardFrom = []
                return x
            }
            guard content(self.jira) == content(after) else {
                Platform.announce("Can't undo that: your Jira has changed since.")
                return
            }
            var back = before
            back.nextNew = max(before.nextNew, self.jira.nextNew) // a NEW-n is never used twice
            back.updatedAt = Date()
            back.heardFrom = self.jira.heardFrom
            // Only what this change did to an answer goes back; one worked out since stays.
            back.fixes = self.jira.fixes.compactMap { f in
                let was = before.fixes.first { $0.id == f.id }, then = after.fixes.first { $0.id == f.id }
                guard was != then, let then, then.state == f.state, then.basis == f.basis else { return f }
                return was
            }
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
    func writeJira() -> Bool {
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
        // The dates that follow their tickets move with it, so one Undo takes all of it back (0.70).
        UndoCenter.shared.together("Imported \(source)") {
            let proposed = jira.items.filter(\.proposed)
            changeJira("Imported \(source)") { diff = $0.take(items, source: source) }
            followJira(items, landed: diff.landed, proposed: proposed, now: jira.importedAt ?? Date())
        }
        handedInJira()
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
            case "Sprint": from = item.sprint ?? ""
            case JiraBook.targetEnd: from = JiraBook.dayText(item.targetEnd)
            case JiraBook.targetStart: from = JiraBook.dayText(item.targetStart)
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
    /// `only`: one ticket's, when just those went (0.83).
    func markJiraSent(_ now: Date, only: Set<UUID>? = nil) {
        guard jiraChangeable else { return }
        for i in jira.changes.indices where jira.changes[i].sentAt == nil && only?.contains(jira.changes[i].id) ?? true { jira.changes[i].sentAt = now }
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
}

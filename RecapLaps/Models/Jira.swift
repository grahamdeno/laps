import Foundation

// Jira, informed by meetings (0.9). The user's Jira can't be reached from the app, so it comes in as an export
// (Jira's Word "full content" export, which is HTML, or CSV) and goes back as files the user imports. Everything
// here is worked out on the device; Jira text goes to Anthropic only for drafting ACs, checking a meeting against
// Jira, and the Talk it through chat. Work details never go in this repo: tests use made-up items.

struct JiraLink: Codable, Equatable, Hashable {
    var relation: String
    var key: String
}

struct JiraItem: Codable, Identifiable, Equatable, Hashable {
    var key: String
    var summary: String
    var type: String
    var status: String
    var projectName: String?
    var components: [String] = []
    /// Jira labels; advice reads them like the item's own words (a team named in a label).
    var labels: [String] = []
    var assignee: String?
    var sprint: String?
    var pi: String?
    var commitment: String?
    var targetEnd: Date?
    var epicName: String?
    /// As exported: a key, or an epic's name (stories); a key with its title (epics' Parent Link).
    var epicLinkRaw: String?
    var parentLinkRaw: String?
    /// The parent's key, worked out after import: an epic for stories, an Initiative for epics.
    var parent: String?
    var description: String = ""
    var acceptance: String = ""
    var links: [JiraLink] = []
    var points: String?
    /// Proposed in the app, not in Jira yet (key "NEW-n"). Goes to the import file.
    var proposed: Bool = false
    /// The target project of a proposed item (its key is "NEW-n").
    var projectKey: String? = nil
    /// As Jira has it, and when it was made (0.23, for triage).
    var priority: String? = nil
    var created: Date? = nil
    /// When it's planned to begin (0.31). Often blank in an export.
    var targetStart: Date? = nil

    var id: String { key }
    var project: String { projectKey ?? String(key.split(separator: "-").first ?? Substring(key)) }
    var isDone: Bool { JiraItem.doneStatuses.contains(status.lowercased()) }
    var isWork: Bool { ["story", "task", "bug", "sub-task", "subtask"].contains(type.lowercased()) }
    var isEpic: Bool { type.lowercased() == "epic" }
    var isInitiative: Bool { type.lowercased() == "initiative" }
    var isMilestone: Bool { type.lowercased() == "milestone" }

    static let doneStatuses: Set<String> = ["done", "closed", "resolved", "won't do", "wont do", "cancelled", "canceled"]

    /// Acceptance criteria as lines, from "[ ] a [ ] b" or one per line.
    var acceptanceLines: [String] { JiraItem.lines(acceptance) }

    static func lines(_ text: String) -> [String] {
        text.replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: CharacterSet(charactersIn: "\n"))
            .flatMap { $0.components(separatedBy: "[ ]").flatMap { $0.components(separatedBy: "[x]") } }
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    /// Existing ACs that read as a task list ("Meet with…", "Deploy…") rather than what is true when done.
    var acceptanceReadsAsTasks: Bool {
        guard let first = acceptanceLines.first?.lowercased() else { return false }
        let verbs = ["meet", "deploy", "troubleshoot", "research", "schedule", "add ", "transfer", "check", "confirm",
                     "gain", "construct", "implement", "determine", "document", "tag ", "review", "define", "scout",
                     "inventory", "build", "create", "configure", "set up", "install", "write"]
        return verbs.contains { first.hasPrefix($0) }
    }
}

extension JiraItem {
    /// Until 0.30 an export's dates were read as midnight UTC, which is the evening before in the Americas, so a date showed, and went back to Jira, a
    /// day early. One stored that way is put on its own day here.
    static func localDay(_ d: Date?) -> Date? {
        guard let d, d.timeIntervalSince1970.truncatingRemainder(dividingBy: 86_400) == 0 else { return d }
        return d.addingTimeInterval(-Double(NSTimeZone.default.secondsFromGMT(for: d)))
    }

    /// Reads what's there and defaults the rest, so a file from an earlier version (or with a field added later) loads.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        key = try c.decode(String.self, forKey: .key)
        summary = (try? c.decodeIfPresent(String.self, forKey: .summary)) ?? key
        type = (try? c.decodeIfPresent(String.self, forKey: .type)) ?? "Story"
        status = (try? c.decodeIfPresent(String.self, forKey: .status)) ?? ""
        projectName = try? c.decodeIfPresent(String.self, forKey: .projectName)
        components = (try? c.decodeIfPresent([String].self, forKey: .components)) ?? []
        labels = (try? c.decodeIfPresent([String].self, forKey: .labels)) ?? []
        assignee = try? c.decodeIfPresent(String.self, forKey: .assignee)
        sprint = try? c.decodeIfPresent(String.self, forKey: .sprint)
        pi = try? c.decodeIfPresent(String.self, forKey: .pi)
        commitment = try? c.decodeIfPresent(String.self, forKey: .commitment)
        targetEnd = JiraItem.localDay(try? c.decodeIfPresent(Date.self, forKey: .targetEnd))
        epicName = try? c.decodeIfPresent(String.self, forKey: .epicName)
        epicLinkRaw = try? c.decodeIfPresent(String.self, forKey: .epicLinkRaw)
        parentLinkRaw = try? c.decodeIfPresent(String.self, forKey: .parentLinkRaw)
        parent = try? c.decodeIfPresent(String.self, forKey: .parent)
        description = (try? c.decodeIfPresent(String.self, forKey: .description)) ?? ""
        acceptance = (try? c.decodeIfPresent(String.self, forKey: .acceptance)) ?? ""
        links = (try? c.decodeIfPresent([JiraLink].self, forKey: .links)) ?? []
        points = try? c.decodeIfPresent(String.self, forKey: .points)
        proposed = (try? c.decodeIfPresent(Bool.self, forKey: .proposed)) ?? false
        projectKey = try? c.decodeIfPresent(String.self, forKey: .projectKey)
        priority = try? c.decodeIfPresent(String.self, forKey: .priority)
        created = try? c.decodeIfPresent(Date.self, forKey: .created)
        targetStart = try? c.decodeIfPresent(Date.self, forKey: .targetStart)
    }
}

struct JiraChange: Codable, Identifiable, Equatable {
    enum Kind: String, Codable { case create, update, link }
    var id = UUID()
    var kind: Kind
    var key: String
    var field: String = ""
    var from: String = ""
    var to: String = ""
    var why: String = ""
    var at = Date()
    /// When it went out in an email (0.30), so the next export can say whether it took.
    var sentAt: Date?
}

/// What the last import changed compared with the one before.
struct JiraDiff: Codable, Equatable {
    var added: [String] = []
    var closed: [String] = []
    var moved: [String] = []
    var slipped: [String] = []
    var gone: [String] = []
    var landed: [String] = []
    /// What became of the changes emailed before this import (0.30).
    var proof: JiraProof?
    var isEmpty: Bool { added.isEmpty && closed.isEmpty && moved.isEmpty && slipped.isEmpty && gone.isEmpty }
}

/// Everything the app keeps about the user's Jira (jira.json, synced like the glossary). From 0.9.
struct JiraBook: Codable, Equatable {
    var items: [JiraItem] = []
    var importedAt: Date?
    var source: String?
    var lastDiff: JiraDiff?
    var changes: [JiraChange] = []
    /// Advice put off with Not now; cleared by the next import.
    var snoozed: [String] = []
    /// Project keys with no items yet that the user wants structure suggested for.
    var emptyProjects: [String] = []
    var nextNew = 1
    /// When each Jira project was last imported, and when this book last changed: for merging two devices' books (0.9.5).
    var importedProjects: [String: Date] = [:]
    var updatedAt: Date?
    /// Answers worked out for gaps in Jira, and the meetings already set against it (0.45, approved 2026-12-28).
    var fixes: [JiraFix] = []
    var heardFrom: [UUID] = []

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // Items of the wrong shape mean a damaged file: fail, so it's never written over as an empty book (Fable).
        items = try (c.decodeIfPresent([Lossy<JiraItem>].self, forKey: .items) ?? []).compactMap(\.value)
        importedAt = try? c.decodeIfPresent(Date.self, forKey: .importedAt)
        source = try? c.decodeIfPresent(String.self, forKey: .source)
        lastDiff = try? c.decodeIfPresent(JiraDiff.self, forKey: .lastDiff)
        changes = ((try? c.decodeIfPresent([Lossy<JiraChange>].self, forKey: .changes)) ?? []).compactMap(\.value)
        snoozed = (try? c.decodeIfPresent([String].self, forKey: .snoozed)) ?? []
        emptyProjects = (try? c.decodeIfPresent([String].self, forKey: .emptyProjects)) ?? []
        nextNew = (try? c.decodeIfPresent(Int.self, forKey: .nextNew)) ?? 1
        importedProjects = (try? c.decodeIfPresent([String: Date].self, forKey: .importedProjects)) ?? [:]
        updatedAt = (try? c.decodeIfPresent(Date.self, forKey: .updatedAt)) ?? nil
        fixes = ((try? c.decodeIfPresent([Lossy<JiraFix>].self, forKey: .fixes)) ?? []).compactMap(\.value)
        heardFrom = (try? c.decodeIfPresent([UUID].self, forKey: .heardFrom)) ?? []
    }

    var isEmpty: Bool { items.isEmpty }
    func item(_ key: String) -> JiraItem? { items.first { $0.key == key } }
    func children(of key: String) -> [JiraItem] { items.filter { $0.parent == key } }
    var projects: [String] {
        var seen = Set<String>()
        return (items.map(\.project) + emptyProjects).filter { seen.insert($0).inserted }
    }
    var components: [String] {
        var seen = Set<String>()
        return items.flatMap(\.components).filter { seen.insert($0).inserted }.sorted()
    }

    /// Stories, tasks and milestones under an Initiative or Epic, any depth.
    func rollup(_ key: String) -> (done: Int, total: Int) {
        var work: [JiraItem] = []
        var seen = Set<String>()
        func walk(_ k: String) {
            for c in children(of: k) where seen.insert(c.key).inserted {
                if !c.isEpic && !c.isInitiative { work.append(c) }
                walk(c.key)
            }
        }
        walk(key)
        return (work.filter(\.isDone).count, work.count)
    }

    // MARK: Import

    /// Takes in a fresh export: items update by key, nothing in the app is deleted (items missing from this export
    /// are kept, so exporting one project never drops another), and what changed is kept. Fable, 0.9 review.
    mutating func take(_ fresh: [JiraItem], source: String, now: Date = Date()) -> JiraDiff {
        var diff = JiraDiff()
        let covered = Set(fresh.map(\.project))
        let sent = Set(changes.filter { c in c.sentAt != nil && covered.contains(item(c.key)?.project ?? c.field) }.map(\.id))
        let oldItems = items.filter { !$0.proposed }
        let old = Dictionary(oldItems.map { ($0.key, $0) }, uniquingKeysWith: { a, _ in a })
        let freshKeys = Set(fresh.map(\.key))
        // "Moved" compares with what Jira had, not with the app's own pending parent change.
        var pendingParent: [String: String] = [:]
        for c in changes where c.kind == .update && (c.field == "Parent Link" || c.field == "Epic Link") { pendingParent[c.key] = c.from }
        for f in fresh {
            guard let o = old[f.key] else { if !old.isEmpty { diff.added.append(f.key) }; continue }
            let jiraParent = pendingParent[f.key].map { $0.isEmpty ? nil : $0 } ?? o.parent
            if f.isDone && !o.isDone { diff.closed.append(f.key) }
            if f.parent != jiraParent { diff.moved.append(f.key) }
            if let a = o.targetEnd, let b = f.targetEnd, b > a { diff.slipped.append(f.key) }
        }
        // Gone only from a project this export covers; other projects weren't exported.
        let freshProjects = Set(fresh.map(\.project))
        diff.gone = old.keys.filter { !freshKeys.contains($0) && freshProjects.contains(old[$0]!.project) }.sorted()
        // Proposed items that now exist in Jira (same project, type and summary) have landed.
        var proposed = items.filter(\.proposed)
        var landedAs: [String: String] = [:]
        for p in proposed {
            if let f = fresh.first(where: { $0.project == p.project && $0.type.lowercased() == p.type.lowercased()
                && $0.summary.lowercased() == p.summary.lowercased() }) {
                diff.landed.append(p.key)
                landedAs[p.key] = f.key
            }
        }
        let freshByKey = Dictionary(fresh.map { ($0.key, $0) }, uniquingKeysWith: { a, _ in a })
        // A landed proposal whose intended parent Jira doesn't show yet (a new Initiative needs a second round)
        // gets a change on the list, so the link isn't forgotten.
        for p in proposed {
            guard let real = landedAs[p.key], let parent = p.parent, let f = freshByKey[real] else { continue }
            let want = landedAs[parent] ?? parent
            guard f.parent != want, !want.hasPrefix("NEW-") else { continue }
            changes.append(JiraChange(kind: .update, key: real, field: f.isEpic || f.isInitiative ? "Parent Link" : "Epic Link",
                                      from: f.parent ?? "", to: want, why: "Proposed under it in the app"))
        }
        proposed.removeAll { diff.landed.contains($0.key) }
        // Anything pointing at a landed proposal now points at its real key.
        for i in proposed.indices { if let p = proposed[i].parent, let k = landedAs[p] { proposed[i].parent = k } }
        for i in changes.indices {
            if let k = landedAs[changes[i].to], ["Parent Link", "Epic Link"].contains(changes[i].field) { changes[i].to = k }
            if changes[i].kind == .link, let k = changes[i].to.split(separator: " ").last.map(String.init), let real = landedAs[k] {
                changes[i].to = String(changes[i].to.dropLast(k.count)) + real
            }
        }
        changes.removeAll { $0.kind == .create && diff.landed.contains($0.key) }
        // A change already made in Jira leaves the list.
        changes.removeAll { c in
            guard let f = freshByKey[c.key] else { return false }
            switch (c.kind, c.field) {
            case (.update, "Summary"): return f.summary == c.to
            case (.update, "Description"): return f.description.trimmingCharacters(in: .whitespacesAndNewlines) == c.to.trimmingCharacters(in: .whitespacesAndNewlines)
            case (.update, "Component/s"): return Set(f.components) == Set(Self.componentList(c.to))
            case (.update, "Parent Link"), (.update, "Epic Link"): return f.parent == c.to
            case (.update, "Acceptance Criteria"): return JiraItem.lines(f.acceptance) == JiraItem.lines(c.to)
            case (.update, "Priority"): return JiraPriority(jira: f.priority) == JiraPriority(jira: c.to)
            case (.update, "Assignee"): return f.assignee.map { TeamName.short($0) == TeamName.short(c.to) } ?? false
            case (.update, "Status"): return f.status.caseInsensitiveCompare(c.to) == .orderedSame || f.isDone && JiraItem.doneStatuses.contains(c.to.lowercased())
            case (.update, "Sprint"): return (f.sprint ?? "").contains(c.to)
            case (.update, Self.targetStart): return Self.dayText(f.targetStart) == c.to
            case (.update, Self.targetEnd): return Self.dayText(f.targetEnd) == c.to
            case (.update, "PI"): return (f.pi ?? "") != c.from
            case (.link, _): return f.links.contains { $0.key == c.to.split(separator: " ").last.map(String.init) }
            default: return false
            }
        }
        if !sent.isEmpty { diff.proof = JiraProof(sent: sent.count, missing: changes.map(\.id).filter(sent.contains)) }
        // Keep what the user changed in the app on top of the fresh copy until Jira has it.
        var merged = fresh
        for c in changes where c.kind != .create {
            guard let i = merged.firstIndex(where: { $0.key == c.key }) else { continue }
            if c.kind == .update { Self.apply(c, to: &merged[i]) }
            else if let l = Self.link(from: c) { merged[i].links.append(l) }
        }
        // Never deleted: an item missing from this export stays (listed under gone when its project was exported).
        let kept = oldItems.filter { !freshKeys.contains($0.key) }
        items = merged + kept + proposed
        // Projects this export doesn't cover keep the date they came in (0.9.5: they had none before).
        for p in Set(oldItems.map(\.project)) where importedProjects[p] == nil { importedProjects[p] = importedAt ?? .distantPast }
        importedAt = now
        for p in freshProjects { importedProjects[p] = now }
        self.source = source
        lastDiff = old.isEmpty ? nil : diff
        snoozed = []
        emptyProjects.removeAll { p in fresh.contains { $0.project == p } }
        return diff
    }

    /// "A, B" as a component list; empty for none.
    static func componentList(_ s: String) -> [String] {
        s.components(separatedBy: ", ").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    /// The link a link change added ("depends on KEY-1").
    static func link(from c: JiraChange) -> JiraLink? {
        guard c.kind == .link, let k = c.to.split(separator: " ").last.map(String.init) else { return nil }
        return JiraLink(relation: String(c.to.dropLast(k.count)).trimmingCharacters(in: .whitespaces), key: k)
    }

    /// Marks what was skipped in a review among what's put off.
    static let skip = "skip:"
    var skipped: Int { snoozed.filter { $0.hasPrefix(Self.skip) }.count }

    static let targetEnd = "Target end"
    static let targetStart = "Target start"
    /// What a start date is called in an export, the planning one first.
    static let startNames = ["target start", "start date", "planned start", "planned start date", "start"]
    private static var days: DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }
    /// A date as the files carry it, and back.
    static func dayText(_ d: Date?) -> String { d.map { days.string(from: $0) } ?? "" }
    static func day(_ s: String) -> Date? { s.isEmpty ? nil : days.date(from: s) }

    static func apply(_ c: JiraChange, to item: inout JiraItem) {
        switch c.field {
        case "Summary": item.summary = c.to
        case "Description": item.description = c.to
        case "Component/s": item.components = componentList(c.to)
        case "Acceptance Criteria": item.acceptance = c.to
        case "Parent Link", "Epic Link": item.parent = c.to.isEmpty ? nil : c.to
        case "Priority": item.priority = c.to.isEmpty ? nil : c.to
        case "Assignee": item.assignee = c.to.isEmpty ? nil : c.to
        case "Status": item.status = c.to
        case "Sprint": item.sprint = c.to.isEmpty ? nil : c.to
        case "PI": item.pi = c.to.isEmpty ? nil : c.to
        case targetEnd: item.targetEnd = day(c.to)
        case targetStart: item.targetStart = day(c.to)
        default: break
        }
    }

    /// Works out each item's parent: stories by Epic Link (a key, or the epic's name), epics by Parent Link.
    static func resolveParents(_ items: inout [JiraItem]) {
        var byName: [String: String] = [:]
        for e in items where e.isEpic {
            for n in [e.epicName, e.summary].compactMap({ $0?.lowercased().trimmingCharacters(in: .whitespaces) }) where !n.isEmpty {
                if byName[n] == nil { byName[n] = e.key }
            }
        }
        let keys = Set(items.map(\.key))
        for i in items.indices {
            let raw = items[i].isEpic || items[i].isInitiative ? items[i].parentLinkRaw : items[i].epicLinkRaw
            guard let raw, !raw.isEmpty else { continue }
            if let k = firstKey(in: raw), keys.contains(k) || items[i].isEpic {
                items[i].parent = k
            } else if let k = byName[raw.lowercased().trimmingCharacters(in: .whitespaces)] {
                items[i].parent = k
            }
        }
    }

    static func firstKey(in s: String) -> String? {
        guard let r = s.range(of: "[A-Z][A-Z0-9]+-[0-9]+", options: .regularExpression) else { return nil }
        return String(s[r])
    }
}

// MARK: Reading exports

enum JiraImportError: Error, Equatable {
    case notAnExport
    var message: String { "That file doesn't look like a Jira export. Use Export › Word or Export › CSV (All fields)." }
}

enum JiraImport {
    static func parse(_ data: Data) throws -> [JiraItem] {
        let text = repairDoubleEncoding(String(decoding: data, as: UTF8.self))
        var items: [JiraItem]
        let firstLine = text.prefix { $0 != "\n" && $0 != "\r" }.lowercased()
        if !firstLine.contains("issue key"), text.contains("formtitle") || text.lowercased().contains("<html") {
            items = parseWord(text)
        } else {
            items = parseCSV(text)
        }
        guard !items.isEmpty else { throw JiraImportError.notAnExport }
        JiraBook.resolveParents(&items)
        return items
    }

    /// Some exports come out UTF-8 read as Windows-1252 and saved again ("â€“" for "–", "Â " for a space). When the
    /// whole text round-trips, put it back; otherwise leave it as it is.
    static func repairDoubleEncoding(_ text: String) -> String {
        let body = text.hasPrefix("\u{FEFF}") ? String(text.dropFirst()) : text
        guard body.contains("â€") || body.contains("Â") || body.contains("Î£"),
              let bytes = body.data(using: .windowsCP1252),
              let fixed = String(data: bytes, encoding: .utf8) else { return text }
        return fixed
    }

    // MARK: Word (HTML)

    static func parseWord(_ html: String) -> [JiraItem] {
        let blocks = html.components(separatedBy: "<table class=\"tableBorder\"").dropFirst()
        var out: [JiraItem] = []
        for b in blocks {
            guard b.contains("formtitle"),
                  let key = firstMatch(b, "\\[([A-Z][A-Z0-9]+-[0-9]+)\\]") else { continue }
            let summary = clean(firstMatch(b, "/browse/\(NSRegularExpression.escapedPattern(for: key))\"[^>]*>(.*?)</a>") ?? "")
            var it = JiraItem(key: key, summary: summary, type: "", status: "")
            var fields: [String: String] = [:]
            var raw: [String: String] = [:]
            for m in matches(b, "<b>([^<:]{1,60}):</b>\\s*</td>\\s*<td[^>]*>(.*?)</td>") {
                let label = clean(m[0])
                if fields[label] == nil { fields[label] = clean(m[1]); raw[label] = m[1] }
            }
            it.type = fields["Type"] ?? "Story"
            it.status = fields["Status"] ?? ""
            it.projectName = fields["Project"]
            if let c = raw["Component/s"] {
                let titles = matches(c, "title=\"([^\"]+)\"").map { clean($0[0]) }
                it.components = titles.isEmpty ? splitList(fields["Component/s"]) : titles
            }
            it.labels = splitList(fields["Labels"]).flatMap { $0.split(separator: " ").map(String.init) }
            it.assignee = nonEmpty(fields["Assignee"])
            it.sprint = nonEmpty(fields["Sprint"])
            it.pi = nonEmpty(fields["PI"])
            it.commitment = nonEmpty(fields["PI Commitment"])
            it.targetEnd = date(fields["Target end"])
            it.targetStart = JiraBook.startNames.lazy.compactMap { n in date(fields.first { $0.key.lowercased() == n }?.value) }.first
            it.priority = nonEmpty(fields["Priority"])
            // In a row of its own, or beside the title.
            it.created = date(fields["Created"]) ?? date(firstMatch(clean(String(b.prefix(4000))), "Created: *([0-9]{1,2}/[A-Za-z]{3}/[0-9]{2,4})"))
            it.epicName = nonEmpty(fields["Epic Name"])
            if let e = raw["Epic Link"] { it.epicLinkRaw = firstMatch(e, "/browse/([A-Z][A-Z0-9]+-[0-9]+)") ?? nonEmpty(fields["Epic Link"]) }
            if let p = raw["Parent Link"] { it.parentLinkRaw = firstMatch(p, "/browse/([A-Z][A-Z0-9]+-[0-9]+)") ?? nonEmpty(fields["Parent Link"]) }
            it.points = nonEmpty(fields["Story Points"])
            it.acceptance = nonEmpty(fields["Acceptance Criteria"]) ?? ""
            if let d = firstMatch(b, "id=\"descriptionArea\"[^>]*>(.*?)</td>") { it.description = clean(d, keepLines: true) }
            // Issue links: rows of relation, then a linked key, inside the Issue Links cell.
            if let start = b.range(of: "<b>Issue Links:</b>") {
                let rest = String(b[start.upperBound...])
                let cell = rest.components(separatedBy: "</table></td></tr>").first ?? rest
                it.links = matches(cell, "<td>([^<]{2,40})</td>\\s*<td><a href=\"[^\"]*/browse/([A-Z][A-Z0-9]+-[0-9]+)\"")
                    .map { JiraLink(relation: clean($0[0]).lowercased(), key: $0[1]) }
            }
            out.append(it)
        }
        return out
    }

    // MARK: CSV

    static func parseCSV(_ text: String) -> [JiraItem] {
        let rows = csvRows(text)
        guard let head = rows.first, head.contains(where: { $0.lowercased() == "issue key" }) else { return [] }
        let h = head.map { $0.lowercased().trimmingCharacters(in: .whitespaces) }
        func all(_ names: [String], in row: [String]) -> [String] {
            h.indices.filter { i in names.contains { h[i] == $0 || h[i] == "custom field (\($0))" } }
                .compactMap { $0 < row.count ? nonEmpty(row[$0]) : nil }
        }
        func one(_ names: String..., in row: [String]) -> String? { all(names, in: row).last }
        var out: [JiraItem] = []
        for row in rows.dropFirst() {
            guard let key = one("issue key", in: row), firstKey(key) != nil else { continue }
            var it = JiraItem(key: key, summary: one("summary", in: row) ?? key, type: one("issue type", in: row) ?? "Story",
                              status: one("status", in: row) ?? "")
            it.projectName = one("project name", in: row)
            it.components = all(["component/s", "components"], in: row)
            it.labels = all(["labels"], in: row)
            it.assignee = one("assignee", in: row)
            it.sprint = one("sprint", in: row)
            it.pi = one("pi", in: row)
            it.commitment = one("pi commitment", in: row)
            it.targetEnd = date(one("target end", in: row))
            it.targetStart = JiraBook.startNames.lazy.compactMap { date(one($0, in: row)) }.first
            it.priority = one("priority", in: row)
            it.created = date(one("created", in: row))
            it.epicName = one("epic name", in: row)
            it.epicLinkRaw = one("epic link", in: row)
            it.parentLinkRaw = one("parent link", in: row)
            it.points = one("story points", in: row)
            it.acceptance = one("acceptance criteria", in: row) ?? ""
            it.description = one("description", in: row) ?? ""
            for i in h.indices where h[i].hasPrefix("outward issue link") || h[i].hasPrefix("inward issue link") {
                guard i < row.count, let k = firstKey(row[i]) else { continue }
                let inward = h[i].hasPrefix("inward")
                let name = h[i].replacingOccurrences(of: "outward issue link (", with: "").replacingOccurrences(of: "inward issue link (", with: "")
                    .replacingOccurrences(of: ")", with: "").trimmingCharacters(in: .whitespaces)
                it.links.append(JiraLink(relation: Self.relation(name, inward: inward), key: k))
            }
            out.append(it)
        }
        return out
    }

    /// A CSV link column's name as words, by direction ("Child" outward: parent of; inward: child of).
    static func relation(_ name: String, inward: Bool) -> String {
        switch (name.lowercased(), inward) {
        case ("child", false): return "parent of"
        case ("child", true): return "child of"
        case ("dependency", false): return "depends on"
        case ("dependency", true): return "is depended on by"
        case ("cloners", false): return "clones"
        case ("cloners", true): return "is cloned by"
        case ("relates", _): return "relates to"
        default: return inward ? "\(name.lowercased()) (inward)" : name.lowercased()
        }
    }

    /// RFC 4180 rows: quoted fields may hold commas, quotes ("") and new lines.
    static func csvRows(_ text: String) -> [[String]] {
        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var quoted = false
        var chars = Array(text)
        if chars.first == "\u{FEFF}" { chars.removeFirst() }
        var i = 0
        while i < chars.count {
            let c = chars[i]
            if quoted {
                if c == "\"" {
                    if i + 1 < chars.count && chars[i + 1] == "\"" { field.append("\""); i += 1 } else { quoted = false }
                } else { field.append(c) }
            } else if c == "\"" {
                quoted = true
            } else if c == "," {
                row.append(field); field = ""
            } else if c == "\n" || c == "\r\n" || c == "\r" {
                row.append(field); field = ""
                if !(row.count == 1 && row[0].isEmpty) { rows.append(row) }
                row = []
            } else {
                field.append(c)
            }
            i += 1
        }
        if !field.isEmpty || !row.isEmpty { row.append(field); rows.append(row) }
        return rows
    }

    // MARK: Helpers

    static func firstKey(_ s: String) -> String? { JiraBook.firstKey(in: s) }

    static func matches(_ s: String, _ pattern: String) -> [[String]] {
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators, .caseInsensitive]) else { return [] }
        let ns = s as NSString
        return re.matches(in: s, range: NSRange(location: 0, length: ns.length)).map { m in
            (1..<m.numberOfRanges).map { m.range(at: $0).location == NSNotFound ? "" : ns.substring(with: m.range(at: $0)) }
        }
    }

    static func firstMatch(_ s: String, _ pattern: String) -> String? { matches(s, pattern).first?.first }

    static func clean(_ html: String, keepLines: Bool = false) -> String {
        var t = html
        if keepLines {
            for tag in ["<br\\s*/?>", "</p>", "</li>", "</div>"] {
                t = t.replacingOccurrences(of: tag, with: "\n", options: [.regularExpression, .caseInsensitive])
            }
        }
        t = t.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
        // In order, with &amp; last, so "&amp;lt;" always reads as "&lt;" (Fable).
        let entities: [(String, String)] = [("&nbsp;", " "), ("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&#39;", "'"),
            ("&apos;", "'"), ("&ndash;", "–"), ("&mdash;", "—"), ("&rsquo;", "'"), ("&lsquo;", "'"), ("&rdquo;", "\""),
            ("&ldquo;", "\""), ("&amp;", "&")]
        for (k, v) in entities { t = t.replacingOccurrences(of: k, with: v) }
        for m in matches(t, "&#([0-9]{2,5});") {
            if let n = Int(m[0]), let u = Unicode.Scalar(n) { t = t.replacingOccurrences(of: "&#\(m[0]);", with: String(Character(u))) }
        }
        if keepLines {
            return t.components(separatedBy: "\n").map { $0.replacingOccurrences(of: "[ \\t]+", with: " ", options: .regularExpression)
                .trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: "\n")
        }
        return t.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces)
    }

    static func nonEmpty(_ s: String?) -> String? {
        guard let t = s?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty,
              !["none", "unassigned", "not specified"].contains(t.lowercased()) else { return nil }
        return t
    }

    static func splitList(_ s: String?) -> [String] {
        (nonEmpty(s) ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    static func date(_ s: String?) -> Date? {
        guard let s = nonEmpty(s) else { return nil }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        // A day in an export is a day here, not midnight somewhere else.
        for fmt in ["dd/MMM/yy h:mm a", "dd/MMM/yy", "d/MMM/yy", "yyyy-MM-dd HH:mm", "yyyy-MM-dd", "dd/MMM/yyyy",
                    "M/d/yyyy H:mm", "M/d/yyyy", "MM/dd/yyyy", "dd/MMM/yyyy h:mm a", "yyyy-MM-dd HH:mm:ss", "M/d/yy H:mm", "M/d/yy"] {
            f.dateFormat = fmt
            if let d = f.date(from: s) { return d }
        }
        return nil
    }
}

// MARK: Files for Jira

enum JiraExport {
    /// New items for Jira's CSV importer: Initiatives first, then Epics, then the rest. Epics carry Epic Name; a
    /// story under an epic new in the same file links by that name; an epic's Parent Link is set only when its
    /// Initiative already exists (a new one needs a second round after the first import).
    static func createCSV(_ book: JiraBook) -> String {
        let order: (JiraItem) -> Int = { $0.isInitiative ? 0 : $0.isEpic ? 1 : 2 }
        let rows = book.items.filter(\.proposed).sorted { (order($0), $0.key.count, $0.key) < (order($1), $1.key.count, $1.key) }
        let ids = Dictionary(uniqueKeysWithValues: rows.enumerated().map { ($1.key, $0 + 1) })
        let head = ["Issue Id", "Project Key", "Issue Type", "Summary", "Description", "Epic Name", "Epic Link",
                    "Parent Link", "Component/s", "Acceptance Criteria"]
        var out = [head.map(q).joined(separator: ",")]
        for r in rows {
            let parent = r.parent.flatMap { book.item($0) }
            var epicLink = "", parentLink = ""
            if r.isEpic { if let p = parent, !p.proposed { parentLink = p.key } }
            else if !r.isInitiative, let p = parent, p.isEpic { epicLink = p.proposed ? (p.epicName ?? p.summary) : p.key }
            out.append([String(ids[r.key] ?? 0), r.project, r.type, r.summary, r.description, r.isEpic ? (r.epicName ?? r.summary) : "",
                        epicLink, parentLink, r.components.first ?? "", r.acceptance].map(q).joined(separator: ","))
        }
        return out.joined(separator: "\r\n")
    }

    /// Changes to existing items, as a checklist (or input for a Bulk Change).
    static func changeCSV(_ book: JiraBook) -> String {
        var out = [["Issue Key", "Field", "Now", "Change to", "Why"].map(q).joined(separator: ",")]
        for c in book.changes where c.kind != .create {
            out.append([c.key, c.field, c.from, c.to, c.why].map(q).joined(separator: ","))
        }
        return out.joined(separator: "\r\n")
    }

    static func q(_ s: String) -> String { "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\"" }

    /// The search to export with, so the same scope comes out every time.
    static func jql(_ projects: [String]) -> String {
        let p = projects.isEmpty ? "KEY1, KEY2" : projects.joined(separator: ", ")
        return "project in (\(p)) AND (statusCategory != Done OR updated >= -90d) ORDER BY key ASC"
    }
}

enum JiraToolError: Error, Equatable {
    case notFound(String)
    case badComponent([String])
    var message: String {
        switch self {
        case .notFound(let k): return "No item \(k) in the export."
        case .badComponent(let list): return "Component must be one of: \(list.joined(separator: ", "))."
        }
    }
}

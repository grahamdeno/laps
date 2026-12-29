import Foundation

// Jira, from review to email (0.30, approved 2026-12-27): every suggestion as one card with answers, one count, then one email with files Jira can
// load and the steps, and proof from the next export. Worked out on the device; the app never reaches Jira.

/// One thing about the user's Jira to decide.
struct JiraCard: Identifiable, Equatable {
    enum Answer: Equatable {
        /// Set these target ends.
        case dates([String: Date])
        /// The user picks dates for these.
        case pick([String])
        case link([String], to: String)
        case propose(project: String, over: [String], name: String)
        case skeleton(String)
        case ask(String, project: String?)
        case priority(String, JiraPriority)
        case open(String)
    }
    struct Choice: Equatable, Identifiable { var label: String; var answer: Answer; var id: String { label } }

    var id: String
    /// Said over the question: the item, or where it comes from.
    var from: String
    var title: String
    var detail: String
    var choices: [Choice]
    /// Its answer is worked out when it opens (0.45).
    var gap: JiraGap?
}

enum JiraReview {
    static func day(_ d: Date) -> String { d.formatted(.dateTime.month(.abbreviated).day()) }

    /// Everything there is to decide, the most telling first. An item's date comes up once, in one card.
    static func cards(_ book: JiraBook, heard: [String: Date] = [:], fresh: [TriageLook] = [], now: Date = Date(), calendar: Calendar = .current) -> [JiraCard] {
        var out: [JiraCard] = []
        let skipped = Set(book.snoozed)
        // Dates already answered are on the list, not here.
        let answered = Set(book.changes.filter { $0.kind == .update && $0.field == JiraBook.targetEnd }.map(\.key))
        let dated = JiraMilestones.dated(book.items).filter { !$0.isDone && !$0.proposed && !answered.contains($0.key) }
        func better(_ i: JiraItem) -> (Date, String)? {
            if let h = heard[i.key], let e = i.targetEnd, abs(h.timeIntervalSince(e)) > 2 * 86_400 { return (h, "A meeting said") }
            if let e = i.targetEnd, let t = JiraMilestones.titleEnd(i.summary, near: e, calendar: calendar), abs(t.timeIntervalSince(e)) > 36 * 3600 { return (t, "Its title says") }
            return nil
        }
        var used = Set<String>()
        for (d, same) in Dictionary(grouping: dated, by: { calendar.startOfDay(for: $0.targetEnd!) }).filter({ $0.value.count >= 4 }).sorted(by: { ($1.value.count, $0.key) < ($0.value.count, $1.key) }) {
            let keys = same.map(\.key).sorted { ($0.count, $0) < ($1.count, $1) }
            used.formUnion(keys)
            let said = same.compactMap { i in better(i).map { (key: i.key, date: $0.0, by: $0.1) } }
            let others = said.map { ($0.key, $0.date) }
            let by = said.allSatisfy { $0.by == "A meeting said" } ? "Meetings" : said.allSatisfy { $0.by == "Its title says" } ? "Titles" : "Meetings and titles"
            var choices: [JiraCard.Choice] = []
            if !others.isEmpty { choices.append(.init(label: others.count == 1 ? "Use that date" : "Use those dates", answer: .dates(Dictionary(others, uniquingKeysWith: { a, _ in a })))) }
            choices.append(.init(label: others.isEmpty ? "Set dates" : "Change", answer: .pick(keys)))
            out.append(JiraCard(id: "same-\(Int(d.timeIntervalSince1970))", from: keys.prefix(3).joined(separator: ", ") + (keys.count > 3 ? " and \(keys.count - 3) more" : ""), title: "\(keys.count) items are due the same day",
                                detail: "\(d.formatted(.dateTime.month(.wide).day())). " + (others.isEmpty ? "Often a placeholder, not a real date." : "\(by) gave \(others.count) of them \(others.count == 1 ? "another date" : "other dates")."), choices: choices))
        }
        for i in dated.filter({ !used.contains($0.key) }).sorted(by: { $0.targetEnd! < $1.targetEnd! }) {
            let end = i.targetEnd!
            if let (d, said) = better(i) {
                out.append(JiraCard(id: "date-\(i.key)", from: i.key, title: i.summary, detail: "\(said) \(day(d)). Jira says \(day(end)).",
                                    choices: [.init(label: "Use \(day(d))", answer: .dates([i.key: d])), .init(label: "Another date", answer: .pick([i.key]))]))
            } else if end < calendar.startOfDay(for: now), JiraMilestones.notStarted(i) {
                out.append(JiraCard(id: "date-\(i.key)", from: i.key, title: i.summary, detail: "Was due \(day(end)), and it hasn't started.",
                                    choices: [.init(label: "New date", answer: .pick([i.key])), .init(label: "Ask the team", answer: .ask("When will \(i.key), \(i.summary), start?", project: i.project))]))
            }
        }
        for a in JiraAdvisor.advice(book, now: now) where a.id != "late" {   // late ones have their own cards
            let choices: [JiraCard.Choice] = a.actions.compactMap { x in
                switch x.action {
                case .open(let k): return .init(label: "Open \(k)", answer: .open(k))
                case .linkAll(let ks, let to): return .init(label: "Link \(ks.count == 1 ? "it" : "them")", answer: .link(ks, to: to))
                case .question(let q, let p): return .init(label: "Ask the team", answer: .ask(q, project: p))
                case .proposeInitiative(let p, let over, let name): return .init(label: "Propose it", answer: .propose(project: p, over: over, name: name))
                case .skeleton(let p): return .init(label: "Add it", answer: .skeleton(p))
                case .talk(_, let k): return k.map { .init(label: "Open \($0)", answer: .open($0)) }
                }
            }
            var seen = Set<String>()
            out.append(JiraCard(id: a.id, from: "Your export", title: a.title, detail: a.reasons.joined(separator: " "), choices: choices.filter { seen.insert($0.label).inserted }))
        }
        for l in fresh {
            let order = [l.suggested] + JiraPriority.allCases.filter { $0 != l.suggested }
            out.append(JiraCard(id: "new-\(l.item.key)", from: "\(l.item.key), new", title: l.item.summary, detail: "I'd say \(l.suggested.rawValue). \(l.why)", choices: order.map { .init(label: $0.rawValue, answer: .priority(l.item.key, $0)) }))
        }
        return out.filter { !skipped.contains($0.id) }
    }

    /// Advice the worked-out answers took the place of.
    static func isReplaced(_ id: String) -> Bool { id == "acs" || ["link-", "ini-", "ask-", "twins-", "comp-", "empty-"].contains { id.hasPrefix($0) } }

    static func card(_ g: JiraGap, _ book: JiraBook) -> JiraCard {
        let i = g.keys.first.flatMap(book.item)
        let from = g.keys.count > 1 || i == nil ? (g.kind == .risk ? "A risk" : g.kind == .initiatives ? "\(g.keys.count) \(g.keys.count == 1 ? "epic" : "epics")" : g.keys.prefix(3).joined(separator: ", ") + (g.keys.count > 3 ? " and \(g.keys.count - 3) more" : ""))
            : ([i!.key, i!.type.lowercased()] + i!.components.prefix(2)).joined(separator: ", ")
        return JiraCard(id: g.id, from: from, title: g.title, detail: g.detail, choices: [], gap: g)
    }

    /// "About 6 minutes", at about 15 seconds each.
    static func time(_ n: Int) -> String { let m = max(1, Int((Double(n) / 4).rounded(.up))); return m == 1 ? "About a minute" : "About \(m) minutes" }
}

/// How many of the emailed changes the next export shows.
struct JiraProof: Codable, Equatable {
    var sent: Int
    var missing: [UUID]
    var landed: Int { sent - missing.count }
}

/// The files for Jira and the words that go with them.
enum JiraMail {
    /// Columns an import can set. The rest (who has it, closing it, links, the PI) is done by hand: a person's name in an export isn't the name Jira
    /// imports by, and closing skips the workflow.
    static let columns = ["Summary", "Description", "Priority", "Component/s", JiraBook.targetStart, JiraBook.targetEnd, "Epic Link", "Parent Link", "Acceptance Criteria"]

    static func loads(_ c: JiraChange) -> Bool { c.kind == .update && columns.contains(c.field) }

    /// Atlassian warns that updating by import can put fields the file leaves out back to their defaults, so each row also carries what Jira has now.
    static func updates(_ book: JiraBook, only: [String]? = nil) -> String? {
        let changes = book.changes.filter(loads)
        var keys: [String] = []
        for c in changes where !keys.contains(c.key) && book.item(c.key) != nil { keys.append(c.key) }
        if let only { keys = keys.filter(only.contains) }
        guard !keys.isEmpty else { return nil }
        var extra = columns.filter { f in !["Summary", "Priority", "Component/s"].contains(f) && changes.contains { $0.field == f } }
        let rows = keys.compactMap(book.item)
        // A new end goes with the start it has, so the start isn't lost.
        if let i = extra.firstIndex(of: JiraBook.targetEnd), !extra.contains(JiraBook.targetStart), rows.contains(where: { $0.targetStart != nil }) { extra.insert(JiraBook.targetStart, at: i) }
        let parts = max(1, rows.map(\.components.count).max() ?? 1)
        let head = ["Issue Key", "Project Key", "Project Name", "Summary", "Issue Type", "Status", "Priority"] + Array(repeating: "Component/s", count: parts) + extra
        var out = [head.map(JiraExport.q).joined(separator: ",")]
        for i in rows {
            // A status to change by hand stays as Jira has it.
            let status = book.changes.first { $0.key == i.key && $0.kind == .update && $0.field == "Status" }?.from ?? i.status
            var r = [i.key, i.project, i.projectName ?? i.project, i.summary, i.type, status, i.priority ?? ""]
            r += (0..<parts).map { $0 < i.components.count ? i.components[$0] : "" }
            r += extra.map { f in
                switch f {
                case "Description": return i.description
                case JiraBook.targetStart: return JiraBook.dayText(i.targetStart)
                case JiraBook.targetEnd: return JiraBook.dayText(i.targetEnd)
                case "Epic Link": return i.isEpic || i.isInitiative ? "" : i.parent ?? ""
                case "Parent Link": return i.isEpic || i.isInitiative ? i.parent ?? "" : ""
                default: return i.acceptance
                }
            }
            out.append(r.map(JiraExport.q).joined(separator: ","))
        }
        return out.joined(separator: "\r\n")
    }

    /// The two to try first: ones that change the most fields, so the trial says the most.
    static func trial(_ book: JiraBook) -> [String]? {
        let by = Dictionary(grouping: book.changes.filter(loads), by: \.key)
        guard by.count > 2 else { return nil }
        return by.sorted { ($1.value.count, $0.key) < ($0.value.count, $1.key) }.prefix(2).map(\.key)
    }

    private static func what(_ c: JiraChange) -> String {
        let to = c.to.replacingOccurrences(of: "\n", with: " ")
        return c.field + " to " + (to.isEmpty ? "nothing" : to.count > 60 ? String(to.prefix(57)) + "\u{2026}" : to)
    }

    /// Changes made in Jira itself, the same ones together.
    static func byHand(_ list: [JiraChange]) -> [String] {
        var out: [String] = []
        let same = Dictionary(grouping: list.filter { $0.kind == .update && ($0.field != "Summary" && $0.field != "Description" && $0.field != "Acceptance Criteria") }, by: { what($0) })
        for (w, cs) in same.sorted(by: { ($1.value.count, $0.key) < ($0.value.count, $1.key) }) {
            let keys = cs.map(\.key).sorted { ($0.count, $0) < ($1.count, $1) }
            out.append("\(w): \(keys.joined(separator: ", "))" + (keys.count > 1 ? "\n   Search for: key in (\(keys.joined(separator: ", ")))" : ""))
        }
        for c in list where c.kind == .update && ["Summary", "Description", "Acceptance Criteria"].contains(c.field) { out.append("\(c.key), \(c.field): the new words are in the checklist file") }
        for c in list where c.kind == .link { out.append("\(c.key): add the link \u{201C}\(c.to)\u{201D}") }
        return out
    }

    struct Files: Equatable {
        var trial: String?; var updates: String?; var new: String?; var checklist: String?
        var names: [String] { [(Name.trial, trial), (Name.updates, updates), (Name.new, new), (Name.checklist, checklist)].compactMap { $0.1 == nil ? nil : $0.0 } }
    }

    static func files(_ book: JiraBook, admin: Bool) -> Files {
        var f = Files()
        if book.changes.contains(where: { $0.kind == .create }) { f.new = JiraExport.createCSV(book) }
        if admin {
            f.updates = updates(book)
            if let two = trial(book) { f.trial = updates(book, only: two) }
        }
        if book.changes.contains(where: { $0.kind != .create && (!admin || !loads($0)) }) { f.checklist = JiraExport.changeCSV(book) }
        return f
    }

    enum Name { static let trial = "jira-try-2-first.csv", updates = "jira-changes.csv", new = "jira-new-items.csv", checklist = "jira-by-hand.csv" }

    /// The steps in a line each, for the screen (0.31). The email has them in full.
    static func short(_ book: JiraBook, admin: Bool) -> [String] {
        let f = files(book, admin: admin)
        if f.updates != nil || (admin && f.new != nil) {
            return ["Open Jira, System, External System Import", "Choose \(f.trial != nil ? Name.trial : f.updates != nil ? Name.updates : Name.new)", f.updates != nil ? "Match \u{201C}Issue Key\u{201D}" : "Match each column to its field"]
                + (f.trial != nil ? ["If those 2 are right, do it again with \(Name.updates)"] : f.updates != nil && f.new != nil ? ["Then the same with \(Name.new)"] : ["Export again and open it in Jonas"])
        }
        var out: [String] = []
        if f.new != nil { out += ["Open Jira, Issues, Import issues from CSV", "Choose \(Name.new)"] }
        if f.checklist != nil { out += ["Paste a line\u{2019}s search into Jira", "Choose Tools, Bulk Change"] }
        return out + ["Export again and open it in Jonas"]
    }

    static func body(_ book: JiraBook, admin: Bool) -> String {
        let f = files(book, admin: admin), n = book.changes.count
        var out = ["\(n) change\(n == 1 ? "" : "s") for Jira, from your review." + (book.importedAt.map { " Based on the export from \(JiraReview.day($0))." } ?? "")]
        var step = 0
        func add(_ s: String) { step += 1; out.append("\(step). \(s)") }
        if f.updates != nil {
            let first = f.trial == nil ? Name.updates : Name.trial
            out.append("\nCHANGES TO ITEMS YOU HAVE")
            add("In Jira, open Administration, then System. Under Import and export, choose External System Import, then CSV. (Not Import issues from the Create or Issues menu: that one makes copies.)")
            add("Choose \(first), then Next. Import to project: Defined in CSV. Date format: yyyy-MM-dd")
            add("Match each column to the Jira field with the same name. Issue Key to Issue Key matters most: without it, Jira makes new items. If a field isn't offered, choose Don't map this field.")
            add("Begin the import, then open \(f.trial == nil ? "an item" : "those two items") and look at History. Only what's listed below should have changed. If anything else did, stop there and put it back.")
            if f.trial != nil { add("Do the same with \(Name.updates).") }
            if let two = trial(book) { out.append("The two to try: \(two.joined(separator: ", "))") }
            out.append("Why try first: Atlassian says fields missing from an import can go back to their defaults, so these files carry what each item has now.")
        }
        if f.new != nil {
            out.append("\nNEW ITEMS")
            add(admin ? "Import \(Name.new) the same way. It has no Issue Key, so Jira makes new items. Match Epic Name for epics." : "In Jira, choose Issues, then Import issues from CSV, and pick \(Name.new). Match each column to the field with the same name.")
        }
        let hand = book.changes.filter { $0.kind != .create && (!admin || !loads($0)) }
        if !hand.isEmpty {
            out.append("\n" + (admin ? "BY HAND" : "CHANGES TO ITEMS YOU HAVE"))
            add("For each line with several items, paste its search into Jira, then choose Tools, Bulk Change. Change only the one field.")
            out += byHand(hand).map { "- " + $0 }
        }
        out.append("\nTHEN")
        add("Export from Jira again and open the file in Jonas. It tells you which changes took.")
        let loaded = book.changes.filter { admin && loads($0) }
        if !loaded.isEmpty {
            out.append("\nWHAT THE FILES CHANGE")
            for (k, cs) in Dictionary(grouping: loaded, by: \.key).sorted(by: { ($0.key.count, $0.key) < ($1.key.count, $1.key) }) { out.append("- \(k): " + cs.map(what).joined(separator: "; ")) }
        }
        return out.joined(separator: "\n")
    }
}

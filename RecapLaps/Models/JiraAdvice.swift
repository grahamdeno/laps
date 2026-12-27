import Foundation

/// A short, ranked list of advice about the user's Jira, each with its reasons drawn from the export (components,
/// links, sprints, owners, dates), never from guesses about the technology. Not now puts an item off until the next
/// import. From 0.9.
struct JiraAdvice: Identifiable, Equatable {
    enum Action: Equatable {
        case open(String)
        /// Set every key's parent to the Initiative (a change list entry each).
        case linkAll([String], to: String)
        /// A question for the next meeting with that team or project.
        case question(String, project: String?)
        /// Propose an Initiative over these epics, named "[Team to name] …".
        case proposeInitiative(project: String, over: [String], name: String)
        /// Propose a starting structure for a project with no items.
        case skeleton(project: String)
        /// Open Talk it through with this question about this item.
        case talk(String, key: String?)
    }

    var id: String
    var weight: Int
    var title: String
    var reasons: [String]
    var actions: [(label: String, action: Action)]

    static func == (a: JiraAdvice, b: JiraAdvice) -> Bool {
        a.id == b.id && a.title == b.title && a.reasons == b.reasons && a.actions.map(\.label) == b.actions.map(\.label)
    }
}

enum JiraAdvisor {
    static func advice(_ book: JiraBook, now: Date = Date()) -> [JiraAdvice] {
        guard !book.items.isEmpty || !book.emptyProjects.isEmpty else { return [] }
        var out: [JiraAdvice] = []
        let items = book.items.filter { !$0.proposed }
        func list(_ ks: [String], max: Int = 4) -> String {
            ks.count <= max ? ks.joined(separator: ", ") : ks.prefix(max).joined(separator: ", ") + " and \(ks.count - max) more"
        }

        // 1. Components: the item's own words name another team.
        let comps = book.components
        var compHits: [(JiraItem, String)] = []
        for i in items where (i.isWork || i.isEpic) && !i.isDone && !i.components.isEmpty {
            let text = (i.description + " " + i.acceptance + " " + i.labels.joined(separator: " ")).lowercased()
            for c in comps where !i.components.contains(c) {
                if mentions(text, component: c) { compHits.append((i, c)); break }
            }
        }
        if !compHits.isEmpty {
            let byTeam = Dictionary(grouping: compHits, by: { $0.1 })
            let team = byTeam.max { ($0.value.count, $1.key) < ($1.value.count, $0.key) }!.key
            let hits = byTeam[team]!
            let from = hits[0].0.components.first ?? "another team"
            out.append(JiraAdvice(id: "comp-\(team)", weight: 95,
                title: hits.count == 1 ? "\(hits[0].0.key) may involve \(team)" : "\(hits.count) items may involve \(team)",
                reasons: hits.prefix(3).map { "\($0.0.key) is \($0.0.components.joined(separator: ", ")), and its labels, description or ACs mention \(team)." }
                    + ["Change the component, or keep the \(from) work and add a \(team) story it depends on."],
                actions: [("Open \(hits[0].0.key)", .open(hits[0].0.key)),
                          ("Talk it through", .talk("\(hits[0].0.key) is \(from), but it mentions \(team). What do you recommend?", key: hits[0].0.key))]))
        }

        // 2. Sprint stories with no ACs: start with the epic that has the most.
        let sprintNoAc = items.filter { $0.isWork && !$0.isDone && $0.sprint != nil && $0.acceptance.isEmpty }
        if !sprintNoAc.isEmpty {
            let byEpic = Dictionary(grouping: sprintNoAc.filter { $0.parent != nil }, by: { $0.parent! })
            let allNoAc = items.filter { $0.isWork && $0.acceptance.isEmpty }.count
            var reasons = ["\(allNoAc) stories in all have none."]
            var acts: [(label: String, action: JiraAdvice.Action)] = []
            if let top = byEpic.max(by: { ($0.value.count, $1.key) < ($1.value.count, $0.key) }) {
                reasons.insert("Start with \(top.key) \u{201C}\(book.item(top.key)?.summary ?? "")\u{201D}: \(top.value.count) of them.", at: 0)
                acts.append(("Open \(top.key)", .open(top.key)))
            }
            out.append(JiraAdvice(id: "acs", weight: 90,
                title: "\(sprintNoAc.count) stories in sprints have no acceptance criteria", reasons: reasons, actions: acts))
        }

        // 3. Epics with no Initiative, by project and component.
        let loose = items.filter { $0.isEpic && $0.parent == nil && !$0.isDone }
        let groups = Dictionary(grouping: loose, by: { "\($0.project)|\($0.components.first ?? "")" })
        for (g, epics) in groups.sorted(by: { $0.value.count > $1.value.count }) {
            let parts = g.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
            let project = parts[0], comp = parts.count > 1 ? parts[1] : ""
            let inis = items.filter { $0.project == project && $0.isInitiative && !$0.isDone }
            let keys = epics.map(\.key)
            let team = comp.isEmpty ? "the team" : comp
            if inis.count == 1, let ini = inis.first {
                out.append(JiraAdvice(id: "link-\(g)", weight: 85, title: "Link \(list(keys)) under \(ini.key)",
                    reasons: ["\(keys.count == 1 ? "An epic" : "\(keys.count) epics") in \(project)\(comp.isEmpty ? "" : ", component \(comp),") with no Initiative, and \(ini.key) \u{201C}\(ini.summary)\u{201D} is the only one in the project.",
                              "One Bulk Change in Jira sets them all."],
                    actions: [("Add to the change list", .linkAll(keys, to: ini.key))]))
            } else if inis.isEmpty {
                out.append(JiraAdvice(id: "ini-\(g)", weight: 55, title: "Proposed: an Initiative over \(project)'s \(keys.count) epic\(keys.count == 1 ? "" : "s")",
                    reasons: ["\(list(keys)) have no home on the portfolio Plan.", "The name is a placeholder for the team to rename."],
                    actions: [("Add to the export", .proposeInitiative(project: project, over: keys, name: "[Team to name] \(project) \(comp.isEmpty ? "work" : comp)"))]))
            } else {
                out.append(JiraAdvice(id: "ask-\(g)", weight: 80, title: "\(team) has \(keys.count) epic\(keys.count == 1 ? "" : "s") in \(project) with no Initiative",
                    reasons: ["\(list(keys)).", "Ask the \(comp.isEmpty ? "team" : comp) lead whether they need an Initiative of their own, or which one they belong under."],
                    actions: [("Add to my questions", .question("Do \(list(keys, max: 3)) need an Initiative, or which one do they belong under?", project: project))]))
            }
        }

        // 3b. Open items with the same long description: often a copy that wasn't changed. Short shared lines
        // ("Reuse the chart with a values file.") are normal for sibling stories, so they don't count.
        let described = items.filter { !$0.isDone && $0.description.count >= 120 }
        let twins = Dictionary(grouping: described, by: { $0.description.lowercased().trimmingCharacters(in: .whitespacesAndNewlines) })
            .values.filter { $0.count > 1 }.map { $0.map(\.key).sorted() }.sorted { $0[0] < $1[0] }
        if !twins.isEmpty {
            let first = twins[0]
            out.append(JiraAdvice(id: "twins-\(first.joined(separator: ","))", weight: 75,
                title: "\(list(first)) have the same description",
                reasons: ["Often a copy that wasn't changed after it was made, or a duplicate.",
                          twins.count > 1 ? "\(twins.count - 1) more pairs like it." : "Check the summary, description and ACs still match each one."],
                actions: [("Open \(first[0])", .open(first[0])), ("Open \(first[1])", .open(first[1]))]))
        }

        // 4. Milestones past their date: mostly status not kept up, or real slips.
        let late = items.filter { $0.isMilestone && !$0.isDone && ($0.targetEnd.map { $0 < now } ?? false) }
        if !late.isEmpty {
            let draft = late.filter { ["draft", "backlog", "to do", "open"].contains($0.status.lowercased()) }.count
            let parents = Array(Set(late.compactMap(\.parent))).sorted()
            out.append(JiraAdvice(id: "late", weight: 70, title: "\(late.count) milestone\(late.count == 1 ? " is" : "s are") past \(late.count == 1 ? "its" : "their") date",
                reasons: [draft == late.count ? "All of them are still \(late[0].status): likely the status isn't kept up, rather than a slip."
                          : "\(draft) are still in an early status; the rest may be real slips.",
                          parents.isEmpty ? "" : "Under \(list(parents)).", "Ask the owners to set a status or a new date."].filter { !$0.isEmpty },
                actions: [("Open \(late[0].key)", .open(late[0].key))]))
        }

        // 5. Owners.
        let unowned = items.filter { $0.assignee == nil && !$0.isDone }
        if items.count > 0, Double(unowned.count) / Double(items.count) > 0.3 {
            let committed = unowned.filter { $0.commitment != nil }
            out.append(JiraAdvice(id: "owners", weight: 60, title: "\(unowned.count) of \(items.count) items have no owner",
                reasons: [committed.isEmpty ? "Start with the items in the current sprints." : "Start with the \(committed.count) committed for the PI.",
                          "Owners let advice and reports name the right person."],
                actions: [("Add to my questions", .question("Who owns the committed items that have no owner?", project: nil))]))
        }

        // 6. Initiatives whose epics have nothing under them.
        for ini in items where ini.isInitiative && !ini.isDone {
            let epics = book.children(of: ini.key).filter(\.isEpic)
            let empty = epics.filter { book.children(of: $0.key).isEmpty }
            if epics.count >= 2, empty.count == epics.count {
                out.append(JiraAdvice(id: "empty-\(ini.key)", weight: 50, title: "\(ini.key) \u{201C}\(ini.summary)\u{201D} has \(epics.count) epics and no stories",
                    reasons: ["Nothing under it can be planned or tracked yet.", "Ask the team for a first story on each, rather than writing them for the team."],
                    actions: [("Add to my questions", .question("What is the first story for each epic under \(ini.key)?", project: ini.project)),
                              ("Open \(ini.key)", .open(ini.key))]))
            }
        }

        // 7. Stories or tasks with no epic.
        let orphans = items.filter { $0.isWork && $0.parent == nil && !$0.isDone }
        if !orphans.isEmpty {
            out.append(JiraAdvice(id: "orphans", weight: 45, title: "\(orphans.count) stor\(orphans.count == 1 ? "y or task has" : "ies or tasks have") no epic",
                reasons: [orphans.prefix(4).map { "\($0.key) \($0.summary)" }.joined(separator: " · "), "Put each under an epic, or close it if it's a test or a duplicate."],
                actions: [("Open \(orphans[0].key)", .open(orphans[0].key))]))
        }

        // 8. Projects with no items yet.
        for p in book.emptyProjects where !book.items.contains(where: { $0.project == p }) {
            out.append(JiraAdvice(id: "sk-\(p)", weight: 40, title: "\(p) has no items yet: proposed starting structure",
                reasons: ["One Initiative, three outcome epics (set up, deliver, run and support) and one first story. Names are placeholders.",
                          "Add the slice, or shape it in Talk it through."],
                actions: [("Add the slice", .skeleton(project: p)), ("Talk it through", .talk("Help me shape a starting Jira structure for \(p).", key: nil))]))
        }

        let snoozed = Set(book.snoozed)
        return out.filter { !snoozed.contains($0.id) }.sorted { ($0.weight, $1.id) > ($1.weight, $0.id) }
    }

    /// Whether text names a component ("Network Services" also by "network"; "Data Platform" only in full).
    static func mentions(_ text: String, component c: String) -> Bool {
        let lc = c.lowercased()
        // Whole words only, so a short name ("UI", "Ops") doesn't match inside another word (Fable).
        if text.range(of: "\\b\(NSRegularExpression.escapedPattern(for: lc))\\b", options: .regularExpression) != nil { return true }
        let first = lc.split(separator: " ").first.map(String.init) ?? lc
        let generic: Set<String> = ["data", "product", "operations", "ops", "platform", "team", "the"]
        guard first.count > 4, !generic.contains(first) else { return false }
        return text.range(of: "\\b\(NSRegularExpression.escapedPattern(for: first))\\b", options: .regularExpression) != nil
    }
}

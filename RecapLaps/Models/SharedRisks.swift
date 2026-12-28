import Foundation

/// One risk on the pages of two projects, because its meeting covered both (0.42, approved 2026-12-28): shown once in Work with both names, and changed on both.
enum SharedRisks {
    struct Spot: Equatable { let project: String; let item: ProjectStatus.Item }

    /// The same words, or nearly, on another page and heard in the same meeting. Never one the user said is separate.
    static func same(_ a: ProjectStatus.Item, _ b: ProjectStatus.Item) -> Bool {
        guard a.id != b.id, a.kind == .risk, b.kind == .risk, a.apart != true, b.apart != true, a.closed == b.closed else { return false }
        let met = Set(a.sources.map(\.meetingID))
        guard b.sources.contains(where: { met.contains($0.meetingID) }) else { return false }
        return ChangeLines.sameThing(a.text, b.text)
    }

    /// Each risk once: the first page's, in the order given, with where else it is.
    static func groups(_ pages: [ProjectStatus]) -> [(first: Spot, also: [Spot])] {
        var out: [(first: Spot, also: [Spot])] = []
        for p in pages {
            for i in p.open(.risk) where i.outOfPlan != true {
                if let at = out.firstIndex(where: { g in g.first.project != p.name && !g.also.contains { $0.project == p.name } && same(g.first.item, i) }) { out[at].also.append(Spot(project: p.name, item: i)) }
                else { out.append((Spot(project: p.name, item: i), [])) }
            }
        }
        return out
    }
}

extension MeetingStore {
    /// Where else a risk is, by its id: every page's copy points at the others.
    private var sharedRisks: [UUID: [SharedRisks.Spot]] {
        once("sharedRisks") {
            var out: [UUID: [SharedRisks.Spot]] = [:]
            for g in SharedRisks.groups(productsInOrder + projects.filter { p in !productsInOrder.contains { $0.id == p.id } }) where !g.also.isEmpty {
                let all = [g.first] + g.also
                for s in all { out[s.item.id] = all.filter { $0.item.id != s.item.id } }
            }
            return out
        }
    }
    func twins(_ id: UUID) -> [SharedRisks.Spot] { sharedRisks[id] ?? [] }

    /// The copies a list leaves out, when it shows all of `shown`: each risk stays under the first of its projects.
    func repeatedRisks(among shown: [String]) -> Set<UUID> {
        var out = Set<UUID>()
        for (n, name) in shown.enumerated() {
            for i in project(named: name)?.items ?? [] where twins(i.id).contains(where: { t in shown.firstIndex(of: t.project).map { $0 < n } ?? false }) { out.insert(i.id) }
        }
        return out
    }

    /// They only look the same: each goes back to being its project's own.
    func separateRisk(_ id: UUID, in project: String) {
        editProject(project, label: "Two separate risks") { p in if let i = p.items.firstIndex(where: { $0.id == id }) { p.items[i].apart = true } }
    }
}

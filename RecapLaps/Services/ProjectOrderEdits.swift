import Foundation

/// The user's order of their projects (0.35): reading it, changing it, and what a meeting said about it.
@MainActor
extension MeetingStore {
    /// As every list of projects shows them: the user's order, else worst status first.
    var productsInOrder: [ProjectStatus] { once("productsInOrder") { ProjectOrder.sorted(products, order: ranking.projects) } }
    /// Teams' pages too, for updates: the user's order, then by name.
    var projectsForUpdates: [ProjectStatus] { ProjectOrder.sorted(projects, order: ranking.projects, byName: true) }
    var placedProjects: [ProjectStatus] { once("placedProjects") { ProjectOrder.placed(products, order: ranking.projects) } }
    private var places: [String: Int] { once("places") { Dictionary(placedProjects.enumerated().map { ($1.id, $0 + 1) }, uniquingKeysWith: { a, _ in a }) } }
    /// 1 for the first. Nil when there's no order, or it isn't placed yet.
    func place(of name: String) -> Int? { ranking.projects.isEmpty ? nil : project(named: name).flatMap { places[$0.id] } }

    /// For briefs, summaries, status updates and Ask. Empty with no order.
    var projectOrderText: String { ProjectOrder.text(placedProjects.map(\.name)) + ProjectOrder.portfolioText(portfolioPlaced.map(\.name)) + followText }

    func orderProjects(_ names: [String], label: String = "Set the order of your projects") {
        guard names.count > 1 else { return }
        changeRanking(label) { $0.projects = names }
    }

    /// Puts one project in a place. With no order yet, the rest keep the order they're shown in.
    func placeProject(_ name: String, at place: Int) {
        guard let p = project(named: name) else { return }
        orderProjects(ProjectOrder.moving(p.name, to: place, in: productsInOrder.map(\.name)), label: "\(p.name) is now #\(place)")
    }

    // MARK: The portfolio's order (0.41)

    /// The pages the portfolio's order places. Empty until the user sets one.
    var portfolioPlaced: [ProjectStatus] { once("portfolioPlaced") { ProjectOrder.placed(products, order: ranking.portfolio) } }
    func portfolioPlace(of name: String) -> Int? { project(named: name).flatMap { p in portfolioPlaced.firstIndex { $0.id == p.id }.map { $0 + 1 } } }
    /// For leaders: the order they care about when there is one, else the user's.
    var projectsForLeaders: [ProjectStatus] { ranking.portfolio.isEmpty ? projectsForUpdates : ProjectOrder.sorted(projects, order: ranking.portfolio, byName: true) }

    func orderPortfolio(_ names: [String], by who: String?) {
        guard names.count > 1 else { return }
        let who = who?.trimmingCharacters(in: .whitespacesAndNewlines)
        changeRanking("Set the portfolio\u{2019}s order") { $0.portfolio = names; $0.portfolioBy = who?.isEmpty == false ? who : nil }
    }
    func clearPortfolio() { changeRanking("Removed the portfolio\u{2019}s order") { $0.portfolio = []; $0.portfolioBy = nil } }

    var portfolioGap: ProjectOrder.Gap? {
        guard !ranking.portfolio.isEmpty, !ranking.projects.isEmpty else { return nil }
        return ProjectOrder.gap(mine: placedProjects.map(\.name), portfolio: portfolioPlaced.map(\.name), waiting: { n in
            let mine = keptMeetings.flatMap { m in (m.actions ?? []).filter { !$0.done && !$0.isDismissed && !$0.isMaybe && $0.mine == true && $0.counts(toward: n, in: m) }.map { _ in m.startedAt } }
            return (mine.count, mine.min().map { max(0, Int(Date().timeIntervalSince($0) / 86_400)) } ?? 0)
        }, fine: Set(ranking.portfolioFine))
    }
    func gapIsFine(_ g: ProjectOrder.Gap) { changeRanking("Kept your order") { $0.portfolioFine.append(g.id) } }

    var rankingSaved: Bool { !unsaved.contains("ranking") }

    // MARK: Heard in a meeting

    func recordOrderHeard(_ found: [(project: String, place: Int, said: String)], meeting: Meeting) {
        // An old meeting's summary written again says nothing about today's order.
        guard !found.isEmpty, Date().timeIntervalSince(meeting.startedAt) < 7 * 86_400 else { return }
        var r = ranking
        for f in found.prefix(3) {
            guard let p = project(named: f.project), let now = place(of: p.name), f.place != now, f.place <= placedProjects.count else { continue }
            r.heard.removeAll { ProjectStatus.key($0.project) == ProjectStatus.key(p.name) || Date().timeIntervalSince($0.at) > 60 * 86_400 }
            r.heard.append(.init(id: UUID(), project: p.name, place: f.place, said: String(f.said.prefix(200)), meetingID: meeting.id, at: Date()))
        }
        saveRankingQuietly(r)
    }

    /// The newest one still waiting for an answer, from a meeting that's still here.
    var orderHeard: RankFile.Heard? {
        ranking.heard.filter { h in !h.answered && place(of: h.project).map { $0 != h.place } == true && meeting(h.meetingID).map { !$0.isDeleted } == true }.max { $0.at < $1.at }
    }

    func answerOrderHeard(_ h: RankFile.Heard, move: Bool) {
        let answered: (inout RankFile) -> Void = { r in if let i = r.heard.firstIndex(where: { $0.id == h.id }) { r.heard[i].answered = true } }
        guard move, let p = project(named: h.project) else { changeRanking("Kept your order", answered); return }
        let names = ProjectOrder.moving(p.name, to: h.place, in: productsInOrder.map(\.name))
        changeRanking("\(p.name) is now #\(h.place)") { r in r.projects = names; answered(&r) }
    }

    // MARK: Where the work doesn't match

    private static let mismatchKey = "mismatchDay"
    /// At most one a day: once today's has been shown, no other takes its place.
    func mismatch(_ now: Date = Date()) -> ProjectOrder.Mismatch? {
        guard let m = ProjectOrder.mismatch(placedProjects, settled: { self.learned.isSettled($0, now: now) }, now: now) else { return nil }
        let had = (UserDefaults.standard.string(forKey: Self.mismatchKey) ?? "").components(separatedBy: "|")
        return had.count == 2 && had[0] == TodayLog.day(now) && had[1] != m.id ? nil : m
    }
    func shown(_ m: ProjectOrder.Mismatch) { UserDefaults.standard.set("\(TodayLog.day())|\(m.id)", forKey: Self.mismatchKey) }
    static var mismatchToday: String { UserDefaults.standard.string(forKey: mismatchKey) ?? "" }

    // MARK: Someone two projects want

    static func pullKey(_ p: AcrossProjects.Pull) -> String {
        "order:pull:" + p.id + ":" + p.items.map { ProjectStatus.key($0.project) + MeetingLibrary.key($0.what) }.sorted().joined(separator: "|")
    }
}

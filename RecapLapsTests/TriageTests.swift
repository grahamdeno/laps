import XCTest
@testable import RecapLaps

/// 0.23: Jira triage and the PI plan. Everything here is made up.
final class TriageTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_798_300_000)
    private let day: TimeInterval = 86_400

    private func item(_ n: Int, _ t: String, type: String = "Story", priority: String? = nil, ago: Double = 100, _ change: (inout JiraItem) -> Void = { _ in }) -> JiraItem {
        var i = JiraItem(key: "ORN-\(n)", summary: t, type: type, status: "To Do")
        i.priority = priority
        i.created = now.addingTimeInterval(-ago * day)
        change(&i)
        return i
    }
    private func build(_ items: [JiraItem], _ t: TriageBook = TriageBook(), plan: PIPlan? = nil, meetings: [Meeting] = []) -> Triage {
        var b = JiraBook()
        b.items = items
        return Triage.build(b, t, plan: plan, meetings: meetings, pages: [], pageFor: [:], areas: [], now: now)
    }
    private func plan(_ o: [Objective]) -> PIPlan { PIPlan(name: "PI 7", start: now.addingTimeInterval(-day), end: now.addingTimeInterval(60 * day), objectives: o) }
    private func only(_ t: Triage, _ n: Int) -> TriageLook? { (t.fresh + t.older).first { $0.id == "ORN-\(n)" } }

    // MARK: Priority

    func testAgeNeverRaisesAPriority() {
        let t = build([item(1, "Rewrite the export screen", ago: 2), item(2, "Change the page footer", ago: 900)])
        XCTAssertEqual(only(t, 1)?.suggested, .low)
        XCTAssertEqual(only(t, 2)?.suggested, .low)
        XCTAssertEqual(only(t, 2)?.age, 900)
        XCTAssertEqual(only(t, 2)?.advice, .close)
    }

    func testHighWhenOthersWaitOrADateIsClose() {
        let t = build([item(1, "Fix the copy test"), item(2, "Copy everything") { $0.links = [JiraLink(relation: "depends on", key: "ORN-1")] },
                       item(3, "Send the notice") { $0.targetEnd = self.now.addingTimeInterval(5 * self.day) }, item(4, "Later thing") { $0.targetEnd = self.now.addingTimeInterval(40 * self.day) }])
        XCTAssertEqual(only(t, 1)?.suggested, .high)
        XCTAssertEqual(only(t, 1)?.waiting, ["ORN-2"])
        XCTAssertEqual(only(t, 3)?.suggested, .high)
        XCTAssertEqual(only(t, 4)?.suggested, .medium)
        // Someone who waits on something finished isn't waiting.
        XCTAssertTrue(build([item(1, "Fix the copy test"), item(2, "Copy everything") { $0.links = [JiraLink(relation: "depends on", key: "ORN-1")]; $0.status = "Done" }]).older.allSatisfy { $0.waiting.isEmpty })
    }

    func testThePlanDecidesMediumAndLow() {
        let p = plan([Objective(title: "Search finds closed records", value: 7)])
        let t = build([item(1, "Search shows closed records", type: "Bug"), item(2, "Search filter for closed records"), item(3, "New colors") { $0.sprint = "Sprint 1" }], plan: p)
        XCTAssertEqual(only(t, 1)?.suggested, .high)
        XCTAssertEqual(only(t, 2)?.suggested, .medium)
        XCTAssertEqual(only(t, 3)?.suggested, .low)
        XCTAssertEqual(t.outside.map(\.id), ["ORN-3"])
    }

    func testTheUsersPlaceForAnItemWins() {
        var o = Objective(title: "Search finds closed records")
        o.not = ["ORN-1"]
        o.keys = ["ORN-2"]
        XCTAssertFalse(o.matches(item(1, "Search finds closed records"), epic: nil))
        XCTAssertTrue(o.matches(item(2, "Something else"), epic: nil))
        XCTAssertFalse(Objective.alike("Search records", "Search page"), "one shared word is no match")
    }

    func testRulesCanBeTurnedOff() {
        var t = TriageBook()
        t.rules.whenWaiting = false
        t.rules.days = 2
        let r = build([item(1, "Fix the copy test"), item(2, "Copy everything") { $0.links = [JiraLink(relation: "depends on", key: "ORN-1")]; $0.targetEnd = self.now.addingTimeInterval(5 * self.day) }], t)
        XCTAssertEqual(only(r, 1)?.suggested, .low)
        XCTAssertEqual(only(r, 2)?.suggested, .medium)
    }

    func testJirasOwnNames() {
        XCTAssertEqual(JiraPriority(jira: "Blocker"), .high)
        XCTAssertEqual(JiraPriority(jira: " Major "), .medium)
        XCTAssertEqual(JiraPriority(jira: "Lowest"), .low)
        XCTAssertNil(JiraPriority(jira: "Unprioritized"))
    }

    // MARK: Piles

    func testNewOlderAndDecided() {
        var t = TriageBook()
        t.marks = [TriageMark(key: "ORN-3", answer: .keep, at: now.addingTimeInterval(-10 * day)), TriageMark(key: "ORN-4", answer: .keep, at: now.addingTimeInterval(-100 * day))]
        let r = build([item(1, "One", ago: 3), item(2, "Two", ago: 30), item(3, "Three"), item(4, "Four"), item(5, "Five") { $0.status = "Done" }, item(6, "Six", type: "Epic")], t)
        XCTAssertEqual(r.fresh.map(\.id), ["ORN-1"])
        XCTAssertEqual(Set(r.older.map(\.id)), ["ORN-2", "ORN-4"])
        XCTAssertEqual(r.open, 4)
    }

    func testTheYoungerOfTwoAlikeIsTheDuplicate() {
        let r = build([item(9, "Export runs slowly on Mondays", type: "Bug", ago: 20), item(1, "Export runs slowly", type: "Bug", ago: 200)])
        XCTAssertEqual(only(r, 9)?.twin?.key, "ORN-1")
        XCTAssertEqual(only(r, 9)?.advice, .duplicate)
        XCTAssertNil(only(r, 1)?.twin)
    }

    func testTooManyHigh() {
        let r = build((1...10).map { item($0, "Item number \($0)", priority: $0 <= 6 ? "High" : "Low") })
        XCTAssertEqual(r.high.count, 6)
        XCTAssertEqual(r.room, 2)
        XCTAssertTrue(r.tooManyHigh)
    }

    // MARK: Import and the change list

    func testPriorityAndCreatedAreRead() throws {
        let csv = "Issue key,Summary,Issue Type,Status,Priority,Created\nORN-1,One,Bug,To Do,Highest,2026-05-26 09:12\n"
        let i = try XCTUnwrap(JiraImport.parseCSV(csv).first)
        XCTAssertEqual(JiraPriority(jira: i.priority), .high)
        XCTAssertNotNil(i.created)
    }

    func testAChangeLeavesTheListOnceJiraHasIt() {
        var b = JiraBook()
        b.items = [item(1, "One", priority: "High") { $0.status = "Closed" }]
        b.importedAt = now
        b.changes = [JiraChange(kind: .update, key: "ORN-1", field: "Priority", from: "High", to: "Low"), JiraChange(kind: .update, key: "ORN-1", field: "Status", from: "To Do", to: "Closed"),
                     JiraChange(kind: .update, key: "ORN-1", field: "Assignee", from: "", to: "Dana Reyes")]
        _ = b.take([item(1, "One", priority: "Low") { $0.status = "Done" }], source: "x")
        XCTAssertEqual(b.changes.map(\.field), ["Assignee"])
        XCTAssertEqual(b.item("ORN-1")?.assignee, "Dana Reyes", "still waiting, so the app keeps it on top")
    }

    // MARK: The plan

    func testReadingAPlan() throws {
        let p = try XCTUnwrap(PlanPrompt.parse(#"```{"name":"PI 7","start":"2027-01-06","end":"2027-03-14","objectives":[{"title":"Cut over","team":"Orion","value":9,"committed":true},{"title":"Cut over","team":"orion"},{"title":"Training","committed":false,"value":300,"unsure":"Value 3 or 8"},{"team":"x"}]}```"#))
        XCTAssertEqual(p.objectives.map(\.title), ["Cut over", "Training"])
        XCTAssertEqual(p.objectives[1].value, 100)
        XCTAssertEqual(p.objectives[1].unsure, "Value 3 or 8")
        XCTAssertNotNil(p.start)
        XCTAssertNil(PlanPrompt.parse(#"{"objectives":[]}"#))
    }

    func testThePlanInUseIsTheOneForToday() {
        var b = TriageBook()
        b.plans = [PIPlan(name: "Old", start: now.addingTimeInterval(-100 * day), end: now.addingTimeInterval(-30 * day)), plan([]), PIPlan(name: "Next", start: now.addingTimeInterval(70 * day), end: now.addingTimeInterval(140 * day))]
        XCTAssertEqual(b.plan(now)?.name, "PI 7")
        XCTAssertEqual(b.plan(now.addingTimeInterval(65 * day))?.name, "Next")
    }

    func testTwoDevicesKeepBothAnswers() throws {
        var a = TriageBook(), b = TriageBook()
        a.marks = [TriageMark(key: "ORN-1", answer: .keep, at: now)]
        b.marks = [TriageMark(key: "ORN-1", answer: .close, at: now.addingTimeInterval(9)), TriageMark(key: "ORN-2", answer: .next, at: now)]
        let m = TriageBook.merge(mine: a, theirs: b, base: nil)
        XCTAssertEqual(m.marks.count, 2)
        XCTAssertEqual(m.mark("ORN-1")?.answer, .close)
        XCTAssertEqual(try JSONDecoder().decode(TriageBook.self, from: Data("{}".utf8)), TriageBook())
    }

    // MARK: Google Drive

    func testOnlyWhatOthersCanUseGoesToDrive() {
        let p = plan([Objective(title: "Cut over", team: "ORION", value: 9), Objective(title: "Home page", committed: false)])
        let run = JobRun(kind: .premortem, title: "Pre-mortem for ORION", parts: [JobPart(title: "Nobody was free")])
        let docs = LivingDocs.more(plan: p, runs: [run], stories: [], maps: [], before: [])
        XCTAssertEqual(docs.map(\.id), ["plan", "made"])
        XCTAssertTrue(docs[0].body.contains("Cut over, ORION, business value 9"))
        XCTAssertTrue(docs[1].body.contains("Nobody was free"))
        // A plan taken away is written over, so the old one never reads as current; one never saved isn't made.
        let none = LivingDocs.more(plan: nil, runs: [], stories: [], maps: [], before: ["plan"])
        XCTAssertEqual(none.map(\.id), ["plan"])
        XCTAssertTrue(none[0].body.contains("no PI plan"))
    }
}

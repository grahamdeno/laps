import XCTest
@testable import RecapLaps

/// The documents kept current in Drive (0.9.9): what's true now, and nothing finished, hidden or half loaded.
final class LivingDocsTests: XCTestCase {
    private let day = Date(timeIntervalSince1970: 1_790_000_000)

    private func meeting(_ actions: [ActionItem], title: String = "Shed review") -> Meeting {
        var m = Meeting.new(startedAt: day)
        m.title = title
        m.actions = actions
        return m
    }

    private func action(_ text: String, done: Bool = false, owner: String? = nil, mine: Bool? = nil, project: String? = "ORION") -> ActionItem {
        var a = ActionItem(id: UUID(), text: text, done: done)
        a.owner = owner
        a.mine = mine
        a.project = project
        return a
    }

    private func item(_ kind: ProjectStatus.Kind, _ text: String, closed: Bool = false) -> ProjectStatus.Item {
        ProjectStatus.Item(id: UUID(), kind: kind, text: text, heardCount: 1, confirmed: true, closed: closed, sources: [], updatedAt: day)
    }

    func testOpenNowLeavesOutWhatIsFinishedOrPutAside() {
        var dismissed = action("Paint the fence")
        dismissed.dismissed = "discussion"
        var maybe = action("Buy a kettle")
        maybe.kind = "maybe"
        let m = meeting([action("Send the plan", mine: true), action("Order the wood", done: true, mine: true), dismissed,
                         action("Check the roof", owner: "Dana"), action("Find a key", owner: "unknown"), maybe])
        let body = LivingDocs.openNow(projects: [], meetings: [m]).body
        XCTAssertFalse(body.contains("Order the wood"))
        XCTAssertFalse(body.contains("Paint the fence"))
        XCTAssertTrue(body.contains("Dana: Check the roof"))
        let parts = ["Actions with nobody named", "Find a key", "Ideas nobody took on", "Buy a kettle"]
        let places = parts.compactMap { body.range(of: $0)?.lowerBound }
        XCTAssertEqual(places.count, parts.count)
        XCTAssertEqual(places, places.sorted())
    }

    func testADeletedMeetingsActionsAreLeftOut() {
        var m = meeting([action("Send the plan", mine: true)])
        m.deletedAt = day
        XCTAssertFalse(LivingDocs.openNow(projects: [], meetings: [m]).body.contains("Send the plan"))
    }

    func testAProjectPageSaysWhatIsTrueNow() {
        var p = ProjectStatus(name: "ORION", level: .atRisk, updatedAt: day)
        p.levelSetByUser = true
        p.levelReason = "The wood is late"
        p.position = [.init(id: UUID(), text: "We keep the old door", addedAt: day)]
        var risk = item(.risk, "Rain <before> the roof")
        risk.roam = "owned"
        risk.roamOwner = "Priya"
        risk.likelihood = 3
        risk.impact = 2
        var outside = item(.risk, "The old door may stick")
        outside.outOfPlan = true
        p.items = [risk, outside, item(.decision, "Use cedar"), item(.milestone, "Roof on; Jan 9"), item(.milestone, "Floor laid", closed: true)]
        let m = meeting([action("Call the yard", owner: "Ravi"), action("Other work", owner: "Ravi", project: "BEACON")])
        let body = LivingDocs.project(p, meetings: [m]).body
        XCTAssertTrue(body.contains("At risk (set by the reader)"))
        XCTAssertTrue(body.contains("Why: The wood is late"))
        XCTAssertTrue(body.contains("We keep the old door"))
        XCTAssertTrue(body.contains("Rain &lt;before&gt; the roof: Owned, owner Priya, likelihood high, impact medium"))
        XCTAssertTrue(body.contains("Ravi: Call the yard"))
        XCTAssertFalse(body.contains("Other work"))
        func at(_ s: String) -> String.Index { body.range(of: s)?.lowerBound ?? body.endIndex }
        XCTAssertLessThan(at("outside this plan"), at("The old door may stick"))
        XCTAssertLessThan(at("Finished or no longer true"), at("Floor laid"))
        XCTAssertLessThan(at("Floor laid"), body.endIndex)
    }

    func testTeamReferenceSaysWhatIsNotConfirmed() {
        let body = LivingDocs.team(people: [Person(name: "Dana Fox", role: "Design lead")],
                                   glossary: [GlossaryTerm(term: "COMET", meaning: "The new shed"),
                                              GlossaryTerm(term: "Cutover", meaning: "Moving day", addedFrom: "Shed review")]).body
        XCTAssertTrue(body.contains("Dana Fox: Design lead"))
        XCTAssertTrue(body.contains("<li>COMET: The new shed</li>"))
        XCTAssertTrue(body.contains("Cutover: Moving day (the AI's understanding, not confirmed)"))
    }

    func testOnlyChangedWordsAreSavedAgainAndEachOnceADay() {
        let a = LivingDoc(id: "open", name: "Jonas · open now", body: "<p>One</p>")
        XCTAssertNotEqual(a.html(now: day), a.html(now: day + 86_400))
        let saved = ["open": a.fingerprint], checked = ["open": day]
        XCTAssertTrue(LivingDocs.plan([a], saved: saved, checked: checked, missing: [:], now: day + 60).save.isEmpty)
        XCTAssertEqual(LivingDocs.plan([a], saved: saved, checked: checked, missing: [:], now: day + 90_000).save, [a])
        var b = a
        b.body = "<p>Two</p>"
        XCTAssertEqual(LivingDocs.plan([b], saved: saved, checked: checked, missing: [:], now: day + 60).save, [b])
    }

    func testAMissingProjectIsMarkedOnlyAfterADayAndNeverWhenNoneIsLeft() {
        let old = LivingDocs.project(ProjectStatus(name: "BEACON", updatedAt: day), meetings: [])
        let here = LivingDocs.project(ProjectStatus(name: "ORION", updatedAt: day), meetings: [])
        var saved = [old.id: old.fingerprint, here.id: here.fingerprint]
        let first = LivingDocs.plan([here], saved: saved, checked: [here.id: day], missing: [:], now: day)
        XCTAssertTrue(first.retire.isEmpty)
        XCTAssertEqual(first.missing, [old.id: day])
        // Rebuild cleared every page: nothing is marked, however long it takes.
        XCTAssertTrue(LivingDocs.plan([], saved: saved, checked: [:], missing: first.missing, now: day + 900_000).retire.isEmpty)
        // Back before the day is over: forgotten.
        XCTAssertTrue(LivingDocs.plan([here, old], saved: saved, checked: [:], missing: first.missing, now: day + 60).missing.isEmpty)
        let later = LivingDocs.plan([here], saved: saved, checked: [here.id: day], missing: first.missing, now: day + 86_400)
        XCTAssertEqual(later.retire.map(\.id), [old.id])
        XCTAssertFalse(later.retire[0].html().contains("this is right"))
        // After signing in to Google again nothing counts as saved, but a page that's gone is still marked.
        XCTAssertEqual(LivingDocs.plan([here], saved: [old.id: "", here.id: ""], checked: [:], missing: first.missing, now: day + 86_400).retire.map(\.id), [old.id])
        saved[old.id] = later.retire.first?.fingerprint
        XCTAssertTrue(LivingDocs.plan([here], saved: saved, checked: [:], missing: later.missing, now: day + 90_000).retire.isEmpty)
        XCTAssertTrue(LivingDocs.plan([here, old], saved: saved, checked: [old.id: day], missing: [:], now: day + 60).save.contains(old))
    }

    func testWhatTheAppShowsAsMaybeIsntACommitment() {
        let m = meeting([action("Look at new paint colours", mine: true)])
        let body = LivingDocs.openNow(projects: [], meetings: [m], examples: ["Look at new paint colours"]).body
        XCTAssertFalse(body.contains("The reader's own actions"))
        XCTAssertTrue(body.contains("Ideas nobody took on"))
    }

    func testASuggestedRiskOwnerSaysSo() {
        var p = ProjectStatus(name: "ORION", updatedAt: day)
        var risk = item(.risk, "Rain before the roof")
        risk.roam = "owned"
        risk.roamOwner = "Priya"
        risk.roamSuggested = true
        p.items = [risk]
        XCTAssertTrue(LivingDocs.project(p, meetings: []).body.contains("owner Priya (suggested by the AI, not confirmed)"))
    }

    @MainActor
    func testAFileStillInICloudHoldsTheDocumentsBack() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let waiting = dir.appendingPathComponent(".meeting-\(UUID().uuidString).json.icloud")
        try Data("x".utf8).write(to: waiting)
        try Data("not json".utf8).write(to: dir.appendingPathComponent("meeting-\(UUID().uuidString).json"))
        try Data("not json".utf8).write(to: dir.appendingPathComponent("people.json"))
        let store = MeetingStore(directory: dir)
        XCTAssertTrue(store.stillArriving)
        XCTAssertFalse(store.teamReadable)
        try FileManager.default.removeItem(at: waiting)
        store.load()
        XCTAssertFalse(store.stillArriving)   // a damaged file never holds them back for good
    }

    func testAProjectsTagIsShortWhateverItsName() {
        let id = LivingDocs.projectID(String(repeating: "It's a long name ", count: 20))
        XCTAssertLessThan(id.count, 60)
        XCTAssertFalse(id.contains("'"))
        XCTAssertEqual(LivingDocs.projectID("ORION"), LivingDocs.projectID("orion"))
    }
}

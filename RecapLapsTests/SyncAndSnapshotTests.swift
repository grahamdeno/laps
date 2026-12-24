import XCTest
@testable import RecapLaps

// 0.9.5. Every name, project and item here is made up.

final class InviteTests: XCTestCase {
    func testNamesGoShort() {
        XCTAssertEqual(TeamName.short("Dana Reyes"), "Dana R.")
        XCTAssertEqual(TeamName.short("Reyes, Dana (Contractor)"), "Dana R.")
        XCTAssertEqual(TeamName.short("dana.reyes@example.com"), "Dana R.")
        XCTAssertEqual(TeamName.short("Dana"), "Dana")
        XCTAssertEqual(TeamName.short("Ravi S."), "Ravi S.")
        XCTAssertEqual(TeamName.short("Dana Reyes <dana@example.com>"), "Dana R.")
        XCTAssertEqual(TeamName.short("dreyes@example.com"), "D.", "a surname never goes whole")
        XCTAssertEqual(TeamName.short("Dr. Dana Reyes"), "Dana R.")
        XCTAssertEqual(TeamName.owner("Dana Reyes and Ravi Shah"), "Dana R. and Ravi S.")
        XCTAssertEqual(TeamName.owner("Dana Reyes, Ravi Shah"), "Dana R., Ravi S.")
        XCTAssertEqual(TeamName.owner("Reyes, Dana"), "Dana R.")
        for role in ["The design team", "Database lead", "Program Manager"] { XCTAssertEqual(TeamName.owner(role), role) }
    }

    func testOwnersNeverGoOutInFull() {
        var m = Meeting.new(startedAt: Date())
        m.summary = "S"
        let a = ActionItem(id: UUID(), text: "Fix the copy", done: false, owner: "Dana Reyes")
        m.actions = [a]
        var p = ProjectStatus(name: "ORION", updatedAt: Date())
        p.items = [.init(id: UUID(), kind: .risk, text: "One tester", heardCount: 1, confirmed: false, closed: false, sources: [],
                         updatedAt: Date(), roam: "owned", roamOwner: "Ravi Shah")]
        let status = BriefPrompt.statusUpdate(project: p, meeting: m)!
        XCTAssertTrue(status.ask.contains("Dana R.") || status.meetingSoFar.contains("Dana R."))
        for text in [status.ask, status.meetingSoFar, status.background] {
            XCTAssertFalse(text.contains("Reyes") || text.contains("Shah"))
        }
        var t = Discussion.Turn(id: UUID(), askedAt: Date(), question: "Write it", answer: "Done.")
        t.draft = MailDraft(kind: .email, to: ["Dana Reyes"], subject: "Copy", body: "Hello")
        let chat = ActionChatPrompt.request(action: a, meeting: m, question: "Shorter", earlier: [t], glossary: [], people: [], readerName: "")
        for text in [chat.ask, chat.meetingSoFar, chat.background] { XCTAssertFalse(text.contains("Reyes")) }
    }

    func testTheInviteNeverSitsWithTheInstructions() {
        var m = Meeting.new(startedAt: Date())
        m.agenda = "Agree the cutover date"
        m.laps = [Lap(id: UUID(), number: 1, startedAt: Date(), endedAt: Date(), transcript: "Hello", brief: nil, briefError: nil)]
        let r = BriefPrompt.lapBrief(meeting: m, lapNumber: 1, past: [], glossary: [])!
        XCTAssertFalse((r.instructions + r.background).contains("cutover"))
    }

    func testAgendaDropsWhatOnlyJoinsTheCall() {
        let raw = """
        Agenda: agree the cutover date and who tests.<br>Then: password reset policy.
        ________________________________
        Microsoft Teams meeting
        Join on your computer: https://teams.example.com/l/meetup/123
        Meeting ID: 234 555 019 22
        Passcode: xY7
        +1 910-555-0142,,55501# United States
        +19105550142,,87654321098#,,,,*123456# US
        zoom.example.us/j/9876543210?pwd=abc
        Sprint 12, 13, 14, 15 plans
        Questions to dana@example.com
        """
        let a = MeetingInvite.agenda(raw)!
        XCTAssertTrue(a.contains("agree the cutover date"))
        XCTAssertTrue(a.contains("password reset policy"), "a real topic stays")
        XCTAssertTrue(a.contains("Sprint 12, 13, 14, 15"))
        for gone in ["http", "Meeting ID", "Passcode", "555", "123456", "pwd", "example.com", "Microsoft Teams meeting", "<br>"] {
            XCTAssertFalse(a.contains(gone), gone)
        }
        XCTAssertNil(MeetingInvite.agenda("https://zoom.example.com/j/1"))
        XCTAssertNil(MeetingInvite.agenda(nil))
        XCTAssertLessThanOrEqual(MeetingInvite.agenda(String(repeating: "Plan the garden. ", count: 400))!.count, MeetingInvite.maxAgenda)
    }

    func testInviteTextFollowsItsSwitchesAndLeavesTheReaderOut() {
        var m = Meeting.new(startedAt: Date())
        m.attendees = ["Dana Reyes", "Pat Morgan"]
        m.agenda = "Agree the date"
        let people = [Person(name: "Dana Reyes", role: "Database lead")]
        let both = MeetingInvite.text(m, people: people, names: true, agenda: true, me: "Pat Morgan")
        XCTAssertTrue(both.contains("Dana R.: Database lead"))
        XCTAssertFalse(both.contains("Reyes"), "never the full name")
        XCTAssertFalse(both.contains("Pat"))
        XCTAssertTrue(both.contains("Agree the date"))
        XCTAssertEqual(MeetingInvite.text(m, people: people, names: false, agenda: false, me: ""), "")
        XCTAssertFalse(MeetingInvite.text(m, people: people, names: false, agenda: true, me: "").contains("Dana"))
    }

    func testOtherSpeakerOnlyInAOneOnOne() {
        XCTAssertEqual(MeetingInvite.otherSpeaker("other speaker", attendees: ["Dana Reyes"], me: "Pat"), "Dana Reyes")
        XCTAssertNil(MeetingInvite.otherSpeaker("other speaker", attendees: ["Dana Reyes", "Ravi Shah"], me: "Pat"))
        XCTAssertNil(MeetingInvite.otherSpeaker("Dana", attendees: ["Dana Reyes"], me: "Pat"))
    }

    func testShortNamesFindTheirPerson() {
        let people = [Person(name: "Sam Ortiz", role: ""), Person(name: "Sam Kline", role: ""), Person(name: "Dana Hartwell", role: "")]
        XCTAssertEqual(MeetingFocus.matchPerson("Sam K.", people: people)?.name, "Sam Kline")
        XCTAssertEqual(MeetingFocus.matchPerson("Dana H.", people: people)?.name, "Dana Hartwell")
        XCTAssertNil(MeetingFocus.matchPerson("Dana R.", people: people), "another Dana isn't guessed")
    }

    func testPromptsCarryShortPeopleAndSpeakers() {
        let bg = BriefPrompt.background(past: [], glossary: [], people: [Person(name: "Dana Reyes", role: "Database lead")])
        XCTAssertTrue(bg.contains("Dana R.: Database lead"))
        XCTAssertFalse(bg.contains("Reyes"))
    }

    func testOlderMeetingLoadsWithoutAnAgenda() throws {
        let data = try MeetingStore.encoder.encode(Meeting.new(startedAt: Date()))
        XCTAssertNil(try MeetingStore.decoder.decode(Meeting.self, from: data).agenda)
    }
}

final class KeyAndReadAloudTests: XCTestCase {
    func testAKeyFromBeforeIsSharedOnceAndADifferentOneIsLeftAlone() {
        XCTAssertEqual(Keychain.move(local: nil, synced: "a"), .nothing)
        XCTAssertEqual(Keychain.move(local: "a", synced: nil), .share)
        XCTAssertEqual(Keychain.move(local: "a", synced: "a"), .dropLocal)
        XCTAssertEqual(Keychain.move(local: "a", synced: "b"), .keepBoth)
    }

    func testHeadphonesAreAskedForOnce() {
        XCTAssertTrue(ReadAloudNote.needsHeadphones(on: true, headphones: false, alreadySaid: false))
        XCTAssertFalse(ReadAloudNote.needsHeadphones(on: true, headphones: false, alreadySaid: true))
        XCTAssertFalse(ReadAloudNote.needsHeadphones(on: true, headphones: true, alreadySaid: false))
        XCTAssertFalse(ReadAloudNote.needsHeadphones(on: false, headphones: false, alreadySaid: false))
        XCTAssertTrue(ReadAloudNote.settings.contains("On the device that's recording, through headphones only"))
    }
}

final class SyncMergeTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_798_000_000)
    private let a = UUID(), b = UUID(), c = UUID()

    // MARK: Rankings

    func testEachOrderMergesOnItsOwn() {
        var base = RankFile(); base.list = [a, b]; base.payoff = [a, b]; base.updatedAt = t0
        var mine = base; mine.list = [b, a]; mine.touch(since: base, now: t0 + 10)
        var theirs = base; theirs.payoff = [b, a]; theirs.decided = [c]; theirs.touch(since: base, now: t0 + 20)
        for m in [RankFile.merge(mine: mine, theirs: theirs, base: base), RankFile.merge(mine: theirs, theirs: mine, base: nil)] {
            XCTAssertEqual(m.list, [b, a])
            XCTAssertEqual(m.payoff, [b, a])
            XCTAssertEqual(m.decided, [c])
        }
    }

    func testUndoingADecisionSticks() {
        var base = RankFile(); base.decided = [a, b]
        var mine = base; mine.decided = [a]
        var theirs = base; theirs.decided = [a, b, c]
        XCTAssertEqual(Set(RankFile.merge(mine: mine, theirs: theirs, base: base).decided), [a, c])
        mine.decided = []; theirs = base
        XCTAssertEqual(RankFile.merge(mine: mine, theirs: theirs, base: base).decided, [])
    }

    // MARK: Project pages

    private func risk(_ id: UUID, _ text: String, meeting: UUID) -> ProjectStatus.Item {
        ProjectStatus.Item(id: id, kind: .risk, text: text, heardCount: 1, confirmed: false, closed: false,
                           sources: [.init(meetingID: meeting, meetingTitle: "Standup", date: t0, heard: nil)], updatedAt: t0)
    }

    private func page() -> ProjectStatus {
        var p = ProjectStatus(name: "ORION", level: .onTrack, note: "Fine.", updatedAt: t0)
        p.items = [risk(a, "One tester", meeting: c)]
        p.meetingIDs = [c]
        p.lastMeetingID = c
        p.lastMeetingDate = t0
        return p
    }

    func testARiskScoredOnOneDeviceSurvivesAMeetingOnTheOther() {
        let base = page()
        var ipad = base
        ipad.items[0].likelihood = 3; ipad.items[0].impact = 2; ipad.items[0].roam = "owned"; ipad.items[0].roamSuggested = false
        ipad.position = [.init(id: b, text: "Not our date", addedAt: t0)]
        ipad.updatedAt = t0 + 10
        var iphone = base
        let m2 = UUID()
        iphone.items[0].heardCount = 2
        iphone.items[0].sources.append(.init(meetingID: m2, meetingTitle: "Review", date: t0 + 20, heard: nil))
        iphone.items.append(risk(b, "Late parts", meeting: m2))
        iphone.meetingIDs.append(m2); iphone.lastMeetingID = m2; iphone.lastMeetingDate = t0 + 20
        iphone.level = .atRisk; iphone.levelChangedAt = t0 + 20; iphone.updatedAt = t0 + 20
        for m in [ProjectStatus.merge(mine: ipad, theirs: iphone, base: base), ProjectStatus.merge(mine: iphone, theirs: ipad, base: nil)] {
            let r = m.items.first { $0.id == a }!
            XCTAssertEqual(r.roam, "owned")
            XCTAssertEqual(r.likelihood, 3)
            XCTAssertEqual(r.heardCount, 2)
            XCTAssertEqual(m.items.count, 2)
            XCTAssertEqual(m.level, .atRisk)
            XCTAssertEqual(m.position.count, 1)
            XCTAssertEqual(Set(m.meetingIDs), [c, m2])
        }
    }

    func testARejectedLineAndADecidedChangeStayGone() {
        var base = page()
        let p = ProjectStatus.Proposal(id: b, action: .add, itemID: a, kind: .risk, text: "One tester", heard: nil, meetingID: c,
                                       meetingTitle: "Standup", date: t0)
        base.proposals = [p]
        var rejected = StatusBook.reject(b, in: base); rejected.updatedAt = t0 + 10
        var other = base; other.aliases = ["Orion cutover"]; other.updatedAt = t0 + 5
        let m = ProjectStatus.merge(mine: other, theirs: rejected, base: base)
        XCTAssertTrue(m.items.isEmpty)
        XCTAssertTrue(m.proposals.isEmpty)
        XCTAssertEqual(m.aliases, ["Orion cutover"])
        XCTAssertTrue(ProjectStatus.merge(mine: other, theirs: rejected, base: nil).items.isEmpty, "the newer page read the meeting and dropped it")

        let confirmed = StatusBook.confirm(b, in: base)
        let n = ProjectStatus.merge(mine: confirmed, theirs: other, base: nil)
        XCTAssertTrue(n.proposals.isEmpty, "decided on one device is decided")
        XCTAssertTrue(n.items[0].confirmed)
    }

    func testTheStatusChangedLastWins() {
        let base = page()
        var mine = base; mine.level = .offTrack; mine.levelSetByUser = true; mine.levelReason = "Missed"; mine.levelChangedAt = t0 + 30; mine.updatedAt = t0 + 30
        var theirs = base; theirs.level = .atRisk; theirs.levelChangedAt = t0 + 10; theirs.updatedAt = t0 + 60
        let m = ProjectStatus.merge(mine: mine, theirs: theirs, base: base)
        XCTAssertEqual(m.level, .offTrack)
        XCTAssertEqual(m.levelSetByUser, true)
    }

    // MARK: Jira

    private func item(_ key: String, _ summary: String, type: String = "Story") -> JiraItem { JiraItem(key: key, summary: summary, type: type, status: "To Do") }

    private func book() -> JiraBook {
        var j = JiraBook()
        _ = j.take([item("ACME-1", "Water the beds"), item("ACME-2", "Buy a hose")], source: "a.doc", now: t0)
        return j
    }

    private func change(_ j: inout JiraBook, _ key: String, ac: String, at: Date) {
        let i = j.items.firstIndex { $0.key == key }!
        let c = JiraChange(kind: .update, key: key, field: "Acceptance Criteria", from: j.items[i].acceptance, to: ac, at: at)
        JiraBook.apply(c, to: &j.items[i])
        j.changes.append(c)
        j.updatedAt = at
    }

    private func propose(_ j: inout JiraBook, _ summary: String, at: Date) {
        var it = item("NEW-\(j.nextNew)", summary, type: "Epic"); it.proposed = true; it.projectKey = "ACME"
        j.items.append(it)
        j.changes.append(JiraChange(kind: .create, key: it.key, field: "ACME", to: summary, at: at))
        j.nextNew += 1
        j.updatedAt = at
    }

    func testAnImportOnOneDeviceKeepsTheOthersDrafts() {
        let base = book()
        var mac = base
        _ = mac.take([item("ACME-1", "Water the beds daily"), item("ACME-2", "Buy a hose"), item("ACME-3", "Plant bulbs")], source: "b.doc", now: t0 + 100)
        var ipad = base
        change(&ipad, "ACME-1", ac: "[ ] Beds are wet", at: t0 + 50)
        for m in [JiraBook.merge(mine: mac, theirs: ipad, base: base), JiraBook.merge(mine: ipad, theirs: mac, base: nil)] {
            XCTAssertEqual(m.items.count, 3)
            XCTAssertEqual(m.item("ACME-1")?.summary, "Water the beds daily")
            XCTAssertEqual(m.item("ACME-1")?.acceptance, "[ ] Beds are wet")
            XCTAssertEqual(m.changes.count, 1)
        }
    }

    func testTwoProposalsWithTheSameNumberBothStay() {
        let base = book()
        var x = base, y = base
        propose(&x, "Build a shed", at: t0 + 1)
        propose(&y, "Dig a pond", at: t0 + 2)
        let m = JiraBook.merge(mine: x, theirs: y, base: base)
        let proposed = m.items.filter(\.proposed)
        XCTAssertEqual(Set(proposed.map(\.summary)), ["Build a shed", "Dig a pond"])
        XCTAssertEqual(Set(proposed.map(\.key)).count, 2)
        XCTAssertEqual(m.item("NEW-1")?.summary, "Build a shed", "this device's number doesn't move")
        XCTAssertEqual(Set(m.changes.map(\.key)), Set(proposed.map(\.key)))
        XCTAssertGreaterThan(m.nextNew, 2)
    }

    func testTakingBackAChangeSticks() {
        var base = book()
        change(&base, "ACME-1", ac: "[ ] Beds are wet", at: t0 + 1)
        var back = base
        back.changes = []; back.items[0].acceptance = ""; back.updatedAt = t0 + 5
        var other = base
        change(&other, "ACME-2", ac: "[ ] Hose reaches", at: t0 + 9)
        let m = JiraBook.merge(mine: other, theirs: back, base: base)
        XCTAssertEqual(m.item("ACME-1")?.acceptance, "")
        XCTAssertEqual(m.item("ACME-2")?.acceptance, "[ ] Hose reaches")
        XCTAssertEqual(m.changes.count, 1)
    }

    // MARK: Through the store

    @MainActor
    func testASaveTakesInWhatAnotherDeviceWrote() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let first = MeetingStore(directory: dir)
        first.saveProject(page())
        first.importJira([item("ACME-1", "Water the beds")], source: "a.doc")
        first.changeRanking("x") { $0.list = [self.a] }
        // Two devices load the same files, then each changes something the other doesn't know about.
        let mac = MeetingStore(directory: dir), ipad = MeetingStore(directory: dir)
        mac.addPosition("Not our date", to: "ORION")
        mac.changeRanking("y") { $0.payoff = [self.b] }
        try mac.jiraUpdate("ACME-1", ["Acceptance Criteria": "[ ] Beds are wet"], why: "")
        ipad.editRisk(a, in: "ORION", label: "x") { $0.likelihood = 3 }
        ipad.changeRanking("z") { $0.effort = [self.c] }
        _ = try ipad.jiraCreate(project: "ACME", type: "Epic", summary: "Build a shed")
        let after = MeetingStore(directory: dir)
        XCTAssertEqual(after.project(named: "ORION")?.position.count, 1)
        XCTAssertEqual(after.project(named: "ORION")?.items.first?.likelihood, 3)
        XCTAssertEqual(after.ranking.list, [a])
        XCTAssertEqual(after.ranking.payoff, [b])
        XCTAssertEqual(after.ranking.effort, [c])
        XCTAssertEqual(after.jira.item("ACME-1")?.acceptance, "[ ] Beds are wet")
        XCTAssertEqual(after.jira.items.count, 2)
    }

    @MainActor
    private func twoDevices(_ setUp: (MeetingStore) -> Void) -> (dir: URL, mac: MeetingStore, ipad: MeetingStore) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        setUp(MeetingStore(directory: dir))
        return (dir, MeetingStore(directory: dir), MeetingStore(directory: dir))
    }

    @MainActor
    func testUndoInJiraNeverRemovesTheOtherDevicesWork() throws {
        let (dir, mac, ipad) = twoDevices { $0.importJira([self.item("ACME-1", "Water the beds")], source: "a.doc") }
        try mac.jiraUpdate("ACME-1", ["Acceptance Criteria": "[ ] Beds are wet"], why: "")
        _ = try ipad.jiraCreate(project: "ACME", type: "Epic", summary: "Build a shed")
        UndoCenter.shared.undoLatest()
        XCTAssertEqual(MeetingStore(directory: dir).jira.item("ACME-1")?.acceptance, "[ ] Beds are wet")
    }

    @MainActor
    func testJiraChangesUndoOneAfterTheOther() throws {
        let store = MeetingStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        store.importJira([item("ACME-1", "Water the beds")], source: "a.doc")
        try store.jiraUpdate("ACME-1", ["Acceptance Criteria": "[ ] Beds are wet"], why: "")
        _ = try store.jiraCreate(project: "ACME", type: "Epic", summary: "Build a shed")
        UndoCenter.shared.undoLatest()
        UndoCenter.shared.undoLatest()
        XCTAssertEqual(store.jira.items.map(\.key), ["ACME-1"])
        XCTAssertEqual(store.jira.item("ACME-1")?.acceptance, "")
        XCTAssertTrue(store.jira.changes.isEmpty)
    }

    @MainActor
    func testAnOpenDiscussionKeepsAQuestionThatArrivedMeanwhile() {
        let store = MeetingStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        var open = Discussion(scope: .all, now: t0)
        open.turns = [Discussion.Turn(id: UUID(), askedAt: t0, question: "First", answer: "Yes.")]
        var arrived = open
        arrived.turns.append(Discussion.Turn(id: UUID(), askedAt: t0 + 5, question: "From the Mac", answer: "Yes."))
        store.saveDiscussion(arrived)
        open.turns.append(Discussion.Turn(id: UUID(), askedAt: t0 + 9, question: "From the iPad", answer: "Yes."))
        store.saveDiscussion(open)
        XCTAssertEqual(store.discussions.first?.turns.map(\.question), ["First", "From the Mac", "From the iPad"])
    }

    func testAMilestonesJiraLinkSurvivesAConflict() {
        var ipad = page(); ipad.items[0].jiraKey = "ACME-1"
        var iphone = page(); iphone.updatedAt = t0 + 50
        iphone.items[0].updatedAt = t0 + 50
        XCTAssertEqual(ProjectStatus.merge(mine: iphone, theirs: ipad, base: nil).items.first?.jiraKey, "ACME-1")
    }

    @MainActor
    func testUndoingAnOlderPageChangeKeepsLaterOnes() {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = MeetingStore(directory: dir)
        store.saveProject(page())
        store.editRisk(a, in: "ORION", label: "score") { $0.likelihood = 3 }
        let score = UndoCenter.shared.recent.first!.id
        store.addPosition("Not our date", to: "ORION")
        UndoCenter.shared.undo(score)
        XCTAssertNil(store.project(named: "ORION")?.items.first?.likelihood)
        XCTAssertEqual(store.project(named: "ORION")?.position.count, 1)
    }

    @MainActor
    func testUndoingAMergeKeepsWhatCameAfter() {
        let store = MeetingStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        store.saveProject(page())
        var other = ProjectStatus(name: "Orion cutover", updatedAt: t0)
        other.items = [risk(b, "Late parts", meeting: c)]
        store.saveProject(other)
        store.mergeProject("Orion cutover", into: "ORION")
        XCTAssertEqual(store.project(named: "ORION")?.items.count, 2)
        store.addPosition("Not our date", to: "ORION")
        store.saveProject(ProjectStatus(name: "BEACON", updatedAt: t0))
        store.undoPages()
        XCTAssertEqual(Set(store.projects.map(\.name)), ["ORION", "Orion cutover", "BEACON"])
        let orion = store.projects.first { $0.name == "ORION" }
        XCTAssertEqual(orion?.items.map(\.text), ["One tester"])
        XCTAssertEqual(orion?.position.count, 1)
        XCTAssertEqual(orion?.aliases, [])
    }

    func testAPageMergedOnOneDeviceTakesInTheOthersEdits() {
        let orion = page()
        let old = ProjectStatus(name: "Orion cutover", updatedAt: t0)
        var into = orion; into.aliases = ["Orion cutover"]; into.updatedAt = t0 + 5
        var edited = old; edited.position = [.init(id: b, text: "Not our date", addedAt: t0 + 6)]; edited.updatedAt = t0 + 6
        // Merged here, edited there; then merged there, edited here.
        for m in [MeetingStore.mergedPages(mine: [into], onDisk: [orion, edited], base: [orion, old]),
                  MeetingStore.mergedPages(mine: [orion, edited], onDisk: [into], base: [orion, old])] {
            XCTAssertEqual(m.map(\.name), ["ORION"])
            XCTAssertEqual(m.first?.position.map(\.text), ["Not our date"])
            XCTAssertEqual(m.first?.aliases, ["Orion cutover"])
        }
        // The merge undone here while the other device still has it.
        let undone = MeetingStore.mergedPages(mine: [orion, old], onDisk: [into], base: [into])
        XCTAssertEqual(Set(undone.map(\.name)), ["ORION", "Orion cutover"])
    }

    @MainActor
    func testADamagedRankingIsKeptInACopy() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: dir.appendingPathComponent("ranking.json"))
        MeetingStore(directory: dir).changeRanking("x") { $0.list = [self.a] }
        let copies = try FileManager.default.contentsOfDirectory(atPath: dir.path).filter { $0.hasPrefix("ranking-damaged-") }
        XCTAssertEqual(copies.count, 1)
        XCTAssertEqual(MeetingStore(directory: dir).ranking.list, [a])
    }

    @MainActor
    func testATapBeforeICloudAnswersDoesNotReplaceItsFiles() {
        let device = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let cloud = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let other = MeetingStore(directory: cloud)
        other.changeRanking("x") { $0.payoff = [self.b]; $0.decided = [self.c] }
        other.saveProject(page())
        other.addPosition("Not our date", to: "ORION")
        let store = MeetingStore(directory: device)
        store.changeRanking("y") { $0.list = [self.a] }
        store.saveProject(page())
        store.editRisk(a, in: "ORION", label: "score") { $0.impact = 2 }
        store.use(cloud)
        XCTAssertEqual(store.ranking.payoff, [b])
        XCTAssertEqual(store.ranking.decided, [c])
        XCTAssertEqual(store.project(named: "ORION")?.position.count, 1)
    }

    func testADiscussionCarriedOnFromTwoDevicesKeepsBoth() {
        func turn(_ q: String, _ at: Date) -> Discussion.Turn { Discussion.Turn(id: UUID(), askedAt: at, question: q, answer: "Yes.") }
        var start = Discussion(scope: .all, now: t0); start.turns = [turn("First", t0)]
        var x = start, y = start
        x.turns.append(turn("From the iPad", t0 + 10)); x.updatedAt = t0 + 10
        y.turns.append(turn("From the Mac", t0 + 5)); y.updatedAt = t0 + 5
        for m in [MeetingStore.mergeDiscussions([x], [y]), MeetingStore.mergeDiscussions([y], [x])] {
            XCTAssertEqual(m.first?.turns.map(\.question), ["First", "From the Mac", "From the iPad"])
        }
    }

    func testAProposalWorkedOnSinceIsNotDropped() {
        var base = book()
        propose(&base, "Build a shed", at: t0 + 1)
        var tookBack = base
        tookBack.items.removeAll(where: \.proposed); tookBack.changes = []; tookBack.updatedAt = t0 + 2
        var drafted = base
        drafted.items[drafted.items.count - 1].acceptance = "[ ] It has a door"; drafted.updatedAt = t0 + 3
        XCTAssertEqual(JiraBook.merge(mine: drafted, theirs: tookBack, base: base).item("NEW-1")?.acceptance, "[ ] It has a door")
        XCTAssertNil(JiraBook.merge(mine: base, theirs: tookBack, base: base).item("NEW-1"))
    }

    func testAStatusTheUserSetBeatsALaterOneFromTheAI() {
        var mine = page(); mine.level = .offTrack; mine.levelSetByUser = true; mine.levelChangedAt = t0 + 1
        var theirs = page(); theirs.level = .atRisk; theirs.levelChangedAt = t0 + 50; theirs.updatedAt = t0 + 50
        XCTAssertEqual(ProjectStatus.merge(mine: mine, theirs: theirs, base: page()).level, .offTrack)
        XCTAssertEqual(ProjectStatus.merge(mine: theirs, theirs: mine, base: nil).level, .offTrack)
    }

    func testNothingTheAIWritesCanBeTapped() {
        let s = BriefCard.markdown("**Done**: see [the plan](https://example.com/x)")
        XCTAssertTrue(s.runs.allSatisfy { $0.link == nil })
        XCTAssertEqual(String(s.characters), "Done: see the plan")
    }

    func testOlderFilesLoad() throws {
        let r = try MeetingStore.decoder.decode(RankFile.self, from: Data(#"{"list":[],"updatedAt":"2026-12-20T10:00:00Z"}"#.utf8))
        XCTAssertNil(r.listAt)
        let j = try MeetingStore.decoder.decode(JiraBook.self, from: Data(#"{"items":[],"nextNew":4}"#.utf8))
        XCTAssertEqual(j.nextNew, 4)
        XCTAssertTrue(j.importedProjects.isEmpty)
    }
}

final class JiraMeetingLinkTests: XCTestCase {
    private func meeting(_ summary: String, transcript: String = "", project: String? = nil) -> Meeting {
        var m = Meeting.new(startedAt: Date(timeIntervalSince1970: 1_798_000_000))
        m.endedAt = m.startedAt.addingTimeInterval(1800)
        m.summary = summary
        m.record = MeetingRecord(projects: project.map { [$0] } ?? [])
        m.laps = [Lap(id: UUID(), number: 1, startedAt: m.startedAt, endedAt: m.startedAt.addingTimeInterval(60), transcript: transcript, brief: nil, briefError: nil)]
        return m
    }

    func testKeysWrittenOrSpokenAndLikelyWords() {
        let it = JiraItem(key: "ACME-12", summary: "Replace the greenhouse heater controls", type: "Story", status: "To Do")
        let spoken = meeting("Talked.", transcript: "so acme 12 is blocked")
        let words = meeting("The greenhouse heater controls will be replaced; replace them by May.", project: "ACME")
        let other = meeting("Lunch menu and parking.", transcript: "sprint 12 went fine")
        let elsewhere = meeting("The greenhouse heater controls; replace them.", project: "BEACON")
        let hits = JiraMentions.meetings(for: it, in: [spoken, words, other, elsewhere], page: "ACME")
        XCTAssertEqual(Set(hits.map(\.id)), [spoken.id, words.id])
        XCTAssertEqual(hits.first { $0.id == spoken.id }?.exact, true)
        XCTAssertEqual(hits.first { $0.id == words.id }?.exact, false)
        var b = JiraBook(); b.items = [it]
        XCTAssertEqual(JiraMentions.items(in: spoken, book: b, pageFor: { _ in nil }).map(\.id), ["ACME-12"])
        XCTAssertTrue(JiraMentions.items(in: other, book: b, pageFor: { _ in nil }).isEmpty)
    }

    func testTheInboxAsksAboutLateItemsUntilPutOff() {
        let now = Date(timeIntervalSince1970: 1_798_000_000)
        var late = JiraItem(key: "ACME-3", summary: "Open the new gate", type: "Milestone", status: "To Do")
        late.targetEnd = now.addingTimeInterval(-10 * 86_400)
        var started = late; started.key = "ACME-4"; started.status = "In Progress"
        var b = JiraBook(); b.items = [late, started]
        let page = ProjectStatus(name: "ACME", updatedAt: now)
        let n = JiraNudge.build(b, pages: [page], now: now)
        XCTAssertEqual(n.map(\.key), ["ACME-3"])
        XCTAssertEqual(n.first?.page, "ACME")
        let g = Inbox.groups(meetings: [], projects: [], glossary: [], decided: [], jira: n, now: now)
        XCTAssertEqual(g.last?.title, "Jira")
        XCTAssertEqual(Inbox.count(g), 1)
        b.snoozed = [n[0].id]
        XCTAssertTrue(JiraNudge.build(b, pages: [page], now: now).isEmpty)
    }
}

final class SnapshotTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_798_000_000)

    func testOneScreenOfAProject() {
        let m = UUID()
        var p = StatusBook.apply(.init(level: .atRisk, note: "The copy test failed.", changes: [
            .init(action: .add, ref: nil, kind: .milestone, text: "Database cutover; Jan 30", heard: nil),
            .init(action: .add, ref: nil, kind: .risk, text: "One tester", heard: nil),
            .init(action: .add, ref: nil, kind: .risk, text: "Another team's licence", heard: nil),
            .init(action: .add, ref: nil, kind: .decision, text: "Search moves to spring", heard: nil),
            .init(action: .add, ref: nil, kind: .ask, text: "Board to set the date", heard: nil)],
            gaps: ["Who tests?"]), to: ProjectStatus(name: "ORION", updatedAt: now), meetingID: m, meetingTitle: "Standup",
            date: now.addingTimeInterval(-86_400))
        p.items[2].outOfPlan = true
        var meeting = Meeting.new(startedAt: now.addingTimeInterval(-86_400)); meeting.id = m
        let mine = ActionItem(id: UUID(), text: "Send the plan", done: false, owner: "Pat", mine: true)
        let theirs = ActionItem(id: UUID(), text: "Fix the copy", done: false, owner: "Dana")
        let s = ProjectSnapshot.build(p, actions: [(item: mine, meeting: meeting), (item: theirs, meeting: meeting)], now: now)
        XCTAssertEqual(s.level, .atRisk)
        XCTAssertEqual(s.next.map(\.text), ["Database cutover"])
        XCTAssertEqual(s.risks.map(\.text), ["One tester"], "outside the reader's plan never shows")
        XCTAssertEqual(s.risks.first?.alert, true)
        XCTAssertEqual(s.mine.map(\.text), ["Send the plan"])
        XCTAssertEqual(s.others.map(\.text), ["Board to set the date", "Fix the copy"])
        XCTAssertEqual(s.decided.count, 1)
        XCTAssertFalse(s.quiet)
        XCTAssertTrue(s.text.contains("ORION: At risk"))
        XCTAssertTrue(s.text.contains("Not known yet\n- Who tests?"))
        XCTAssertFalse(s.text.contains("licence"))
        let later = ProjectSnapshot.build(p, actions: [], now: now.addingTimeInterval(30 * 86_400))
        XCTAssertTrue(later.quiet)
        XCTAssertTrue(later.asOf.hasPrefix("Nothing heard for"))
    }
}

final class EarlierTranscriptTests: XCTestCase {
    private func meeting(_ day: Double, _ words: String, project: String) -> Meeting {
        var m = Meeting.new(startedAt: Date(timeIntervalSince1970: 1_798_000_000 + day * 86_400))
        m.title = "\(project) \(Int(day))"
        m.summary = "S"
        m.record = MeetingRecord(projects: [project])
        m.laps = [Lap(id: UUID(), number: 1, startedAt: m.startedAt, endedAt: m.startedAt, transcript: words, brief: nil, briefError: nil)]
        return m
    }

    func testNewestThreeEarlierMeetingsWithinTheBudget() {
        let now = meeting(10, "now", project: "ORION")
        let all = [now, meeting(1, "oldest", project: "ORION"), meeting(2, "two", project: "ORION"), meeting(3, "three", project: "ORION"),
                   meeting(4, "four", project: "ORION"), meeting(5, "elsewhere", project: "BEACON"), meeting(20, "future", project: "ORION")]
        let t = BriefPrompt.earlierTranscripts(for: now, project: "ORION", all: all)
        XCTAssertTrue(t.contains("four") && t.contains("three") && t.contains("two"))
        XCTAssertFalse(t.contains("oldest") || t.contains("elsewhere") || t.contains("future"))
        XCTAssertLessThan(t.range(of: "four")!.lowerBound, t.range(of: "two")!.lowerBound)
        XCTAssertEqual(BriefPrompt.earlierTranscripts(for: now, project: "ORION", all: [now]), "")
        let long = meeting(6, String(repeating: "word ", count: 5000), project: "ORION")
        XCTAssertLessThan(BriefPrompt.earlierTranscripts(for: now, project: "ORION", all: [long], budget: 1000).count, 1300)
    }
}

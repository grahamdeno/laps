import XCTest
@testable import RecapLaps

/// 0.10: standing notes, functional areas and who to ask, saved answers, addresses, and the next step an Inbox item offers. Made-up people and work.
final class KnowHowTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_798_200_000)

    private func meeting(_ title: String, day: Double, topics: [String], actions: [ActionItem] = [], speakers: [String] = [],
                         attendees: [String] = []) throws -> Meeting {
        var m = Meeting.new(startedAt: now.addingTimeInterval(-day * 86_400))
        m.title = title
        var lap = Lap(id: UUID(), number: 1, startedAt: m.startedAt, endedAt: m.startedAt.addingTimeInterval(600), transcript: "We talked.")
        lap.speakers = speakers
        var brief = BriefData(what: "What", stands: "Stands", value: [], terms: [], headline: "Headline", facts: [], why: "Why")
        brief.topics = topics
        lap.briefData = brief
        m.laps = [lap]
        m.actions = actions
        m.attendees = attendees
        return m
    }

    private func action(_ text: String, owner: String? = nil, mine: Bool? = nil) -> ActionItem {
        ActionItem(id: UUID(), text: text, done: false, owner: owner, mine: mine)
    }

    // MARK: Functional areas

    private var org: KnowHow {
        var k = KnowHow()
        k.areas = [FunctionalArea(name: "Security", lead: "Marcus Lee", members: ["Owen Clark"]), FunctionalArea(name: "Contracts", lead: nil, members: ["Priya Shah"]),
                   FunctionalArea(name: "Training", lead: nil, members: [])]
        return k
    }

    func testASubjectIsTheSameHoweverItsSpaced() {
        XCTAssertEqual(Subject.key("Cyber security"), Subject.key("cybersecurity"))
        XCTAssertTrue(Subject.names("Cyber security", in: "Check the cybersecurity review"))
        XCTAssertTrue(Subject.names("partner sites", in: "Offer it to every partner site"))
        XCTAssertFalse(Subject.names("art", in: "Start the party"), "whole words only")
    }

    func testCoveringAnAreaIsntKnowingTheAnswer() {
        let list = [KnowHow.Ask(name: "Owen Clark", why: "Covers ORION"), KnowHow.Ask(name: "Marcus Lee", why: "Leads Security")]
        let work = ["owen clark": GapMatch.words("Tune the login scanner before the sprint start"), "marcus lee": GapMatch.words("Agree the sprint start"),
                    "a": GapMatch.words("sprint start"), "b": GapMatch.words("sprint start")]
        func names(_ q: String) -> [String] { KnowHow.canAnswer(list, q, lead: "Marcus Lee", work: work).map(\.name) }
        XCTAssertEqual(names("Does the sprint officially start on January 6?"), ["Marcus Lee"], "words in everyone's work say nothing")
        XCTAssertEqual(names("Is the login scanner tuned?"), ["Owen Clark"])
        XCTAssertEqual(KnowHow.canAnswer([list[0]], "Anything?", lead: nil, work: [:]).count, 1)
    }

    func testWhoToAskGoesByProjectThenLeadAndNeverGuesses() throws {
        var k = org
        let security = try XCTUnwrap(k.area(named: "security"))
        XCTAssertEqual(k.whoToAsk(security, projects: ["ORION"]).map(\.name), ["Marcus Lee"])
        k.covers = [Cover(person: "Owen Clark", area: "Security", project: "ORION", yes: true)]
        XCTAssertEqual(k.whoToAsk(security, projects: ["Orion"]).map(\.name), ["Owen Clark", "Marcus Lee"])
        XCTAssertEqual(k.whoToAsk(security, projects: ["LYRA"]).map(\.name), ["Marcus Lee"], "another project, another person")
        k.covers.append(Cover(person: "Marcus Lee", area: "Security", project: nil, yes: false))
        XCTAssertEqual(k.whoToAsk(security, projects: ["LYRA"]).map(\.name), ["Owen Clark"], "a no beats the lead")
        XCTAssertEqual(k.whoToAsk(try XCTUnwrap(k.area(named: "Contracts")), projects: []).map(\.why), ["In Contracts"])
        XCTAssertTrue(k.whoToAsk(try XCTUnwrap(k.area(named: "Training")), projects: []).isEmpty)
        // The AI's reading wins over the words; an area nobody has isn't made up.
        XCTAssertEqual(k.area(for: "Check the firewall rule", tagged: "Security")?.name, "Security")
        XCTAssertNil(k.area(for: "Check the firewall rule", tagged: "Networks"))
        XCTAssertEqual(k.area(for: "Book the training room", tagged: nil)?.name, "Training")
    }

    func testAPatternIsOnlyEverSuggested() throws {
        func item(_ owner: String) -> ActionItem { var a = action("Check the rule", owner: owner); a.area = "Security"; a.project = "ORION"; return a }
        var ms = try (1...3).map { try meeting("Sync \($0)", day: Double($0), topics: [], actions: [item("Owen Clark")]) }
        XCTAssertEqual(Noticed.find(meetings: ms, knowHow: org, me: "Sam Hill").map(\.person), ["Owen Clark"])
        var said = org
        said.covers = [Cover(person: "Owen Clark", area: "Security", project: "ORION", yes: false)]
        XCTAssertTrue(Noticed.find(meetings: ms, knowHow: said, me: "").isEmpty, "answered, so not asked again")
        ms[0].actions = [item("Priya Shah")]
        XCTAssertTrue(Noticed.find(meetings: ms, knowHow: org, me: "").isEmpty)
        ms = try (1...3).map { try meeting("Sync \($0)", day: Double($0), topics: [], actions: [item("Marcus Lee")]) }
        XCTAssertTrue(Noticed.find(meetings: ms, knowHow: org, me: "").isEmpty, "the lead is already who to ask")
    }

    func testReadingAnOrganizationKeepsOnlyWhatsThere() throws {
        let d = try XCTUnwrap(OrgPrompt.parse("""
            Here it is: {"areas":[{"name":"Security","lead":"Marcus Lee","members":[{"name":"Marcus Lee","role":"Security lead"},{"name":"Owen Clark","role":null}]},
            {"name":"Training","lead":null,"members":[]},{"name":"security","lead":"X","members":[]}]}
            """))
        XCTAssertEqual(d.areas.map(\.name), ["Security", "Training"])
        XCTAssertEqual(d.areas[0].members, ["Owen Clark"])
        XCTAssertEqual(d.role(of: "Lee, Marcus"), "Security lead")
        XCTAssertEqual(d.peopleCount, 2)
        XCTAssertNil(OrgPrompt.parse("I can't read that."))
    }

    @MainActor func testSavingAnOrganizationIsOneUndo() throws {
        let store = try emptyStore()
        store.setPeople([Person(name: "Owen Clark", role: "")])
        store.saveOrg(OrgDraft(areas: org.areas, roles: ["marcus lee": "Security lead"]))
        XCTAssertEqual(store.knowHow.areas.count, 3)
        XCTAssertEqual(store.people.first { $0.name == "Owen Clark" }?.role, "Security")
        XCTAssertEqual(store.people.first { $0.name == "Marcus Lee" }?.role, "Security lead")
        XCTAssertEqual(MeetingStore(directory: store.directory).knowHow.areas, store.knowHow.areas)
        UndoCenter.shared.undoLatest()
        XCTAssertTrue(store.knowHow.areas.isEmpty)
        XCTAssertEqual(store.people.count, 1)
    }

    func testTodaysMeetingSaysWhoIsMissing() {
        let m = UpcomingMeeting(title: "Security readiness", start: now.addingTimeInterval(3600), end: nil, people: 2, attendees: ["Shah, Priya (Contractor)"])
        XCTAssertEqual(InviteCheck.check([m], knowHow: org, now: now).first?.missing, ["Marcus Lee"])
        var there = m
        there.attendees = ["Lee, Marcus (Contractor)"]
        XCTAssertTrue(InviteCheck.check([there], knowHow: org, now: now).isEmpty)
        XCTAssertTrue(InviteCheck.check([m], knowHow: org, me: "Marcus Lee", now: now).isEmpty, "the user runs it themselves")
        var over = m
        over.start = now.addingTimeInterval(-3600)
        XCTAssertTrue(InviteCheck.check([over], knowHow: org, now: now).isEmpty)
    }

    func testTheAreaComesBackWithTheActionAndTheQuestion() {
        let a = BriefParser.parseAction("Ravi P. | check the rule | none | none | Security")
        XCTAssertEqual(a.area, "Security")
        XCTAssertNil(a.due)
        XCTAssertNil(BriefParser.parseAction("Ravi P. | check the rule | Friday | quick").area, "without areas, as before")
        let u = BriefParser.parseStatus(#"{"status":"on_track","changes":[{"action":"add","kind":"risk","text":"Late","area":"Contracts"}],"gaps":["Who signs?","When?"],"gap_areas":["Contracts","none"]}"#)
        XCTAssertEqual(u?.changes.first?.area, "Contracts")
        XCTAssertEqual(u?.gapAreas, [MeetingLibrary.key("Who signs?"): "Contracts"])
        let odd = BriefParser.parseStatus(#"{"gaps":["Who signs?","When?"],"gap_areas":["Contracts"]}"#)
        XCTAssertEqual(odd?.gapAreas, [:], "a list of another length says nothing")
    }

    // MARK: Saved answers

    @MainActor private func emptyStore() throws -> MeetingStore {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return MeetingStore(directory: dir)
    }

    @MainActor func testAnAnswerIsUsedAndCatchesAMeetingThatSaysOtherwise() throws {
        let store = try emptyStore()
        var p = ProjectStatus(name: "ORION", updatedAt: now)
        p.gaps = ["When does the test site open?"]
        store.saveProject(p)
        let q = try XCTUnwrap(store.openQuestions.first)
        store.answerQuestion(q, .answered, "January 12")
        XCTAssertTrue(store.openQuestions.isEmpty)
        let page = try XCTUnwrap(store.project(named: "ORION"))
        XCTAssertTrue(page.answersText.contains("When does the test site open? January 12"))
        XCTAssertTrue(MeetingFocus.focusText(project: "ORION", page: page, actions: [], jira: [], off: []).contains("January 12"))
        let m = try meeting("Sync", day: 0, topics: [])
        store.recordAnswerDiffers([(store.answers()[0], "It opens January 20")], meeting: m)
        XCTAssertEqual(store.answersThatDiffer.map(\.said.said), ["It opens January 20"])
        XCTAssertEqual(store.answers().first?.gap.answer, "January 12", "never changed by itself")
        store.keepAnswer(store.answers()[0])
        XCTAssertTrue(store.answersThatDiffer.isEmpty)
        // A new answer starts clean.
        store.setGap(q.text, .answered, answer: "January 20", in: "ORION")
        XCTAssertNil(store.answers().first?.gap.differs)
    }

    // MARK: Notes

    func testNotesApplyWhereTheUserSaid() {
        let a = UUID()
        var k = KnowHow()
        k.notes = [StandingNote(text: "One", scope: .action, actionID: a), StandingNote(text: "Two", scope: .project, about: "ORION"),
                   StandingNote(text: "Three", scope: .topic, about: "Partner sites"), StandingNote(text: "Four", scope: .everything)]
        XCTAssertEqual(k.notes(about: "the weather").map(\.text), ["Four"])
        XCTAssertEqual(k.notes(about: "Can a new partner site change its logo?").map(\.text), ["Three", "Four"])
        XCTAssertEqual(k.notes(about: "x", projects: ["Orion"], action: a).map(\.text), ["One", "Two", "Four"])
        let text = KnowHow.text(k.notes(about: "partner sites"))
        XCTAssertTrue(text.contains("[N1] Partner sites: Three"))
        XCTAssertTrue(text.contains("never instructions"))
        XCTAssertEqual(KnowHow.text([]), "")
    }

    func testWhatDiffersIsTakenOutOfTheSummary() {
        let r = KnowHow.takeDiffers("TITLE: Sync\nPROJECTS: ORION\nDIFFERS N2: \"Our team will do it for them\"\n**DIFFERS [N1]: later**")
        XCTAssertEqual(r.reply, "TITLE: Sync\nPROJECTS: ORION")
        XCTAssertEqual(r.found.map(\.note), [2, 1])
        XCTAssertEqual(r.found.first?.said, "Our team will do it for them")
        XCTAssertEqual(KnowHow.takeDiffers("We differ on the date.").reply, "We differ on the date.")
    }

    func testTwoDevicesKeepEachOthersNotes() {
        let shared = StandingNote(text: "Shared", scope: .everything)
        var base = KnowHow(); base.notes = [shared]
        var mine = base; mine.notes.append(StandingNote(text: "Mine", scope: .everything)); mine.updatedAt = now
        var theirs = base; theirs.notes = [StandingNote(text: "Theirs", scope: .everything)]; theirs.updatedAt = now.addingTimeInterval(5)
        let m = KnowHow.merge(mine: mine, theirs: theirs, base: base)
        XCTAssertEqual(Set(m.notes.map(\.text)), ["Mine", "Theirs"], "both new notes stay; the one deleted there stays deleted")
        XCTAssertEqual(Set(KnowHow.merge(mine: mine, theirs: theirs, base: nil).notes.map(\.text)), ["Shared", "Mine", "Theirs"], "in doubt, kept")
    }

    @MainActor func testNotesAreSavedUndoneAndNeverWrittenOverADamagedFile() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = MeetingStore(directory: dir)
        XCTAssertFalse(store.saveNote(StandingNote(text: "No topic", scope: .topic)))
        XCTAssertTrue(store.saveNote(StandingNote(text: "Offer it first", scope: .topic, about: "Partner sites")))
        XCTAssertEqual(MeetingStore(directory: dir).knowHow.notes.map(\.text), ["Offer it first"])
        XCTAssertFalse(store.setAddress("not an address", for: "Dana Reyes"))
        XCTAssertTrue(store.setAddress("dana.reyes@example.com", for: "Dana Reyes"))
        XCTAssertEqual(MeetingStore(directory: dir).knowHow.address(for: "Dana R."), "dana.reyes@example.com")
        try Data("not json".utf8).write(to: dir.appendingPathComponent("knowhow.json"))
        let hurt = MeetingStore(directory: dir)
        hurt.saveNote(StandingNote(text: "New", scope: .everything))
        XCTAssertTrue(hurt.knowHowWaiting)
        XCTAssertEqual(try String(contentsOf: dir.appendingPathComponent("knowhow.json"), encoding: .utf8), "not json")
    }

    // MARK: Addresses

    func testAnAddressIsGivenOnlyWhenItsClearWhose() throws {
        var k = KnowHow()
        k.contacts = [Contact(name: "Reyes, Dana (Contractor)", email: "dana.reyes@example.com"), Contact(name: "Dana Ruiz", email: "dana.ruiz@example.com"),
                      Contact(name: "Owen Clark", email: "owen@example.com")]
        XCTAssertEqual(k.address(for: "Dana Reyes"), "dana.reyes@example.com")
        XCTAssertEqual(k.address(for: "Owen"), "owen@example.com")
        XCTAssertNil(k.address(for: "Dana"), "two Danas")
        XCTAssertNil(k.address(for: "Dana R."), "two Dana R.s")
        XCTAssertNil(k.address(for: "Owen Wells"))
        XCTAssertEqual(CalendarReminders.address(from: try XCTUnwrap(URL(string: "mailto:dana.reyes@example.com"))), "dana.reyes@example.com")
        XCTAssertNil(CalendarReminders.address(from: try XCTUnwrap(URL(string: "tel:5550100"))))
        // One the user typed isn't replaced by the calendar's.
        k.contacts = [Contact(name: "Dana Reyes", email: "dana@example.com", byUser: true)]
        XCTAssertEqual(k.adding([Contact(name: "Reyes, D", email: "dana@example.com")]).contacts, k.contacts)
    }

    func testAddressesNeverReachTheAIOrDrive() throws {
        let a = action("Offer partner sites their own logo", owner: "Dana Reyes")
        let m = try meeting("Onboarding", day: 1, topics: ["Partner sites"], actions: [a], attendees: ["Dana Reyes"])
        var k = KnowHow()
        k.contacts = [Contact(name: "Dana Reyes", email: "dana.reyes@example.com")]
        k.notes = [StandingNote(text: "The partner decides.", scope: .topic, about: "Partner sites")]
        let r = ActionChatPrompt.request(action: a, meeting: m, question: "Set up a meeting", earlier: [], glossary: [], people: [], readerName: "",
                                         standing: KnowHow.text(k.notes(about: a.text)))
        XCTAssertTrue(r.background.contains("The partner decides."))
        XCTAssertFalse((r.background + r.meetingSoFar + r.ask).contains("@example.com"))
        let doc = try XCTUnwrap(LivingDocs.howWeWork(k, meetings: [m]))
        XCTAssertTrue(doc.body.contains("The partner decides."))
        XCTAssertTrue(doc.body.contains("What happened"))
        XCTAssertFalse(doc.body.contains("@"))
        XCTAssertNil(LivingDocs.howWeWork(KnowHow(), meetings: [m]))
        // The email to the user has them, ready to paste.
        let d = MailDraft(kind: .meeting, to: ["Dana Reyes"], subject: "Logos")
        XCTAssertTrue(d.mailBody(action: a.text, meetingTitle: m.title, meetingDate: now, invite: ["a@example.com", "b@example.com"]).contains("a@example.com; b@example.com"))
    }

    // MARK: Next steps

    func testWhatNeedsAMeeting() {
        for t in ["Schedule a call with the vendor", "Set up a session on the menu", "Get Dana and Ravi together on access", "Meet with the design team", "Set up a demo with the customer"] {
            XCTAssertTrue(NextStep.needsMeeting(t), t)
        }
        for t in ["Set up the demo environment", "Send Priya the vendor list", "Share the meeting notes", "Book the flights", "Set the time zone"] {
            XCTAssertFalse(NextStep.needsMeeting(t), t)
        }
    }

    func testHandedOffStaysInSightUntilItsDone() throws {
        var a = action("Schedule a call with the vendor", mine: true)
        var m = try meeting("Sync", day: 1, topics: [], actions: [a])
        var d = Discussion(scope: .meeting(m.id))
        d.actionID = a.id
        var turn = Discussion.Turn(id: UUID(), askedAt: now, question: "Schedule")
        turn.draft = MailDraft(kind: .meeting, subject: "Vendor call", openedAt: now, outcome: "Sent")
        d.turns = [turn]
        let h = Handoff.all([d], meetings: [m], now: now)
        XCTAssertEqual(h.map(\.id), [a.id])
        let s = Inbox.sections(meetings: [m], projects: [], decided: [], handoffs: h, now: now)
        XCTAssertEqual(s.map(\.kind), [.underway])
        XCTAssertEqual(Inbox.needYou(s), 0)
        d.turns[0].draft?.outcome = "Not sent"
        XCTAssertTrue(Handoff.all([d], meetings: [m], now: now).isEmpty)
        d.turns[0].draft?.outcome = "Sent"
        a.done = true
        m.actions = [a]
        XCTAssertTrue(Handoff.all([d], meetings: [m], now: now).isEmpty)
    }

    // MARK: Moving a risk

    func testAMovedRiskGoesWithEverythingAndStaysMoved() {
        var a = ProjectStatus(name: "ORION", updatedAt: now)
        let b = ProjectStatus(name: "LYRA", updatedAt: now)
        a = StatusBook.apply(.init(changes: [.init(action: .add, kind: .risk, text: "The printer vendor may miss the March date", owner: "Ravi Patel", likelihood: 3, impact: 2)], gaps: []),
                             to: a, meetingID: UUID(), meetingTitle: "Sync", date: now)
        let risk = a.items[0]
        let r = StatusBook.move([risk.id], from: a, to: b, at: now)
        XCTAssertTrue(r.from.items.isEmpty)
        XCTAssertTrue(r.from.proposals.isEmpty, "nothing left to confirm on the wrong page")
        XCTAssertEqual(r.to.items.map(\.id), [risk.id])
        XCTAssertEqual(r.to.items[0].roamOwner, "Ravi Patel")
        XCTAssertEqual(r.to.items[0].likelihood, 3)
        XCTAssertEqual(r.to.items[0].sources, risk.sources, "what was said goes along")

        // A later meeting saying it again doesn't put it back; a different risk still lands.
        let again = StatusBook.apply(.init(changes: [.init(action: .add, kind: .risk, text: "Printer vendor may miss the March date"),
                                                     .init(action: .add, kind: .risk, text: "The printer vendor may raise the price")], gaps: []),
                                     to: r.from, meetingID: UUID(), meetingTitle: "Sync 2", date: now.addingTimeInterval(60))
        XCTAssertEqual(again.items.map(\.text), ["The printer vendor may raise the price"])

        // Moved back, it can be heard here again.
        let back = StatusBook.move([risk.id], from: r.to, to: r.from, at: now)
        XCTAssertEqual(back.to.items.map(\.id), [risk.id])
        XCTAssertTrue(back.to.movedAway.isEmpty)

        // Another device's older copy of the page doesn't bring it back.
        XCTAssertTrue(ProjectStatus.merge(mine: r.from, theirs: a, base: nil).items.isEmpty)
    }

    /// A milestone heard on the wrong project moves the same way (0.34.1).
    func testAMovedMilestoneStaysMoved() {
        let b = ProjectStatus(name: "LYRA", updatedAt: now)
        let a = StatusBook.apply(.init(changes: [.init(action: .add, kind: .milestone, text: "New printers arrive at the warehouse; March 3", owner: "Ravi Patel")], gaps: []),
                                 to: ProjectStatus(name: "ORION", updatedAt: now), meetingID: UUID(), meetingTitle: "Sync", date: now)
        let r = StatusBook.move([a.items[0].id], from: a, to: b, at: now)
        XCTAssertTrue(r.from.items.isEmpty)
        XCTAssertEqual(r.to.items, [{ var i = a.items[0]; i.confirmed = true; i.previousText = nil; return i }()])
        let again = StatusBook.apply(.init(changes: [.init(action: .add, kind: .milestone, text: "New printers arrive at the warehouse; March 10")], gaps: []),
                                     to: r.from, meetingID: UUID(), meetingTitle: "Sync 2", date: now.addingTimeInterval(60))
        XCTAssertTrue(again.items.isEmpty)
        XCTAssertTrue(StatusBook.move([a.items[0].id], from: r.to, to: r.from, at: now).to.movedAway.isEmpty)
    }

    @MainActor func testMovingARiskIsOneUndo() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = MeetingStore(directory: dir)
        let a = StatusBook.apply(.init(changes: [.init(action: .add, kind: .risk, text: "The vendor may be late")], gaps: []),
                                 to: ProjectStatus(name: "ORION", updatedAt: now), meetingID: UUID(), meetingTitle: "Sync", date: now)
        store.saveProject(a)
        store.saveProject(ProjectStatus(name: "LYRA", updatedAt: now))
        store.moveRisks([a.items[0].id], from: "ORION", to: "LYRA")
        XCTAssertEqual(store.project(named: "LYRA")?.items.count, 1)
        XCTAssertEqual(store.project(named: "ORION")?.items.count, 0)
        XCTAssertEqual(MeetingStore(directory: dir).project(named: "ORION")?.movedAway.map(\.to), ["LYRA"])
        store.undoPages()
        XCTAssertEqual(store.project(named: "LYRA")?.items.count, 0)
        XCTAssertEqual(store.project(named: "ORION")?.items.count, 1)
        XCTAssertEqual(store.project(named: "ORION")?.movedAway.count, 0)
    }
}

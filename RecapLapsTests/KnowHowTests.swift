import XCTest
@testable import RecapLaps

/// 0.10: standing notes, who handles a topic, addresses, and the next step an Inbox item offers. Made-up people and work.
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

    // MARK: Topics

    func testATopicIsTheSameHoweverItsSpaced() {
        XCTAssertEqual(TopicBook.key("Cyber security"), TopicBook.key("cybersecurity"))
        XCTAssertEqual(TopicBook.key("Cyber-Security"), TopicBook.key("cybersecurity"))
        XCTAssertTrue(TopicBook.names("Cyber security", in: "Check the cybersecurity review"))
        XCTAssertTrue(TopicBook.names("partner sites", in: "Offer it to every partner site"))
        XCTAssertFalse(TopicBook.names("art", in: "Start the party"), "whole words only")
    }

    func testWhoHandlesATopicComesFromWorkNotFromBeingInvited() throws {
        let everyone = ["Marcus Lee", "Owen Clark", "Priya Shah", "Sam Hill"]
        let ms = [
            try meeting("Release", day: 9, topics: ["Cyber security"], actions: [action("Fix the cyber security scan", owner: "Marcus Lee")], speakers: ["Owen Clark"], attendees: everyone),
            try meeting("Release", day: 5, topics: ["Cybersecurity"], actions: [action("Book the cybersecurity review", owner: "Marcus Lee")], speakers: ["Owen Clark"], attendees: everyone),
            try meeting("Release", day: 2, topics: ["Cyber security"], attendees: everyone),
        ]
        let t = try XCTUnwrap(TopicBook(meetings: ms, me: "Sam Hill").topic("cyber security"))
        XCTAssertEqual(t.meetings.count, 3)
        XCTAssertEqual(t.handlers.map(\.name), ["Marcus Lee", "Owen Clark"])
        XCTAssertEqual(t.onlyThere.map(\.name), ["Priya Shah"], "always there, never the one who handles it")
        XCTAssertFalse(t.people.contains { $0.name == "Sam Hill" }, "never the user")
        // The user's answer wins, both ways.
        var k = KnowHow()
        k.people = [TopicPerson(topic: "Cyber security", name: "Marcus Lee", handles: false), TopicPerson(topic: "cybersecurity", name: "Priya Shah", handles: true)]
        let told = try XCTUnwrap(TopicBook(meetings: ms, knowHow: k).topic("Cyber security"))
        XCTAssertEqual(told.handlers.first?.name, "Priya Shah")
        XCTAssertFalse(told.handlers.contains { $0.name == "Marcus Lee" })
    }

    func testTodaysMeetingSaysWhoIsMissing() throws {
        var k = KnowHow()
        k.people = [TopicPerson(topic: "Cyber security", name: "Marcus Lee", handles: true), TopicPerson(topic: "Cyber security", name: "Owen Clark", handles: true)]
        let book = TopicBook(meetings: [], knowHow: k)
        let m = UpcomingMeeting(title: "Cybersecurity readiness", start: now.addingTimeInterval(3600), end: nil, people: 2, attendees: ["Clark, Owen (Contractor)", "Dana Reyes"])
        XCTAssertEqual(InviteCheck.check([m], book: book, now: now).first?.missing, ["Marcus Lee"])
        var over = m
        over.start = now.addingTimeInterval(-3600)
        XCTAssertTrue(InviteCheck.check([over], book: book, now: now).isEmpty)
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
        let doc = try XCTUnwrap(LivingDocs.howWeWork(k, topics: TopicBook(meetings: [m], knowHow: k).topics, meetings: [m]))
        XCTAssertTrue(doc.body.contains("The partner decides."))
        XCTAssertTrue(doc.body.contains("What happened"))
        XCTAssertFalse(doc.body.contains("@"))
        XCTAssertNil(LivingDocs.howWeWork(KnowHow(), topics: [], meetings: [m]))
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

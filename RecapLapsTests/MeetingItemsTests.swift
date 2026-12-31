import XCTest
@testable import RecapLaps

/// Note this (0.53): reading an agenda, following it, and placing a note. Made-up items only.
final class MeetingItemsTests: XCTestCase {
    private let a = MeetingItem(number: "CR-12", title: "Move the Orion database")
    private let b = MeetingItem(number: "CR-14", title: "New sign-in page")

    func testAgendaFromWords() {
        let numbered = AgendaText.items("Change board\n1. CR-12 Move the Orion database\n2. CR 14: New sign-in page\nClosing")
        XCTAssertEqual(numbered.map(\.number), ["CR-12", "CR-14"])
        XCTAssertEqual(numbered.map(\.title), ["Move the Orion database", "New sign-in page"])
        XCTAssertEqual(AgendaText.items("- Budget\n- Dates for the pilot").map(\.title), ["Budget", "Dates for the pilot"])
        XCTAssertTrue(AgendaText.items("CR-12 ask dana@example.com")[0].title.contains("dana") == false)
        XCTAssertTrue(AgendaText.fromInvite("We will talk about CR-12 and the plan.").isEmpty)
        XCTAssertEqual(AgendaText.fromInvite("CR-12 Move it\nCR-14 Page").count, 2)
    }

    func testAForwardedInviteIsNotAnAgenda() {
        let raw = """
        -----Original Appointment-----
        From: Dana Reyes
        Sent: Thursday, March 4, 2027 9:30:02 AM (UTC-06:00) Central Time (US & Canada)
        To: Ravi Shah; Priya Shah
        Subject: Orion review
        When: Thursday, March 4, 2027 1:00 PM-1:30 PM.
        Where: Microsoft Teams Meeting

        We go through the open points.
        """
        XCTAssertEqual(MeetingInvite.agenda(raw), "We go through the open points.")
        XCTAssertTrue(AgendaText.fromInvite(raw).isEmpty, "A zone and a time aren't numbers on an agenda")
        XCTAssertEqual(AgendaText.fromInvite("PM-12 Plan the move\nPM-14 Page").count, 2, "A real number that starts with PM still counts")
        XCTAssertEqual(MeetingInvite.agenda("Where: the site plan\nThen the budget"), "Where: the site plan\nThen the budget", "One line alone stays")
    }

    func testAChangedListKeepsNotes() {
        var had = a
        had.note = ItemNote(decision: "Approved")
        let new = AgendaText.merged([MeetingItem(number: "cr-12", title: "Move the database"), b], over: [had])
        XCTAssertEqual(new[0].id, a.id)
        XCTAssertEqual(new[0].note?.decision, "Approved")
        XCTAssertEqual(new[0].title, "Move the database")
        XCTAssertEqual(AgendaText.merged([b], over: [had]).count, 2, "One with a note is never dropped")
    }

    func testFollowsTheNumberSaid() {
        var f = AgendaFollow()
        let list = [a, b]
        XCTAssertEqual(f.turn(to: "First is CR 12, moving the Orion database.", items: list, current: nil), a.id)
        XCTAssertEqual(f.turn(to: "Next up is C R fourteen.", items: list, current: a.id), b.id)
        XCTAssertEqual(f.turn(to: "Let's go to change request 14", items: list, current: a.id), b.id)
        XCTAssertNil(f.turn(to: "Today we have CR 12 and CR 14.", items: list, current: nil), "A list read out changes nothing")
        XCTAssertNil(f.turn(to: "It costs 120 dollars and 14 days.", items: list, current: a.id))
    }

    func testAPassingMentionWaitsForASecond() {
        var f = AgendaFollow()
        let now = Date()
        XCTAssertNil(f.turn(to: "It's a bit like CR 14.", items: [a, b], current: a.id, now: now))
        XCTAssertEqual(f.turn(to: "So for CR 14 the scan isn't done.", items: [a, b], current: a.id, now: now.addingTimeInterval(30)), b.id)
    }

    func testANumberNotOnTheList() {
        XCTAssertEqual(AgendaFollow.newNumber(in: "One more, CR nineteen.", items: [a, b]), "CR-19")
        XCTAssertNil(AgendaFollow.newNumber(in: "CR 12 again", items: [a, b]))
        XCTAssertNil(AgendaFollow.newNumber(in: "phase 2 of it", items: [a, b]))
        XCTAssertEqual(AgendaFollow.digits("forty-one and twelve"), "41 and 12")
    }

    func testTimesAndWords() {
        var list = [a, b]
        let t = Date(timeIntervalSince1970: 1_000_000)
        list.start(a.id, at: t, lap: 1, piece: 1)
        list.start(a.id, at: t.addingTimeInterval(30), lap: 1, piece: 2)
        XCTAssertEqual(list[0].talked?.count, 1, "Already on it")
        list.start(b.id, at: t.addingTimeInterval(360), lap: 2, piece: 1)
        XCTAssertEqual(list[0].minutes(until: t), 6)
        var m = Meeting(title: "Change board", startedAt: t)
        var one = Lap(id: UUID(), number: 1, startedAt: t, endedAt: t, transcript: ""), two = one
        one.pieces = ["hello", "first", "scan"]; two.id = UUID(); two.number = 2; two.pieces = ["approved", "next"]
        m.laps = [one, two]
        m.items = list
        XCTAssertEqual(m.words(about: list[0]), ["first", "scan", "approved"])
        XCTAssertEqual(m.words(about: list[1], now: ["page"]), ["next", "page"])
        XCTAssertEqual(m.currentItem?.id, b.id)
    }

    func testReadsANote() throws {
        let said = "Okay. We're fine with it once the scan comes back clean."
        let r = try XCTUnwrap(NotePrompt.parse(#"{"number":"CR-12","title":"Move the Orion database","decision":"Approved, with one condition","undecided":false,"lines":["- Condition: a clean scan"],"nobody_said":"Who tells the sites?","heard":"we're fine with it once the scan comes back clean","who":"Security"}"#, said: said))
        XCTAssertEqual(r.note.lines, ["Condition: a clean scan"])
        XCTAssertEqual(r.note.who, "Security")
        XCTAssertFalse(r.note.isUndecided)
        let made = try XCTUnwrap(NotePrompt.parse(#"{"decision":"","undecided":true,"lines":[],"heard":"we all agreed","number":"null"}"#, said: said))
        XCTAssertNil(made.note.heard, "Words nobody said are never shown as said")
        XCTAssertEqual(made.note.decision, "No decision recorded")
        XCTAssertNil(made.number)
    }

    func testWhereANoteGoes() {
        let n = ItemNote(decision: "Approved")
        var list = [a, b]
        XCTAssertEqual(NotePrompt.place(.init(number: "CR-14", title: "", note: n), in: &list, thought: a.id, sure: false), b.id, "It was clearly about the other one")
        XCTAssertEqual(NotePrompt.place(.init(number: "CR-14", title: "", note: n), in: &list, thought: a.id, sure: true), a.id, "The user chose")
        XCTAssertEqual(NotePrompt.place(.init(number: nil, title: "Something", note: n), in: &list, thought: a.id, sure: false), a.id)
        _ = NotePrompt.place(.init(number: "CR-19", title: "Badge readers", note: n), in: &list, thought: a.id, sure: false)
        XCTAssertEqual(list.last?.name, "CR-19, Badge readers")
    }

    /// Given on one device, there on the other, before or after it's opened.
    @MainActor func testAnAgendaGivenAheadReachesTheOtherDevice() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let ipad = MeetingStore(directory: dir), phone = MeetingStore(directory: dir)
        let start = Date(timeIntervalSince1970: Date().timeIntervalSince1970.rounded())
        XCTAssertTrue(ipad.setAgendaAhead([a, b], title: "Change board", start: start))
        XCTAssertNil(phone.agendaAhead("Change board", near: start))
        phone.load()
        XCTAssertEqual(phone.agendaAhead("change board", near: start.addingTimeInterval(400))?.items.map(\.id), [a.id, b.id])
        XCTAssertNil(phone.agendaAhead("Change board", near: start.addingTimeInterval(86_400)), "Not tomorrow's")
        // The event moved ten minutes: still the same agenda, not a second one.
        phone.setAgendaAhead([b], title: "Change board", start: start.addingTimeInterval(600), now: Date().addingTimeInterval(5))
        ipad.load()
        XCTAssertEqual(ipad.agendas.count, 1)
        XCTAssertEqual(ipad.agendas.first?.items.map(\.id), [b.id])
        // A week on it's gone.
        ipad.loadAgendas(try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil), now: start.addingTimeInterval(9 * 86_400))
        XCTAssertTrue(ipad.agendas.isEmpty)
    }

    /// Given before iCloud answered: it moves to the synced folder with everything else.
    @MainActor func testAnAgendaMovesToTheSyncedFolder() {
        let one = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString), two = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: one); try? FileManager.default.removeItem(at: two) }
        let store = MeetingStore(directory: one)
        store.setAgendaAhead([a], title: "Change board", start: Date())
        store.use(two)
        XCTAssertEqual(MeetingStore(directory: two).agendas.first?.items.map(\.id), [a.id])
    }

    func testTheLaterAgendaWins() {
        let t = Date(timeIntervalSince1970: 1_800_000_000)
        let one = AgendaAhead(title: "Change board", start: t, items: [a], updatedAt: t), two = AgendaAhead(title: "Change board", start: t, items: [], updatedAt: t.addingTimeInterval(9))
        XCTAssertEqual(AgendaAhead.newer(one, two), two)
        XCTAssertEqual(AgendaAhead.newer(two, one), two)
        XCTAssertEqual(one.file, two.file)
    }

    func testMovedToTheRightItem() {
        var list = [a, b]
        list.start(a.id, at: Date(), lap: 1, piece: 0)
        list[0].note = ItemNote(decision: "Denied")
        list.move(a.id, to: b.id)
        XCTAssertNil(list[0].note)
        XCTAssertNil(list[0].talked)
        XCTAssertEqual(list[1].note?.decision, "Denied")
    }

    func testWordsToPaste() throws {
        var m = Meeting(title: "Change board", startedAt: Date(timeIntervalSince1970: 1_798_563_600))
        var one = a
        one.note = ItemNote(decision: "Approved", lines: ["Dana sends the results"])
        m.items = [one, b]
        XCTAssertTrue(m.itemNotesText.hasPrefix("CR-12, Move the Orion database\nChange board, "))
        XCTAssertTrue(m.itemNotesText.contains("\nApproved\n- Dana sends the results"))
        XCTAssertTrue(m.itemNotesText.hasSuffix("No note: CR-14, New sign-in page"))
        let back = try JSONDecoder().decode(Meeting.self, from: JSONEncoder().encode(m))
        XCTAssertEqual(back.items?.map(\.name), m.items?.map(\.name))
        // An older file has no items.
        XCTAssertNil(try JSONDecoder().decode(Meeting.self, from: JSONEncoder().encode(Meeting(title: "Old", startedAt: Date()))).items)
    }
}

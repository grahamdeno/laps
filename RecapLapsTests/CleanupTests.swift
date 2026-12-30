import XCTest
@testable import RecapLaps

final class CleanupTests: XCTestCase {
    private let t = Date(timeIntervalSince1970: 1_798_000_000)
    private func item(_ text: String, _ kind: ProjectStatus.Kind = .milestone) -> ProjectStatus.Item {
        .init(id: UUID(), kind: kind, text: text, heardCount: 1, confirmed: false, closed: false, sources: [.init(meetingID: UUID(), meetingTitle: "Orion sync", date: t, heard: nil)], updatedAt: t)
    }

    func testOnlyWhatTheCleanupChangedIsChanged() {
        var orion = ProjectStatus(name: "Orion", updatedAt: t), lyra = ProjectStatus(name: "Lyra", updatedAt: t)
        orion.items = [item("Ravi sends the list Friday"), item("Cutover, Jan 26"), item("Vendor may slip", .risk)]
        let base = [orion, lyra]
        // Cleaned: the task goes to history, the risk goes to the other project.
        var c = orion, l = lyra
        c.items[0].closed = true; c.items[0].asideAt = t.addingTimeInterval(9000)
        l.items = [c.items.remove(at: 2)]
        // Since the export, a line was added and another reworded by the user.
        var now = orion
        now.items[1].text = "Cutover, Feb 2"; now.items[1].updatedAt = t.addingTimeInterval(500)
        now.items.append(item("Training, Feb 9"))
        now.updatedAt = t.addingTimeInterval(500)
        let out = Cleanup.pages([now, lyra], base: base, clean: [c, l], at: t.addingTimeInterval(10_000))
        XCTAssertEqual(out.map(\.name), ["Orion", "Lyra"])
        XCTAssertEqual(out[0].items.map(\.text).sorted(), ["Cutover, Feb 2", "Ravi sends the list Friday", "Training, Feb 9"])
        XCTAssertNotNil(out[0].items.first { $0.text.hasPrefix("Ravi") }?.asideAt)
        XCTAssertEqual(out[1].items.map(\.text), ["Vendor may slip"])
    }

    func testAndItCanAllBePutBack() {
        var orion = ProjectStatus(name: "Orion", updatedAt: t)
        orion.items = [item("Ravi sends the list Friday"), item("Cutover, Jan 26")]
        var c = orion
        c.items[0].closed = true; c.items[0].asideAt = t.addingTimeInterval(9000)
        c.items.remove(at: 1)
        let after = Cleanup.pages([orion], base: [orion], clean: [c], at: t.addingTimeInterval(10_000))
        let back = Cleanup.pages(after, base: after, clean: [orion], at: t.addingTimeInterval(20_000))
        XCTAssertTrue(back[0].sameContent(as: orion))
    }

    func testAMeetingsActions() {
        var m = Meeting.new(startedAt: t)
        m.title = "Orion sync"
        m.actions = [ActionItem(id: UUID(), text: "Roll the password", done: false, owner: "Thomas Wells"), ActionItem(id: UUID(), text: "Send the list", done: false, owner: "Ravi Shah")]
        let base = CleanupFile.Slim(m)
        var clean = base
        clean.actions?[0].owner = "Thomas Reed"
        clean.actions?[1].dismissed = "past"
        clean.actions?.append(ActionItem(id: UUID(), text: "Book the test", done: false))
        // Finished in the app since: that stays.
        m.actions?[1].done = true
        let out = Cleanup.meeting(m, base: base, clean: clean)
        XCTAssertEqual(out?.actions?.first { $0.text == "Roll the password" }?.owner, "Thomas Reed")
        XCTAssertEqual(out?.actions?.first { $0.text == "Send the list" }?.done, true)
        XCTAssertNil(out?.actions?.first { $0.text == "Send the list" }?.dismissed)
        XCTAssertEqual(out?.actions?.count, 3)
        XCTAssertNil(Cleanup.meeting(m, base: base, clean: base))
    }

    func testNoAddressLeavesAndTheFileReadsBack() throws {
        var m = Meeting.new(startedAt: t)
        m.summary = "Write to dana.reyes@example.com today."
        let f = CleanupFile(pages: [ProjectStatus(name: "Orion", updatedAt: t)], meetings: [.init(m)], people: [Person(name: "Dana Reyes", role: "Lead")], know: KnowHow())
        let e = JSONEncoder(), d = JSONDecoder()
        e.dateEncodingStrategy = .iso8601; d.dateDecodingStrategy = .iso8601
        let data = Cleanup.noAddresses(try e.encode(f))
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("@"))
        let back = try d.decode(CleanupFile.self, from: data)
        XCTAssertEqual(back.meetings[0].summary, "Write to (address) today.")
        XCTAssertEqual(back.people, f.people)
        var c = back
        c.people = []
        XCTAssertEqual(Cleanup.counts(CleanupChanges(note: nil, base: back, clean: c)).map(\.name), ["People"])
    }

    func testAddressesAreAddedOrPutUnderTheRightName() {
        let now = [Contact(name: "Dana R", email: "dana@example.com"), Contact(name: "Boss", email: "kim@example.com", byUser: true), Contact(name: "Luis Vega", email: "luis@example.com")]
        let clean = [Contact(name: "Dana Reyes", email: "dana@example.com"), Contact(name: "Kim Park", email: "kim@example.com"), Contact(name: "Dana Reyes", email: "dana@partner.example.com")]
        let out = Cleanup.contacts(now, base: [], clean: clean)
        XCTAssertEqual(out.map(\.name), ["Dana Reyes", "Boss", "Luis Vega", "Dana Reyes"])
        // And all of it can be put back.
        XCTAssertEqual(Cleanup.contacts(out, base: out, clean: now), now)
    }

    func testTheNameSomeoneGoesBy() throws {
        let people = [Person(name: "Rob Hale", role: "Lead", also: ["Robert Hale", "Bobby"]), Person(name: "Tom Vance", role: "", also: ["Thomas Vance"]), Person(name: "Thomas Wells", role: "")]
        func who(_ n: String) -> String? { MeetingFocus.matchPerson(n, people: people)?.name }
        XCTAssertEqual(who("Robert Hale"), "Rob Hale")
        XCTAssertEqual(who("Hale, Robert J CTR ORG HQ (USA)"), "Rob Hale")
        XCTAssertEqual(who("Robert H."), "Rob Hale")
        XCTAssertEqual(who("Bobby"), "Rob Hale")
        XCTAssertEqual(who("Thomas Vance"), "Tom Vance")
        XCTAssertEqual(who("Tom"), "Tom Vance")
        let mac = Person(name: "Michael Macready", role: "", called: "Mac"), will = Person(name: "Will Marsh Green", role: "", called: "Will MG")
        XCTAssertEqual([mac.short, will.short, people[0].short], ["Mac", "Will MG", "Rob H."])
        XCTAssertEqual(MeetingFocus.matchPerson("Mac", people: [mac, will])?.name, "Michael Macready")
        XCTAssertEqual(MeetingFocus.matchPerson("Will MG", people: [mac, will])?.name, "Will Marsh Green")
        XCTAssertNil(who("Thomas"), "Two people it could be: asked, not guessed")
        // One person in the book, with the address from the invite.
        let book = PeopleBook(people: people, contacts: [Contact(name: "Hale, Robert J CTR ORG", email: "robert.hale@example.com")])
        XCTAssertEqual(book.entries.map(\.name), ["Rob Hale", "Tom Vance", "Thomas Wells"])
        XCTAssertEqual(book.person("Robert Hale")?.emails, ["robert.hale@example.com"])
        // Older files load.
        XCTAssertNil(try JSONDecoder().decode(Person.self, from: Data(#"{"name":"Dana Reyes","role":""}"#.utf8)).also)
    }
}

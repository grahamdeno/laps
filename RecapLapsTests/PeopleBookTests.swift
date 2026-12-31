import XCTest
@testable import RecapLaps

/// 0.16: one clean entry a person. Made-up people.
final class PeopleBookTests: XCTestCase {
    func testNamesComeOutClean() {
        for (raw, want) in [("Reyes, Dana M CTR ORG HQ (USA)", "Dana Reyes"), ("Reyes, Dana (Contractor)", "Dana Reyes"), ("Dana Reyes <dana@example.com>", "Dana Reyes"),
                            ("dana.m.reyes.ctr@example.com", "Dana Reyes"), ("dana.m.reyes.ctr", "Dana Reyes"), ("Dana Reyes, PMP", "Dana Reyes"), ("Dana Reyes CTR ORG", "Dana Reyes"), ("DANA REYES", "Dana Reyes"),
                            ("Van Dyke, Anna", "Anna Van Dyke"), ("VAN DYKE, ANNA", "Anna Van Dyke"), ("Tom (support)", "Tom (support)"), ("JT", "JT"), ("Clark, Owen T CTR ORG G3-5-7 (USA)", "Owen Clark"), ("Priya", "Priya"), ("Sam K.", "Sam K."),
                            ("dreyes@example.com", "dreyes@example.com")] {
            XCTAssertEqual(PersonName.clean(raw), want, raw)
        }
        XCTAssertEqual(PersonName.key("Dana M Reyes"), PersonName.key("Reyes, Dana"))
        XCTAssertNotEqual(PersonName.key("Dana Reyes"), PersonName.key("Dana Ruiz"))
    }

    func testOnePersonOnceWithEveryAddress() {
        let b = PeopleBook(people: [Person(name: "Marcus Lee", role: "Security lead")], teams: [FunctionalArea(name: "Infrastructure", lead: "Luis Vega", members: ["Owen Clark"])],
                           met: ["Lee, Marcus T CTR ORG (USA)", "Priya", "Ortiz, Sam"],
                           contacts: [Contact(name: "Lee, Marcus T CTR ORG (USA)", email: "marcus.lee@example.com"), Contact(name: "Vega, Luis", email: "luis@example.com"),
                                      Contact(name: "Luis Vega", email: "lvega@example.com"), Contact(name: "Kim Park", email: "kim@example.com")], me: "Pat Doe")
        XCTAssertEqual(b.list().map(\.name), ["Luis Vega", "Marcus Lee", "Owen Clark", "Sam Ortiz"], "no first names alone, and nobody only on an invite")
        XCTAssertEqual(b.person("Marcus Lee")?.email, "marcus.lee@example.com")
        XCTAssertEqual(b.person("Marcus Lee")?.detail, "Security lead")
        XCTAssertEqual(b.person("Luis Vega")?.emails.count, 2)
        XCTAssertNil(b.person("Luis Vega")?.email, "two addresses are never guessed between")
        XCTAssertEqual(b.toFix.map(\.name), ["Luis Vega", "Owen Clark", "Sam Ortiz"])
        XCTAssertEqual(b.list("kim").map(\.name), ["Kim Park"], "found once looked for")
        XCTAssertNil(PeopleBook(people: [Person(name: "Pat Doe", role: "")], me: "Pat Doe").person("Pat Doe"))
    }

    func testAToLineFromOutlook() {
        let got = PastedPeople.read("Clark, Owen T CTR ORG HQ (USA) <owen.clark@example.com>; Park, Kim <kim.park@example.com>;\nana.diaz@example.com")
        XCTAssertEqual(got.map(\.name), ["Owen Clark", "Kim Park", "Ana Diaz"])
        XCTAssertEqual(got.map(\.email), ["owen.clark@example.com", "kim.park@example.com", "ana.diaz@example.com"])
        XCTAssertEqual(PastedPeople.read("Dana Reyes <dana@example.com>, Ravi Shah <ravi@example.com>").map(\.name), ["Dana Reyes", "Ravi Shah"])
        XCTAssertEqual(PastedPeople.read("Chris: infrastructure engineer").map(\.role), ["infrastructure engineer"])
        XCTAssertEqual(PastedPeople.read("Reyes, Dana; Shah, Ravi").map(\.name), ["Dana Reyes", "Ravi Shah"], "names alone are kept, to add an address to")
        XCTAssertTrue(PastedPeople.read(" ;; \n 12 ").isEmpty)
    }

    @MainActor func testAddingSomeoneKeepsThemAndUndoTakesThemOut() {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = MeetingStore(directory: dir)
        store.changeKnowHow { $0.contacts = [Contact(name: "Vega, Luis", email: "luis@example.com"), Contact(name: "Luis Vega", email: "lvega@example.com")] }
        XCTAssertNil(store.knowHow.address(for: "Luis Vega"))
        XCTAssertTrue(store.setAddress("luis@example.com", for: "Luis Vega"))
        XCTAssertEqual(MeetingStore(directory: dir).knowHow.address(for: "Luis Vega"), "luis@example.com", "picking one settles it")
        XCTAssertEqual(store.addPeople([.init(name: "Owen Clark", email: "owen@example.com", role: "DevOps")]), ["Owen Clark"])
        let again = MeetingStore(directory: dir)
        XCTAssertEqual(again.people.map(\.name), ["Owen Clark"])
        XCTAssertEqual(again.knowHow.address(for: "Owen Clark"), "owen@example.com")
        if let e = UndoCenter.shared.recent.first { UndoCenter.shared.undo(e.id) }
        XCTAssertTrue(store.people.isEmpty)
        XCTAssertNil(store.knowHow.address(for: "Owen Clark"))
        XCTAssertEqual(store.knowHow.address(for: "Luis Vega"), "luis@example.com")
    }

    @MainActor func testSomeoneCanHaveThreeAddresses() {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = MeetingStore(directory: dir)
        store.changeKnowHow { $0.contacts = [Contact(name: "Vega, Luis", email: "luis@example.com"), Contact(name: "Luis Vega", email: "lvega@example.org")] }
        XCTAssertTrue(store.setAddresses(["lvega@example.org", "Luis@example.com", "luis@example.com", "lv@example.net", "one@example.too.many"], for: "Luis Vega"))
        let k = MeetingStore(directory: dir).knowHow
        XCTAssertEqual(k.addresses(for: "Luis Vega"), ["lvega@example.org", "Luis@example.com", "lv@example.net"])
        // The main one is the one to write to, by any form of the name.
        XCTAssertEqual(k.address(for: "Luis Vega"), "lvega@example.org")
        XCTAssertEqual(k.address(for: "Luis"), "lvega@example.org")
        let e = PeopleBook(contacts: k.contacts).person("Luis Vega")
        XCTAssertEqual(e?.email, "lvega@example.org")
        XCTAssertEqual(e?.needs, false)
        // Pasting them again with a known address changes nothing.
        store.addPeople([.init(name: "Luis Vega", email: "lv@example.net", role: "Ops")])
        XCTAssertEqual(store.knowHow.address(for: "Luis Vega"), "lvega@example.org")
        XCTAssertFalse(store.setAddresses(["fine@example.com", "not one"], for: "Luis Vega"))
        XCTAssertEqual(store.knowHow.addresses(for: "Luis Vega").count, 3)
        // Down to one again.
        XCTAssertTrue(store.setAddress("lv@example.net", for: "Luis Vega"))
        XCTAssertEqual(store.knowHow.addresses(for: "Luis Vega"), ["lv@example.net"])
    }

    /// 0.35: someone removed stays gone when they're on a later invite, until the user adds them again. Undo puts everything back.
    @MainActor func testSomeoneRemovedStaysGone() {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = MeetingStore(directory: dir)
        store.addPeople([.init(name: "Owen Clark", email: "owen@example.com", role: "DevOps")])
        store.setTeams(["Security"], for: "Owen Clark")
        let e = store.peopleBook().person("Owen Clark")!
        store.removePerson(e)
        let k = MeetingStore(directory: dir).knowHow
        XCTAssertEqual(k.gone, [PersonName.key("Owen Clark")])
        XCTAssertTrue(k.areas.allSatisfy { $0.everyone.isEmpty })
        XCTAssertTrue(store.people.isEmpty)
        let met = ["Clark, Owen T CTR ORG (USA)", "Ortiz, Sam"]
        XCTAssertEqual(PeopleBook(met: met, gone: Set(k.gone)).list().map(\.name), ["Sam Ortiz"])
        XCTAssertEqual(PeopleBook(people: [Person(name: "Owen Clark", role: "")], met: met, gone: Set(k.gone)).list().count, 2, "added again, they're back")
        if let u = UndoCenter.shared.recent.first { UndoCenter.shared.undo(u.id) }
        XCTAssertTrue(store.knowHow.gone.isEmpty)
        XCTAssertEqual(store.people.map(\.name), ["Owen Clark"])
        XCTAssertEqual(store.knowHow.area(of: "Owen Clark").map(\.name), ["Security"])
    }

    func testRemovedPeopleJoinFromTwoDevicesAndOlderFilesLoad() throws {
        var a = KnowHow(), b = KnowHow()
        a.gone = ["owen clark"]; b.gone = ["sam ortiz"]
        XCTAssertEqual(Set(KnowHow.merge(mine: a, theirs: b, base: KnowHow()).gone), ["owen clark", "sam ortiz"])
        XCTAssertTrue(try JSONDecoder().decode(KnowHow.self, from: Data("{}".utf8)).gone.isEmpty)
    }

    func testAMainAddressFromTheCalendarCounts() {
        let two = [Contact(name: "Dana Reyes", email: "dana@old.example"), Contact(name: "Dana Reyes", email: "dana@new.example", main: true)]
        let b = PeopleBook(people: [Person(name: "Dana Reyes", role: "Lead")], contacts: two)
        XCTAssertEqual(b.person("Dana Reyes")?.email, "dana@new.example")
        XCTAssertTrue(b.toFix.isEmpty)
        var k = KnowHow(); k.contacts = two
        XCTAssertEqual(k.address(for: "Dana Reyes"), "dana@new.example")
    }

    func testTheUserIsNeverAskedForTheirOwnAddress() {
        let b = PeopleBook(people: [Person(name: "Alex Moore", role: "")], contacts: [Contact(name: "Alex Moore", email: "a@one.example"), Contact(name: "Alex Moore", email: "a@two.example")], me: "Alex")
        XCTAssertTrue(b.toFix.isEmpty)
        XCTAssertNotNil(b.person("Alex Moore"))
    }

    func testWhatSomebodyDidIsNotAName() {
        XCTAssertTrue(OwnerNames.read("facilitator (tagged Dana R., possibly you)").isNobody)
        XCTAssertEqual(OwnerNames.read("Dana Reyes (contractor)").people.count, 1)
        XCTAssertEqual(OwnerNames.read("dana").people, ["dana"])
    }

    /// 0.75: one person, listed or invited under more than one name.
    func testSomeoneListedUnderAnotherOfTheirNamesShowsOnce() {
        let people = [Person(name: "Marc Reyes", role: "Leads Data", also: ["Marcus Reyes", "D Marcus Reyes"]), Person(name: "Marcus Reyes", role: "Data"),
                      Person(name: "Dana Reyes", role: "", also: ["D Reyes"]), Person(name: "Kim Park", role: "")]
        let book = PeopleBook(people: people, met: ["D Reyes", "Marcus Reyes"])
        XCTAssertEqual(book.list().map(\.name), ["Dana Reyes", "Kim Park", "Marc Reyes"])
        XCTAssertEqual(book.person("Marcus Reyes")?.detail, "Leads Data")
        XCTAssertEqual(book.person("D Reyes")?.name, "Marc Reyes", "how the invite for D Marcus used to read")
        XCTAssertEqual(PersonName.clean("Reyes, D Marcus (Marc) CIV ORG HQ (USA)"), "Marcus Reyes")
        XCTAssertEqual(PersonName.clean("Reyes, D CTR ORG"), "D Reyes")
        XCTAssertEqual(PersonName.clean("Reyes, Dana M CTR ORG"), "Dana Reyes")
    }

    func testANameTwoPeopleShareIsNobodys() {
        let people = [Person(name: "Sam Ortiz", role: "", also: ["S Ortiz"]), Person(name: "Sara Ortiz", role: "", also: ["S Ortiz"])]
        XCTAssertNil(PeopleBook(people: people).person("S Ortiz"))
    }
}

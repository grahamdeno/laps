import XCTest
@testable import RecapLaps

/// 0.16: one clean entry a person. Made-up people.
final class PeopleBookTests: XCTestCase {
    func testNamesComeOutClean() {
        for (raw, want) in [("Reyes, Dana M CTR ORG HQ (USA)", "Dana Reyes"), ("Reyes, Dana (Contractor)", "Dana Reyes"), ("Dana Reyes <dana@example.com>", "Dana Reyes"),
                            ("dana.m.reyes.ctr@example.com", "Dana Reyes"), ("Dana Reyes, PMP", "Dana Reyes"), ("Dana Reyes CTR ORG", "Dana Reyes"), ("DANA REYES", "Dana Reyes"),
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
}

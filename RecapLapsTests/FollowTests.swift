import XCTest
@testable import RecapLaps

/// Following only what's yours (0.37). Made-up people and projects.
final class FollowTests: XCTestCase {
    private var f: Follow { Follow(people: Set(["Dana Reyes", "Ravi Shah"].map(KnowHow.plain)), levels: [ProjectStatus.key("Lyra"): .people, ProjectStatus.key("Cygnus"): .nothing]) }

    func testNothingIsHiddenUntilTheUserChooses() {
        XCTAssertTrue(Follow().shows(owner: "Kim Park", mine: false, projects: ["Lyra"]))
        XCTAssertFalse(Follow().isOn)
    }

    func testAProjectTheyAnswerForShowsEverything() {
        XCTAssertTrue(f.shows(owner: "Kim Park", mine: false, projects: ["Orion"]))
        XCTAssertTrue(f.shows(owner: nil, mine: false, projects: ["Orion"]))
        XCTAssertTrue(f.shows(owner: "Kim Park", mine: false, projects: ["Cygnus", "Orion"]), "one of its projects is enough")
        XCTAssertTrue(f.shows(owner: "Kim Park", mine: false, projects: []))
    }

    func testOnlyTheirPeopleCountOnTheOthers() {
        XCTAssertTrue(f.shows(owner: "Ravi Shah", mine: false, projects: ["Lyra"]))
        XCTAssertTrue(f.shows(owner: "Kim Park and Ravi Shah", mine: false, projects: ["Lyra"]))
        XCTAssertFalse(f.shows(owner: "Kim Park", mine: false, projects: ["Lyra"]))
        XCTAssertFalse(f.shows(owner: nil, mine: false, projects: ["Lyra"]))
        XCTAssertFalse(f.shows(owner: "Ravi Shah", mine: false, projects: ["Cygnus"]))
        XCTAssertTrue(f.shows(owner: "you", mine: true, projects: ["Cygnus"]), "their own always shows")
    }

    func testWhatHoldsThemUpStillShows() {
        XCTAssertTrue(f.shows(owner: "Kim Park", mine: false, projects: ["Lyra"], waitingOn: "Dana Reyes"))
        var quiet = f
        quiet.holdups = false
        XCTAssertFalse(quiet.shows(owner: "Kim Park", mine: false, projects: ["Lyra"], waitingOn: "Dana Reyes"))
    }

    func testTheChoicesAreKeptAndOlderFilesLoad() throws {
        var p = ProjectStatus(name: "Lyra", updatedAt: Date())
        XCTAssertNil(try JSONDecoder().decode(ProjectStatus.self, from: JSONEncoder().encode(p)).follow)
        p.follow = "people"
        XCTAssertEqual(try JSONDecoder().decode(ProjectStatus.self, from: JSONEncoder().encode(p)).follow, "people")
        var k = KnowHow()
        k.myPeople = ["Dana Reyes"]
        XCTAssertEqual(try JSONDecoder().decode(KnowHow.self, from: JSONEncoder().encode(k)).myPeople, ["Dana Reyes"])
        XCTAssertNil(try JSONDecoder().decode(KnowHow.self, from: Data("{}".utf8)).myPeople)
        XCTAssertEqual(KnowHow.merge(mine: k, theirs: KnowHow(), base: KnowHow()).myPeople, ["Dana Reyes"])
    }
}

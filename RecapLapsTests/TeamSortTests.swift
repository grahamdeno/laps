import XCTest
@testable import RecapLaps

/// 0.43: who is likely on which team. Made-up people.
final class TeamSortTests: XCTestCase {
    private let leads = [(team: "Security", lead: "Dana Reyes"), (team: "Data", lead: "Ravi Shah")]
    func testSmallMeetingsWithOneLeadSaySo() {
        let four = Array(repeating: ["Priya Patel", "Dana Reyes"], count: 4)
        XCTAssertEqual(TeamSort.met("Priya Patel", invites: four, leads: leads)?.team, "Security")
        XCTAssertNil(TeamSort.met("Priya Patel", invites: four + Array(repeating: ["Priya Patel", "Ravi Shah"], count: 3), leads: leads), "as often with another lead")
        XCTAssertNil(TeamSort.met("Priya Patel", invites: Array(four.prefix(2)), leads: leads), "too few")
        let big = Array(repeating: ["Priya Patel", "Dana Reyes"] + (0..<20).map { "Guest \($0)" }, count: 5)
        XCTAssertNil(TeamSort.met("Priya Patel", invites: big, leads: leads), "a big meeting says nothing")
    }
}

import XCTest
@testable import RecapLaps

/// 0.76: a name leads to one person, or nowhere. Made-up people.
final class NameLinksTests: XCTestCase {
    func testAWrittenNameIsOnePersonOrNobody() {
        let b = NameLinks.book(["Dana Reyes", "Ravi Shah", "Sam Ortiz", "Sam Cole", "Kim"])
        XCTAssertEqual(NameLinks.person("Dana", b), "Dana Reyes")
        XCTAssertEqual(NameLinks.person("Dana R.", b), "Dana Reyes")
        XCTAssertEqual(NameLinks.person("Kim", b), "Kim")
        XCTAssertNil(NameLinks.person("Sam", b), "two Sams")
        XCTAssertEqual(NameLinks.person("Sam O", b), "Sam Ortiz")
        XCTAssertNil(NameLinks.person("Owen", b))
    }
    func testALinkComesBackAsTheSameName() {
        for to in [NameLinks.To.person("Zoë O\u{2019}Neil & Co"), .team("Data Engineering")] { XCTAssertEqual(NameLinks.url(to).flatMap(NameLinks.to), to) }
        XCTAssertNil(NameLinks.to(URL(string: "https://example.com/person?n=Dana")!))
    }
}

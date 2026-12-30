import XCTest
@testable import RecapLaps

/// Old meetings from Teams, with names and photos (0.52). Made-up people only.
final class TeamsFileTests: XCTestCase {
    private var utc: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "America/New_York")!; return c }
    private func at(_ s: String) -> Date { ISO8601DateFormatter().date(from: s)! }

    private let spoken = "UEsDBBQAAAAIAFF6nV0g3+yPOQEAAHMDAAARAAAAd29yZC9kb2N1bWVudC54bWy1U01PwkAQ/SuTPRhNgH4AgmtbQsCTISLi2WzbTd3AfmR2sfTfm0VRoyQYEi5v5vDem5eZTDLayjW8cbRCq5REnZCMsqSmpS42kisHW7lWltYpqclnz1LC9j2mBInn57psfDUe0IPLHlBoBbbAjWzHYXwdxfHwJYrCbq/bnnHuhKpgwQuNpVBVEniJR9yh+e025QWXOUeIhy3wdi3o0bA7nx1VRgMJ/b49wiuR1UJVWcJovhYGkPpxZUowJsFO8MWoaY7Bh/eCN9y2YMoUg0eYLBcwnszu4PL5aXwF1jF0vASHTNkChXFCq5NjRKfGAAhpOPic+0O0fOVQaNOA49aBYdbysnOAVouCd86yvTnDVQvuhfwbOaLRzaHITK0sXDBpbqHSusybM0U7clhtzD8OG+wfI/j+qOwdUEsDBBQAAAAIAFF6nV2FqgPXaAAAAMUAAAAcAAAAd29yZC9fcmVscy9kb2N1bWVudC54bWwucmVsc7MJSs1JLMnMzyvOyCwotrNB5ip4ptgqFRkqKYQkFqWnltgq5aamZCbqJ+oV5KUr6WNTa4SuNgm3WmOE2oySkoJiK339Cr3UisTcgpxU/WSwPqgC3/yUVFsl14qS1KK8xByQafqorgYAUEsDBBQAAAAIAFF6nV1xM6CH4AAAANsAAAAQAAAAd29yZC9tZWRpYS9hLnBuZwHbACT/iVBORw0KGgoAAAANSUhEUgAAABgAAAAYCAIAAABvFaqvAAAAoklEQVR4Xq3SiwqDIBSA4b+t3ddlau3933TkWEmWnWODHxGFDxUL4P6PyoGh2N8IHdhXCB3Z0QwqyS2GTmS1CJ3RtwZdUJaArmhKQzfEbULSby+BHggSQk+2kkMVq/VQqaCaeW5c0UINUzaYNxlQy5Dx41Qe9CIqAzJeMbO0kPXX+UI2TAU5/7oh5PilguolqMMnh3r/ZeITdQxbvRyqktD7A2RUEzibUGtVAAAAAElFTkSuQmCCUEsDBBQAAAAIAFF6nV0GLQRZZgAAAGUAAAAQAAAAd29yZC9tZWRpYS9iLnBuZ+sM8HPn5ZLiYmBg4PX0cAliYGCQAGEOJgYGhnzRVesZGBh0PF0cQyrikm0OBhx04D3gwuvskHBF4VCCSQ9H80UDJR63wx0GErzKhxI+tAoymOczFrD57bNlYGBg8HT1c1nnlNAEAFBLAQIUAxQAAAAIAFF6nV0g3+yPOQEAAHMDAAARAAAAAAAAAAAAAACAAQAAAAB3b3JkL2RvY3VtZW50LnhtbFBLAQIUAxQAAAAIAFF6nV2FqgPXaAAAAMUAAAAcAAAAAAAAAAAAAACAAWgBAAB3b3JkL19yZWxzL2RvY3VtZW50LnhtbC5yZWxzUEsBAhQDFAAAAAgAUXqdXXEzoIfgAAAA2wAAABAAAAAAAAAAAAAAAIABCgIAAHdvcmQvbWVkaWEvYS5wbmdQSwECFAMUAAAACABRep1dBi0EWWYAAABlAAAAEAAAAAAAAAAAAAAAgAEYAwAAd29yZC9tZWRpYS9iLnBuZ1BLBQYAAAAABAAEAAUBAACsAwAAAAA="
    private let timed = "UEsDBBQAAAAIAFF6nV1CUy7i5wAAAAACAAARAAAAd29yZC9kb2N1bWVudC54bWylkVFLw0AMx79KuAdR2O5y2oqebUfZfPDBBzf9AO0WukGvJ+nVrt9eTjsUN0EQQhKS/5/8IMlsb2t4I253rkmFlihmWdKbjVt3lhoPe1s3relT0YuxL1JRHHpOBYugL91mCPU1JA7JZ4gmRCSjW4Tp9KzydzDOYhnFmKigCmZWn44lDdROYFE0BTzB/HkJ+fzxHs5fVvnFsTqveVdtvRw36uOwGhlOgMTyGn+C3EjEf4M8QNVR24J31jG7fgILWpMtieEK/fZvgNpoDDDfAbXRl78AupLYH89XRDC47tRJdfiS+npv9g5QSwECFAMUAAAACABRep1dQlMu4ucAAAAAAgAAEQAAAAAAAAAAAAAAgAEAAAAAd29yZC9kb2N1bWVudC54bWxQSwUGAAAAAAEAAQA/AAAAFgEAAAAA"

    func testAWordTranscriptGivesNamesTimesAndRealPhotosOnly() throws {
        let f = try XCTUnwrap(TeamsFile.read(Data(base64Encoded: spoken)!, name: "whatever.docx", calendar: utc))
        XCTAssertEqual(f.title, "Orion scrum")
        XCTAssertEqual(f.start, at("2026-12-28T16:03:00Z"))
        XCTAssertEqual(f.when, .said)
        XCTAssertEqual(f.people, ["Dana Reyes", "Kim Park"])
        XCTAssertEqual(f.lines.map(\.text), ["The copy test passed. Twice.", "Thanks & goodbye."])
        XCTAssertEqual(f.lines[0].start, 7)
        XCTAssertEqual(f.lines[0].end, 79)
        XCTAssertEqual(f.seconds, 1075)
        // Kim has only the letter Teams drew.
        XCTAssertEqual(Array(f.photos.keys), ["Dana Reyes"])
        XCTAssertNotNil(PersonPhotos.small(f.photos["Dana Reyes"]!))
    }

    func testAWordFileWithTimesFindsItsDayInTheWords() throws {
        let f = try XCTUnwrap(TeamsFile.read(Data(base64Encoded: timed)!, name: "Orion__Daily_Standup.docx", now: at("2026-12-29T20:00:00Z"), calendar: utc))
        XCTAssertEqual(f.title, "Orion: Daily Standup")
        XCTAssertEqual(f.lines.count, 2)
        XCTAssertEqual(f.people, ["Dana Reyes", "Robert"])
        XCTAssertEqual(utc.dateComponents([.year, .month, .day], from: try XCTUnwrap(f.start)), DateComponents(year: 2026, month: 12, day: 29))
        XCTAssertEqual(f.when, .heard("tomorrow, December 30th"))
        // The same file under another name is the same meeting.
        XCTAssertEqual(f.id, TeamsFile.read(Data(base64Encoded: timed)!, name: "b.docx", now: at("2026-12-29T20:00:00Z"), calendar: utc)?.id)
    }

    func testANamedDownloadHasItsDayAndAnythingElseIsRefused() {
        XCTAssertEqual(TeamsFile.stamp("Orion scrum-20261228_110343-Meeting Recording", calendar: utc).start, at("2026-12-28T16:03:43Z"))
        XCTAssertNil(TeamsFile.stamp("Release 20269999", calendar: utc).start)
        XCTAssertEqual(TeamsFile.length("1h 2m 3s"), 3723)
        XCTAssertNil(TeamsFile.read(Data("hello".utf8), name: "a.txt"))
        XCTAssertNil(DocxFile(Data([0x50, 0x4B, 3, 4, 0, 0])))
        XCTAssertNil(TeamsFile.read(Data(base64Encoded: spoken)!.prefix(300), name: "a.docx"))
    }

    func testPeopleAreMatchedToTheListAndAFirstNameIsAsked() throws {
        let a = try XCTUnwrap(TeamsFile.read(Data(base64Encoded: spoken)!, name: "a.docx")), b = try XCTUnwrap(TeamsFile.read(Data(base64Encoded: timed)!, name: "b.docx"))
        let all = FoundPerson.all([a, b], listed: ["Kim Park"], me: "Dana Reyes")
        XCTAssertEqual(all.map(\.said), ["Dana Reyes", "Kim Park", "Robert"])
        XCTAssertEqual(all.map(\.known), [.me, .listed, .firstOnly])
        XCTAssertEqual(all[0].turns, 2)
        XCTAssertEqual(FoundPerson.choices("Robert", ["Robert Chen", "Roberta Lee", "Robert"]), ["Robert Chen"])
        let r = try XCTUnwrap(b.start == nil ? nil : b.recording(names: ["Robert": "Robert Chen"]))
        XCTAssertEqual(r.speech.last?.w, "Robert Chen")
    }

    func testAPhotosFileDoesNotSayWhoseItIs() {
        XCTAssertEqual(PersonPhotos.file("Reyes, Dana Q CTR ACME (USA)"), PersonPhotos.file("Dana Reyes"))
        XCTAssertFalse(PersonPhotos.file("Dana Reyes").lowercased().contains("dana"))
    }

    func testAnOrdinaryWordFileIsReadAsWords() throws {
        let d = try XCTUnwrap(Give.draft("Notes.docx", "", Data(base64Encoded: spoken)!))
        XCTAssertNil(d.problem)
        XCTAssertTrue(d.draft.text.contains("The copy test passed."))
        XCTAssertEqual(d.draft.kind, .file)
    }

    /// Brought in before under a slightly different name: not twice (0.54).
    func testAMeetingAlreadyHereIsKnownByWhatWasSaid() {
        let nine = Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: Date())!
        let said = ["The second copy test passed this morning and nobody had to restart it", "Kim takes the vendor list to the security team before Friday", "We keep the old server running until the visitors have moved"]
        let file = TeamsFile(id: "t", title: "Internal draft review", start: nine, when: .said, lines: said.enumerated().map { .init(start: Double($0.offset) * 9, end: Double($0.offset) * 9 + 8, who: "Ravi", text: $0.element) })
        func here(_ title: String, _ start: Date, _ words: String) -> Meeting {
            var m = Meeting.new(startedAt: start); m.title = title
            m.laps = [Lap(id: UUID(), number: 1, startedAt: start, endedAt: start, transcript: words, brief: nil, briefError: nil)]
            return m
        }
        XCTAssertTrue(file.isSame(as: here("Evaluation deck", nine.addingTimeInterval(7200), said.joined(separator: ". "))))
        XCTAssertTrue(file.isSame(as: here("Draft review, internal", nine.addingTimeInterval(300), "")))
        // Another meeting that day, also one with a near name, and the same words on another day.
        XCTAssertFalse(file.isSame(as: here("Lyra standup", nine, "Nothing in common")))
        XCTAssertFalse(file.isSame(as: here("Draft review, internal", nine.addingTimeInterval(4 * 3600), "Nothing in common")))
        XCTAssertFalse(file.isSame(as: here("Evaluation deck", nine.addingTimeInterval(-86_400), said.joined(separator: ". "))))
    }
}

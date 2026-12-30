import XCTest
@testable import RecapLaps

final class XlsxTests: XCTestCase {
    /// A made-up workbook with macros, shaped like Excel's own: three sheets, one of them hidden.
    private let book = Data(base64Encoded: """
        UEsDBBQAAAAIAAlwnl2J9H5FwgAAAGABAAAPAAAAeGwvd29ya2Jvb2sueG1sjY5LasNADECvMugAUeJAF8bjRemi2ZRcYeKR4yGekZGUNL19ycfgdNWVQDw9veab5XRgPrlrHot6GMymGlG7gXLQFU
        9UrnnsWXIwXbEcUSehEHUgsjxitV6/YQ6pwMNQy38c3Pepow/uzpmKPSRCY7DERYc0KbTNXLYXbJv7O31OV0ImD+/neCQDd9/toocNOKlT9CC7uAF8pfeSLsFogVfg1IKRhwvJz2eKkcrCUP01fLGR
        Lu63C3h7g3GuxLm9/QVQSwMEFAAAAAgACXCeXdyORraaAAAAYQEAABoAAAB4bC9fcmVscy93b3JrYm9vay54bWwucmVsc43QSwqDMBSF4a2ELCDxAYUW49xZKW4g6q2x5kXupbW7L+3IgoijM/q/wa
        luYDVNwaOZIrLFWY+KG6J4kRJ7A06jCBH84uw9JKcJRUijjLqf9QiyyLKTTGuD19XaZM2geGqGnLP2HUFx4qzVaQRS/BXSjAaAUP4mF4uzXG4DxQGg2APKA0C5B5w3gGenryk8oCfRTf5byr9H6w9Q
        SwMEFAAAAAgACXCeXaRqn42MAAAA/AAAABQAAAB4bC9zaGFyZWRTdHJpbmdzLnhtbF3OsQrCQBAE0N6vCPmAbLCwkPMabezvB464msDtXdhZNZ8vISIx5byBYRxg1SQp41T3ZuORCF3PEtGUkfMk6V
        5UoqEp+iCMyvGGntkk0b5tDyRxyLV3GLwzfzUWR+YdzXmxc4Ft7fLkf9JZA8OqxfVLYH2x/mw1EYrFtN0N77JLQ2ZsC3CnvLpBgPkPUEsDBBQAAAAIAAlwnl2FQVQcwwAAAHkBAAANAAAAeGwvc3R5
        bGVzLnhtbG2QMY/CMAyF/0qU4cY6h6AD13ZBQmKFBQkYosa9IsVJqVOp/fcoFAEVnWw/ve85ccZhsHioEYPoyTrOZR1CswbgskbSnPgGXU+28i3pwIlv/4GbFrXhCJGFhVIpkL46WWSuoy0FFqXvXM
        jl4iWJsexMLn/TpRRj3MYbzCWBgWE4i3pNJGGWWE2J0x7NRSXq59b58CeMHnhsIw7PRxRZidYe4v+OFRdZX31GLh/WqSNO31YVnTPwVErntNVrySMW3scu7lBLAwQUAAAACAAJcJ5dywdUqPYAAABY
        AgAAGAAAAHhsL3dvcmtzaGVldHMvc2hlZXQxLnhtbF2SzW6FIBCFX8WwajcOf5rmBklq3XbV9AGo1dpUxADR+/jNlVuKsCKcw3xnBsRu7I+bhsEXVz0vrkGT9+sFwPXToJUrzTosVz2PxmrlXWnsF7
        jVDurzuKRnoBjXoNX3gqQ4zjrllRTW7IVtEEFS9LfNM0GFb5BDUmwSC9ikgP6utalGztpLqtGogTV7hNAIoYmZZRAaylOMyypjUFS4kHWTvOYku9qFsh9ZvlMG9pehZaHFkuHz4hmUHVD6Dy1rzEkd
        VmbugjmU5kn+UwYe58DvDUHmqKKjSiaVwdqba5Rv768PLb207FHAGEf3lKEheXOIn0n+AlBLAwQUAAAACAAJcJ5d6SoOTHkAAACdAAAAGAAAAHhsL3dvcmtzaGVldHMvc2hlZXQyLnhtbE2OSwrCMB
        BArxLmAJ3WRRcyGRC8SIjRiPkxE5oev9iFuHs8ePBoVPloDKGbPaeiFmLv7YqoPobsdKotlD2nZ5Xsuk5VXqhNgnucUU54mecVs3sXYDrd3XXHJHUYsbAAk//CbQHTLSgwbbwSbkzomVDqYMK/EH9H
        fABQSwMEFAAAAAgACXCeXb0LaU94AAAAnQAAABgAAAB4bC93b3Jrc2hlZXRzL3NoZWV0My54bWxNjksKAjEMQK9ScoDJUNCFpNnoRUqtVuyPpEzn+OIsxN3jwYNHs8lbU4zD7CVXdZDG6BdEDSkWr0
        vrse4lP5oUP3Rp8kTtEv39iEpGu65nLP5VgelwNz88k7RpxIEFpvCFqwUzHCgwbXwi3JgwMKG0yYR/If6O+ANQSwMEFAAAAAgACXCeXfME21kHAAAABQAAABEAAAB4bC92YmFQcm9qZWN0LmJpbvN1
        dA7yBwBQSwECFAMUAAAACAAJcJ5difR+RcIAAABgAQAADwAAAAAAAAAAAAAAgAEAAAAAeGwvd29ya2Jvb2sueG1sUEsBAhQDFAAAAAgACXCeXdyORraaAAAAYQEAABoAAAAAAAAAAAAAAIAB7wAAAH
        hsL19yZWxzL3dvcmtib29rLnhtbC5yZWxzUEsBAhQDFAAAAAgACXCeXaRqn42MAAAA/AAAABQAAAAAAAAAAAAAAIABwQEAAHhsL3NoYXJlZFN0cmluZ3MueG1sUEsBAhQDFAAAAAgACXCeXYVBVBzD
        AAAAeQEAAA0AAAAAAAAAAAAAAIABfwIAAHhsL3N0eWxlcy54bWxQSwECFAMUAAAACAAJcJ5dywdUqPYAAABYAgAAGAAAAAAAAAAAAAAAgAFtAwAAeGwvd29ya3NoZWV0cy9zaGVldDEueG1sUEsBAh
        QDFAAAAAgACXCeXekqDkx5AAAAnQAAABgAAAAAAAAAAAAAAIABmQQAAHhsL3dvcmtzaGVldHMvc2hlZXQyLnhtbFBLAQIUAxQAAAAIAAlwnl29C2lPeAAAAJ0AAAAYAAAAAAAAAAAAAACAAUgFAAB4
        bC93b3Jrc2hlZXRzL3NoZWV0My54bWxQSwECFAMUAAAACAAJcJ5d8wTbWQcAAAAFAAAAEQAAAAAAAAAAAAAAgAH2BQAAeGwvdmJhUHJvamVjdC5iaW5QSwUGAAAAAAgACAATAgAALAYAAAAA
        """, options: .ignoreUnknownCharacters)!

    func testReadsWhatTheCellsShow() throws {
        let x = try XCTUnwrap(XlsxFile(book))
        XCTAssertEqual(x.sheets.map(\.name), ["Budget", "Notes"])
        XCTAssertEqual(x.sheets[0].rows, [["Item", "Cost", "Due"], ["Test server", "1200.5", "2027-01-26", "Yes"], ["", "0.3", "2027-01-26 14:30", "4.5"], ["Total", "1200.8"]])
        XCTAssertEqual(x.sheets[1].rows, [["", "", "Two / lines"]])
    }

    func testHiddenSheetsAndMacrosStayOut() throws {
        let t = try XCTUnwrap(XlsxFile(book)).text
        XCTAssertFalse(t.contains("secret"))
        XCTAssertFalse(t.contains("MACRO"))
        XCTAssertTrue(t.contains("1 hidden sheet was left out"))
    }

    func testDates() {
        XCTAssertEqual(XlsxFile.day(1), "1900-01-01")
        XCTAssertEqual(XlsxFile.day(61), "1900-03-01")
        XCTAssertEqual(XlsxFile.day(0, from1904: true), "1904-01-01")
        XCTAssertNil(XlsxFile.day(0.5))
    }

    func testCanBeGivenAndKeepsItsName() throws {
        let d = try XCTUnwrap(Give.draft("Plan budget.xlsm", "", book))
        XCTAssertNil(d.problem)
        XCTAssertEqual(d.draft.files.first?.name, "Plan budget.txt")
        XCTAssertTrue(d.draft.text.hasPrefix("SHEET: Budget\nItem | Cost | Due"))
        XCTAssertNil(d.draft.cut)
        XCTAssertNil(XlsxFile(Data([0x50, 0x4B, 3, 4, 0, 0])))
    }
}

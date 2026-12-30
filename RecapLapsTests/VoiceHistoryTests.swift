import XCTest
@testable import RecapLaps

/// 0.60: what earlier meetings say about who a voice could be. Made-up people and words.
final class VoiceHistoryTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func meeting(_ title: String, daysAgo: Double, _ words: [(String, String)], actions: [(String, String)] = []) -> Meeting {
        var m = TranscriptFile.meeting(words.enumerated().map { i, x in .init(start: Double(i) * 45, end: Double(i) * 45 + 40, who: x.0, text: x.1) }, title: title, startedAt: now.addingTimeInterval(-daysAgo * 86_400), me: "Pat Quinn")
        m.actions = actions.map { ActionItem(id: UUID(), text: $0.1, done: false, owner: $0.0) }
        return m
    }
    private func guess(_ m: Meeting, _ all: [Meeting], people: [String] = ["Priya Patel", "Marcus Lee"]) -> VoiceGuess? {
        VoiceGuess.about("Voice 1", lines: m.voiceLines, invited: [], people: people, me: "Pat Quinn", voices: m.voices ?? [], past: VoiceHistory.about(m, in: all))
    }
    private var asked: [(String, String)] { [("Marcus Lee", "Priya, where are we on access?"), ("Voice 1", "I sent the access request on Monday.")] }

    func testTheirActionBacksUpBeingCalledOn() {
        let m = meeting("Orion sync", daysAgo: 0, asked), before = meeting("Orion sync", daysAgo: 7, [("Marcus Lee", "Hello there.")], actions: [("Priya Patel", "Send the access request")])
        XCTAssertNil(guess(m, [m]), "called on alone isn't enough without an invite")
        let g = guess(m, [m, before])
        XCTAssertEqual(g?.name, "Priya Patel")
        XCTAssertEqual(g?.why().hasPrefix("Marcus asked for Priya. \u{201C}Send the access request\u{201D} was Priya\u{2019}s action in Orion sync"), true)
    }

    func testEarlierMeetingsAloneNeverGuess() {
        let m = meeting("Orion sync", daysAgo: 0, [("Marcus Lee", "Where are we on access?"), ("Voice 1", "I sent the access request on Monday.")])
        let old = (1...4).map { meeting("Orion sync", daysAgo: Double($0) * 7, [("Priya Patel", "Hello."), ("Marcus Lee", "Hello.")], actions: [("Priya Patel", "Send the access request")]) }
        XCTAssertNil(guess(m, old))
        let r = VoiceGuess.ranked("Voice 1", lines: m.voiceLines, invited: [], people: ["Kim Park", "Priya Patel"], me: "Pat Quinn", voices: m.voices ?? [], past: VoiceHistory.about(m, in: old))
        XCTAssertEqual(r.first?.name, "Priya Patel", "but the name comes first")
        XCTAssertEqual(VoiceGuess.reasons(r)["Priya Patel"], "Spoke in 4 of the last 4 \u{201C}Orion sync\u{201D} meetings")
    }

    func testOnlyWhatCameBefore() {
        let m = meeting("Orion sync", daysAgo: 30, asked), later = meeting("Orion sync", daysAgo: 7, [], actions: [("Priya Patel", "Send the access request")])
        XCTAssertTrue(VoiceHistory.about(m, in: [m, later]).work.isEmpty)
        let long = meeting("Orion sync", daysAgo: 120, [], actions: [("Priya Patel", "Send the access request")])
        XCTAssertTrue(VoiceHistory.about(m, in: [long]).work.isEmpty, "too long ago")
    }

    func testOnceIsNotARegular() {
        let m = meeting("Orion sync", daysAgo: 0, asked)
        XCTAssertTrue(VoiceHistory.about(m, in: [meeting("Orion sync", daysAgo: 7, [("Kim Park", "Hello.")]), meeting("Lyra review", daysAgo: 8, [("Kim Park", "Hello.")])]).regulars.isEmpty)
    }

    func testWhoseWorkItIs() {
        XCTAssertTrue(VoiceHistory.ownWork("Did I send the access request?").isEmpty)
        XCTAssertTrue(VoiceHistory.ownWork("I asked Priya to send the access request.").isEmpty)
        XCTAssertTrue(VoiceHistory.ownWork("The access request went in.").isEmpty)
        let said = VoiceHistory.ownWork("I sent the access request on Monday.").first?.stems ?? []
        func work(_ owner: String, _ t: String) -> VoiceHistory.Work { .init(owner: owner, text: t, from: "", stems: VoiceHistory.stems(t)) }
        XCTAssertEqual(VoiceHistory(work: [work("Priya Patel", "Send the access request")]).work(said)?.owner, "Priya Patel")
        XCTAssertNil(VoiceHistory(work: [work("Priya Patel", "Send the access request"), work("Kim Park", "Check the access request")]).work(said), "two people had it")
        XCTAssertNil(VoiceHistory(work: [work("Priya Patel", "Send the poster on Monday")]).work(said), "only everyday words in common")
    }

    func testTheListOfMeetings() {
        let good = meeting("Orion sync", daysAgo: 3, asked), older = meeting("Orion sync", daysAgo: 10, [("Priya Patel", "Hello.")], actions: [("Priya Patel", "Send the access request")]), none = meeting("Vega planning", daysAgo: 1, [("Voice 1", "The photos have to move first.")])
        let list = UnnamedVoices.all([none, good, older], people: ["Priya Patel", "Marcus Lee"], me: "Pat Quinn") { _, _ in [] }
        XCTAssertEqual(list.map(\.title), ["Orion sync", "Vega planning"])
        XCTAssertEqual(list.map(\.detail), ["1 voice. Priya is a good guess", "1 voice. No good guess"])
        XCTAssertTrue(UnnamedVoices.all([none], people: [], me: "") { _, _ in [] }.first?.guesses.isEmpty == true)
    }

    func testVoicesInFilesBeingBroughtIn() {
        let f = TeamsFile(id: "t", title: "Orion sync", start: now, when: .said, lines: [.init(start: 0, end: 40, who: "Marcus Lee", text: "Priya, where are we on access?"), .init(start: 45, end: 85, who: "Speaker 2", text: "I sent the access request on Monday.")])
        guard let r = f.recording(names: [:]), let m = OldPlan(recording: r, parts: [.init(title: r.title, from: 0, to: r.seconds)]).meetings(from: "Teams", me: "").first else { return XCTFail("no meeting") }
        let got = ImportVoices.all([(file: f, meeting: m)], kept: [meeting("Orion sync", daysAgo: 7, [], actions: [("Priya Patel", "Send the access request")])], people: ["Priya Patel"], me: "", no: [:])
        XCTAssertEqual(got.map(\.id), ["t|Voice 2"])
        XCTAssertEqual(got.first?.guess?.name, "Priya Patel")
    }
}

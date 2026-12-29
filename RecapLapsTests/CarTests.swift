import AVFoundation
import XCTest
@testable import RecapLaps

final class CarTests: XCTestCase {
    func testAFewWordsOpenWhatTheScreenOffers() {
        XCTAssertEqual(CarWords.command("Morning update."), .morning)
        XCTAssertEqual(CarWords.command("Hey Jonas, play my morning update please"), .morning)
        XCTAssertEqual(CarWords.command("What's my next meeting?"), .meeting)
        XCTAssertEqual(CarWords.command("What went quiet?"), .quiet)
        XCTAssertEqual(CarWords.command("Let's practice"), .practice)
        XCTAssertEqual(CarWords.command("That's all, thanks"), nil, "more than one thing is left to the conversation")
        XCTAssertEqual(CarWords.command("That's all"), .stop)
        XCTAssertEqual(CarWords.command("Stop"), .stop)
    }

    func testAQuestionStaysAQuestion() {
        for q in ["What should I ask in my next meeting?", "Did the morning standup move the date?", "What is at risk?", "Who has the quiet hours change?", ""] {
            XCTAssertNil(CarWords.command(q), q)
        }
    }

    func testQuietEndsATurnButABreathDoesNot() {
        XCTAssertFalse(CarWords.isFinished("where does Orion", quiet: 0.8))
        XCTAssertTrue(CarWords.isFinished("where does Orion stand", quiet: 1.6))
        XCTAssertFalse(CarWords.isFinished("  ", quiet: 9), "nobody spoke yet")
        XCTAssertFalse(CarWords.isFinished("the vendor", quiet: 2, thinking: true))
    }

    func testTheNextMeetingIsTheOneGoingOnOrAhead() {
        let now = Date()
        func at(_ t: String, _ min: Double) -> UpcomingMeeting { UpcomingMeeting(title: t, start: now.addingTimeInterval(min * 60), end: nil, people: 3) }
        XCTAssertEqual(CarLines.next([at("Later", 90), at("Soon", 25), at("Gone", -40)], now: now)?.title, "Soon")
        XCTAssertEqual(CarLines.next([at("Soon", 25), at("Just started", -5)], now: now)?.title, "Just started")
        XCTAssertNil(CarLines.next([at("Gone", -40)], now: now))
        XCTAssertEqual(CarLines.intro(at("Soon", 25), now: now), "It starts in 25 minutes.")
        XCTAssertEqual(CarLines.intro(at("x", -1), now: now), "It started a minute ago.")
    }

    func testWhatWentQuietIsSaidShortly() {
        func one(_ n: Int) -> QuietItem { QuietItem(kind: .owed, who: "Dana", text: "Send report \(n)", meetingTitle: "Standup", since: Date(), days: 6) }
        XCTAssertEqual(CarLines.quiet([]), "Nothing has gone quiet.")
        let five = CarLines.quiet((1...5).map(one))
        XCTAssertTrue(five.hasPrefix("5 things went quiet. The first 3."))
        XCTAssertTrue(five.contains("Send report 3.") && !five.contains("Send report 4"))
    }

    func testPracticeGoesToTheProjectInTrouble() {
        func page(_ n: String, _ l: ProjectStatus.Level, _ ago: Double) -> ProjectStatus {
            var p = ProjectStatus(name: n, updatedAt: Date().addingTimeInterval(-ago))
            p.level = l
            p.items = [.init(id: UUID(), kind: .risk, text: "r", heardCount: 1, confirmed: true, closed: false, sources: [], updatedAt: Date())]
            return p
        }
        XCTAssertEqual(CarLines.practiceFor([page("New", .onTrack, 1), page("Risky", .atRisk, 900), page("Off", .offTrack, 9000)])?.name, "Off")
        XCTAssertEqual(CarLines.practiceFor([page("Old", .onTrack, 900), page("New", .onTrack, 1)])?.name, "New")
        XCTAssertNil(CarLines.practiceFor([ProjectStatus(name: "Empty", updatedAt: Date())]))
    }

    func testARefusalFromAppleComesBackAsWordsNotACrash() {
        XCTAssertNil(Microphone.refusal {})
        XCTAssertEqual(Microphone.refusal { NSException(name: .invalidArgumentException, reason: "no", userInfo: nil).raise() }, "no")
    }

    func testTheMicrophonesOwnRateWins() throws {
        let car = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 24_000, channels: 1)), phone = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 1))
        XCTAssertEqual(Microphone.tapFormat(offered: phone, hardware: car).sampleRate, 24_000)
        XCTAssertEqual(Microphone.tapFormat(offered: phone, hardware: phone).sampleRate, 48_000)
    }

    @MainActor func testACarScreenHasAtMostFiveStates() {
        let all = CarTalk.Look.shown(recording: false) + CarTalk.Look.shown(recording: true)
        XCTAssertLessThanOrEqual(CarTalk.Look.shown(recording: false).count, 5)
        XCTAssertEqual(Set(all), Set(CarTalk.Look.allCases))
    }

    @MainActor func testTheWaveFitsWhatCarPlayAllows() {
        for look in CarTalk.Look.allCases {
            let i = CarWave.image(look, dark: true)
            XCTAssertNotNil(i)
            XCTAssertLessThanOrEqual(i?.size.width ?? 999, 150)
            XCTAssertLessThanOrEqual(i?.size.height ?? 999, 150)
            XCTAssertLessThanOrEqual(i?.duration ?? 9, 5)
        }
        XCTAssertGreaterThan(CarWave.image(.listening, dark: true)?.images?.count ?? 0, 10)
    }
}

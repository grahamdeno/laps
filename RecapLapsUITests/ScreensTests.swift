import XCTest

/// Opens each screen of the app in demo mode (sample meetings, no microphone, no Claude) and saves a screenshot,
/// in dark and light. Run by .github/workflows/screenshots.yml; uploads nothing outside GitHub.
final class ScreensTests: XCTestCase {
    static let screens = ["home", "live", "answer", "questions", "ask", "topic", "meeting", "summary", "settings", "setup", "status", "snapshot", "report"]

    override func setUp() { continueAfterFailure = true }

    private func shoot(_ screen: String, _ appearance: String) {
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "-demoScreen", screen, "-appearance", appearance, "-setupDone", screen == "setup" ? "NO" : "YES"]
        app.launch()
        sleep(4)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "\(screen)-\(appearance)"
        shot.lifetime = .keepAlways
        add(shot)
        app.terminate()
    }

    func testDarkScreens() { for s in Self.screens { shoot(s, "dark") } }
    func testLightScreens() { for s in Self.screens { shoot(s, "light") } }
}

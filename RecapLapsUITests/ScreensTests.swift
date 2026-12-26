import XCTest

/// Opens each screen of the app in demo mode (sample meetings, no microphone, no Claude) and saves a screenshot,
/// in dark and light. Run by .github/workflows/screenshots.yml; uploads nothing outside GitHub.
final class ScreensTests: XCTestCase {
    static let screens = ["home", "brief", "live", "answer", "questions", "ask", "topic", "meeting", "summary", "settle", "settings", "setup",
                          "work", "risks", "risktalk", "mergecard", "manycards", "tasks", "projects", "project", "tracks", "who", "across", "jiraplan", "maps", "orgmap", "processmap",
                          "inbox", "people", "peoplebook", "schedule", "addpeople", "area", "person", "find", "update", "teamupdate", "personupdate", "report"]

    override func setUp() { continueAfterFailure = true }

    private func shoot(_ screen: String, _ appearance: String) {
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "-demoScreen", screen, "-appearance", appearance, "-setupDone", screen == "setup" ? "NO" : "YES"]
        app.launch()
        sleep(4)
        // The whole screen: a picture of the app alone cuts off the right side when the iPad is on its side.
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "\(screen)-\(appearance)"
        shot.lifetime = .keepAlways
        add(shot)
        app.terminate()
    }

    /// The iPad on its side, as it's used.
    @MainActor private func all(_ appearance: String) {
        if UIDevice.current.userInterfaceIdiom == .pad { XCUIDevice.shared.orientation = .landscapeLeft }
        defer { XCUIDevice.shared.orientation = .portrait }
        for s in Self.screens { shoot(s, appearance) }
    }

    @MainActor func testDarkScreens() { all("dark") }
    @MainActor func testLightScreens() { all("light") }

    /// Putting the iPad's sidebar away leaves one way back and the menu of places.
    @MainActor func testDesk() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "The sidebar is iPad and Mac only")
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "-demoScreen", "home", "-appearance", "light", "-setupDone", "YES"]
        app.launch()
        let toggles = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'sidebar'"))
        XCTAssertTrue(toggles.firstMatch.waitForExistence(timeout: 10), "No button to hide the sidebar")
        toggles.firstMatch.tap()
        XCTAssertTrue(app.buttons["Show sidebar"].waitForExistence(timeout: 5), "No way to bring the sidebar back")
        XCTAssertEqual(toggles.count, 1, "One sidebar button, ours or the system's, never both")
        let menu = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Place:'")).firstMatch
        XCTAssertTrue(menu.exists, "No menu of places")
        menu.tap()
        XCTAssertTrue(app.buttons["Follow iPhone"].waitForExistence(timeout: 5), "The menu of places doesn't open")
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "sidebar-hidden"
        shot.lifetime = .keepAlways
        add(shot)
    }
}

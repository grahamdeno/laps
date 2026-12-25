import XCTest

/// Opens each screen of the app in demo mode (sample meetings, no microphone, no Claude) and saves a screenshot,
/// in dark and light. Run by .github/workflows/screenshots.yml; uploads nothing outside GitHub.
final class ScreensTests: XCTestCase {
    static let screens = ["home", "today", "brief", "live", "answer", "questions", "ask", "topic", "meeting", "summary", "settings", "setup", "status", "snapshot", "report", "inbox", "people", "area", "person", "tasks"]

    override func setUp() { continueAfterFailure = true }

    private func shoot(_ screen: String, _ appearance: String, newLayout: Bool = false) {
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "-demoScreen", screen, "-appearance", appearance, "-setupDone", screen == "setup" ? "NO" : "YES", "-newLayout", newLayout ? "YES" : "NO"]
        app.launch()
        sleep(4)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "\(newLayout ? "new-" : "")\(screen)-\(appearance)"
        shot.lifetime = .keepAlways
        add(shot)
        app.terminate()
    }

    /// The iPad desk, on its side as it's used, and the sidebar put away (0.9.8).
    private func shootDesk(_ section: String, _ appearance: String, then: ((XCUIApplication) -> Void)? = nil, name: String? = nil, soon: Bool = false) {
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "-demoScreen", "home", "-appearance", appearance, "-setupDone", "YES", "-deskSection", section, "-demoSoon", soon ? "YES" : "NO", "-newLayout", "NO"]
        app.launch()
        sleep(3)
        then?(app)
        sleep(2)
        // The whole screen: a picture of the app alone cuts off the right side when the iPad is on its side.
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "desk-\(name ?? section)-\(appearance)"
        shot.lifetime = .keepAlways
        add(shot)
        app.terminate()
    }

    @MainActor func testDesk() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "The desk is iPad and Mac only")
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        for look in ["light", "dark"] {
            for s in ["today", "projects", "people", "questions", "reports"] { shootDesk(s, look) }
            shootDesk("inbox", look, then: { app in
                XCTAssertTrue(app.staticTexts["SAID AROUND THEN"].waitForExistence(timeout: 5), "The words around an action don't show")
            })
            shootDesk("today", look, name: "brief", soon: true)
            shootDesk("discussions", look)
            shootDesk("discussions", look, then: { app in
                let row = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Where does ORION stand?")).firstMatch
                if row.waitForExistence(timeout: 5) { row.tap() } else { XCTFail("No discussion in the list") }
            }, name: "discussion-open")
        }
        let putAway: (XCUIApplication) -> XCUIElement = { app in
            let toggles = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'sidebar'"))
            XCTAssertTrue(toggles.firstMatch.waitForExistence(timeout: 5), "No button to hide the sidebar")
            toggles.firstMatch.tap()
            XCTAssertTrue(app.buttons["Show sidebar"].waitForExistence(timeout: 5), "No way to bring the sidebar back")
            XCTAssertEqual(toggles.count, 1, "One sidebar button, ours or the system's, never both")
            let menu = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Section:'")).firstMatch
            XCTAssertTrue(menu.exists, "No section menu")
            XCTAssertLessThan(menu.frame.minX, 300, "The section menu belongs beside Show sidebar")
            return menu
        }
        shootDesk("today", "light", then: { app in _ = putAway(app) }, name: "sidebar-hidden")
        shootDesk("today", "light", then: { app in
            putAway(app).tap()
            XCTAssertTrue(app.buttons["Follow iPhone"].waitForExistence(timeout: 5), "The section menu doesn't open")
        }, name: "section-menu")
    }

    /// The new layout (0.12), on iPhone and iPad.
    static let places = ["home", "brief", "work", "risks", "tasks", "projects", "project", "find", "update", "report", "settle", "summary", "live"]
    @MainActor func testPlaces() {
        if UIDevice.current.userInterfaceIdiom == .pad { XCUIDevice.shared.orientation = .landscapeLeft }
        defer { XCUIDevice.shared.orientation = .portrait }
        for look in ["dark", "light"] { for s in Self.places { shoot(s, look, newLayout: true) } }
    }

    func testDarkScreens() { for s in Self.screens { shoot(s, "dark") } }
    func testLightScreens() { for s in Self.screens { shoot(s, "light") } }
}

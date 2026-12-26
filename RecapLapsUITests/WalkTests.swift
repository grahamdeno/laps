import XCTest

/// Walks the real app the way a person would, tap by tap, on sample data, with a picture after every step. A step it can't find is
/// written down as a dead end and the walk goes on. Run by .github/workflows/walk.yml on the walk branch only.
final class WalkTests: XCTestCase {
    private var app: XCUIApplication!
    private var flow = "", step = 0
    private var isPad: Bool { UIDevice.current.userInterfaceIdiom == .pad }

    override func setUp() { continueAfterFailure = true }
    override func tearDown() { XCUIDevice.shared.orientation = .portrait }

    private func open(_ flow: String, _ screen: String = "home", _ more: [String] = [], look: String = "dark") {
        self.flow = flow; step = 0
        app = XCUIApplication()
        app.launchArguments = ["-demo", "-demoScreen", screen, "-appearance", look, "-setupDone", screen == "setup" ? "NO" : "YES", "-todayAsList", "NO"] + more
        app.launch()
        _ = app.windows.firstMatch.waitForExistence(timeout: 20)
        sleep(3)
        snap("start")
    }

    private func snap(_ name: String) {
        step += 1
        let s = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        s.name = "\(flow)-\(String(format: "%02d", step))-\(name)"
        s.lifetime = .keepAlways
        add(s)
    }

    private func find(_ text: String) -> XCUIElement? {
        let p = NSPredicate(format: "label CONTAINS[c] %@", text)
        for q in [app.buttons, app.cells, app.menuItems, app.switches, app.staticTexts, app.otherElements] {
            let m = q.matching(p)
            guard m.firstMatch.exists else { continue }
            for i in 0..<min(m.count, 6) where m.element(boundBy: i).isHittable { return m.element(boundBy: i) }
        }
        return nil
    }

    /// Taps the first thing on screen that says it, scrolling down to look for it up to three times.
    @discardableResult private func tap(_ text: String, _ name: String? = nil, scroll: Int = 3) -> Bool {
        var target = find(text)
        for _ in 0..<scroll where target == nil { app.swipeUp(velocity: .slow); target = find(text) }
        guard let target else {
            print("WALK|\(flow)|\(step)|DEAD END|\(text)")
            return false
        }
        let height = Int(target.frame.height)
        target.tap()
        print("WALK|\(flow)|\(step + 1)|tapped|\(text)|\(height)pt")
        usleep(1_200_000)
        snap(name ?? text.lowercased().filter { $0.isLetter || $0 == " " }.replacingOccurrences(of: " ", with: "-"))
        return true
    }

    private func down(_ n: Int = 1) { for i in 1...n { app.swipeUp(velocity: .slow); usleep(600_000); snap("scrolled-\(i)") } }
    private func back() {
        let b = app.navigationBars.buttons.firstMatch
        if b.exists, b.isHittable { b.tap(); usleep(900_000) } else { print("WALK|\(flow)|\(step)|NO WAY BACK") }
    }
    private func done() { app.terminate() }

    // MARK: The new layout, iPhone and iPad

    override func setUpWithError() throws { if isPad { XCUIDevice.shared.orientation = .landscapeLeft } }

    func testN1Follow() {
        open("follow", "followups"); down(1); tap("Change it", "changing"); done()
        open("follow-light", "followups", look: "light"); done()
        open("quiet", "quiet"); down(1); done()
        open("quiet-light", "quiet", look: "light"); done()
        open("followset", "followset"); tap("Follow-ups", "page"); done()
    }
    func testN2Make() {
        open("project", "project", look: "light"); down(4); done()
        open("slides", "slides", look: "light"); down(1); done()
        open("slide", "slides"); tap("The cutover moved", "picked"); down(1); done()
        open("present", "slides", look: "light"); tap("Present", "one"); tap("Next", "two"); done()
        open("onepage", "onepage", look: "light"); tap("For the team", "team"); tap("Dark", "dark"); tap("Copy picture", "copied"); done()
        open("story", "story", look: "light"); tap("The copy test failed", "said"); done()
        open("practice", "practice", look: "light"); down(1); done()
        open("practice-dark", "practice"); tap("Type it instead", "typing"); tap("Skip", "next"); done()
    }
}

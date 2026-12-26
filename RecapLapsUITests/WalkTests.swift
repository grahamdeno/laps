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

    func testN1Areas() {
        open("questions", "tasks"); down(1); tap("ORION, 6", "folded"); done()
        open("answer", "tasks"); tap("Go through these", "one"); tap("Skip for now", "next"); done()
        open("answer-light", "tasks", look: "light"); tap("Does security need", "who"); tap("Ask at", "ask-at"); done()
    }
    func testN2Pages() {
        open("across", "across"); down(1); done()
        open("jiraplan", "jiraplan"); down(2); done()
        open("maps", "maps"); done()
        open("orgmap", "orgmap"); done()
        open("processmap", "processmap"); down(1); done()
    }
    func testN3Updates() {
        open("teamupdate", "teamupdate"); down(1); done()
        open("personupdate", "personupdate"); down(1); done()
        open("projects-light", "projects", look: "light"); done()
        open("risks", "risks"); down(1); done()
    }
    func testN4Sidebar() {
        open("sidebar", "projects"); if isPad { tap("Hide sidebar", "hidden"); tap("Show sidebar", "shown") }; done()
    }
}

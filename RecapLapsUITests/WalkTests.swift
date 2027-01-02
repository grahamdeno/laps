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
        app.launchArguments = ["-demo", "-demoScreen", screen, "-appearance", look, "-setupDone", screen == "setup" ? "NO" : "YES", "-todayAsList", "NO", "-userName", "Alex"] + more
        app.launch()
        _ = app.windows.firstMatch.waitForExistence(timeout: 20)
        sleep(3)
        snap("start")
    }

    private func snap(_ name: String) {
        step += 1
        let shot = XCUIScreen.main.screenshot()
        let s = XCTAttachment(screenshot: shot)
        s.name = "\(flow)-\(String(format: "%02d", step))-\(name)"
        s.lifetime = .keepAlways
        add(s)
        try? FileManager.default.createDirectory(atPath: "/tmp/shots", withIntermediateDirectories: true)
        try? shot.pngRepresentation.write(to: URL(fileURLWithPath: "/tmp/shots/\(s.name!).png"))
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

    /// Holds a word on the page, so its menu opens.
    private func select(_ text: String) {
        guard let t = find(text) else { print("WALK|\(flow)|\(step)|NOTHING TO SELECT|\(text)"); return }
        t.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.2)).press(forDuration: 1.2)
        usleep(1_000_000)
        snap("selected")
    }

    private func down(_ n: Int = 1) { for i in 1...n { app.swipeUp(velocity: .slow); usleep(600_000); snap("scrolled-\(i)") } }
    private func back() {
        let b = app.navigationBars.buttons.firstMatch
        if b.exists, b.isHittable { b.tap(); usleep(900_000) } else { print("WALK|\(flow)|\(step)|NO WAY BACK") }
    }
    private func done() { app.terminate() }

    // MARK: The new layout, iPhone and iPad

    override func setUpWithError() throws { if isPad { XCUIDevice.shared.orientation = .landscapeLeft } }
    private func exact(_ t: String, _ name: String) {
        let m = app.buttons.matching(NSPredicate(format: "label == %@", t))
        for i in 0..<min(m.count, 6) where m.element(boundBy: i).isHittable { m.element(boundBy: i).tap(); usleep(1_500_000); snap(name); return }
        print("WALK|\(flow)|\(step)|DEAD END|exact \(t)")
    }
    private func pop() { usleep(500_000) }
    private func up(_ n: Int = 1) { for _ in 0..<n { app.swipeDown() }; usleep(500_000) }
    private func drag(_ a: CGVector, _ b: CGVector) {
        app.coordinate(withNormalizedOffset: a).press(forDuration: 1.0, thenDragTo: app.coordinate(withNormalizedOffset: b))
        usleep(1_000_000); snap("selected")
    }
    private func row(_ text: String, _ name: String) { tap(text, name, scroll: 2) }
    private func say(_ words: String, _ name: String) {
        for q in ["Reply", "Ask me", "Ask about", "Ask or", "Tell me"] {
            let b = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@ OR placeholderValue BEGINSWITH %@", q, q)).allElementsBoundByIndex.first { $0.isHittable }
            if let b { b.tap(); break }
        }
        usleep(1_200_000)
        let f = app.textViews.firstMatch.exists ? app.textViews.firstMatch : app.textFields.firstMatch
        guard f.waitForExistence(timeout: 4) else { print("WALK|\(name)|NO FIELD"); snap(name + "-nofield"); return }
        f.typeText(words); snap(name + "-typed")
        let s = app.buttons.matching(NSPredicate(format: "label IN %@", ["Send", "Ask", "Ask follow-up", "Ask this next"])).allElementsBoundByIndex.last { $0.isHittable }
        s?.tap(); sleep(3); snap(name)
    }
    func testCAAction() { open("action", "p-actionpage", look: "light"); down(1); done() }
    func testCDDecision() { open("decision", "p-decision", look: "dark"); down(1); done() }
    func testCFPerson() { open("person", "p-persondetails", look: "light"); down(1); done() }
    func testCIMeeting() { open("meeting", "p-meetingpage", look: "light"); down(1); done() }
    func testCJReport() { open("report", "p-filed", look: "light"); down(1); done() }
    func testCLCall() { open("call", "p-call", look: "light"); down(1); done() }
    func testCMTalk() { open("calltalk", "p-call-talk", look: "dark"); down(1); done() }
    func testCNChange() { open("callchange", "p-call-change", look: "light"); sleep(2); snap("later"); done() }
    func testCPTicket() { open("ticket", "p-ticket", look: "dark"); down(2); done() }
}

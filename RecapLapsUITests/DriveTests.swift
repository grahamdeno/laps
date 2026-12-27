import XCTest

/// Lets someone use the app from far away, one step at a time: reads a command file, does it, leaves a picture and the names of what can be tapped.
/// On the drive branch only, on sample data; never merged.
final class DriveTests: XCTestCase {
    private var app: XCUIApplication!
    private let box = URL(fileURLWithPath: "/tmp/drive")

    func testDrive() throws {
        continueAfterFailure = true
        if UIDevice.current.userInterfaceIdiom == .pad { XCUIDevice.shared.orientation = .landscapeLeft }
        start("home", "light")
        answer(0, "ready")
        var n = 1
        let end = Date().addingTimeInterval(110 * 60)
        while Date() < end {
            let f = box.appendingPathComponent("in/\(n).txt")
            guard let line = try? String(contentsOf: f, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines), !line.isEmpty else { usleep(300_000); continue }
            if line == "quit" { return }
            answer(n, run(line))
            n += 1
        }
    }

    private func start(_ screen: String, _ look: String) {
        app?.terminate()
        app = XCUIApplication()
        app.launchArguments = ["-demo", "-demoScreen", screen, "-appearance", look, "-setupDone", screen == "setup" ? "NO" : "YES", "-todayAsList", "NO"]
        app.launch()
        _ = app.windows.firstMatch.waitForExistence(timeout: 20)
        sleep(3)
    }

    private func run(_ line: String) -> String {
        let p = line.split(separator: " ", maxSplits: 1).map(String.init), what = p[0], rest = p.count > 1 ? p[1] : ""
        switch what {
        case "open":
            let a = rest.split(separator: " ").map(String.init)
            start(a.first ?? "home", a.count > 1 ? a[1] : "light")
        case "tap", "hold":
            guard let e = find(rest) else { return "NOT ON SCREEN: \(rest)" }
            if what == "tap" { e.tap() } else { e.press(forDuration: 1.2) }
        case "at", "holdat":
            let v = rest.split(separator: " ").compactMap { Double($0) }
            guard v.count == 2 else { return "Say two numbers from 0 to 1." }
            let c = app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: v[0], dy: v[1]))
            if what == "at" { c.tap() } else { c.press(forDuration: 1.2) }
        case "type": app.typeText(rest)
        case "down": app.swipeUp(velocity: .slow)
        case "up": app.swipeDown(velocity: .slow)
        case "left": app.swipeLeft()
        case "right": app.swipeRight()
        case "look": break
        default: return "UNKNOWN: \(what)"
        }
        usleep(1_200_000)
        return "ok"
    }

    /// The whole label first, then part of it.
    private func find(_ text: String) -> XCUIElement? {
        for p in [NSPredicate(format: "label ==[c] %@", text), NSPredicate(format: "label CONTAINS[c] %@", text)] {
            for q in [app.buttons, app.menuItems, app.cells, app.switches, app.textFields, app.textViews, app.staticTexts, app.otherElements] {
                let m = q.matching(p)
                guard m.firstMatch.exists else { continue }
                for i in 0..<min(m.count, 6) where m.element(boundBy: i).isHittable { return m.element(boundBy: i) }
            }
        }
        return nil
    }

    private func answer(_ n: Int, _ said: String) {
        let out = box.appendingPathComponent("out")
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: out.appendingPathComponent("\(n).png"))
        let frame = app.windows.firstMatch.frame
        var seen: [String] = []
        for (kind, q) in [("button", app.buttons), ("switch", app.switches), ("field", app.textFields), ("menu item", app.menuItems)] {
            for e in q.allElementsBoundByIndex.prefix(70) where e.exists && frame.intersects(e.frame) && !e.label.isEmpty {
                seen.append("\(kind) | \(e.label.prefix(90).replacingOccurrences(of: "\n", with: " ")) | \(Int(e.frame.width))x\(Int(e.frame.height)) at \(String(format: "%.2f %.2f", e.frame.midX / frame.width, e.frame.midY / frame.height))")
            }
        }
        try? (said + "\n" + seen.joined(separator: "\n")).write(to: out.appendingPathComponent("\(n).txt"), atomically: true, encoding: .utf8)
    }
}

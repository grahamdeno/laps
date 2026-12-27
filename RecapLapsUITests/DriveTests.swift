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
        let end = Date().addingTimeInterval(150 * 60)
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
        usleep(900_000)
        return "ok"
    }

    /// Everything on screen, read once: asking for each element one by one takes over a minute.
    private func all() -> [(kind: String, label: String, frame: CGRect)] {
        guard let root = try? app.snapshot() else { return [] }
        let screen = root.frame
        var out: [(String, String, CGRect)] = []
        func walk(_ e: XCUIElementSnapshot) {
            let kind: String? = { switch e.elementType {
                case .button: return "button"
                case .switch, .toggle: return "switch"
                case .textField, .textView, .searchField, .secureTextField: return "field"
                case .menuItem: return "menu item"
                case .cell: return "row"
                case .staticText: return "text"
                case .tab: return "tab"
                default: return nil } }()
            let label = e.label.isEmpty ? (e.placeholderValue ?? "") : e.label
            if let kind, !label.isEmpty, screen.contains(CGPoint(x: e.frame.midX, y: e.frame.midY)), e.frame.width > 1 { out.append((kind, label, e.frame)) }
            for c in e.children { walk(c) }
        }
        walk(root)
        return out
    }

    /// The whole label first, then part of it; buttons before words. The last drawn is the one on top.
    private func find(_ text: String) -> XCUICoordinate? {
        let list = all(), t = text.lowercased()
        let kinds = [["button", "menu item", "switch", "tab"], ["field", "row"], ["text"]]
        for same in [true, false] {
            for k in kinds {
                if let e = list.last(where: { k.contains($0.kind) && (same ? $0.label.lowercased() == t : $0.label.lowercased().contains(t)) }) { return at(e.frame.midX, e.frame.midY) }
            }
        }
        return nil
    }

    private func at(_ x: CGFloat, _ y: CGFloat) -> XCUICoordinate { app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: x, dy: y)) }

    private func answer(_ n: Int, _ said: String) {
        let out = box.appendingPathComponent("out")
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: out.appendingPathComponent("\(n).png"))
        let size = app.frame.size
        let seen = all().filter { $0.kind != "text" }.prefix(90).map { e in
            "\(e.kind) | \(e.label.prefix(90).replacingOccurrences(of: "\n", with: " ")) | \(Int(e.frame.width))x\(Int(e.frame.height)) at \(String(format: "%.2f %.2f", e.frame.midX / size.width, e.frame.midY / size.height))"
        }
        try? (said + "\n" + seen.joined(separator: "\n") + "\n").write(to: out.appendingPathComponent("\(n).txt"), atomically: true, encoding: .utf8)
    }
}

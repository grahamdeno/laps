import SwiftUI
#if os(macOS)
/// Test branch only: presses real buttons with the mouse and says what opened.
struct MacPics: ViewModifier {
    @EnvironmentObject private var store: MeetingStore
    let go: (String) -> Void
    let say: () -> String
    func body(content: Content) -> some View { content.task { await run() } }
    private var window: NSWindow? { NSApp.windows.first { $0.isVisible && $0.styleMask.contains(.titled) } }
    private func find(_ e: Any, _ title: String, _ depth: Int = 0) -> NSAccessibilityProtocol? {
        guard depth < 60, let o = e as? NSAccessibilityProtocol, let n = e as? NSObject else { return nil }
        let label = (n.value(forKeyPath: "accessibilityLabel") as? String) ?? ""
        if label.lowercased().hasPrefix(title.lowercased()), o.accessibilityRole() == .button { return o }
        for k in o.accessibilityChildren() ?? [] { if let f = find(k, title, depth + 1) { return f } }
        return nil
    }
    /// A mouse click in the middle of it, as a person clicks.
    private func click(_ title: String) {
        guard let w = window, let b = find(w, title) else { print("PRESS|\(title)|not found"); fflush(stdout); return }
        let f = b.accessibilityFrame(), at = w.convertPoint(fromScreen: NSPoint(x: f.midX, y: f.midY))
        for t in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            if let e = NSEvent.mouseEvent(with: t, location: at, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) { NSApp.postEvent(e, atStart: false) }
        }
        print("PRESS|\(title)|clicked at \(Int(at.x)),\(Int(at.y)) of \(Int(w.frame.width))x\(Int(w.frame.height))"); fflush(stdout)
    }
    private func run() async {
        guard ProcessInfo.processInfo.environment["PICS"] != nil else { return }
        func at(_ n: String) async { try? await Task.sleep(nanoseconds: 1_800_000_000); print("PATH|\(n)|\(say())"); print("NAV|\(n)"); fflush(stdout); try? await Task.sleep(nanoseconds: 2_200_000_000) }
        func size(_ w: CGFloat, _ h: CGFloat) { window?.setContentSize(NSSize(width: w, height: h)); window?.center() }
        NSApp.activate(ignoringOtherApps: true); size(1400, 860)
        let orion = store.project(named: "Orion")
        let decision = store.projects.lazy.compactMap { $0.open(.decision).last }.first.map { "line|" + $0.id.uuidString } ?? ""
        let date = orion?.open(.milestone).first.map { "line|" + $0.id.uuidString } ?? ""
        let action = store.rankedActions(for: "Orion").first.map { "action|" + $0.id.uuidString } ?? ""
        let things: [(String, String)] = [("decision", decision), ("date", date), ("action", action)]
        await at("01-start")
        for (n, r) in things {
            go("project:Orion"); await at("\(n)-1-project")
            go("thing|" + r); await at("\(n)-2-page")
            click("Show details"); await at("\(n)-3-details")
            click("Back"); await at("\(n)-4-back")
        }
        go("people"); await at("person-1"); go("person"); await at("person-2-page"); click("Show details"); await at("person-3-details")
        // With the conversation open beside it.
        go("project:Orion"); go("ask"); await at("chat-1-project"); go("thing|" + decision); await at("chat-2-page"); click("Show details"); await at("chat-3-details"); go("putdown")
        // Half a laptop's screen.
        size(760, 820); go("today"); await at("half-1-today"); click("Why this one"); await at("half-2-why")
        go("project:Orion"); await at("half-3-project"); go("thing|" + decision); await at("half-4-decision"); click("Show details"); await at("half-5-details")
        size(1400, 860); go("projects"); await at("risks-1"); click("Risks"); await at("risks-2")
        await at("over")
    }
}
#endif

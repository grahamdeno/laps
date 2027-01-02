import SwiftUI
#if os(macOS)
/// Test branch only: presses real buttons with the mouse and says what opened.
struct MacPics: ViewModifier {
    @EnvironmentObject private var store: MeetingStore
    let go: (String) -> Void
    let say: () -> String
    func body(content: Content) -> some View { content.task { await run() } }
    private var window: NSWindow? { NSApp.windows.first { $0.isVisible && $0.styleMask.contains(.titled) } }
    private func run() async {
        guard ProcessInfo.processInfo.environment["PICS"] != nil else { return }
        func at(_ n: String) async { try? await Task.sleep(nanoseconds: 1_800_000_000); print("PATH|\(n)|\(say())"); print("NAV|\(n)"); fflush(stdout); try? await Task.sleep(nanoseconds: 2_200_000_000) }
        func size(_ w: CGFloat, _ h: CGFloat) { window?.setContentSize(NSSize(width: w, height: h)); window?.center() }
        NSApp.activate(ignoringOtherApps: true); size(1000, 660)
        let orion = store.project(named: "Orion")
        let decision = store.projects.lazy.compactMap { $0.items.last { $0.kind == .decision && !$0.closed } }.first.map { "line|" + $0.id.uuidString } ?? ""
        let date = orion?.open(.milestone).first.map { "line|" + $0.id.uuidString } ?? ""
        let action = store.rankedActions(for: "Orion").first.map { "action|" + $0.id.uuidString } ?? ""
        let things: [(String, String)] = [("decision", decision), ("date", date), ("action", action)]
        size(1000, 680)
        go("people"); go("person"); await at("person-page"); go("detperson"); await at("person-details")
        for (n, r) in things { go("projects"); go("project:Orion"); await at("\(n)-project"); go("thing|" + r); await at("\(n)-page"); go("det|" + r); await at("\(n)-details"); go("back"); await at("\(n)-back") }
        go("projects"); go("project:Orion"); go("ask"); await at("chat-wide"); size(760, 680); await at("chat-narrow"); go("putdown"); await at("project-narrow"); go("today"); await at("today-narrow"); size(1000, 680); await at("today-wide"); go("projects"); await at("projects-wide"); go("reports"); await at("reports-wide")
        await at("over")
    }
}
#endif

import SwiftUI
#if os(macOS)
/// Test branch only: pictures of what opens after a meeting, in a narrow and a wide window.
struct MacPics: ViewModifier {
    @EnvironmentObject private var store: MeetingStore
    struct One: Identifiable { let id = UUID(); let kind: String; let w: CGFloat }
    @State private var one: One?
    let go: (String) -> Void
    func body(content: Content) -> some View {
        content
            .sheet(item: $one) { o in page(o).environmentObject(store).frame(width: o.w, height: 640) }
            .task { await run() }
    }
    @ViewBuilder private func page(_ o: One) -> some View {
        if let id = Demo.settledID {
            switch o.kind {
            case "notes": ItemNotesView(meetingID: id, next: {}).screenBackground().environment(\.colorScheme, .dark)
            case "after": AfterMeeting(meetingID: id) {}
            default: SettleView(meetingID: id) {}
            }
        } else { Text("No meeting") }
    }
    /// Presses a button the way VoiceOver does.
    private func press(_ root: Any?, _ title: String) {
        func walk(_ e: Any, _ depth: Int) -> Bool {
            guard depth < 40, let o = e as? NSObject else { return false }
            let label = (o.value(forKeyPath: "accessibilityLabel") as? String) ?? ""
            if label.uppercased() == title, let a = o as? NSAccessibilityProtocol { print("PRESS|\(a.accessibilityPerformPress())"); fflush(stdout); return true }
            let kids = (o as? NSAccessibilityProtocol)?.accessibilityChildren() ?? []
            for k in kids where walk(k, depth + 1) { return true }
            return false
        }
        if let root, !walk(root, 0) { print("PRESS|not found"); fflush(stdout) }
    }
    private func run() async {
        guard ProcessInfo.processInfo.environment["PICS"] != nil else { return }
        func at(_ n: String) async { try? await Task.sleep(nanoseconds: 2_500_000_000); print("NAV|\(n)"); fflush(stdout); try? await Task.sleep(nanoseconds: 3_000_000_000) }
        NSApp.activate(ignoringOtherApps: true); NSApp.windows.first?.setContentSize(NSSize(width: 1100, height: 700)); NSApp.windows.first?.center()
        func size(_ n: String) { let w = NSApp.windows.first { $0.isVisible && $0.styleMask.contains(.titled) }; print("SIZE|\(n)|\(Int(w?.frame.width ?? 0))x\(Int(w?.frame.height ?? 0))"); fflush(stdout) }
        await at("01-start"); size("start")
        go("people"); await at("02-people"); size("people")
        go("push-explain"); await at("03-mywork"); size("mywork")
        go("land"); await at("04-mywork-answer"); size("answer")
        go("people"); await at("05-people"); size("people2")
        go("push-everyone"); await at("06-everyone"); size("everyone")
        go("push-area"); await at("07-team"); size("team")
        go("people"); go("push-everyone"); await at("08-everyone")
        press(NSApp.windows.first { $0.isVisible }, "SECURITY"); await at("09-title-pressed"); size("pressed")
        await at("over")
    }
}
#endif

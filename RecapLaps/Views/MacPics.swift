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
    private func run() async {
        guard ProcessInfo.processInfo.environment["PICS"] != nil else { return }
        func at(_ n: String) async { try? await Task.sleep(nanoseconds: 2_500_000_000); print("NAV|\(n)"); fflush(stdout); try? await Task.sleep(nanoseconds: 3_000_000_000) }
        NSApp.activate(ignoringOtherApps: true); NSApp.windows.first?.setContentSize(NSSize(width: 1100, height: 700)); NSApp.windows.first?.center()
        await at("01-today")
        go("projects"); await at("02-projects")
        go("ask"); await at("03-projects-asking")
        go("work"); await at("04-work-asking")
        go("putdown"); await at("05-work")
        if let id = Demo.settledID, var m = store.meeting(id) {
            let t = m.startedAt
            m.items = [MeetingItem(number: "CR-12", title: "Never came up")]; store.save(m)
            one = One(kind: "after", w: 520); await at("06-after-none-talked"); one = nil; try? await Task.sleep(nanoseconds: 900_000_000)
            m = store.meeting(id) ?? m
            m.items = [MeetingItem(number: "CR-12", title: "Move the Orion database to the new server", talked: [.init(from: t, lap: 1, piece: 0, to: t.addingTimeInterval(500))], note: ItemNote(decision: "Approved for January 16", lines: ["Ravi writes the rollback plan first", "Two hours of downtime is fine"])),
                       MeetingItem(number: "CR-14", title: "New sign-in page")]
            store.save(m)
            for w in [520, 980] { one = One(kind: "after", w: CGFloat(w)); await at("07-notes-\(w)"); one = nil; try? await Task.sleep(nanoseconds: 900_000_000) }
        }
        for w in [520, 980] { one = One(kind: "settle", w: CGFloat(w)); await at("08-settle-\(w)"); one = nil; try? await Task.sleep(nanoseconds: 900_000_000) }
        await at("over")
    }
}
#endif

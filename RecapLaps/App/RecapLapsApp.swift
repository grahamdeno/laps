import SwiftUI
#if os(iOS)
import UIKit
#endif
import UserNotifications

@main
struct RecapLapsApp: App {
    #if os(iOS)
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    #else
    init() {
        UNUserNotificationCenter.current().delegate = ReminderNotificationHandler.shared
        CalendarReminders.shared.startWatching()
        if ProcessInfo.processInfo.environment["SAY_TEST"] != nil { SayTest.go() }
    }
    #endif
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var store = AppStart.store
    @AppStorage("appearance") private var appearance = "dark"

    var body: some Scene {
        WindowGroup {
            ZStack {
                Theme.ground.ignoresSafeArea()
                // iPhone: Home. iPad and Mac: the desk, full width (0.8.5); screens keep their own reading widths.
                // One Undo bar for the whole app (0.8.3); shake to undo on iPhone.
                WithUndoBar { HomeView() }
            }
                #if os(iOS)
                .onReceive(NotificationCenter.default.publisher(for: .deviceShaken)) { _ in UndoCenter.shared.undoLatest() }
                #endif
                .environmentObject(store)
                .font(Theme.body)
                .preferredColorScheme(appearance == "light" ? .light : appearance == "system" ? nil : .dark)
                .task {
                    await AppStart.run(store)
                }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background, !Demo.isOn { GoogleDrive.shared.saveBeforeLeaving(store) }
            if phase == .active, !Demo.isOn { DueReminders.refresh(store.keptMeetings) }
            if phase == .active, !Demo.isOn {
                Task { await CalendarReminders.shared.reschedule() }
                SummaryQueue.resume(store: store)
            }
        }
    }
}

/// The one store, and what's done once when the app starts, whether from its own window or the car's screen (0.29).
@MainActor
enum AppStart {
    static let store: MeetingStore = Demo.isOn ? Demo.fresh() : MeetingStore()
    /// The meetings are where they should be: read from this device, or from iCloud.
    private(set) static var isReady = false
    private static var started: Task<Void, Never>?

    static func run(_ store: MeetingStore) async {
        if let started { return await started.value }
        let t = Task { await start(store) }
        started = t
        await t.value
    }

    private static func start(_ store: MeetingStore) async {
        defer { isReady = true }
        if Demo.isOn { return }   // screenshot run: no iCloud, no calendar, no Claude
        UndoJournal.shared.start(store)
        #if os(iOS)
        // Onyx and champagne was removed in 0.2.1: put the main icon back on devices that switched.
        if UIApplication.shared.alternateIconName != nil {
            try? await UIApplication.shared.setAlternateIconName(nil)
        }
        UserDefaults.standard.removeObject(forKey: "palette")
        #endif
        CrashNotes.shared.start()
        Keychain.shareAPIKeyIfNeeded()   // a key saved before 0.9.5 joins iCloud Keychain
        await CloudSync.shared.start(store: store)
        isReady = true
        SummaryQueue.resume(store: store)   // summaries cut off when the app closed
        GoogleDrive.shared.keepCurrent(store)   // project, open now and team documents (0.9.9)
        await store.refreshAddresses()   // names and addresses on the last year's invites (0.10)
        store.noteFeatures()
        store.finishScheduled()
        store.doAlone()
    }
}

#if os(macOS)
enum SayTest {
    struct Kit: Decodable { var brief: String; var speed: Double; var names: [String: String]? }
    static func line(_ s: String) { print(s); fflush(stdout) }
    static func go() {
        Task.detached {
            line("WALK|here|\(JonasOwnVoice.isHere)|wanted \(OwnVoiceMaker.isWanted)|home \(NSHomeDirectory())")
            do {
                let f = Bundle.main.resourceURL!.appendingPathComponent("JonasVoice/zz-briefs.json")
                let all = try JSONDecoder().decode([String: Kit].self, from: Data(contentsOf: f))
                for (n, k) in all.sorted(by: { $0.key < $1.key }) where k.names == nil {
                    let m = try await OwnVoiceMaker.shared.make(k.brief)
                    line("WALK|\(n)|speed \(m.speed) kit \(k.speed)|samples \((m.sound.count - 44) / 2)|opening \(m.opening)|speaking \(m.speaking) s|\(Int(m.memory)) MB|guessed \(m.guessed)")
                }
            } catch { line("WALK|problem|\(error)") }
            line("WALK|over")
        }
    }
}
#endif

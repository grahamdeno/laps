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
    }
    #endif
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var store = Demo.isOn ? Demo.store() : MeetingStore()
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
                    if Demo.isOn { return }   // screenshot run: no iCloud, no calendar, no Claude
                    #if os(iOS)
                    // Onyx and champagne was removed in 0.2.1: put the main icon back on devices that switched.
                    if UIApplication.shared.alternateIconName != nil {
                        try? await UIApplication.shared.setAlternateIconName(nil)
                    }
                    UserDefaults.standard.removeObject(forKey: "palette")
                    #endif
                    Keychain.shareAPIKeyIfNeeded()   // a key saved before 0.9.5 joins iCloud Keychain
                    await CloudSync.shared.start(store: store)
                    SummaryQueue.resume(store: store)   // summaries cut off when the app closed
                    GoogleDrive.shared.keepCurrent(store)   // project, open now and team documents (0.9.9)
                    await store.refreshAddresses()   // names and addresses on the last year's invites (0.10)
                    store.noteFeatures()
                    store.finishScheduled()
                    store.doAlone()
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

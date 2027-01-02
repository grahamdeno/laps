import Foundation
import UserNotifications
#if os(iOS)
import BackgroundTasks
import UIKit
#endif

/// Keeps something the user started running after they leave Jonas for another app (0.57). iOS 26 and later show it, with its progress, until it ends, and the user can stop it there;
/// before that, iOS gives about half a minute. A notice says when it's ready. Nothing new is sent anywhere, and neither the notice nor iOS's own line says what's in it.
@MainActor
final class KeepGoing {
    static let prefix = "com.grahamdeno.recaplaps.going."
    /// Whether iOS can keep it going for as long as it takes.
    static var canLeave: Bool {
        #if os(iOS)
        if #available(iOS 26.0, *) { return true }
        return false
        #else
        return true
        #endif
    }

    /// The user was in another app at some point while it ran.
    private(set) var left = false
    private var ended = false
    #if os(iOS)
    private var short = UIBackgroundTaskIdentifier.invalid
    private var watch: NSObjectProtocol?
    private var ticking: Task<Void, Never>?
    /// iOS's own task, once it has started it.
    private var long: BGTask?
    #endif

    /// `shown`: false for work the user didn't start, which iOS shouldn't announce; it has the short allowance only.
    /// Call it while Jonas is on screen: iOS only takes work the user can see starting.
    init(_ title: String, _ subtitle: String, shown: Bool = true) {
        #if os(iOS)
        left = UIApplication.shared.applicationState == .background
        watch = NotificationCenter.default.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.left = true } }
        short = UIApplication.shared.beginBackgroundTask { [weak self] in MainActor.assumeIsolated { self?.endShort() } }
        if #available(iOS 26.0, *), shown, !Demo.isOn { ask(title, subtitle) }
        #endif
    }

    #if os(iOS)
    @available(iOS 26.0, *)
    private func ask(_ title: String, _ subtitle: String) {
        // One name each time: iOS refuses to register the same one twice.
        let id = Self.prefix + UUID().uuidString
        let took = BGTaskScheduler.shared.register(forTaskWithIdentifier: id, using: .main) { [weak self] task in
            MainActor.assumeIsolated {
                guard let task = task as? BGContinuedProcessingTask else { task.setTaskCompleted(success: false); return }
                guard let self, !self.ended else { task.setTaskCompleted(success: true); return }
                self.started(task)
            }
        }
        guard took else { return }
        let r = BGContinuedProcessingTaskRequest(identifier: id, title: title, subtitle: subtitle)
        r.strategy = .queue
        // Refused: it still runs as it did before, with the short allowance.
        try? BGTaskScheduler.shared.submit(r)
    }

    @available(iOS 26.0, *)
    private func started(_ task: BGContinuedProcessingTask) {
        long = task
        task.progress.totalUnitCount = 1000
        task.expirationHandler = { Task { @MainActor [weak self] in self?.long?.setTaskCompleted(success: false); self?.long = nil; self?.ticking?.cancel() } }
        // The AI doesn't say how far it is, and iOS ends work that looks stopped: it creeps along and never claims to be finished.
        ticking = Task { @MainActor [weak task] in
            var t = 0.0
            while !Task.isCancelled, let task {
                t += 1
                task.progress.completedUnitCount = Int64(950 * (1 - exp(-t / 60)))
                try? await Task.sleep(nanoseconds: 1_000_000_000)
            }
        }
    }

    private func endShort() {
        guard short != .invalid else { return }
        UIApplication.shared.endBackgroundTask(short)
        short = .invalid
    }
    #endif

    /// `ready`: what the notice says when the user is in another app.
    func end(_ ready: String?) {
        guard !ended else { return }
        ended = true
        #if os(iOS)
        ticking?.cancel()
        if #available(iOS 26.0, *), let t = long as? BGContinuedProcessingTask { t.progress.completedUnitCount = t.progress.totalUnitCount }
        long?.setTaskCompleted(success: ready != nil)
        long = nil
        if let watch { NotificationCenter.default.removeObserver(watch) }
        watch = nil
        if let ready, UIApplication.shared.applicationState != .active {
            let c = UNMutableNotificationContent()
            c.title = ready
            c.body = "Open Jonas to see it."
            c.userInfo = ["kind": "ready"]
            // Shown only if notices are already allowed; this never asks.
            UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "ready-" + UUID().uuidString, content: c, trigger: nil))
        }
        endShort()
        #endif
    }

    /// The line was cut because the app was put to sleep, so it's worth one more try by itself.
    func cutOff(_ e: Error) -> Bool { left && [.networkConnectionLost, .timedOut, .notConnectedToInternet, .cannotConnectToHost].contains((e as? URLError)?.code) }

    /// Waits until Jonas is on screen again.
    func back() async {
        #if os(iOS)
        while UIApplication.shared.applicationState != .active { try? await Task.sleep(nanoseconds: 500_000_000) }
        #endif
    }
}

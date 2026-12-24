import Foundation
import UserNotifications

/// A quiet notification at 8 am on the day one of the user's own action items is due (0.8.3). Scheduled by the
/// phone itself from dates worked out on the device; no server. Off in Settings, Briefs if the user turns it off.
enum DueReminders {
    static let prefix = "due-"
    static var isOn: Bool {
        get { UserDefaults.standard.object(forKey: "dueReminders") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "dueReminders") }
    }

    struct Planned: Equatable { var id: String; var text: String; var fire: DateComponents }

    /// What to schedule: open, mine, not dismissed, due today or later. At most 30 (the system keeps 64).
    static func plan(_ meetings: [Meeting], now: Date = Date(), calendar: Calendar = .current) -> [Planned] {
        let today = calendar.startOfDay(for: now)
        var out: [Planned] = []
        for m in meetings {
            for a in m.actions ?? [] where a.mine == true && !a.done && !a.isDismissed {
                guard let due = ActionDue.date(from: a.due, meetingDate: m.startedAt, calendar: calendar), due >= today else { continue }
                var c = calendar.dateComponents([.year, .month, .day], from: due)
                c.hour = 8
                if calendar.isDate(due, inSameDayAs: today), calendar.component(.hour, from: now) >= 8 { continue }
                out.append(Planned(id: prefix + a.id.uuidString, text: a.text, fire: c))
            }
        }
        return Array(out.prefix(30))
    }

    static func refresh(_ meetings: [Meeting]) {
        let c = UNUserNotificationCenter.current()
        c.getPendingNotificationRequests { pending in
            c.removePendingNotificationRequests(withIdentifiers: pending.map(\.identifier).filter { $0.hasPrefix(prefix) })
            guard isOn else { return }
            for p in plan(meetings) {
                let content = UNMutableNotificationContent()
                content.title = "Due today"
                content.body = p.text
                content.sound = nil
                let trigger = UNCalendarNotificationTrigger(dateMatching: p.fire, repeats: false)
                c.add(UNNotificationRequest(identifier: p.id, content: content, trigger: trigger))
            }
        }
    }
}

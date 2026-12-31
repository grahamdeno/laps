import Foundation
import EventKit
import UserNotifications
#if os(iOS)
import BackgroundTasks
import UIKit
#endif

/// Turns a calendar event's title into a meeting name: drops forwarding and invitation clutter.
enum MeetingTitle {
    private static let prefixes = ["fw:", "fwd:", "re:", "invitation:", "updated invitation:", "new event:",
                                   "accepted:", "tentative:", "copy:", "[external]", "[ext]", "external:"]
    private static let suffixes = [" - microsoft teams meeting", " | microsoft teams meeting", " (teams)",
                                   " - teams meeting", " - zoom meeting"]

    nonisolated static func clean(_ raw: String) -> String {
        var t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        var changed = true
        while changed {
            changed = false
            for p in prefixes where t.lowercased().hasPrefix(p) {
                t = String(t.dropFirst(p.count)).trimmingCharacters(in: .whitespacesAndNewlines)
                changed = true
            }
            for s in suffixes where t.lowercased().hasSuffix(s) {
                t = String(t.dropLast(s.count)).trimmingCharacters(in: .whitespacesAndNewlines)
                changed = true
            }
        }
        // Updated invitations often end "@ Mon Dec 22, 10am - 11am (EST) (name@company.com)".
        if let at = t.range(of: " @ ", options: .backwards), t[at.upperBound...].contains(where: \.isNumber) {
            t = String(t[..<at.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        t = t.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return t.isEmpty ? "Meeting" : t
    }
}

/// A calendar event reduced to what the reminder rules need. Keeps the rules testable without EventKit.
struct CalendarItem: Equatable {
    var id: String
    var title: String
    var start: Date
    var isAllDay: Bool
    var declined: Bool
    var otherAttendees: Int
    /// Location, notes and URL together, to spot an online meeting link.
    var details: String
    var end: Date? = nil
    var attendeeNames: [String] = []
    /// The invite's description as written; `MeetingInvite.agenda` cleans it before it's kept or sent (0.9.5).
    var notes: String? = nil
}

/// The next meeting, for the home screen.
struct UpcomingMeeting: Equatable, Hashable {
    var title: String
    var start: Date
    var end: Date?
    var people: Int
    /// The other people invited, names only, kept on the device (0.8.5, for Prep).
    var attendees: [String] = []
}

/// Notifies a few minutes before each meeting on the iPhone's calendars so the user remembers to record.
/// Nothing here touches the network. A meeting the user records keeps its invitees and the invite's cleaned description,
/// which go with its briefs when the Settings switches are on (0.9.5).
@MainActor
final class CalendarReminders {
    static let shared = CalendarReminders()
    nonisolated static let refreshTaskID = "com.grahamdeno.recaplaps.refresh"
    nonisolated static let idPrefix = "meeting-"
    /// The brief before a meeting (0.11): only the next few, to leave room for the other notices.
    nonisolated static let briefPrefix = "brief-"
    nonisolated static let maxBriefs = 6
    nonisolated static let briefKind = "meetingBrief"
    /// iOS keeps at most 64 pending notifications per app; leave room.
    nonisolated static let maxScheduled = 50

    private let store = EKEventStore()
    /// The day's meetings as last read, and a number that goes up when they change (0.32).
    private var dayRead: (day: Date, of: Set<String>, at: Date, list: [UpcomingMeeting])?
    private(set) var dayVersion = 0
    private var observer: NSObjectProtocol?

    // MARK: Settings

    private static let onKey = "remindersOn"
    private static let leadKey = "remindersLeadMinutes"
    private static let calendarsKey = "remindersCalendars"
    private static let briefsKey = "meetingBriefsOn"

    /// A notice 30 minutes before each meeting that opens its brief. On with reminders unless turned off.
    static var briefsOn: Bool {
        get { UserDefaults.standard.object(forKey: briefsKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: briefsKey) }
    }

    static var isOn: Bool {
        get { UserDefaults.standard.bool(forKey: onKey) }
        set { UserDefaults.standard.set(newValue, forKey: onKey) }
    }

    static var leadMinutes: Int {
        get {
            let v = UserDefaults.standard.integer(forKey: leadKey)
            return v == 0 ? 2 : min(max(v, 1), 10)
        }
        set { UserDefaults.standard.set(min(max(newValue, 1), 10), forKey: leadKey) }
    }

    /// Calendars to watch, by identifier. Empty means every calendar.
    static var calendarIDs: Set<String> {
        get { Set(UserDefaults.standard.stringArray(forKey: calendarsKey) ?? []) }
        set { UserDefaults.standard.set(Array(newValue).sorted(), forKey: calendarsKey) }
    }

    // MARK: Access

    var hasCalendarAccess: Bool { EKEventStore.authorizationStatus(for: .event) == .fullAccess }

    /// Asks for calendar and notification access. Returns true when both are granted.
    /// Said no, or the device doesn't allow it: only the system's own settings can change that.
    var isRefused: Bool { [.denied, .restricted, .writeOnly].contains(EKEventStore.authorizationStatus(for: .event)) }
    /// Only to see the meetings (0.73): reminders are asked for on their own.
    func askCalendar() async { _ = try? await store.requestFullAccessToEvents() }

    func requestAccess() async -> Bool {
        let calendar = (try? await store.requestFullAccessToEvents()) ?? false
        let notify = (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
        return calendar && notify
    }

    var calendars: [EKCalendar] {
        guard hasCalendarAccess else { return [] }
        return store.calendars(for: .event).sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
    }

    // MARK: Scheduling

    /// Starts watching for calendar changes. Called once at launch.
    func startWatching() {
        guard observer == nil else { return }
        observer = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { _ in
            Task { @MainActor in
                CalendarReminders.shared.dayRead = nil
                await CalendarReminders.shared.reschedule()
            }
        }
    }

    /// Replaces every pending meeting reminder with fresh ones for the next three days.
    func reschedule(now: Date = Date()) async {
        let center = UNUserNotificationCenter.current()
        let pending = await center.pendingNotificationRequests()
        center.removePendingNotificationRequests(withIdentifiers: pending.map(\.identifier).filter { $0.hasPrefix(Self.idPrefix) || $0.hasPrefix(Self.briefPrefix) })
        guard Self.isOn, hasCalendarAccess else { return }

        let watched = Self.calendarIDs
        let cals = store.calendars(for: .event).filter { watched.isEmpty || watched.contains($0.calendarIdentifier) }
        guard !cals.isEmpty else { return }
        let predicate = store.predicateForEvents(withStart: now, end: now.addingTimeInterval(3 * 86_400), calendars: cals)
        let items = store.events(matching: predicate).map(Self.item)

        for plan in Self.plan(items, lead: Self.leadMinutes, now: now) {
            let content = UNMutableNotificationContent()
            content.title = plan.title
            content.body = "Starts in \(Self.leadMinutes) min. Record it?"
            content.sound = .default
            content.userInfo = ["title": plan.title]
            let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: plan.fireAt)
            let trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
            try? await center.add(UNNotificationRequest(identifier: plan.id, content: content, trigger: trigger))
        }
        if Self.briefsOn {
            for plan in Self.plan(items, lead: Int(MeetingBrief.lead / 60), now: now).prefix(Self.maxBriefs) {
                let content = UNMutableNotificationContent()
                content.title = plan.title
                content.body = "Starts in 30 min. Your brief is ready."
                content.sound = .default
                content.userInfo = ["kind": Self.briefKind]
                let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: plan.fireAt)
                try? await center.add(UNNotificationRequest(identifier: Self.briefPrefix + plan.id, content: content,
                                                            trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)))
            }
        }
        scheduleRefresh()
    }

    private static func item(_ e: EKEvent) -> CalendarItem {
        let attendees = e.attendees ?? []
        let declined = attendees.contains { $0.isCurrentUser && $0.participantStatus == .declined }
        let others = attendees.filter { !$0.isCurrentUser }.count
        let details = [e.location, e.notes, e.url?.absoluteString].compactMap { $0 }.joined(separator: " ")
        return CalendarItem(id: e.calendarItemIdentifier, title: e.title ?? "Meeting", start: e.startDate,
                            isAllDay: e.isAllDay, declined: declined, otherAttendees: others, details: details,
                            end: e.endDate,
                            attendeeNames: attendees.filter { !$0.isCurrentUser }.compactMap { $0.name }.filter { !$0.isEmpty },
                            notes: e.notes)
    }

    // MARK: Rules

    struct Plan: Equatable {
        let id: String
        let title: String
        let fireAt: Date
    }

    /// Whether an event gets a reminder: a real meeting (others invited, or an online meeting link),
    /// not all-day, not declined.
    nonisolated static func shouldRemind(_ e: CalendarItem) -> Bool {
        guard !e.isAllDay, !e.declined else { return false }
        if e.otherAttendees > 0 { return true }
        let d = e.details.lowercased()
        return ["teams.microsoft", "zoom.us", "meet.google", "webex"].contains { d.contains($0) }
    }

    /// The reminders to schedule: one per meeting, `lead` minutes before it starts, only in the future,
    /// soonest first, at most `maxScheduled`.
    nonisolated static func plan(_ items: [CalendarItem], lead: Int, now: Date) -> [Plan] {
        var seen = Set<String>()
        return items
            .filter(shouldRemind)
            .map { Plan(id: "\(idPrefix)\($0.id)-\(Int($0.start.timeIntervalSince1970))",
                        title: MeetingTitle.clean($0.title),
                        fireAt: $0.start.addingTimeInterval(-Double(lead) * 60)) }
            .filter { $0.fireAt > now }
            .sorted { $0.fireAt < $1.fireAt }
            .filter { seen.insert($0.id).inserted }
            .prefix(maxScheduled)
            .map { $0 }
    }

    /// The meeting happening now: its cleaned name, the other people invited, and the invite's description without
    /// links, phone numbers and IDs.
    func currentMeeting(now: Date = Date()) -> (title: String, attendees: [String], agenda: String?)? {
        guard hasCalendarAccess else { return nil }
        let watched = Self.calendarIDs
        let cals = store.calendars(for: .event).filter { watched.isEmpty || watched.contains($0.calendarIdentifier) }
        guard !cals.isEmpty else { return nil }
        let predicate = store.predicateForEvents(withStart: now.addingTimeInterval(-30 * 60),
                                                 end: now.addingTimeInterval(10 * 60), calendars: cals)
        let items = store.events(matching: predicate).map(Self.item)
        return Self.nearest(items, to: now).map { (MeetingTitle.clean($0.title), $0.attendeeNames, MeetingInvite.agenda($0.notes)) }
    }

    /// The meeting on now or next in the coming 12 hours, for the home screen. Nil without calendar access.
    func upcomingMeeting(now: Date = Date()) -> UpcomingMeeting? {
        guard hasCalendarAccess else { return nil }
        let watched = Self.calendarIDs
        let cals = store.calendars(for: .event).filter { watched.isEmpty || watched.contains($0.calendarIdentifier) }
        guard !cals.isEmpty else { return nil }
        let predicate = store.predicateForEvents(withStart: now.addingTimeInterval(-3 * 3600),
                                                 end: now.addingTimeInterval(12 * 3600), calendars: cals)
        return Self.upcoming(store.events(matching: predicate).map(Self.item), now: now)
    }

    /// Today's real meetings, in order, with the people invited (0.8.5, the iPad and Mac Prep list). Empty without
    /// calendar access. Names stay on the device.
    func todaysMeetings(now: Date = Date()) -> [UpcomingMeeting] {
        if Demo.isOn { return Demo.today(now) }
        guard hasCalendarAccess else { return [] }
        // Asked for on every redraw of Today; the calendar itself is read at most every 30 seconds, and at once when it says it changed (0.32).
        let day = Calendar.current.startOfDay(for: now), of = Self.calendarIDs
        if let t = dayRead, t.day == day, t.of == of, abs(Date().timeIntervalSince(t.at)) < 30 { return t.list }
        let list = readToday(now)
        if dayRead?.list != list { dayVersion += 1 }
        dayRead = (day: day, of: of, at: Date(), list: list)
        return list
    }

    private func readToday(_ now: Date) -> [UpcomingMeeting] {
        let watched = Self.calendarIDs
        let cals = store.calendars(for: .event).filter { watched.isEmpty || watched.contains($0.calendarIdentifier) }
        guard !cals.isEmpty else { return [] }
        let dayStart = Calendar.current.startOfDay(for: now)
        let dayEnd = dayStart.addingTimeInterval(24 * 3600)
        let predicate = store.predicateForEvents(withStart: dayStart, end: dayEnd, calendars: cals)
        return Self.today(store.events(matching: predicate).map(Self.item))
    }

    /// Meetings on the calendar between two days (0.30), to name and split old recordings. Kept on the device.
    func meetings(from: Date, to: Date) -> [UpcomingMeeting] {
        guard !Demo.isOn, hasCalendarAccess, from < to else { return [] }
        let watched = Self.calendarIDs
        let cals = store.calendars(for: .event).filter { watched.isEmpty || watched.contains($0.calendarIdentifier) }
        guard !cals.isEmpty else { return [] }
        return Self.today(store.events(matching: store.predicateForEvents(withStart: from, end: to, calendars: cals)).map(Self.item))
    }

    /// Who's on one meeting's invite and what it says (0.62.1).
    func invite(for m: UpcomingMeeting) -> (attendees: [String], agenda: String?)? {
        guard !Demo.isOn, hasCalendarAccess else { return nil }
        let watched = Self.calendarIDs, cals = store.calendars(for: .event).filter { watched.isEmpty || watched.contains($0.calendarIdentifier) }
        guard !cals.isEmpty else { return nil }
        return store.events(matching: store.predicateForEvents(withStart: m.start.addingTimeInterval(-60), end: m.start.addingTimeInterval(60), calendars: cals)).map(Self.item)
            .first { $0.start == m.start && MeetingTitle.clean($0.title) == m.title }.map { ($0.attendeeNames, MeetingInvite.agenda($0.notes)) }
    }

    /// Names and addresses on the last year's invites (0.10), so a meeting's details can say who to invite. Reads its own
    /// copy of the calendar, away from the main thread. A big meeting says nothing about who works with whom, so
    /// it only gives the addresses of people already `known` (0.16).
    nonisolated static func addresses(in watched: Set<String>, known: Set<String> = [], now: Date = Date()) -> [Contact] {
        let store = EKEventStore()
        let cals = store.calendars(for: .event).filter { watched.isEmpty || watched.contains($0.calendarIdentifier) }
        guard !cals.isEmpty else { return [] }
        let predicate = store.predicateForEvents(withStart: now.addingTimeInterval(-365 * 86_400), end: now.addingTimeInterval(30 * 86_400), calendars: cals)
        var found: [String: Contact] = [:]
        for e in store.events(matching: predicate).sorted(by: { $0.startDate < $1.startDate }) {
            guard let people = e.attendees else { continue }
            let big = people.count > 30
            for p in people where !p.isCurrentUser && (p.participantType == .person || p.participantType == .unknown) {
                guard let email = address(from: p.url) ?? p.name.flatMap({ $0.contains("@") && !$0.contains(" ") ? $0 : nil }) else { continue }
                let given = p.name ?? "", named = !given.isEmpty && !given.contains("@")
                // Only an address on the invite: the name is read from it, when it has a first and a last.
                let name = PersonName.clean(named ? given : email)
                guard !name.isEmpty, !name.contains("@"), named || found[email.lowercased()] == nil else { continue }
                if big, !known.contains(PersonName.key(name)) { continue }
                found[email.lowercased()] = Contact(name: name, email: email)
            }
        }
        return found.values.sorted { $0.id < $1.id }
    }

    struct Use: Sendable { var count: Int; var last: Date }

    /// How many of the last year's invites each address was on, and the latest, to help the user pick one.
    static func use(of emails: [String]) async -> [String: Use] {
        guard emails.count > 1, !Demo.isOn, shared.hasCalendarAccess else { return [:] }
        let watched = calendarIDs, want = Set(emails.map { $0.lowercased() }), now = Date()
        return await Task.detached(priority: .userInitiated) { () -> [String: Use] in
            let store = EKEventStore()
            let cals = store.calendars(for: .event).filter { watched.isEmpty || watched.contains($0.calendarIdentifier) }
            guard !cals.isEmpty else { return [:] }
            var out: [String: Use] = [:]
            let predicate = store.predicateForEvents(withStart: now.addingTimeInterval(-365 * 86_400), end: now, calendars: cals)
            for e in store.events(matching: predicate) {
                let here = Set((e.attendees ?? []).compactMap { CalendarReminders.address(from: $0.url)?.lowercased() }).intersection(want)
                for a in here {
                    let was = out[a]
                    out[a] = Use(count: (was?.count ?? 0) + 1, last: max(was?.last ?? .distantPast, e.startDate))
                }
            }
            return out
        }.value
    }

    /// The address in an invitee's link, whatever comes before its colon; nil when there's none (a room, a phone).
    nonisolated static func address(from url: URL) -> String? {
        let raw = url.absoluteString
        guard let colon = raw.firstIndex(of: ":") else { return nil }
        let e = raw[raw.index(after: colon)...].split(separator: "?").first.map(String.init) ?? ""
        let clean = e.removingPercentEncoding ?? e
        return clean.contains("@") && !clean.contains(where: \.isWhitespace) ? clean : nil
    }

    /// Whether a meeting with this title was put on the calendar since then, for the next three months.
    func isScheduled(_ title: String, since: Date, now: Date = Date()) -> Bool {
        let want = MeetingTitle.clean(title).lowercased()
        guard hasCalendarAccess, want.count > 3 else { return false }
        let watched = Self.calendarIDs
        let cals = store.calendars(for: .event).filter { watched.isEmpty || watched.contains($0.calendarIdentifier) }
        guard !cals.isEmpty else { return false }
        let predicate = store.predicateForEvents(withStart: now, end: now.addingTimeInterval(90 * 86_400), calendars: cals)
        return store.events(matching: predicate).contains { e in
            // One that was already there isn't the one the user just set up.
            MeetingTitle.clean(e.title ?? "").lowercased() == want && (e.creationDate.map { $0 > since.addingTimeInterval(-300) } ?? true)
        }
    }

    nonisolated static func today(_ items: [CalendarItem]) -> [UpcomingMeeting] {
        var seen = Set<String>()
        // The same event on two calendars shows once.
        return items.filter(shouldRemind).sorted { $0.start < $1.start }
            .filter { seen.insert(MeetingTitle.clean($0.title).lowercased() + "|\($0.start.timeIntervalSince1970)").inserted }
            .map {
                UpcomingMeeting(title: MeetingTitle.clean($0.title), start: $0.start, end: $0.end, people: $0.otherAttendees,
                                attendees: $0.attendeeNames)
            }
    }

    /// A real meeting not yet over (or 30 minutes in, without an end time), soonest first.
    nonisolated static func upcoming(_ items: [CalendarItem], now: Date) -> UpcomingMeeting? {
        items.filter(shouldRemind)
            .filter { ($0.end ?? $0.start.addingTimeInterval(30 * 60)) > now }
            .min { $0.start < $1.start }
            .map { UpcomingMeeting(title: MeetingTitle.clean($0.title), start: $0.start, end: $0.end, people: $0.otherAttendees,
                                   attendees: $0.attendeeNames) }
    }

    /// The real meeting whose start is nearest to `now`, among those already on.
    nonisolated static func nearest(_ items: [CalendarItem], to now: Date) -> CalendarItem? {
        items.filter(shouldRemind)
            .filter { $0.start <= now.addingTimeInterval(10 * 60) && $0.start >= now.addingTimeInterval(-30 * 60) }
            .min { abs($0.start.timeIntervalSince(now)) < abs($1.start.timeIntervalSince(now)) }
    }

    // MARK: Background refresh

    /// Asks iOS to wake the app now and then so reminders follow calendar changes while it's closed.
    func scheduleRefresh() {
        #if os(iOS)
        guard Self.isOn else { return }
        let request = BGAppRefreshTaskRequest(identifier: Self.refreshTaskID)
        request.earliestBeginDate = Date().addingTimeInterval(3600)
        try? BGTaskScheduler.shared.submit(request)
        #endif
    }

    /// Registers the background refresh. Must run before the app finishes launching.
    nonisolated static func registerBackgroundRefresh() {
        #if os(iOS)
        BGTaskScheduler.shared.register(forTaskWithIdentifier: refreshTaskID, using: nil) { task in
            let work = Task { @MainActor in
                await CalendarReminders.shared.reschedule()
                task.setTaskCompleted(success: true)
            }
            task.expirationHandler = { work.cancel() }
        }
        #endif
    }
}

/// A request to start a meeting, from a tapped reminder. HomeView watches it.
@MainActor
final class StartRequest: ObservableObject {
    static let shared = StartRequest()
    @Published var title: String?
    /// A tapped meeting reminder: ask whether to record, never start by itself (0.73).
    @Published var ask: String?
    /// Open Today, from a tapped brief notice.
    @Published var today = false
    /// Open Today itself, from a "Due today" notice (0.72).
    @Published var due = false
}

/// Handles taps on reminders and shows them while the app is open.
final class ReminderNotificationHandler: NSObject, UNUserNotificationCenterDelegate, @unchecked Sendable {
    static let shared = ReminderNotificationHandler()

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        // A name cue while the app is open shows as the in-app banner instead.
        if notification.request.content.userInfo["kind"] as? String == SpeakUpCue.notificationKind { completionHandler([]); return }
        completionHandler([.banner, .sound])
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        let r = response.notification.request
        switch Self.tapped(id: r.identifier, kind: r.content.userInfo["kind"] as? String, title: r.content.userInfo["title"] as? String) {
        case .ask(let title): Task { @MainActor in StartRequest.shared.ask = title }
        case .brief: Task { @MainActor in StartRequest.shared.today = true }
        case .today: Task { @MainActor in StartRequest.shared.due = true }
        case .open: break
        }
        completionHandler()
    }

    enum Tap: Equatable { case ask(String), brief, today, open }
    /// No notice records by itself (0.73, his ask): a meeting's reminder opens the app and asks. Until 0.72 every notice this didn't know, like "Due today", started a meeting.
    static func tapped(id: String, kind: String?, title: String?) -> Tap {
        if kind == nil, let title, id.hasPrefix(CalendarReminders.idPrefix) { return .ask(title) }
        if kind == CalendarReminders.briefKind { return .brief }
        if id.hasPrefix(DueReminders.prefix) { return .today }
        return .open
    }
}

#if os(iOS)
/// Sets up reminders at launch.
@MainActor
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = ReminderNotificationHandler.shared
        Platform.applyTypeface()
        if Demo.isOn { return true }   // screenshot run: never touch the calendar
        CalendarReminders.registerBackgroundRefresh()
        CalendarReminders.shared.startWatching()
        Task { await CalendarReminders.shared.reschedule() }
        return true
    }
}
#endif

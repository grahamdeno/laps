import EventKit
import SwiftUI
#if os(iOS)
import EventKitUI
#else
import AppKit
#endif

/// Opens a filled-in event for the user to add (0.39, approved 2026-12-28). Apple's own form on iPhone and iPad; on Mac, an event file the user's calendar app
/// opens. Jonas adds nothing itself, and this file never saves an event. The calendar is read here only for an open time.
@MainActor
enum PutOnCalendar {
    static let store = EKEventStore()

    static var canRead: Bool { EKEventStore.authorizationStatus(for: .event) == .fullAccess }

    /// The calendar most of the user's real meetings are on, so a work meeting doesn't land on a private one.
    static func calendar(now: Date = Date()) -> EKCalendar? {
        guard canRead else { return nil }
        let events = store.events(matching: store.predicateForEvents(withStart: now.addingTimeInterval(-14 * 86_400), end: now.addingTimeInterval(14 * 86_400), calendars: nil))
        let count = Dictionary(grouping: events.filter { $0.hasAttendees && $0.calendar?.allowsContentModifications == true }, by: { $0.calendar.calendarIdentifier }).mapValues(\.count)
        guard let most = count.max(by: { ($0.value, $1.key) < ($1.value, $0.key) }) else { return store.defaultCalendarForNewEvents }
        return store.calendar(withIdentifier: most.key)
    }

    static func busy(now: Date = Date()) -> [DateInterval] {
        guard canRead else { return [] }
        return store.events(matching: store.predicateForEvents(withStart: now, end: now.addingTimeInterval(22 * 86_400), calendars: nil))
            .filter { !$0.isAllDay && $0.availability != .free && $0.status != .canceled && !($0.attendees ?? []).contains { $0.isCurrentUser && $0.participantStatus == .declined } }
            .compactMap { e in e.endDate > e.startDate ? DateInterval(start: e.startDate, end: e.endDate) : nil }
    }

    /// The meeting as a file to email to the user's own work address, for Outlook (0.44, approved 2026-12-28). No one's address is in it: they're in the email, to paste.
    static func file(_ d: MailDraft) -> (note: String, files: [URL]) {
        let p = CalendarPut(d), start = OpenTime.start(p, busy: busy(), now: Date())
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("invite", isDirectory: true)
        try? FileManager.default.removeItem(at: folder)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let u = folder.appendingPathComponent(EventFile.name(p.title))
        guard (try? Data(EventFile.text(p, start: start).utf8).write(to: u, options: [.atomic])) != nil else { return ("", []) }
        return (EventFile.note(start), [u])
    }

    static func event(_ p: CalendarPut) -> EKEvent {
        let e = EKEvent(eventStore: store)
        e.title = p.title
        e.notes = p.notes
        e.startDate = OpenTime.start(p, busy: busy(), now: Date())
        e.endDate = e.startDate.addingTimeInterval(Double(p.minutes) * 60)
        if let c = calendar() { e.calendar = c }
        if let w = p.everyWeeks { e.recurrenceRules = [EKRecurrenceRule(recurrenceWith: .weekly, interval: w, end: nil)] }
        return e
    }
}

extension View {
    /// Shows the filled-in event when one is set. `outcome` hears whether the user added it.
    func puttingOnCalendar(_ put: Binding<CalendarPut?>, outcome: @escaping (String) -> Void) -> some View { modifier(PutOut(put: put, outcome: outcome)) }
}

private struct PutOut: ViewModifier {
    @Binding var put: CalendarPut?
    let outcome: (String) -> Void
    #if os(iOS)
    @State private var showing: CalendarPut?
    #endif

    func body(content: Content) -> some View {
        content
            .onChange(of: put) { _, p in
                guard let p else { return }
                put = nil
                if !p.addresses.isEmpty { Platform.pasteboardString = p.addresses.joined(separator: ", ") }
                #if os(iOS)
                showing = p
                #else
                open(p)
                #endif
            }
            #if os(iOS)
            .sheet(item: $showing) { p in
                // The note sits above Apple's form, never over its Cancel and Add buttons (0.43).
                VStack(spacing: 0) {
                    if !p.hint.isEmpty {
                        Text(p.hint).font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.ink).frame(maxWidth: .infinity).padding(.top, 18).padding(.bottom, 10).padding(.horizontal, 24)
                    }
                    EventForm(put: p) { added in
                        showing = nil
                        if added { outcome("On your calendar") }
                    }
                    .ignoresSafeArea(edges: .bottom)
                }
                .background(Theme.selected.ignoresSafeArea())
            }
            #endif
    }

    #if os(macOS)
    private func open(_ p: CalendarPut) {
        let start = OpenTime.start(p, busy: PutOnCalendar.busy(), now: Date())
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("Meeting-\(p.id.uuidString.prefix(8)).ics")
        guard (try? Data(EventFile.text(p, start: start).utf8).write(to: u)) != nil, NSWorkspace.shared.open(u) else { outcome("Your calendar app didn\u{2019}t open"); return }
        outcome("Opened in your calendar app")
    }
    #endif
}

#if os(iOS)
private struct EventForm: UIViewControllerRepresentable {
    let put: CalendarPut
    let done: (Bool) -> Void

    func makeUIViewController(context: Context) -> EKEventEditViewController {
        let c = EKEventEditViewController()
        c.eventStore = PutOnCalendar.store
        c.event = PutOnCalendar.event(put)
        c.editViewDelegate = context.coordinator
        return c
    }
    func updateUIViewController(_ c: EKEventEditViewController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(done) }

    final class Coordinator: NSObject, EKEventEditViewDelegate {
        let done: (Bool) -> Void
        init(_ done: @escaping (Bool) -> Void) { self.done = done }
        func eventEditViewController(_ controller: EKEventEditViewController, didCompleteWith action: EKEventEditViewAction) { done(action == .saved) }
    }
}
#endif

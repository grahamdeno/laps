import SwiftUI

/// Where today's meetings go when Jonas can't see them (0.73): it says so and offers to look, never "No meetings today".
struct CalendarAsk: View {
    var otherwise: String
    @State private var turn = 0
    @EnvironmentObject private var store: MeetingStore

    enum State_: Equatable { case fine, ask, refused, empty }
    static func state(access: Bool, refused: Bool, calendars: Int) -> State_ { access ? (calendars == 0 ? .empty : .fine) : refused ? .refused : .ask }
    static var now: State_ { Demo.isOn ? (Demo.screen == "p-nocalendar" ? .ask : .fine) : state(access: CalendarReminders.shared.hasCalendarAccess, refused: CalendarReminders.shared.isRefused, calendars: CalendarReminders.shared.calendars.count) }

    var body: some View {
        let s = Self.now
        VStack(alignment: .leading, spacing: 8) {
            Text(s == .fine ? otherwise : s == .empty ? "The Calendar app on this \(Platform.deviceWord) has no calendars, so I can\u{2019}t see your meetings." : "I can\u{2019}t see your calendar on this \(Platform.deviceWord), so I don\u{2019}t know your meetings.")
                .font(Theme.Pic.sub).foregroundStyle(s == .fine ? Theme.inkSecondary : Theme.ink).fixedSize(horizontal: false, vertical: true)
            switch s {
            case .fine: EmptyView()
            case .ask: Button("Let Jonas see it") { Task { await CalendarReminders.shared.askCalendar(); turn += 1; store.objectWillChange.send() } }.buttonStyle(SmallButtonStyle(primary: true))
            case .refused: Text(Platform.isMac ? "To turn it on: System Settings, Privacy & Security, Calendars, then Jonas, Full Access." : "To turn it on: Settings, Apps, Jonas, Calendars, Full Access.").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).fixedSize(horizontal: false, vertical: true)
            case .empty: Text(Platform.isMac ? "Add your work account in System Settings, Internet Accounts, with Calendars on." : "Add your work account in Settings, Apps, Calendar, Calendar Accounts.").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 8)
    }
}

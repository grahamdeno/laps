import Foundation
#if os(iOS)
import ActivityKit
#endif

/// Starts, updates and ends the meeting's Live Activity (0.7). iPhone only; nothing leaves the device (no push
/// updates, no server): the app updates it locally while it records in the background.
@MainActor
enum LiveActivityController {
    #if os(iOS)
    private static var activity: Activity<MeetingActivityAttributes>?

    static func start(title: String, startedAt: Date) {
        guard !Demo.isOn, ActivityAuthorizationInfo().areActivitiesEnabled, activity == nil else { return }
        BriefMeIntent.action = { await ActiveMeeting.shared.session?.lap() }
        let state = MeetingActivityAttributes.ContentState(listening: true, briefs: 0, headline: nil, nameHeardAt: nil, writing: false)
        activity = try? Activity.request(attributes: MeetingActivityAttributes(title: title, startedAt: startedAt),
                                         content: .init(state: state, staleDate: nil))
    }

    static func update(listening: Bool, briefs: Int, headline: String?, nameHeardAt: Date?, writing: Bool) {
        guard let activity else { return }
        let state = MeetingActivityAttributes.ContentState(listening: listening, briefs: briefs, headline: headline,
                                                           nameHeardAt: nameHeardAt, writing: writing)
        Task { await activity.update(.init(state: state, staleDate: nil)) }
    }

    static func end() {
        guard let a = activity else { return }
        activity = nil
        Task { await a.end(nil, dismissalPolicy: .immediate) }
    }
    #else
    static func start(title: String, startedAt: Date) {}
    static func update(listening: Bool, briefs: Int, headline: String?, nameHeardAt: Date?, writing: Bool) {}
    static func end() {}
    #endif
}

#if os(iOS)
import ActivityKit
import AppIntents
import Foundation

/// The meeting on the Lock Screen and in the Dynamic Island while it records (0.7). Shared by the app and the
/// widget extension. Holds only the title, times, counts and the latest brief's one-line headline; no transcript.
struct MeetingActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var listening: Bool
        var briefs: Int
        /// The latest brief's headline, one line.
        var headline: String?
        /// When the user's name or role was last heard.
        var nameHeardAt: Date?
        var writing: Bool
    }
    var title: String
    var startedAt: Date
}

/// "Brief me" from the Lock Screen or Dynamic Island. Runs inside the app, which is already recording.
struct BriefMeIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Brief me"
    static let description = IntentDescription("Briefs what's being said in the meeting now.")
    /// Set by the app at launch; nil in the widget extension, which never runs the intent itself.
    @MainActor static var action: (() async -> Void)?

    func perform() async throws -> some IntentResult {
        await BriefMeIntent.action?()
        return .result()
    }
}
#endif

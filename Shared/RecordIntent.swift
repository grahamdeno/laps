import AppIntents

/// One press to record (0.22): the Action button, Control Center, the Lock Screen or Shortcuts. It opens Jonas, which starts at once, because
/// the microphone may only be opened by an app the user can see.
struct RecordMeetingIntent: AppIntent {
    static let title: LocalizedStringResource = "Record a meeting"
    static let description = IntentDescription("Opens Jonas and starts recording at once.")
    static let openAppWhenRun: Bool = true

    /// Set by the app once its first screen is up; until then the press waits.
    @MainActor static var action: (() -> Void)?
    @MainActor static var waiting = false

    @MainActor
    func perform() async throws -> some IntentResult {
        if let go = Self.action { go() } else { Self.waiting = true }
        return .result()
    }
}

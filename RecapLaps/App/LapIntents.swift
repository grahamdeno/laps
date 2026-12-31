import AppIntents
import Foundation

/// Takes a lap in the meeting that's running. Works from Siri, Shortcuts, Back Tap and the Action button.
struct LapIntent: AppIntent {
    static let title: LocalizedStringResource = "Take a lap"
    static let description = IntentDescription("Briefs what was said since the last lap in the meeting that's listening.")
    static let openAppWhenRun: Bool = false

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let session = ActiveMeeting.shared.session, session.isListening else {
            return .result(dialog: "No meeting is listening. Start one in Jonas.")
        }
        let ok = await session.lap()
        return .result(dialog: IntentDialog(stringLiteral: ok ? "Lap taken." : "Nothing heard since the last lap."))
    }
}

/// One brief over the last three laps.
struct RebriefIntent: AppIntent {
    static let title: LocalizedStringResource = "Re-brief the last three laps"
    static let description = IntentDescription("One brief that ties the last three laps together.")
    static let openAppWhenRun: Bool = false

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let session = ActiveMeeting.shared.session, session.isListening else {
            return .result(dialog: "No meeting is listening. Start one in Jonas.")
        }
        await session.rebrief(lastN: 3)
        return .result(dialog: "Re-brief on its way.")
    }
}

struct RecapLapsShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: AskJonasIntent(),
                    phrases: ["Ask \(.applicationName)", "Ask \(.applicationName) a question", "Talk to \(.applicationName)"],
                    shortTitle: "Ask",
                    systemImageName: "bubble.left.and.text.bubble.right")
        AppShortcut(intent: NeedsMeIntent(),
                    phrases: ["What needs me in \(.applicationName)", "What do I owe in \(.applicationName)", "My actions in \(.applicationName)"],
                    shortTitle: "What needs me",
                    systemImageName: "checklist")
        AppShortcut(intent: NextMeetingIntent(),
                    phrases: ["Get me ready with \(.applicationName)", "My next meeting in \(.applicationName)", "What's next in \(.applicationName)"],
                    shortTitle: "Next meeting",
                    systemImageName: "calendar")
        AppShortcut(intent: WrapUpDayIntent(),
                    phrases: ["Wrap up my day in \(.applicationName)", "Wrap up my day with \(.applicationName)", "Close my day in \(.applicationName)"],
                    shortTitle: "Wrap up my day",
                    systemImageName: "moon")
        AppShortcut(intent: AddActionIntent(),
                    phrases: ["Add an action to \(.applicationName)", "Add an action in \(.applicationName)", "Tell \(.applicationName) to remember something"],
                    shortTitle: "Add an action",
                    systemImageName: "plus.circle")
        AppShortcut(intent: RecordMeetingIntent(),
                    phrases: ["Record a meeting in \(.applicationName)", "Record with \(.applicationName)"],
                    shortTitle: "Record",
                    systemImageName: "record.circle")
        AppShortcut(intent: LapIntent(),
                    phrases: ["Lap in \(.applicationName)", "Take a lap in \(.applicationName)"],
                    shortTitle: "Lap",
                    systemImageName: "flag.checkered")
        AppShortcut(intent: RebriefIntent(),
                    phrases: ["Re-brief in \(.applicationName)"],
                    shortTitle: "Re-brief",
                    systemImageName: "arrow.counterclockwise")
    }
}

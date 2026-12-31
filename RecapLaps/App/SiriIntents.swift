import AppIntents
import Foundation

// Siri (0.37, asked for 2026-12-28). "Ask Jonas", what needs you, your next meeting, and a new action. Siri hears the words and says the answer; the device has to be
// unlocked, since answers are about the user's work. Only Ask reaches the AI. Nothing Siri starts changes a record except adding an action the user said.

struct AskJonasIntent: AppIntent {
    static let title: LocalizedStringResource = "Ask Jonas"
    static let description = IntentDescription("Asks Jonas about your meetings and projects, and says the answer.")
    static let openAppWhenRun = false
    static var authenticationPolicy: IntentAuthenticationPolicy { .requiresAuthentication }

    @Parameter(title: "Question", requestValueDialog: "What do you want to know?")
    var question: String

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: IntentDialog(stringLiteral: await SiriTalk.answer(question)))
    }
}

struct NeedsMeIntent: AppIntent {
    static let title: LocalizedStringResource = "What needs me"
    static let description = IntentDescription("Says your top three actions. Worked out on the device.")
    static let openAppWhenRun = false
    static var authenticationPolicy: IntentAuthenticationPolicy { .requiresAuthentication }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        await AppStart.run(AppStart.store)
        let store = AppStart.store, r = RankedActions(store: store, mineOnly: true)
        return .result(dialog: IntentDialog(stringLiteral: SiriTalk.top(r.list.compactMap { r.rows[$0] }.map { (text: $0.item.text, due: ActionDue.date(from: $0.item.due, meetingDate: $0.meeting.startedAt)) })))
    }
}

/// Opens Today as it is in the evening: what's left, then the day as a story (0.75).
struct WrapUpDayIntent: AppIntent {
    static let title: LocalizedStringResource = "Wrap up my day"
    static let description = IntentDescription("Opens what still needs you today, then your day as a story.")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        WrapUpDay.set(true)
        UserDefaults.standard.set(Place.today.rawValue, forKey: "place")
        AppStart.store.objectWillChange.send()
        return .result()
    }
}

struct NextMeetingIntent: AppIntent {
    static let title: LocalizedStringResource = "Get ready for my next meeting"
    static let description = IntentDescription("Says what to leave your next meeting with, what to ask, and what's owed. Worked out on the device.")
    static let openAppWhenRun = false
    static var authenticationPolicy: IntentAuthenticationPolicy { .requiresAuthentication }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        await AppStart.run(AppStart.store)
        guard let m = CarLines.next(CalendarReminders.shared.todaysMeetings()) else { return .result(dialog: "You have no more meetings today.") }
        let b = AppStart.store.meetingBrief(m, now: Date())
        return .result(dialog: IntentDialog(stringLiteral: CarLines.intro(m) + " " + b.spoken(b.opening)))
    }
}

struct AddActionIntent: AppIntent {
    static let title: LocalizedStringResource = "Add an action"
    static let description = IntentDescription("Adds an action of your own to Jonas. Say when it's due, if it is.")
    static let openAppWhenRun = false
    static var authenticationPolicy: IntentAuthenticationPolicy { .requiresAuthentication }

    @Parameter(title: "Action", requestValueDialog: "What do you need to do?")
    var action: String

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        await AppStart.run(AppStart.store)
        let t = action.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return .result(dialog: "I didn't catch that, so nothing was added.") }
        let text = t.prefix(1).uppercased() + t.dropFirst(), store = AppStart.store
        let made = store.addOwnAction(text)
        // "Friday" in the words is its date, as it is for one typed in the app.
        let due = ActionDue.date(from: text, meetingDate: Date())
        if due != nil { store.updateAction(meetingID: made.meetingID, actionID: made.actionID, label: "Added an action", offer: false) { $0.due = text } }
        return .result(dialog: IntentDialog(stringLiteral: "Added: \(text)." + (due.map { " Due \(TodayTalk.near($0, Date()))." } ?? "")))
    }
}

@MainActor
enum SiriTalk {
    /// Siri gives up after about half a minute, so the answer is asked for within that; a slower one is kept in Jonas.
    static func answer(_ question: String) async -> String {
        let store = AppStart.store
        await AppStart.run(store)
        guard let client = ClaudeClient.current() else { return "Jonas needs its AI key before it can answer. Add it in Settings." }
        guard !store.keptMeetings.isEmpty else { return "There are no meetings to look in yet." }
        var talk = Discussion()
        let id = UUID()
        talk.turns = [Discussion.Turn(id: id, askedAt: Date(), question: question, scopeWords: DiscussionScope.all.words(store.keptMeetings))]
        store.saveDiscussion(talk)
        func keep(_ change: (inout Discussion.Turn) -> Void) {
            change(&talk.turns[0])
            store.saveDiscussion(talk)
        }
        do {
            let reply = try await withThrowingTaskGroup(of: String?.self) { g in
                g.addTask { @MainActor in try await AppLookup.answer(question: question, earlier: [], scope: .all, store: store, client: client, spoken: true, driving: true) }
                g.addTask { try await Task.sleep(nanoseconds: 24_000_000_000); return nil }
                defer { g.cancelAll() }
                return try await g.next() ?? nil
            }
            guard let reply else {
                keep { $0.error = "Siri ran out of time. Try again here." }
                return "That's taking too long for Siri. The question is in Jonas, where you can ask it again."
            }
            let r = ChatProposal.read(reply, in: store.chatRecords()), p = DiscussionReply.parse(r.text)
            keep { t in
                t.answer = p.answer
                t.changes = r.changes.isEmpty ? nil : r.changes
                t.followUps = p.followUps.isEmpty ? nil : p.followUps
            }
            return SpokenStream.clean(p.answer) + (r.changes.isEmpty ? "" : " It's waiting for your yes in Jonas.")
        } catch {
            let why = ClaudeClient.message(for: error)
            keep { $0.error = why }
            return why
        }
    }

    /// "Three things need you. Send the plan, due Friday. …"
    static func top(_ mine: [(text: String, due: Date?)], now: Date = Date()) -> String {
        guard !mine.isEmpty else { return "Nothing needs you right now." }
        let few = mine.prefix(3)
        let intro = mine.count == 1 ? "One thing needs you." : mine.count <= 3 ? "\(mine.count) things need you." : "\(mine.count) things need you. The first three:"
        return ([intro] + few.map { a in
            let when = a.due.map { d in (ActionDue.bucket(d) == .overdue ? ", was due " : ", due ") + TodayTalk.near(d, now) } ?? ""
            return MeetingBrief.ended(a.text.trimmingCharacters(in: CharacterSet(charactersIn: ". ")) + when)
        }).joined(separator: " ")
    }
}

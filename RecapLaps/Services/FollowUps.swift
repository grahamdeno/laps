import Foundation

/// Follow-ups written before the user asks (0.20): off until they turn it on. Each is one AI call, made when Today opens and never more than
/// their daily number. It's kept as the action's own chat, so it opens, changes and sends the way every draft does. Jonas never sends it.
@MainActor
final class FollowUps: ObservableObject {
    static let shared = FollowUps()

    static var isOn: Bool {
        get { UserDefaults.standard.bool(forKey: "followUpsOn") }
        set { UserDefaults.standard.set(newValue, forKey: "followUpsOn") }
    }
    static var most: Int {
        get { UserDefaults.standard.object(forKey: "followUpsMost") as? Int ?? 3 }
        set { UserDefaults.standard.set(newValue, forKey: "followUpsMost") }
    }
    static var days: Int {
        get { UserDefaults.standard.object(forKey: "quietDays") as? Int ?? 5 }
        set { UserDefaults.standard.set(newValue, forKey: "quietDays") }
    }

    /// The start of every question Jonas asks for the user here, so these drafts can be told from the user's own.
    nonisolated static let marker = "Write a follow-up"

    @Published private(set) var items: [QuietItem] = []
    @Published private(set) var writing = false
    private var running = false
    private var again = false

    /// Looks again, and writes what's missing. On its own task: saving a draft redraws Today, which would stop the next one halfway.
    func refresh(_ store: MeetingStore) {
        guard !running else { again = true; return }
        running = true
        Task {
            repeat {
                again = false
                await writeMissing(store)
            } while again
            running = false
        }
    }

    private func writeMissing(_ store: MeetingStore) async {
        await find(store)
        guard Self.isOn, !Features.paused, !Demo.isOn, ClaudeClient.current() != nil else { return }
        for i in items.filter({ $0.kind == .waiting }).prefix(Self.most) where Self.ready(i, store) == nil {
            guard Self.leftToday > 0 else { break }
            Self.countOne()
            writing = true
            let ok = await write(i, ask: Self.question(i), store: store)
            if ok { store.used(Feature.followups.rawValue, calls: 1) }
            writing = false
            // Offline or busy: try again the next time Today opens.
            if !ok { break }
        }
    }

    func find(_ store: MeetingStore) async {
        let meetings = store.keptMeetings, projects = store.products, people = store.everyone, me = AppSettings.userName, days = Self.days
        var sent: [UUID: Date] = [:]
        for d in store.discussions {
            guard let a = d.actionID, let at = d.turns.compactMap(\.draft).filter({ $0.kind == .email && Handoff.went($0) }).compactMap(\.openedAt).max() else { continue }
            sent[a] = max(sent[a] ?? .distantPast, at)
        }
        let settled = Dictionary(store.learned.settled.map { ($0.key, $0.at) }, uniquingKeysWith: { max($0, $1) })
        let never = store.learned.never, sentAll = sent
        let found = await Task.detached(priority: .userInitiated) {
            Quiet.find(meetings: meetings, projects: projects, sent: sentAll, settled: settled, never: never, people: people, me: me, after: days)
        }.value
        if found != items { items = found }
    }

    /// The draft waiting for the user on something quiet, when there is one that hasn't gone out.
    static func ready(_ i: QuietItem, _ store: MeetingStore) -> (discussion: Discussion, turn: Discussion.Turn, draft: MailDraft)? {
        guard let a = i.actionID else { return nil }
        for d in store.discussions where d.actionID == a {
            if let t = d.turns.last(where: { $0.draft?.kind == .email }), let m = t.draft, !Handoff.went(m), t.askedAt > i.since { return (d, t, m) }
        }
        return nil
    }

    static func question(_ i: QuietItem) -> String {
        let when = i.since.formatted(.dateTime.month(.abbreviated).day())
        return "\(marker) email to \(TeamName.short(i.who)). " + (i.followedUp ? "I already followed up on \(when) and heard nothing, so keep it short and kind. " : "It hasn't come up in a meeting since \(when). ")
            + "Ask how it's going and whether anything is in the way. Write the draft now, and ask me nothing first."
    }

    /// Writes a draft, or writes the waiting one again the way the user asked. False when it couldn't.
    func write(_ i: QuietItem, ask: String, store: MeetingStore) async -> Bool {
        guard let aid = i.actionID, let mid = i.meetingID, let meeting = store.meeting(mid), let action = meeting.actions?.first(where: { $0.id == aid }),
              let client = ClaudeClient.current() else { return false }
        var d = store.discussions.first { $0.actionID == aid } ?? Discussion(scope: .meeting(mid))
        d.actionID = aid
        let request = ActionChatPrompt.request(action: action, meeting: meeting, question: ask, earlier: d.turns, glossary: store.glossary, people: store.people,
                                               readerName: AppSettings.userName,
                                               standing: store.standingText(about: action.text, projects: action.projects(in: meeting), action: aid, area: action.area) + store.learned.styleText("draft"))
        guard let reply = try? await client.send(request) else { return false }
        let p = ActionChatReply.parse(ChatProposal.read(reply, in: store.chatRecords(this: aid, addTo: mid)).text)
        guard var draft = p.draft, draft.kind == .email else { return false }
        draft.to = draft.to.map { MeetingFocus.matchPerson($0, people: store.people)?.name ?? $0 }
        // Done or dismissed while it was being written.
        guard let still = store.meeting(mid)?.actions?.first(where: { $0.id == aid }), !still.done, !still.isDismissed else { return true }
        var t = Discussion.Turn(id: UUID(), askedAt: Date(), question: ask, scopeWords: "Action from \(meeting.title)")
        t.answer = p.answer
        t.draft = draft
        d.turns.append(t)
        store.saveDiscussion(d)
        return true
    }

    // MARK: How many today, on this device

    private static let countKey = "followUpsToday"
    static var leftToday: Int {
        let c = UserDefaults.standard.dictionary(forKey: countKey) ?? [:]
        return most - (c["day"] as? String == TodayLog.day() ? c["n"] as? Int ?? 0 : 0)
    }
    private static func countOne() { UserDefaults.standard.set(["day": TodayLog.day(), "n": most - leftToday + 1] as [String: Any], forKey: countKey) }
}

extension LearnedBook {
    /// People the user never wants to follow up with.
    var never: [String] { settled.filter { $0.key.hasPrefix("never:") }.map { String($0.key.dropFirst(6)) }.sorted() }
}

extension MeetingStore {
    /// Answered, or fine as it is: the count of quiet days starts again.
    func notQuiet(_ i: QuietItem, label: String) {
        let was = learned.settled.first { $0.key == i.settleKey }
        changeLearned { $0.settle(i.settleKey) }
        TubeDrums.play(.right)
        UndoCenter.shared.record(label) { [weak self] in
            self?.changeLearned { b in
                b.settled.removeAll { $0.key == i.settleKey }
                if let was { b.settled.append(was) }
            }
        }
    }

    func neverFollowUp(_ name: String, _ on: Bool) {
        func set(_ on: Bool) {
            changeLearned { b in
                b.settled.removeAll { $0.key.hasPrefix("never:") && KnowHow.plain(String($0.key.dropFirst(6))) == KnowHow.plain(name) }
                if on { b.settle("never:" + name) }
            }
        }
        set(on)
        UndoCenter.shared.record(on ? "Never follow up with \(name)" : "Follow up with \(name) again") { set(!on) }
    }

    /// What Mail said about a follow-up; kept with the draft. True when it went out.
    @discardableResult
    func recordFollowUp(_ discussion: UUID, _ turn: UUID, outcome: String) -> Bool {
        guard var d = discussions.first(where: { $0.id == discussion }), let i = d.turns.firstIndex(where: { $0.id == turn }), d.turns[i].draft != nil else { return false }
        d.turns[i].draft?.openedAt = Date()
        d.turns[i].draft?.outcome = outcome
        saveDiscussion(d)
        return d.turns[i].draft.map(Handoff.went) == true
    }

    /// Changes whenever something quiet could have changed, cheaply.
    var quietStamp: String {
        "\(meetings.count)|\(Int(learned.updatedAt.timeIntervalSince1970))|\(discussions.first.map { "\($0.id)\($0.turns.count)\(Int($0.updatedAt.timeIntervalSince1970))" } ?? "")|\(UndoCenter.shared.recent.first?.id.uuidString ?? "")|\(FollowUps.days)\(FollowUps.isOn)"
    }
}

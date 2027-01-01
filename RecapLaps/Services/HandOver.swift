import Foundation

/// What was just given, so Today can say it's with the user before it goes on (0.76).
@MainActor
final class HandNow: ObservableObject {
    static let shared = HandNow()
    /// Shown on Today until "What's next?".
    @Published var latest: UUID?
    /// Said to be done, and the action it was for is still open: is that finished too?
    @Published var finishing: UUID?
}

@MainActor
extension MeetingStore {
    /// With the user, newest first. One they'll do another day comes last.
    func handedOpen(_ now: Date = Date()) -> [Handed] {
        work.handed.filter { h in h.isOpen && (h.project.isEmpty || follow.level(project(named: h.project)?.name ?? h.project) != .nothing) }
            .sorted { $0.waits(now) != $1.waits(now) ? $1.waits(now) : $0.at > $1.at }
    }
    /// Seen to be done by a meeting, something given or a Jira export, in the last day. What the user said themself isn't news.
    func handedSeen(_ now: Date = Date(), by meeting: UUID? = nil) -> [Handed] {
        work.handed.filter { h in h.state == "did" && h.how != Self.saidSo && now.timeIntervalSince(h.doneAt ?? .distantPast) < 24 * 3600 && (meeting == nil || h.heardIn == meeting) }.sorted { ($0.doneAt ?? .distantPast) > ($1.doneAt ?? .distantPast) }
    }
    static let saidSo = "You said so"

    /// The matter, or the action behind it, is out with the user: Today doesn't ask for it again until the day they said.
    func isHanded(_ m: Matter, now: Date = Date()) -> Bool {
        work.handed.contains { h in h.isOpen && (h.after.map { $0 > now } ?? true) && (h.matter == m.id || h.action != nil && h.action?.uuidString == m.lead?.id) }
    }
    func isHanded(action: UUID, now: Date = Date()) -> Bool { work.handed.contains { $0.isOpen && $0.action == action && ($0.after.map { $0 > now } ?? true) } }

    /// Taken to do outside the app. The same thing given again takes the older one's place. One Undo.
    func handOver(_ new: Handed) {
        var h = new
        if h.action == nil, let m = h.matter.flatMap({ id in dayRun?.matters.first { $0.id == id } }) {
            if let r = m.lead, r.kind == "action", ownAction(m) != nil { h.action = UUID(uuidString: r.id); h.meeting = r.meeting }
            if h.project.isEmpty { h.project = m.project }
        }
        if let a = h.action, let (_, m) = openAction(a) { h.meeting = m.id }
        // Already called that: seeing the title in Jira again would prove nothing.
        if let j = h.jira, j != "*", let i = jira.item(j), MeetingLibrary.key(i.summary) == MeetingLibrary.key(Handed.bare(h.title)) { h.jira = nil }
        let old = work.handed.filter { h.replaces($0) }.map(\.id), was = work.handed.filter { old.contains($0.id) }
        changeWork { b in b.handed.removeAll { old.contains($0.id) }; b.handed.append(h) }
        UndoCenter.shared.record("With you: \(h.title)") { [weak self] in
            self?.changeWork { b in b.handed.removeAll { $0.id == h.id }; b.handed += was }
            if HandNow.shared.latest == h.id { HandNow.shared.latest = nil }
        }
        HandNow.shared.latest = h.id
    }

    private func setHanded(_ id: UUID, _ label: String, _ change: (inout Handed) -> Void) {
        guard let was = work.handed.first(where: { $0.id == id }) else { return }
        changeWork { b in
            guard let i = b.handed.firstIndex(where: { $0.id == id }) else { return }
            change(&b.handed[i])
            b.handed[i].changedAt = Date()
        }
        UndoCenter.shared.record(label) { [weak self] in
            self?.changeWork { b in if let i = b.handed.firstIndex(where: { $0.id == id }) { b.handed[i] = was; b.handed[i].changedAt = Date() } }
        }
    }

    /// The user did it. What it was for may not be finished: that's asked, never assumed.
    func handedDid(_ h: Handed) {
        setHanded(h.id, "You did it: \(h.title)") { $0.state = "did"; $0.doneAt = Date(); $0.how = Self.saidSo }
        if HandNow.shared.latest == h.id { HandNow.shared.latest = nil }
        if let a = h.action, let (x, _) = openAction(a), x.mine == true { HandNow.shared.finishing = a }
    }
    func handedTomorrow(_ h: Handed, now: Date = Date()) {
        setHanded(h.id, "Tomorrow: \(h.title)") { $0.after = Self.nextMorning(now) }
        if HandNow.shared.latest == h.id { HandNow.shared.latest = nil }
    }
    /// Why it wasn't done. It comes back the next working day, and the words go with everything Jonas works out about it.
    func handedWhy(_ h: Handed, _ why: String, now: Date = Date()) {
        let w = String(why.trimmingCharacters(in: .whitespacesAndNewlines).prefix(600))
        setHanded(h.id, "Kept why: \(h.title)") { $0.why = w; $0.after = Self.nextMorning(now) }
    }
    func handedDrop(_ h: Handed) {
        setHanded(h.id, "Dropped: \(h.title)") { $0.state = "dropped"; $0.doneAt = Date() }
        if HandNow.shared.latest == h.id { HandNow.shared.latest = nil }
    }
    /// Jonas saw it wrong.
    func handedBack(_ h: Handed) { setHanded(h.id, "Back with you: \(h.title)") { $0.state = ""; $0.doneAt = nil; $0.how = nil; $0.quote = nil; $0.heardIn = nil } }

    private static func nextMorning(_ now: Date) -> Date { BackPlan.workday(now, 1, .current).addingTimeInterval(4 * 3600) }

    // MARK: Listening

    /// What a meeting, or something given, is listened to for.
    func handedToHear(_ m: Meeting) -> [Handed] { Array(handedOpen().filter { $0.at < (m.endedAt ?? m.startedAt).addingTimeInterval(12 * 3600) && ($0.at < (m.endedAt ?? m.startedAt) || m.given != nil) }.prefix(6)) }

    /// Said there to have happened, with the words to show for it. The user's own list is ticked; the action it was for is only asked about.
    func handedHeard(_ found: [(handed: Handed, answer: HeardAnswer)], in m: Meeting) {
        guard !found.isEmpty else { return }
        changeWork { b in
            for (h, a) in found {
                guard let i = b.handed.firstIndex(where: { $0.id == h.id && $0.isOpen }) else { continue }
                b.handed[i].state = "did"; b.handed[i].doneAt = Date(); b.handed[i].changedAt = Date()
                b.handed[i].how = (m.given == nil ? "Heard in " : "In what you gave me, ") + m.title
                b.handed[i].quote = a.quote; b.handed[i].heardIn = m.id
                if let id = h.action, let (x, _) = openAction(id), x.mine == true, !b.answers.contains(where: { $0.action == id && $0.state.isEmpty }) {
                    b.answers.append(HeardAnswer(meetingID: m.id, meetingTitle: m.title, question: "Is this finished: \(x.text)", project: h.project, answered: true, answer: a.answer, quote: a.quote, action: id))
                }
            }
        }
    }

    /// What a new export shows by itself.
    func handedInJira() {
        guard workReady, let at = jira.importedAt else { return }
        let hits = Set(work.handed.filter { Handed.inJira($0, jira) }.map(\.id))
        guard !hits.isEmpty else { return }
        changeWork { b in
            for i in b.handed.indices where hits.contains(b.handed[i].id) {
                b.handed[i].state = "did"; b.handed[i].doneAt = Date(); b.handed[i].changedAt = Date()
                b.handed[i].how = "In your Jira export from \(at.formatted(.dateTime.month(.abbreviated).day()))"
            }
        }
    }

    /// For the AI: what's out with the user, and why something wasn't done. With ids where it may propose a change.
    func handedText(ids: Bool, now: Date = Date()) -> String {
        let open = handedOpen(now), done = work.handed.filter { $0.state == "did" && now.timeIntervalSince($0.doneAt ?? .distantPast) < 3 * 86_400 }
        guard !open.isEmpty || !done.isEmpty else { return "" }
        var t = "\nIN THE READER'S HANDS, things already given to them to do outside the app. Never tell them to do one again or write it again unless they ask:\n"
        for h in open.prefix(12) {
            t += "- " + (ids ? "(id: \(h.id.uuidString)) " : "") + "\(h.title), given \(TodayTalk.near(h.at, now))"
            if let w = h.why { t += ". Not done because: \(w)" }
            if let a = h.after, a > now { t += ". They'll do it \(TodayTalk.near(a, now))" }
            t += "\n"
            // Only what the user said needs changing comes with its words.
            if ids, h.why != nil, !h.words.isEmpty { t += "  What was written for it: \(h.words.prefix(3000))\n" }
        }
        for h in done.suffix(8) { t += "- Done: \(h.title). \(h.how ?? "")\n" }
        return t
    }
}

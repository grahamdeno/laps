import Foundation

/// What a job needs before it starts.
struct JobAsk: Equatable {
    var kind: JobKind
    var project: String?
    /// The user's own words, or a meeting's purpose.
    var words = ""
    /// "3 months", the readers of an update, or how far back a retrospective looks.
    var detail = ""
    var minutes = 30
    var people: [String] = []
    /// How many meetings, newest first, for themes.
    var count = 8
    var days = 14
}

/// Runs jobs one at a time in the background of the app: leaving the page doesn't stop one, closing the app does.
@MainActor
final class Jobs: ObservableObject {
    static let shared = Jobs()
    struct Working: Identifiable, Equatable {
        enum State: Equatable { case waiting, reading, writing, checking, failed(String) }
        let id: UUID
        let title: String
        let ask: JobAsk
        var state: State
    }
    @Published private(set) var working: [Working] = []
    private var busy = false

    static func title(_ a: JobAsk) -> String {
        switch a.kind {
        case .own: return String(a.words.prefix(80))
        case .premortem: return "Pre-mortem for \(a.project ?? "")"
        case .agenda: return "Agenda: \(a.words.prefix(60))"
        case .themes: return "What keeps coming up"
        case .audiences: return "\(a.project ?? "") for \(a.detail.lowercased())"
        case .retro: return "Retrospective for \(a.project ?? "")"
        }
    }

    @discardableResult
    func start(_ ask: JobAsk, store: MeetingStore) -> UUID {
        let w = Working(id: UUID(), title: Self.title(ask), ask: ask, state: .waiting)
        working.append(w)
        Task { await run(store) }
        return w.id
    }

    func again(_ id: UUID, store: MeetingStore) {
        set(id, .waiting)
        Task { await run(store) }
    }
    func drop(_ id: UUID) { working.removeAll { $0.id == id } }

    private func set(_ id: UUID, _ s: Working.State) { if let i = working.firstIndex(where: { $0.id == id }) { working[i].state = s } }

    private func run(_ store: MeetingStore) async {
        guard !busy else { return }
        busy = true
        let going = KeepGoing("Making what you asked for", "Jonas is working on it"), had = working.count
        defer { busy = false; going.end(working.count < had ? "What you asked for is ready" : nil) }
        while let w = working.first(where: { $0.state == .waiting }) {
            do {
                let made = try await make(w, store)
                // Taken off the list while it was being written: it isn't kept.
                guard working.contains(where: { $0.id == w.id }) else { continue }
                store.changeWork { $0.runs.append(made) }
                drop(w.id)
            } catch let e as Told { set(w.id, .failed(e.words)) } catch { set(w.id, .failed(ClaudeClient.message(for: error))) }
        }
    }

    private struct Told: Error { let words: String }

    private func make(_ w: Working, _ store: MeetingStore) async throws -> JobRun {
        let a = w.ask
        set(w.id, .reading)
        guard let client = ClaudeClient.current(deep: true) else { throw ClaudeError.noKey }
        var run = JobRun(id: w.id, kind: a.kind, title: w.title, project: a.project)
        if a.kind == .own {
            set(w.id, .writing)
            let q = "Do this piece of work for me and give me the finished piece, ready to use, not a plan of how you'd do it. Look up everything it needs first. Say what you couldn't find. Don't propose changes to my records.\n\nTHE WORK: \(a.words)"
            let reply = try await AppLookup.answer(question: q, earlier: [], scope: .all, store: store, client: client)
            store.used(a.kind.key, calls: 1)
            let p = DiscussionReply.parse(ChatProposal.read(reply, in: store.chatRecords(addTo: nil)).text)
            run.lead = p.answer
            if let act = p.action { run.parts = [JobPart(title: "A next step", text: act, next: .init(label: "Add it", action: act, owner: nil))] }
            return run
        }
        var text = "", lines: [String: UUID] = [:], met: [String: UUID] = [:]
        if let name = a.project, !name.isEmpty {
            guard let m = store.makePage(name) else { throw Told(words: "There's no page for \(name) yet.") }
            text += "THE PROJECT'S PAGE:\n" + m.text
            lines = m.handles
        }
        let past: [Meeting]
        switch a.kind {
        case .themes: past = Array(store.keptMeetings.filter { $0.summary != nil }.sorted { $0.startedAt > $1.startedAt }.prefix(a.count))
        case .retro: past = Array(store.projectMeetings(a.project ?? "").filter { $0.summary != nil && $0.startedAt > Date().addingTimeInterval(-Double(a.days) * 86_400) }.prefix(12))
        case .agenda: past = Array(store.projectMeetings(a.project ?? "").filter { $0.summary != nil }.prefix(3))
        default: past = []
        }
        if a.kind == .themes, past.count < 2 { throw Told(words: "It needs at least 2 meetings with a summary.") }
        if a.kind == .retro, past.isEmpty { throw Told(words: "No meetings about \(a.project ?? "it") in that time. Try a longer one.") }
        if !past.isEmpty {
            let r = JobPrompt.meetings(past)
            text += "\nMEETINGS:\n" + r.text
            met = r.handles
            run.read = past.count
        }
        var ask = "Do it now."
        if a.kind == .agenda {
            let people = a.people.map { TeamName.short($0) }
            let owed = store.keptMeetings.flatMap { m in (m.actions ?? []).filter { x in !x.done && !x.isDismissed && a.people.contains { MeetingBrief.first($0).lowercased() == MeetingBrief.first(x.owner ?? "").lowercased() } }.map { "\(TeamName.owner($0.owner ?? "")): \($0.text)" } }.prefix(20)
            ask = "THE MEETING: \(a.words)\nLENGTH: \(a.minutes) minutes\nCOMING: \(people.isEmpty ? "not known" : people.joined(separator: ", "))\n" + (owed.isEmpty ? "" : "THEY OWE:\n- " + owed.joined(separator: "\n- ") + "\n") + "\nWrite the agenda."
        }
        set(w.id, .writing)
        let standing = store.standingText(about: a.words + " " + (a.project ?? ""), projects: a.project.map { [$0] } ?? []) + store.learned.styleText("job")
        let reply = try await client.send(BriefRequest(instructions: JobPrompt.instructions(a.kind, detail: a.detail), background: standing, meetingSoFar: text.isEmpty ? "No records." : text, ask: ask, maxTokens: 4000, mustBeComplete: true))
        store.used(a.kind.key, calls: 1)
        set(w.id, .checking)
        let r = JobPrompt.read(reply, kind: a.kind, lines: lines, meetings: met)
        guard !r.parts.isEmpty else { throw Told(words: a.kind == .themes ? "Nothing came up in more than one of those meetings." : "Nothing in your records was firm enough to use. Try again after another meeting.") }
        run.lead = r.lead
        run.parts = r.parts
        return run
    }
}

// MARK: Switches, uses, and what's done without asking

extension MeetingStore {
    func used(_ key: String, calls: Int = 0, count: Int = 1) {
        guard !Demo.isOn else { return }
        changeWork { $0.used(key, calls: calls, count: count, device: Self.deviceName) }
    }

    func isOn(_ f: Feature) -> Bool {
        switch f {
        case .followups: return FollowUps.isOn
        case .drums: return TubeDrums.feelOn
        case .alone: return work.isOn("feature:" + f.rawValue, usually: f.usually)
        // Tried since 0.18 and kept: no switch from 0.31 (approved 2026-12-27).
        default: return true
        }
    }
    func isOn(_ k: JobKind) -> Bool { isOn(.jobs) && work.isOn(k.key) }
    func isOn(_ r: Did.Rule) -> Bool { !work.paused && (r == .calendar || r == .repeats || r == .placed || isOn(.alone)) && work.isOn(r.key, usually: r.usually) }

    func setFeature(_ f: Feature, _ on: Bool) {
        guard isOn(f) != on else { return }
        func put(_ v: Bool, back: Bool) {
            switch f {
            case .followups: FollowUps.isOn = v
            case .drums: TubeDrums.feelOn = v
            default: break
            }
            // Turned on again, its two weeks start over.
            changeWork { b in b.set("feature:" + f.rawValue, v); if v, !back { b.set("since:" + f.rawValue, true); b.marks.removeAll { $0.key == "keep:" + f.rawValue } } }
        }
        put(on, back: false)
        UndoCenter.shared.record("\(f.title): \(on ? "on" : "off")") { put(!on, back: true) }
    }

    func setSwitch(_ key: String, _ on: Bool, label: String) {
        let was = work.mark(key)
        changeWork { $0.set(key, on) }
        UndoCenter.shared.record(label) { [weak self] in self?.changeWork { b in b.marks.removeAll { $0.key == key }; if let was { b.marks.append(was) } else { b.set(key, !on) } } }
    }

    func turnAllOff() { UndoCenter.shared.together("Every new feature is off") { for f in Feature.allCases where isOn(f) { setFeature(f, false) } } }

    /// When each feature was first here, so "Keep it?" waits two weeks.
    func noteFeatures(now: Date = Date()) {
        guard workReady else { return }
        let new = Feature.allCases.filter { work.mark("since:" + $0.rawValue) == nil && isOn($0) }
        if !new.isEmpty { changeWork { b in for f in new { b.set("since:" + f.rawValue, true, now: now) } } }
    }

    /// Uses and ratings in words, for the page and for "Keep it?".
    func featureLine(_ f: Feature) -> String {
        let t = work.total(f.keys)
        switch f {
        case .followups:
            let w = followUpCounts
            return w.written == 0 ? "None written yet" : "Wrote \(w.written). You sent \(w.sent)"
        case .alone:
            let n = work.did.count, u = work.did.filter { $0.undoneAt != nil }.count
            return n == 0 ? "Nothing yet" : "Did \(n) \(n == 1 ? "thing" : "things")" + (u == 0 ? "" : ". You undid \(u)")
        case .drums: return ""
        default: return Self.usedWords(t.n) + ratings(f == .jobs ? ["job"] : f == .make ? ["slides", "story"] : [])
        }
    }
    func jobLine(_ k: JobKind) -> String {
        let ids = Set(work.runs.filter { $0.kind == k }.map(\.id.uuidString))
        return Self.usedWords(work.total([k.key]).n) + ratings(["job"], among: ids)
    }
    static func usedWords(_ n: Int) -> String { n == 0 ? "Not used yet" : n == 1 ? "Used once" : "Used \(n) times" }
    private func ratings(_ kinds: [String], among: Set<String>? = nil) -> String {
        let t = learned.thumbs.filter { kinds.contains($0.kind) && (among?.contains($0.target) ?? true) }
        let up = t.filter(\.up).count, off = t.count - up
        let words = [up > 0 ? "\(up) great" : nil, off > 0 ? "\(off) off" : nil].compactMap { $0 }
        return words.isEmpty ? "" : ". " + words.joined(separator: ", ")
    }
    var followUpCounts: (written: Int, sent: Int) {
        let t = discussions.flatMap(\.turns).filter { $0.question.hasPrefix(FollowUps.marker) && $0.draft != nil }
        return (t.count, t.filter { $0.draft.map(Handoff.went) == true }.count)
    }
    /// What the user said was off, newest first.
    func saidOff(_ f: Feature) -> [Thumb] {
        let kinds: [String] = f == .jobs ? ["job"] : f == .make ? ["slides", "story"] : f == .followups ? ["draft"] : []
        return Array(learned.thumbs.filter { !$0.up && kinds.contains($0.kind) && (!$0.reasons.isEmpty || $0.note != nil) }.sorted { $0.at > $1.at }.prefix(3))
    }
    var featureToAsk: Feature? { Feature.toAsk(work, isOn: { self.isOn($0) }, uses: { f in f == .followups ? self.followUpCounts.written : f == .alone ? self.work.did.count : self.work.total(f.keys).n }) }
    func keepFeature(_ f: Feature, later: Bool = false) { changeWork { $0.set("keep:" + f.rawValue, true, until: later ? Date().addingTimeInterval(7 * 86_400) : nil) } }

    func deleteRun(_ id: UUID) {
        guard let was = work.runs.first(where: { $0.id == id }) else { return }
        changeWork { $0.runs.removeAll { $0.id == id } }
        UndoCenter.shared.record("Deleted \(was.title)") { [weak self] in self?.changeWork { b in if !b.runs.contains(where: { $0.id == id }) { b.runs.append(was) } } }
    }
    /// How many things a feature made, and taking them all away with one Undo.
    func madeCount(_ f: Feature) -> Int { f == .jobs ? work.runs.count : f == .make ? made.decks.count + made.stories.count + made.practices.count : 0 }
    func deleteMade(_ f: Feature) {
        if f == .jobs {
            let was = work.runs
            changeWork { $0.runs = [] }
            UndoCenter.shared.record("Deleted what jobs made") { [weak self] in self?.changeWork { b in b.runs += was.filter { r in !b.runs.contains { $0.id == r.id } } } }
        } else if f == .make {
            let was = made
            changeMade { $0.decks = []; $0.stories = []; $0.practices = [] }
            UndoCenter.shared.record("Deleted slides, stories and practice") { [weak self] in
                self?.changeMade { b in
                    b.decks += was.decks.filter { d in !b.decks.contains { $0.id == d.id } }
                    b.stories += was.stories.filter { d in !b.stories.contains { $0.id == d.id } }
                    b.practices += was.practices.filter { d in !b.practices.contains { $0.id == d.id } }
                }
            }
        }
    }

    func setAdded(_ run: UUID, _ part: UUID, _ on: Bool) {
        changeWork { b in
            guard let i = b.runs.firstIndex(where: { $0.id == run }), let j = b.runs[i].parts.firstIndex(where: { $0.id == part }) else { return }
            b.runs[i].parts[j].added = on ? true : nil
            b.runs[i].changedAt = Date()
        }
    }

    /// A risk the user adds from a job: theirs, so it's firm.
    func addRisk(_ text: String, to project: String, meetings ids: [UUID]) {
        guard let p = self.project(named: project), !p.items.contains(where: { $0.kind == .risk && !$0.closed && KnowHow.plain($0.text) == KnowHow.plain(text) }) else { return }
        let from = ids.compactMap { meeting($0) }.map { ProjectStatus.Source(meetingID: $0.id, meetingTitle: $0.title, date: $0.startedAt, heard: nil) }
        editProject(project, label: "Added a risk to \(p.name)") { $0.items.append(.init(id: UUID(), kind: .risk, text: text, heardCount: 1, confirmed: true, closed: false, sources: from, updatedAt: Date())) }
    }

    // MARK: Without asking

    /// Does what the user allowed, after a meeting and when Today opens. One Undo for all of it, and a list that keeps.
    func doAlone() {
        guard !Demo.isOn, projectsReady, workReady, !work.paused else { return }
        let found = Alone.find(projects, meetings: keptMeetings, isOn: { self.isOn($0) }, already: work.did)
        guard !found.isEmpty else { return }
        UndoCenter.shared.together(found.count == 1 ? "Done without asking: \(found[0].did.title)" : "Did \(found.count) things without asking") {
            for f in found {
                let d = f.did
                if let name = d.project, d.itemID != nil, let p = project(named: name) { changeProject("Confirmed", from: p, to: Alone.confirm(d, on: p)) }
                else if let m = d.meetingID, let a = d.actionID { updateAction(meetingID: m, actionID: a, label: "Joined with a newer one") { $0.dismissed = "duplicate" } }
                logDid(d)
            }
        }
    }

    func logDid(_ d: Did) {
        changeWork { $0.did.append(d) }
        UndoCenter.shared.record(d.title) { [weak self] in self?.changeWork { b in if let i = b.did.firstIndex(where: { $0.id == d.id }) { b.did[i].undoneAt = Date() } } }
    }

    /// From the list, any time later.
    func undoDid(_ d: Did) {
        guard d.undoneAt == nil else { return }
        if d.rule == .placed, let n = d.person, let t = d.team { unplace(n, t) }
        if let name = d.project, d.itemID != nil, let p = project(named: name) { saveProject(Alone.undo(d, on: p)) }
        else if let m = d.meetingID, let a = d.actionID, var mt = meeting(m), let i = mt.actions?.firstIndex(where: { $0.id == a }) {
            if d.rule == .calendar { mt.actions?[i].done = false; DoneLog.set(a, false) } else if mt.actions?[i].dismissed == "duplicate" { mt.actions?[i].dismissed = nil }
            save(mt)
        }
        changeWork { b in if let i = b.did.firstIndex(where: { $0.id == d.id }) { b.did[i].undoneAt = Date() } }
        Platform.announce("Undone: \(d.title)")
    }
    func undoAllDid() { for d in work.did.sorted(by: { $0.at > $1.at }) { undoDid(d) } }
}

import Foundation

/// Writes the day's story in the evening (0.75), once, and again when a meeting ended since. One AI call each time. It changes nothing but the story.
@MainActor
final class StoryWriter: ObservableObject {
    static let shared = StoryWriter()
    @Published private(set) var writing = false
    @Published private(set) var problem: String?
    private static let key = "storyTries"
    private static var tries: Int {
        get { let t = UserDefaults.standard.string(forKey: key)?.split(separator: "|") ?? []; return t.first.map(String.init) == TodayLog.day() ? Int(t.last ?? "0") ?? 0 : 0 }
        set { UserDefaults.standard.set("\(TodayLog.day())|\(newValue)", forKey: key) }
    }

    func writeIfDue(_ store: MeetingStore, now: Date = Date()) async {
        guard !Demo.isOn, !Features.paused, store.workReady, store.dayMoment(now) == .evening, Self.tries < 4, store.storyIsDue(now) else { return }
        await UsageNow.$byItself.withValue(true) { await write(store, now: now) }
    }

    func write(_ store: MeetingStore, now: Date = Date()) async {
        guard !writing, !Demo.isOn else { return }
        guard let client = ClaudeClient.current(deep: true) else { problem = ClaudeError.noKey.userMessage; return }
        let facts = store.storyFacts(now)
        guard !facts.sources.isEmpty else { return }
        writing = true
        problem = nil
        defer { writing = false }
        Self.tries += 1
        let request = BriefRequest(instructions: StoryPrompt.rules, background: store.dayBackground, meetingSoFar: facts.text, ask: "Tell the day.", maxTokens: 5000, mustBeComplete: true)
        do {
            let reply = try await client.send(request, onText: { _ in })
            store.used("day", calls: 1)
            guard var s = StoryPrompt.read(reply, facts: facts, day: MeetingStore.storyDay(now), now: now) else { problem = "The story didn\u{2019}t come back right. Try again."; return }
            // What the user put right today stands.
            if let was = store.story(now), was.changedAt > was.madeAt { s = s.keeping(was) }
            store.changeWork { b in b.stories.removeAll { $0.id == s.id }; b.stories.append(s) }
            Platform.announce("Your day is written up")
        } catch { problem = ClaudeClient.message(for: error) }
    }
}

@MainActor
extension MeetingStore {
    /// Before four in the morning it's still the evening before.
    nonisolated static func storyDay(_ now: Date) -> String { TodayLog.day(now.addingTimeInterval(-4 * 3600)) }
    func story(_ now: Date = Date()) -> DayStory? { work.stories.first { $0.id == Self.storyDay(now) } }

    func storyMeetings(_ now: Date) -> [Meeting] {
        let from = Calendar.current.startOfDay(for: now.addingTimeInterval(-4 * 3600))
        return keptMeetings.filter { $0.startedAt >= from && $0.startedAt <= now && $0.summary != nil && isFollowed($0) }.sorted { $0.startedAt < $1.startedAt }
    }

    /// None yet today, or a meeting was written up since.
    func storyIsDue(_ now: Date) -> Bool {
        let read = Set(story(now)?.meetings ?? []), today = storyMeetings(now)
        if story(now) == nil { return !today.isEmpty || !TodayLog.shared.shown(now).isEmpty }
        return today.contains { !read.contains($0.id) }
    }

    func correctStory(_ line: UUID, _ words: String, now: Date = Date()) {
        guard let was = story(now) else { return }
        changeWork { b in if let i = b.stories.firstIndex(where: { $0.id == was.id }) { b.stories[i].correct(line, words) } }
        UndoCenter.shared.record("Put the story right") { [weak self] in
            self?.changeWork { b in if let i = b.stories.firstIndex(where: { $0.id == was.id }) { var back = was; back.changedAt = Date(); b.stories[i] = back } }
        }
    }

    /// Today, a line at a time, each with a handle and where it came from. Nothing else may be in the story.
    func storyFacts(_ now: Date = Date()) -> StoryFacts {
        var f = StoryFacts()
        let from = Calendar.current.startOfDay(for: now.addingTimeInterval(-4 * 3600)), today = storyMeetings(now)
        func who(_ s: String?) -> String { (s ?? "").isEmpty ? "Nobody" : TeamName.owner(s ?? "") }
        func add(_ said: String, _ from: String, _ m: UUID? = nil) { f.add(shortNames(said), from: from, meeting: m) }
        f.meetings = today.map(\.id)

        f.text += "THE PROJECTS, IN ORDER:\n"
        for p in followedPages.prefix(10) {
            f.text += "\nPROJECT: \(p.name). \(p.level.words).\n"
            for r in MilestoneOrder.rows(p.open(.milestone).filter { $0.outOfPlan != true && follows($0, on: p) }).prefix(5) {
                add("Date: \(r.item.text)" + (r.due.map { ", \($0.formatted(.dateTime.month(.wide).day()))" } ?? ", no date") + (r.item.isFirm ? "" : ". Heard once") + ". \(who(r.item.holder)) has it", "\(p.name)\u{2019}s page")
            }
            for r in p.open(.risk).filter({ $0.outOfPlan != true && $0.column != .resolved && follows($0, on: p) }).prefix(4) { add("Risk: \(r.text). \(who(r.holder)) has it", "\(p.name)\u{2019}s page") }
            for g in p.openGaps.prefix(4) { add("Not answered: \(g)", "\(p.name)\u{2019}s page") }
            for w in p.needs where w.state == .yes {
                guard let a = p.items.first(where: { "item:" + $0.id.uuidString == w.from }), let b = p.items.first(where: { "item:" + $0.id.uuidString == w.to }) else { continue }
                add(w.words(from: ProjectLine.title(a.text), to: ProjectLine.title(b.text)), "\(p.name)\u{2019}s page")
            }
        }

        for m in today.suffix(12) {
            f.text += "\nTODAY, \(m.title), \(m.startedAt.clock)\(MeetingLibrary.projects(of: m).isEmpty ? "" : " (\(MeetingLibrary.projects(of: m).joined(separator: ", ")))"):\n"
            for l in (m.summary ?? "").components(separatedBy: "\n").map({ $0.trimmingCharacters(in: CharacterSet(charactersIn: "-*\u{2022}# ")) }).filter({ $0.count > 20 }).prefix(12) { add(String(l.prefix(500)), m.title, m.id) }
            for d in m.standingDecisions.prefix(6) { add("Decided: \(d)", m.title, m.id) }
            for a in (m.actions ?? []).filter({ !$0.isDismissed && !$0.isMaybe }).prefix(20) {
                add("\(a.done ? "Done" : "To do"), \(a.mine == true ? "the reader" : who(a.owner)): \(a.text)" + (a.due.map { ", due \($0)" } ?? ""), m.title, m.id)
            }
            for q in (m.record?.openQuestions ?? []).prefix(5) { add("Left open: \(q)", m.title, m.id) }
        }

        f.text += "\nWHAT THE READER DID TODAY:\n"
        let done = DoneLog.since(from)
        for m in keptMeetings { for a in m.actions ?? [] where a.done && done.contains(a.id) { add("Finished by \(a.mine == true ? "the reader" : who(a.owner)): \(a.text)" + (a.projects(in: m).first.map { " (\($0))" } ?? ""), "You marked it done", m.id) } }
        for l in TodayLog.shared.shown(now) where !l.text.hasPrefix("Done: ") { add(l.text, "You did this on Today") }
        for t in work.told where t.at >= from { add("The reader told \(TeamName.owner(t.to)): \(String(t.words.prefix(400)))", "You sent this") }
        for d in discussions {
            for t in d.turns where t.askedAt >= from {
                // Only what the user said, never what they asked or what Jonas answered.
                if !t.question.hasSuffix("?"), t.question.count > 25 { add("The reader said: \(String(t.question.prefix(500)))", "You told me, \(t.askedAt.clock)") }
                for x in t.allDrafts { add("Drafted for the reader: \(x.subject.isEmpty ? String(x.body.prefix(80)) : x.subject). \(x.outcome.map { "Mail said: \($0)" } ?? "Not known whether it was sent")", "I wrote this for you, \(t.askedAt.clock)") }
            }
        }

        if !knownTerms.isEmpty { f.text += "\nWORDS THE READER KNOWS: \(knownTerms.joined(separator: ", "))\n" }

        if let last = work.stories.filter({ $0.id < Self.storyDay(now) }).max(by: { $0.id < $1.id }) {
            f.text += "\nLAST NIGHT\u{2019}S STORY (\(last.id)), to go on from. It has no handles, so nothing rests on it:\n" + shortNames(String(last.words.prefix(5000))) + "\n"
        }
        if let s = story(now), !s.corrections.isEmpty { f.text += "\nTHE READER PUT THIS RIGHT TODAY:\n"; for c in s.corrections { add(c.text, "You said so") } }
        return f
    }

    /// "I know this one" (0.77): never explained again, on any device.
    var knownTerms: [String] { work.marks.filter { $0.on && $0.key.hasPrefix("known:") }.map { String($0.key.dropFirst(6)) } }
    func knowTerm(_ w: DayStory.Worth) {
        let key = "known:" + w.title.trimmingCharacters(in: CharacterSet(charactersIn: " \u{201C}\u{201D}\"")).lowercased()
        changeWork { $0.set(key, true) }
        UndoCenter.shared.record("You know \(w.title)") { [weak self] in self?.changeWork { $0.set(key, false) } }
    }

    /// Someone's day in the story: every sentence that names them, project by project.
    func storyOf(_ name: String, in s: DayStory) -> [(project: String, lines: [DayStory.Line])] {
        let book = nameBook, k = KnowHow.plain(name)
        return s.parts.compactMap { p in
            let on = p.lines.filter { l in NameMarks.ranges(l.text, namePattern).contains { NameLinks.person(String(l.text[$0]), book).map(KnowHow.plain) == k } }
            return on.isEmpty ? nil : (p.project, on)
        }
    }
}

extension DayStory {
    /// A new telling of the same day, with the sentences the user put right still theirs: each takes the place of the one closest to it, or joins its project.
    func keeping(_ was: DayStory) -> DayStory {
        var out = self
        for p in was.parts {
            guard let i = out.parts.firstIndex(where: { MeetingLibrary.key($0.project) == MeetingLibrary.key(p.project) }) else { continue }
            for l in p.lines where l.corrected == true && !out.parts[i].lines.contains(where: { $0.text == l.text }) {
                if p.lead.id == l.id { out.parts[i].lead = l; continue }
                if p.watch?.id == l.id { out.parts[i].watch = l; continue }
                if let g = out.parts[i].paragraphs.indices.first(where: { n in out.parts[i].paragraphs[n].contains { GapMatch.similar($0.text, l.text) } }), let n = out.parts[i].paragraphs[g].firstIndex(where: { GapMatch.similar($0.text, l.text) }) { out.parts[i].paragraphs[g][n] = l }
                else if out.parts[i].paragraphs.isEmpty { out.parts[i].paragraphs = [[l]] } else { out.parts[i].paragraphs[out.parts[i].paragraphs.count - 1].append(l) }
            }
        }
        return out
    }
}

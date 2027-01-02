import AVFoundation
import Combine
import Foundation

/// A call with Jonas (0.84, drawing 125, approved by the product owner 2027-01-01): he listens, knows by the quiet that the user has finished, answers out loud, acts on the screen, and listens again. The turns are kept in
/// the one conversation; the sound never is. Never while a meeting records, and the microphone is off while he talks.
@MainActor
final class JonasCall: ObservableObject {
    static let shared = JonasCall()
    enum Look: Equatable { case listening, thinking, talking }

    @Published private(set) var on = false
    @Published private(set) var look = Look.listening
    /// What was said last, and his answer to it.
    @Published private(set) var said = ""
    @Published private(set) var answer = ""
    /// The line that just changed, by its id: it lights up on its page.
    @Published private(set) var lit: String?
    /// Why it ended by itself, or couldn't start.
    @Published var problem: String?

    private var voice = VoiceTalk()
    private var flow: Task<Void, Never>?
    private var watch: Set<AnyCancellable> = []
    private var readBack: UUID?
    private var opened: DeskRoute?
    private weak var store: MeetingStore?

    var loudness: Double { voice.loudness }

    func start(_ store: MeetingStore) {
        guard !on else { return }
        guard !VoiceTalk.meetingIsRecording else { problem = VoiceTalk.duringMeeting; Platform.announce(VoiceTalk.duringMeeting); return }
        guard ClaudeClient.current() != nil else { problem = ClaudeError.noKey.userMessage; return }
        self.store = store
        problem = nil; said = ""; answer = ""; lit = nil; readBack = nil; opened = nil
        on = true
        look = .thinking
        voice = VoiceTalk()
        watch = []
        // What he has heard so far, as it's said.
        voice.$words.sink { [weak self] w in if let self, self.look == .listening, !w.isEmpty { self.said = w } }.store(in: &watch)
        flow = Task { [weak self] in await self?.go(); if !Task.isCancelled { self?.end() } }
    }

    func end() {
        flow?.cancel(); flow = nil
        voice.cancel()
        watch = []
        #if os(iOS)
        VoiceTalk.holdsSound = false
        if !VoiceTalk.meetingIsRecording, !LiveTranscriber.micOpen { try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation) }
        #endif
        if on { on = false; if let store { GoogleDrive.shared.saveDiscussionsIfOn(store) } }
    }

    /// Tapped while he talks: he stops, and listens.
    func cutIn() { if look == .talking { voice.stopSpeaking() } }

    private func pause(_ ms: UInt64) async { try? await Task.sleep(nanoseconds: ms * 1_000_000) }

    private func go() async {
        #if os(iOS)
        VoiceTalk.holdsSound = true
        #endif
        while !Task.isCancelled, let words = await hear() {
            said = words
            if CallWords.isOver(words) { return }
            if CallWords.isUndo(words) { await undo(); continue }
            await reply(to: words)
        }
    }

    /// What was said, or nil after a minute of quiet, or when something else took the sound.
    private func hear() async -> String? {
        look = .thinking
        await voice.begin(terms: store?.spokenTerms ?? [])
        guard !Task.isCancelled, voice.phase == .listening else {
            if !Task.isCancelled { problem = voice.problem ?? "I couldn\u{2019}t start listening." }
            return nil
        }
        look = .listening
        let since = Date()
        while !Task.isCancelled, voice.phase == .listening {
            await pause(100)
            if CarWords.isFinished(voice.words, quiet: voice.quietFor) { look = .thinking; return await voice.end() ?? "" }
            if voice.words.isEmpty, Date().timeIntervalSince(since) > 58 { break }
        }
        return nil
    }

    private func spoken() async {
        while !Task.isCancelled, voice.phase == .speaking || voice.phase == .thinking {
            if voice.phase == .speaking { look = .talking }
            await pause(80)
        }
    }
    private func say(_ t: String) async { answer = t; voice.say(t); await spoken() }

    private func undo() async {
        guard let e = UndoCenter.shared.recent.first, Date().timeIntervalSince(e.at) < 600 else { return await say("There\u{2019}s nothing to undo.") }
        UndoCenter.shared.undo(e.id)
        lit = nil
        await say(UndoCenter.shared.problem ?? "Undone: \(e.label).")
    }

    /// Opens what was asked about. Opening a page never needs a yes.
    private func open(_ r: DeskRoute) {
        guard opened != r else { return }
        opened = r
        AskAnywhere.shared.go = r
    }

    private func reply(to words: String) async {
        guard let store, !words.isEmpty else { return }
        let day = TodayThread.id()
        var talk = store.discussions.first { $0.id == day } ?? Discussion(id: day)
        // A plain yes or no answers what was just read back; it costs nothing.
        if let yes = SpokenYes.read(words), let last = talk.turns.last, last.id == readBack {
            let waiting = (last.changes ?? []).map { store.chatChange($0) }.filter(\.isWaiting)
            readBack = nil
            if yes == .no { for c in waiting { ChatChanges.decline(c, keep: { store.keepChange($0) }) }; return await say("All right, nothing changed.") }
            return await say(make(waiting, store))
        }
        readBack = nil
        let about = CallWords.place(words, store) ?? AskAnywhere.shared.here
        if let r = CallWords.route(words, store) { open(r) }
        var turn = Discussion.Turn(id: UUID(), askedAt: Date(), question: words)
        turn.device = Platform.deviceWord
        if let s = about?.subject { turn.aboutKey = s.key; turn.aboutTitle = s.title; turn.aboutScope = about.flatMap { $0.scope == .all ? nil : $0.scope.raw } }
        let earlier = Array(OneTalk.parts(store.discussions, today: talk).filter(\.always).map(\.turn).suffix(24))
        talk.turns.append(turn); talk.updatedAt = Date()
        store.saveDiscussion(talk)
        func keep(_ change: (inout Discussion.Turn) -> Void) {
            guard var d = store.discussions.first(where: { $0.id == day }), let i = d.turns.firstIndex(where: { $0.id == turn.id }) else { return }
            change(&d.turns[i]); store.saveDiscussion(d)
        }
        guard let client = ClaudeClient.current(deep: false) else { return await say(ClaudeError.noKey.userMessage) }
        look = .thinking
        answer = ""
        let id = voice.startReply()
        var extra: String?
        do {
            let voice = self.voice
            let whole = try await AppLookup.answer(question: words, earlier: earlier, scope: .all, store: store, client: client, about: DiscussionScope(raw: turn.aboutScope ?? "all"), viewing: AskAnywhere.shared.viewing(about).map { store.shortNames($0) }, spoken: true, onText: { voice.hear(id, $0) })
            guard !Task.isCancelled else { return }
            let found = TalkItem.read(whole), could = found.maybe.compactMap { store.thing($0) }
            if !could.isEmpty {
                let q = could.count == 1 ? "Do you mean \(store.thingName(could[0])?.title ?? "this")?" : "Which one: " + could.compactMap { store.thingName($0)?.title }.joined(separator: ", or ") + "?"
                keep { $0.answer = q; $0.followUps = could.compactMap { c in store.thingName(c).map { "It\u{2019}s about \u{201C}\($0.title)\u{201D}" } } }
                answer = q
                voice.finish(id, extra: q)
                return await spoken()
            }
            let r = ChatProposal.read(found.text, in: store.chatRecords()), m = ActionChatReply.parseAll(r.text), p = DiscussionReply.parse(m.answer)
            keep { t in
                t.answer = p.answer
                t.changes = r.changes.isEmpty ? nil : r.changes
                t.draft = m.drafts.first
                t.followUps = p.followUps.isEmpty ? nil : p.followUps
                t.action = r.changes.contains { $0.known == .addAction } ? nil : p.action
            }
            answer = p.answer
            let waiting = r.changes.filter(\.isWaiting)
            if let one = CallWords.doNow(waiting, said: words) { extra = make([one], store) }
            else if !waiting.isEmpty { readBack = turn.id; extra = waiting.count > 5 ? "That\u{2019}s \(waiting.count) changes. They\u{2019}re in the conversation for you to go through." : SpokenYes.readBack(waiting); if waiting.count > 5 { readBack = nil } }
            else if let item = found.item.flatMap({ store.thing($0) }) { open(item.isJira ? .jiraItem(item.id) : .thing(item.kind, item.id)) }
            if let d = m.drafts.first, d.kind == .email {
                let who = d.to.first.map { MeetingFocus.matchPerson($0, people: store.people)?.name ?? $0 } ?? ""
                if !who.isEmpty { UndoCenter.shared.telling = Tell(who: who, project: "", words: d.body, subject: d.subject); extra = [extra, "It\u{2019}s written. I can\u{2019}t send it for you, so that\u{2019}s your tap."].compactMap { $0 }.joined(separator: " ") }
            }
        } catch {
            guard !Task.isCancelled else { return }
            let why = ClaudeClient.message(for: error)
            keep { $0.error = why }
            answer = why
            extra = why
        }
        voice.finish(id, extra: extra)
        if let extra, !answer.contains(extra) { answer = [answer, extra].filter { !$0.isEmpty }.joined(separator: " ") }
        await spoken()
    }

    /// Makes them, and says what happened. One Undo for all of it.
    private func make(_ list: [ChatChange], _ store: MeetingStore) -> String {
        var done: [ChatChange] = [], failed: [String] = []
        UndoCenter.shared.together(list.count == 1 ? "Changed on the call" : "\(list.count) changes on the call") {
            for c in list { ChatChanges.apply(c, store: store, keep: { k in store.keepChange(k); if k.state == "done" { done.append(k) } else if k.state == "failed" { failed.append(k.note ?? "") } }) }
        }
        if let c = done.last { lit = (c.itemID ?? c.actionID)?.uuidString; show(c, store) }
        if !failed.isEmpty { return done.isEmpty ? "I couldn\u{2019}t change that. \(failed[0])" : "I changed \(done.count), and couldn\u{2019}t change \(failed.count)." }
        return done.count == 1 ? "Done." : "Done, all \(done.count)."
    }

    /// Where the change can be seen.
    private func show(_ c: ChatChange, _ store: MeetingStore) {
        if let id = c.itemID, let l = store.line(.line(id)), opened != .project(l.project.name) { open(.thing("line", id.uuidString)) }
        else if let id = c.actionID, store.action(.action(id)) != nil { open(.thing("action", id.uuidString)) }
        else if let p = c.project, store.project(named: p) != nil { open(.project(p)) }
    }

    /// For the pictures: no microphone, no AI.
    func pose(_ l: Look, said: String, answer: String, lit: String? = nil) { on = true; look = l; self.said = said; self.answer = answer; self.lit = lit }
}

/// What's said on a call that the device can work out by itself.
enum CallWords {
    private static func plain(_ s: String) -> String {
        s.lowercased().replacingOccurrences(of: "\u{2019}", with: "'").map { $0.isLetter || $0 == " " || $0 == "'" ? String($0) : " " }.joined().split(separator: " ").filter { !["please", "jonas", "ok", "okay", "um", "uh", "well"].contains($0) }.joined(separator: " ")
    }
    /// "That's all", "bye": the call is over. "No" alone is an answer, not an end.
    static func isOver(_ s: String) -> Bool { ["that's all", "that is all", "that's it", "bye", "goodbye", "bye bye", "stop", "end the call", "end call", "hang up", "i'm done", "we're done", "that's all thanks", "that's all thank you", "thanks that's all", "thank you that's all", "thanks bye"].contains(plain(s)) }
    static func isUndo(_ s: String) -> Bool { ["undo", "undo that", "undo it", "take that back", "put it back", "put that back", "change it back", "change that back", "no undo that", "wait undo that"].contains(plain(s)) }

    /// A question is never an order, whatever the AI proposes with it.
    static func isQuestion(_ s: String) -> Bool {
        if s.trimmingCharacters(in: .whitespaces).hasSuffix("?") { return true }
        let first = plain(s).split(separator: " ").first.map(String.init) ?? ""
        return ["what", "what's", "who", "who's", "when", "when's", "where", "where's", "why", "how", "how's", "which", "should", "is", "are", "do", "does", "did", "would", "was", "were", "maybe"].contains(first)
    }

    /// One clear change, done at once (approved 2027-01-01). Several, words the AI wrote, anything that takes something away, and anything said as a question are read back first.
    static func doNow(_ waiting: [ChatChange], said: String) -> ChatChange? {
        guard waiting.count == 1, let c = waiting.first, !c.writtenByAI, !isQuestion(said), let k = c.known else { return nil }
        let clear: Set<ChatChange.Kind> = [.done, .reopen, .owner, .due, .move, .answer, .status, .riskOwner, .riskBoard, .riskScore, .handed, .actionOrder, .meetingProject]
        return clear.contains(k) ? c : nil
    }

    /// The project, person or team named in what was said, when it's only one.
    @MainActor static func route(_ said: String, _ store: MeetingStore) -> DeskRoute? {
        let words = Subject.Words(said)
        let projects = store.products.filter { p in ([p.name] + p.aliases).contains { words.name(Subject.key($0)) } }
        if projects.count == 1 { return .project(projects[0].name) }
        guard projects.isEmpty else { return nil }
        let people = store.everyone.filter { n in
            guard !store.isMe(n) else { return false }
            let first = MeetingBrief.firstWord(n)
            return said.range(of: "\\b\(NSRegularExpression.escapedPattern(for: n))\\b", options: [.regularExpression, .caseInsensitive]) != nil || (first.count > 2 && !GoesBy.isShared(n) && said.range(of: "\\b\(NSRegularExpression.escapedPattern(for: first))\\b", options: .regularExpression) != nil)
        }
        // "Ask Ravi about…" isn't about opening Ravi's page.
        if people.count == 1, isQuestion(said) { return .person(people[0]) }
        return nil
    }
    @MainActor static func place(_ said: String, _ store: MeetingStore) -> AskAbout? { route(said, store).flatMap { AskAbout.page($0, store) } }
}

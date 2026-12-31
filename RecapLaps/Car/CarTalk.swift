#if os(iOS)
import AVFoundation
import Combine
import Foundation

/// Talking with Jonas while driving (0.29): it listens as soon as it's opened, knows by the quiet that someone has finished, answers out loud, then
/// listens once more. Nothing it says is shown, and it changes nothing: what a conversation proposes waits for a tap later. Never while a meeting records.
@MainActor
final class CarTalk {
    enum Look: String, CaseIterable {
        case ready, listening, thinking, speaking, morning, busy

        /// The states one car screen is made with: Apple allows five.
        static func shown(recording: Bool) -> [Look] { recording ? [.busy] : allCases.filter { $0 != .busy } }
    }

    private(set) var look = Look.ready { didSet { if look != oldValue { onLook?(look) } } }
    var onLook: ((Look) -> Void)?

    private let store: MeetingStore
    private let voice = VoiceTalk()
    private var player: MorningPlayer { .shared }
    private var flow: Task<Void, Never>?
    private var talk = Discussion(id: TodayThread.id())

    init(store: MeetingStore) {
        self.store = store
        voice.keepsGoing = true
        Task { await AppStart.run(store) }
        // A phone call takes the sound; talking doesn't pick itself up again afterwards.
        NotificationCenter.default.addObserver(self, selector: #selector(interrupted), name: AVAudioSession.interruptionNotification, object: nil)
    }

    @objc nonisolated private func interrupted(_ n: Notification) {
        let began = (n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt) == AVAudioSession.InterruptionType.began.rawValue
        if began { Task { @MainActor [weak self] in self?.stop() } }
    }

    /// The car can start the app by itself, so the meetings may still be arriving. It listens meanwhile, and waits only before looking something up.
    private func ready() async {
        let since = Date()
        while !Task.isCancelled, !AppStart.isReady, Date().timeIntervalSince(since) < 6 { look = .thinking; await pause(100) }
    }

    // MARK: What the buttons do

    func ask() { run { await $0.converse() } }
    func morning() { run { await $0.playMorning() } }
    func meeting() { run { await $0.nextMeeting() } }
    func quiet() { run { await $0.whatWentQuiet() } }
    func practice() { run { await $0.practise() } }
    func nextPart() { player.skip() }

    func stop() {
        flow?.cancel()
        flow = nil
        rest()
    }

    /// The car's screen went away, or another app came to the front. Speaking goes on, as the radio would; an open microphone doesn't.
    func away() { if voice.isHearing { stop() } }

    private func rest() {
        voice.cancel()
        player.pause()
        letGo()
        look = VoiceTalk.meetingIsRecording ? .busy : .ready
    }

    private func letGo() {
        VoiceTalk.holdsSound = false
        guard !VoiceTalk.meetingIsRecording, !LiveTranscriber.micOpen else { return }
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func run(_ work: @escaping @MainActor (CarTalk) async -> Void) {
        let before = flow
        before?.cancel()
        voice.cancel()
        player.pause()
        guard !VoiceTalk.meetingIsRecording else { flow = nil; look = .busy; return }
        flow = Task { [weak self] in
            _ = await before?.value
            guard let self, !Task.isCancelled else { return }
            VoiceTalk.holdsSound = true
            await work(self)
            if !Task.isCancelled { self.rest() }
        }
    }

    // MARK: Saying and hearing

    private func pause(_ ms: UInt64) async { try? await Task.sleep(nanoseconds: ms * 1_000_000) }

    private func say(_ text: String) async {
        guard !Task.isCancelled else { return }
        look = .speaking
        voice.say(text)
        await spoken()
    }

    private func spoken() async {
        while !Task.isCancelled, voice.phase == .speaking || voice.phase == .thinking { await pause(120) }
    }

    /// What was said, or nil when nobody spoke for `patience` seconds.
    private func hear(patience: TimeInterval, thinking: Bool = false) async -> String? {
        guard !Task.isCancelled else { return nil }
        look = .thinking
        // The first time, iOS asks for permission on the phone, where a driver can't answer: it doesn't wait for that.
        let voice = self.voice, terms = store.spokenTerms
        var answered = false
        Task { await voice.begin(terms: terms); answered = true }
        let asked = Date()
        while !Task.isCancelled, !answered, Date().timeIntervalSince(asked) < 10 { await pause(80) }
        if voice.phase != .listening { voice.cancel() }
        guard !Task.isCancelled else { return nil }
        guard voice.phase == .listening else {
            if VoiceTalk.meetingIsRecording { look = .busy } else { await say("I couldn't start listening. Your morning, your next meeting and what went quiet still work.") }
            return nil
        }
        look = .listening
        let since = Date()
        while !Task.isCancelled, voice.phase == .listening {
            await pause(100)
            if CarWords.isFinished(voice.words, quiet: voice.quietFor, thinking: thinking) {
                look = .thinking
                return await voice.end()
            }
            if voice.words.isEmpty, Date().timeIntervalSince(since) > patience { break }
        }
        voice.cancel()
        return nil
    }

    // MARK: Asking

    private func converse() async {
        var patience: TimeInterval = 12
        while !Task.isCancelled, let said = await hear(patience: patience) {
            switch CarWords.command(said) {
            case .stop: return
            case .morning: return await playMorning()
            case .meeting: await nextMeeting()
            case .quiet: await whatWentQuiet()
            case .practice: return await practise()
            case nil: await answer(said)
            }
            // Once more, for a follow-up, then it's quiet.
            patience = 6
        }
    }

    private func answer(_ question: String) async {
        await ready()
        guard let client = ClaudeClient.current() else { return await say("Jonas needs its AI key before it can answer. Your next meeting and what went quiet still work.") }
        guard !store.keptMeetings.isEmpty else { return await say("There are no meetings to look in yet.") }
        // The one conversation (0.75): what was said at the desk is known in the car, and the other way round.
        let day = TodayThread.id()
        talk = store.discussions.first { $0.id == day } ?? (talk.id == day ? talk : Discussion(id: day))
        var turn = Discussion.Turn(id: UUID(), askedAt: Date(), question: question)
        turn.device = Platform.deviceWord
        let earlier = Array(OneTalk.parts(store.discussions, today: talk).filter(\.always).map(\.turn).suffix(24))
        talk.turns.append(turn)
        store.saveDiscussion(talk)
        look = .thinking
        let id = voice.startReply()
        let speaking = voice.$phase.sink { [weak self] p in if p == .speaking { self?.look = .speaking } else if p == .thinking { self?.look = .thinking } }
        defer { speaking.cancel() }
        var extra: String?
        do {
            let reply = try await AppLookup.answer(question: question, earlier: earlier, scope: .all, store: store, client: client, spoken: true, driving: true,
                                                   onText: { [weak self] in self?.voice.hear(id, $0) })
            guard !Task.isCancelled else { return }
            let r = ChatProposal.read(reply, in: store.chatRecords()), p = DiscussionReply.parse(r.text)
            keep(turn.id) { t in
                t.answer = p.answer
                t.changes = r.changes.isEmpty ? nil : r.changes
                t.followUps = p.followUps.isEmpty ? nil : p.followUps
                t.action = r.changes.contains { $0.known == .addAction } ? nil : p.action
            }
            if !r.changes.isEmpty { extra = "It's waiting for your yes, in this conversation." }
        } catch {
            guard !Task.isCancelled else { return }
            let why = ClaudeClient.message(for: error)
            keep(turn.id) { $0.error = why }
            extra = why
        }
        voice.finish(id, extra: extra)
        await spoken()
    }

    private func keep(_ id: UUID, _ change: (inout Discussion.Turn) -> Void) {
        guard let i = talk.turns.firstIndex(where: { $0.id == id }) else { return }
        change(&talk.turns[i])
        store.saveDiscussion(talk)
    }

    /// The drive is over: with Drive on, the conversation is kept with the others.
    func finished() {
        stop()
        if talk.turns.contains(where: { $0.answer != nil }) { GoogleDrive.shared.saveDiscussionsIfOn(store) }
        talk = Discussion(id: TodayThread.id())
    }

    // MARK: The four things to pick from

    private func playMorning() async {
        await ready()
        let minutes = UserDefaults.standard.object(forKey: "morningMinutes") as? Int ?? MorningShow.Length.five.rawValue
        var show = store.morningShow()
        if show == nil {
            await say("Putting your morning together.")
            guard !Task.isCancelled else { return }
            look = .thinking
            let made = await store.makeMorning(minutes: minutes)
            guard !Task.isCancelled else { return }
            guard let new = made.show else { return await say(made.note ?? "There's nothing new to tell this morning.") }
            show = new
        }
        guard let show, !Task.isCancelled else { return }
        player.load(show)
        look = .morning
        player.play()
        while !Task.isCancelled, player.playing { await pause(200) }
    }

    private func nextMeeting() async {
        await ready()
        guard let m = CarLines.next(CalendarReminders.shared.todaysMeetings()) else { return await say("You have no more meetings today.") }
        let b = store.meetingBrief(m, now: Date())
        await say(CarLines.intro(m) + " " + b.spoken(b.opening))
    }

    private func whatWentQuiet() async {
        await ready()
        await FollowUps.shared.find(store)
        await say(CarLines.quiet(FollowUps.shared.items))
    }

    private func practise() async {
        await ready()
        guard let page = CarLines.practiceFor(store.products) else { return await say("There's no project to practice for yet.") }
        var made = store.made.practices.last { $0.project == page.name && $0.rounds.contains { $0.answer == nil } }
        if made == nil {
            await say("Getting hard questions ready about \(page.name).")
            guard !Task.isCancelled else { return }
            look = .thinking
            if let problem = await store.makePractice(page.name) { return await say(problem) }
            made = store.made.practices.last { $0.project == page.name }
        }
        guard let made, !Task.isCancelled else { return }
        await say("Answer as you would in the room. Say stop when you've had enough.")
        for round in made.rounds where round.answer == nil {
            await say(round.question)
            guard let said = await hear(patience: 25, thinking: true), CarWords.command(said) != .stop else { return }
            if let problem = await store.coach(made.id, round.id, answer: said) { return await say(problem) }
            guard !Task.isCancelled, let r = store.made.practices.first(where: { $0.id == made.id })?.rounds.first(where: { $0.id == round.id }) else { return }
            await say([r.landed, r.tryThis].compactMap { $0 }.map(MeetingBrief.ended).joined(separator: " "))
        }
        await say("That's all of them.")
    }
}
#endif

import AVFoundation
import Combine
import Foundation
#if os(iOS)
import UIKit
#else
import AppKit
#endif

/// Talking with Jonas (0.9.7): hold to talk, let go to send, and the answer is spoken as it's written. Speech becomes
/// text the way a meeting's does; the sound is never kept. Never during a meeting: it can't start while one is being
/// recorded, and starting one stops it at once (`stopAll`), so the app's voice never ends up in a transcript.
@MainActor
final class VoiceTalk: NSObject, ObservableObject {
    enum Phase: Equatable { case idle, starting, listening, finishing, thinking, speaking }

    static let duringMeeting = "Talking is off while a meeting is recording. You can still type."

    @Published private(set) var phase: Phase = .idle
    /// Listening goes on without holding the button, until it's tapped again.
    @Published private(set) var latched = false
    /// The last words came from holding the button: they're answered on the screen only (product owner, 2027-01-01). Talking back is for a conversation.
    private(set) var wasHeld = false
    /// What's been heard so far.
    @Published private(set) var words = ""
    @Published var problem: String?

    /// In the car (0.29): the phone is locked or put away, and the car's screen is the one in use.
    var keepsGoing = false
    /// Between a question and its answer in the car, the sound stays Jonas's, so the radio doesn't come back in the gaps. `CarTalk` lets it go.
    static var holdsSound = false
    /// How long since a word was heard.
    var quietFor: TimeInterval { Date().timeIntervalSince(lastWordsAt) }

    private static weak var current: VoiceTalk?
    /// The microphone being let go. Whoever listens next waits for it, because letting go also ends the audio session.
    private static var stopping: Task<[String], Never>?
    /// The microphone being opened. A meeting waits for it too, so the two never overlap.
    private static var opening: Task<String?, Never>?
    private var lastWordsAt = Date()

    private var transcriber: LiveTranscriber?
    private var watch: Set<AnyCancellable> = []
    private var turn = 0
    private let synth = AVSpeechSynthesizer()
    private var reply = 0
    private var open = false
    private var stream = SpokenStream()
    private var waiting: [AVSpeechUtterance] = []
    /// A brief in Alfred (0.69): being made, then playing.
    private var making: Task<Void, Never>?
    private var player: AVAudioPlayer?
    /// What's being said in Alfred, a sentence at a time (0.71): made in order, and played as soon as it's ready.
    private final class Sentence {
        let text: String
        /// Nil while it's being made; an empty one couldn't be made, so Apple's voice says it.
        var sound: Data?
        /// The first of a new topic: it starts after a moment (0.81).
        let topic: Bool
        init(_ t: String, topic: Bool = false) { text = t; self.topic = topic }
    }
    private var sentences: [Sentence] = []
    private var maker: Task<Void, Never>?

    override init() {
        super.init()
        synth.delegate = self
        #if os(iOS)
        // Leaving the app never leaves the microphone on.
        NotificationCenter.default.addObserver(self, selector: #selector(leftApp),
                                               name: UIApplication.didEnterBackgroundNotification, object: nil)
        #else
        NotificationCenter.default.addObserver(self, selector: #selector(leftApp),
                                               name: NSApplication.didResignActiveNotification, object: nil)
        #endif
    }

    @objc private func leftApp() {
        #if os(iOS)
        if isHearing, !keepsGoing { cancel() }
        #else
        // Not while it's starting: the permission question itself takes the Mac app out of front.
        if phase == .listening { cancel() }
        #endif
    }

    /// A meeting is recording here or about to, or this device is following one on another.
    static var meetingIsRecording: Bool {
        LiveTranscriber.meetingOwnsAudio || ActiveMeeting.shared.session?.isListening == true || DeviceLink.shared.role == .joined
            || DeviceLink.shared.role == .joining
    }

    var isHearing: Bool { phase == .starting || phase == .listening }

    /// Called before a meeting starts listening.
    static func stopAll() async {
        MorningPlayer.shared.pause()
        await stopTalking()
    }

    /// Whoever is talking or listening stops, and has let go of the sound when this returns.
    static func stopTalking() async {
        current?.cancel()
        _ = await opening?.value
        opening = nil
        _ = await stopping?.value
        stopping = nil
    }

    /// How lively the wave should be, 0 to 1: the user's own voice, or the beat of the words Jonas is saying.
    var loudness: Double {
        switch phase {
        case .listening:
            if let level = transcriber?.levelNow { return min(1, Double(max(level, 0)).squareRoot() * 3) }
            return Date().timeIntervalSince(lastWordsAt) < 0.6 ? 0.7 : 0.2
        case .speaking:
            if let player, player.isMeteringEnabled { player.updateMeters(); return min(1, 0.2 + pow(10, Double(player.averagePower(forChannel: 0)) / 20) * 3) }
            return 0.25 + 0.65 * exp(-4 * max(0, Date().timeIntervalSince(lastBeat)))
        default:
            return 0
        }
    }
    private var lastBeat = Date.distantPast

    // MARK: Listening

    func begin(terms: [String]) async {
        guard !isHearing, phase != .finishing else { return }
        guard !Self.meetingIsRecording else {
            problem = Self.duringMeeting
            Platform.announce(Self.duringMeeting)
            return
        }
        if let other = Self.current, other !== self { other.cancel() }
        MorningPlayer.shared.pause()
        Self.current = self
        stopSpeaking()
        problem = nil
        words = ""
        turn += 1
        let mine = turn
        phase = .starting
        // An earlier start that was cancelled lets go of the microphone first.
        _ = await Self.opening?.value
        _ = await Self.stopping?.value
        Self.stopping = nil
        guard mine == turn else { return }
        guard await LiveTranscriber.requestMicrophone() else {
            fail(mine, "Jonas needs the microphone to hear you. Turn it on in Settings, Privacy, Microphone.")
            return
        }
        guard mine == turn else { return }
        let t = LiveTranscriber()
        t.contextualStrings = terms
        t.$settled.combineLatest(t.$draft).sink { [weak self] settled, draft in
            self?.words = [settled, draft].filter { !$0.isEmpty }.joined(separator: " ")
            self?.lastWordsAt = Date()
        }.store(in: &watch)
        t.$problem.sink { [weak self] p in self?.problem = p }.store(in: &watch)
        // Said before the microphone opens, so VoiceOver isn't heard as part of the question.
        Platform.announce("Listening in a moment")
        let task = Task { [weak self] () -> String? in
            do { try await t.start(forVoice: true) } catch { return error.localizedDescription }
            // Let go, or a meeting started, while the microphone was getting ready.
            if self?.turn != mine || Self.meetingIsRecording {
                _ = await t.stop()
                return Self.duringMeeting
            }
            return nil
        }
        Self.opening = task
        let trouble = await task.value
        if let trouble {
            fail(mine, trouble)
            return
        }
        guard mine == turn else {
            letGo(of: t)
            return
        }
        transcriber = t
        lastWordsAt = Date()
        phase = .listening
        Task { [weak self] in await self?.watchForQuiet(mine) }
    }

    /// A forgotten microphone turns itself off after a minute without words.
    private func watchForQuiet(_ mine: Int) async {
        while mine == turn, phase == .listening {
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            guard mine == turn, phase == .listening else { return }
            if Date().timeIntervalSince(lastWordsAt) > 60 {
                cancel()
                problem = "Stopped listening after a minute of quiet."
                return
            }
        }
    }

    func latch() {
        if isHearing { latched = true }
    }

    /// Stops listening and gives back what was said, or nil when there's nothing to send.
    func end() async -> String? {
        guard phase == .listening, let t = transcriber else {
            if phase == .starting {
                cancel()
                problem = "Wait until it says Listening, then talk."
            }
            return nil
        }
        let seen = words
        let mine = turn
        phase = .finishing
        wasHeld = !latched
        latched = false
        transcriber = nil
        watch = []
        let pieces = await letGo(of: t).value
        guard mine == turn else { return nil }
        phase = .idle
        words = ""
        let said = Self.better(said: pieces.joined(separator: " "), seen: seen)
        if said.isEmpty {
            problem = "I didn't catch that. Try again."
            Platform.announce("I didn't catch that. Try again.")
            return nil
        }
        return said
    }

    /// The finished words, unless the last of them never settled and the screen showed clearly more.
    nonisolated static func better(said: String, seen: String) -> String {
        let a = said.trimmingCharacters(in: .whitespacesAndNewlines)
        let b = seen.trimmingCharacters(in: .whitespacesAndNewlines)
        return b.count > a.count + 12 ? b : a
    }

    /// Drops what was heard, stops talking, and lets go of the microphone.
    func cancel() {
        turn += 1
        if problem?.hasPrefix("Getting Apple") == true { problem = nil }
        stopSpeaking()
        watch = []
        words = ""
        latched = false
        phase = .idle
        if let t = transcriber {
            transcriber = nil
            letGo(of: t)
        }
    }

    @discardableResult
    private func letGo(of t: LiveTranscriber) -> Task<[String], Never> {
        let task = Task { await t.stop() }
        Self.stopping = task
        return task
    }

    private func fail(_ mine: Int, _ why: String) {
        guard mine == turn else { return }
        watch = []
        latched = false
        phase = .idle
        problem = why
        Platform.announce(why)
    }

    // MARK: Speaking

    /// Opens a spoken answer. Its words arrive with `hear`, then `finish`. A newer one, or talking, makes this one stop.
    /// While the user is talking it stays quiet: the answer is on the screen, and -1 is never the open answer.
    func startReply() -> Int {
        guard !isHearing, phase != .finishing else { return -1 }
        stopSpeaking()
        if let other = Self.current, other !== self { other.cancel() }
        MorningPlayer.shared.pause()
        Self.current = self
        stream = SpokenStream()
        open = true
        phase = .thinking
        return reply
    }

    func hear(_ id: Int, _ text: String) {
        guard id == reply, open else { return }
        for (n, s) in stream.add(text).enumerated() { speak(s, topic: stream.topics.contains(n)) }
    }

    /// The answer is complete. `extra` is said last ("Tap the card to confirm.").
    func finish(_ id: Int, extra: String? = nil) {
        guard id == reply, open else { return }
        for (n, s) in stream.end().enumerated() { speak(s, topic: stream.topics.contains(n)) }
        if let extra { speak(extra) }
        open = false
        if waiting.isEmpty, sentences.isEmpty { quiet() }
    }

    func say(_ text: String) {
        guard !Self.meetingIsRecording else { problem = Self.duringMeeting; return }
        guard !isHearing, phase != .finishing else { return }
        problem = nil
        let id = startReply()
        hear(id, text)
        finish(id)
    }

    /// A brief, in Alfred when the user picked it. While it's being made the phase is `thinking`; if it can't be made, Apple's voice reads it.
    func sayBrief(_ words: String) {
        let text = GoesBy.aloud(words)
        guard AlfredMaker.isWanted else { say(text); return }
        guard !Self.meetingIsRecording else { problem = Self.duringMeeting; return }
        guard !isHearing, phase != .finishing else { return }
        problem = nil
        let id = startReply()
        making = Task { [weak self] in
            let made = try? await AlfredMaker.shared.make(text)
            guard let self, !Task.isCancelled, self.reply == id, self.open else { return }
            guard !Self.meetingIsRecording, !LiveTranscriber.micOpen else { self.stopSpeaking(); return }
            self.takeSound()
            if let made, let p = try? AVAudioPlayer(data: made.sound) {
                p.delegate = self
                p.isMeteringEnabled = true
                self.player = p
                if p.play() { self.open = false; self.phase = .speaking; return }
                self.player = nil
            }
            self.hear(id, text)
            self.finish(id)
        }
    }

    func stopSpeaking() {
        reply += 1
        open = false
        making?.cancel()
        making = nil
        player?.stop()
        player = nil
        maker?.cancel()
        maker = nil
        sentences = []
        let talking = !waiting.isEmpty
        waiting = []
        if talking { synth.stopSpeaking(at: .immediate) }
        if phase == .thinking || phase == .speaking { quiet() }
    }

    private func speak(_ words: String, topic: Bool = false) {
        let text = GoesBy.aloud(words)
        guard !Self.meetingIsRecording else { stopSpeaking(); return }
        guard AlfredMaker.isWanted else { apple(text); return }
        sentences.append(Sentence(text, topic: topic))
        makeSentences()
    }

    private func makeSentences() {
        guard maker == nil else { return }
        maker = Task { [weak self] in
            while let self, !Task.isCancelled, let next = self.sentences.first(where: { $0.sound == nil }) {
                let made = try? await AlfredMaker.shared.make(next.text, more: true)
                guard !Task.isCancelled else { return }
                next.sound = made?.sound ?? Data()
                self.sayNext()
            }
            if !Task.isCancelled { self?.maker = nil }
        }
    }

    /// The next sentence, once the one before is over and it's ready.
    private func sayNext() {
        guard player == nil, waiting.isEmpty, let next = sentences.first else { return }
        guard let sound = next.sound else { if phase == .speaking { phase = .thinking }; return }
        guard !Self.meetingIsRecording, !LiveTranscriber.micOpen else { stopSpeaking(); return }
        if phase != .speaking { takeSound() }
        if !sound.isEmpty, let p = try? AVAudioPlayer(data: sound) {
            p.delegate = self
            p.isMeteringEnabled = true
            player = p
            // The pause between two sentences is in the sound already; this is the rest of the one between two topics.
            let going = next.topic && phase == .speaking ? p.play(atTime: p.deviceCurrentTime + 0.8) : p.play()
            if going { phase = .speaking; return }
            player = nil
        }
        apple(next.text)
    }

    /// A sentence is over. When nothing more is coming, it's quiet.
    private func sentenceOver() {
        if !sentences.isEmpty { sentences.removeFirst() }
        if !sentences.isEmpty { sayNext() } else if !open { quiet() } else { phase = .thinking }
    }

    private func apple(_ text: String) {
        if waiting.isEmpty, phase != .speaking { takeSound() }
        let u = AVSpeechUtterance(string: text)
        u.voice = VoiceList.chosen()
        u.rate = AppSettings.voiceRate
        waiting.append(u)
        phase = .speaking
        synth.speak(u)
    }

    private func takeSound() {
        #if os(iOS)
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .spokenAudio, options: [])
        try? session.setActive(true)
        #endif
    }

    private func beat() { lastBeat = Date() }

    private func said(_ id: ObjectIdentifier) {
        guard let i = waiting.firstIndex(where: { ObjectIdentifier($0) == id }) else { return }
        waiting.remove(at: i)
        if waiting.isEmpty, !sentences.isEmpty { sentenceOver(); return }
        guard waiting.isEmpty, phase == .speaking else { return }
        guard open else { quiet(); return }
        // Between two sentences it's still speaking; after a longer gap (a lookup) it's thinking again.
        let mine = reply
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            guard let self, self.reply == mine, self.open, self.waiting.isEmpty, self.phase == .speaking else { return }
            self.phase = .thinking
        }
    }

    private func quiet() {
        phase = .idle
        #if os(iOS)
        // Never while a meeting listens: it owns the session.
        if !Self.meetingIsRecording, !Self.holdsSound {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
        #endif
    }
}

extension VoiceTalk: AVAudioPlayerDelegate {
    nonisolated func audioPlayerDidFinishPlaying(_ p: AVAudioPlayer, successfully ok: Bool) {
        Task { @MainActor [weak self] in
            guard let self, p === self.player else { return }
            self.player = nil
            if !self.sentences.isEmpty { self.sentenceOver() } else if self.phase == .speaking { self.quiet() }
        }
    }
}

extension VoiceTalk: AVSpeechSynthesizerDelegate {
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, willSpeakRangeOfSpeechString characterRange: NSRange,
                                       utterance: AVSpeechUtterance) {
        Task { @MainActor [weak self] in self?.beat() }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor [weak self] in self?.said(id) }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor [weak self] in self?.said(id) }
    }
}

/// Turns an answer that arrives a few letters at a time into sentences to say, leaving out what's only for the app:
/// suggested follow-ups, CHANGE lines, drafts, Markdown and ids.
struct SpokenStream {
    private var buffer = ""
    private var atLineStart = true
    private var ended = false
    /// Which of the sentences just given back start a new topic: a blank line came before them.
    private(set) var topics: Set<Int> = []
    private var blank = false, said = false, skipped = false

    /// From here on nothing is said.
    private static let stops = #"^((?i:follow[- ]ups:)|DRAFT EMAIL|DRAFT MEETING)"#
    /// This line isn't said.
    private static let skips = #"^((?i:action:)|CHANGE\W{0,4}\{|ITEM:|MAYBE:)"#

    mutating func add(_ text: String) -> [String] {
        buffer += text
        return take(all: false)
    }

    mutating func end() -> [String] { take(all: true) }

    private mutating func take(all: Bool) -> [String] {
        var out: [String] = []
        topics = []
        while !ended {
            let fresh = atLineStart
            guard let piece = next(all: all) else { break }
            let t = Self.clean(piece)
            if t.isEmpty { if fresh, piece.allSatisfy(\.isWhitespace), !skipped { blank = said }; continue }
            if blank { topics.insert(out.count) }
            (blank, said) = (false, true)
            out.append(t)
        }
        return out
    }

    private mutating func next(all: Bool) -> String? {
        skipped = false
        guard !buffer.isEmpty else { return nil }
        if atLineStart {
            let marks = CharacterSet(charactersIn: " \t\r*`#-•")
            let head = String(buffer.drop(while: { $0.unicodeScalars.allSatisfy(marks.contains) }))
            if head.range(of: Self.stops, options: .regularExpression) != nil {
                ended = true
                buffer = ""
                return nil
            }
            if head.range(of: Self.skips, options: .regularExpression) != nil {
                guard let nl = buffer.firstIndex(of: "\n") else {
                    if all { buffer = "" }
                    return nil
                }
                buffer = String(buffer[buffer.index(after: nl)...])
                skipped = true
                return ""
            }
        }
        let c = Array(buffer)
        for i in c.indices {
            if c[i] == "\n" {
                buffer = String(c[(i + 1)...])
                atLineStart = true
                return String(c[..<i])
            }
            // A full stop, then a space, with enough said for it to sound like a sentence ("Dec. 18" and "Dana R." don't).
            if c[i] == "." || c[i] == "!" || c[i] == "?", i >= 24, i + 1 < c.count, c[i + 1] == " " {
                let word = c[..<i].reversed().prefix(while: { $0.isLetter })
                if c[i] == ".", (1...3).contains(word.count), word.last?.isUppercase == true { continue }
                buffer = String(c[(i + 1)...])
                atLineStart = false
                return String(c[...i])
            }
        }
        guard all else { return nil }
        let rest = buffer
        buffer = ""
        return rest
    }

    static func clean(_ s: String) -> String {
        var t = s
        for (find, put) in [(#"CHANGE\W{0,4}\{.*"#, ""), (#"[\[(]id:? [0-9A-Fa-f-]{36}[\])]"#, ""), (#"\[([^\]]+)\]\([^)]*\)"#, "$1"), (#"https?://\S+"#, ""),
                            (#"^\s*([-•>]|#+)\s+"#, ""), (#"[*`#_]"#, "")] {
            t = t.replacingOccurrences(of: find, with: put, options: .regularExpression)
        }
        t = t.trimmingCharacters(in: .whitespacesAndNewlines)
        // The tail of a proposal whose words held a full stop.
        return t.hasSuffix("\"}") ? "" : t
    }
}

/// Apple's voices worth listening to (from Tolstoy): downloaded Premium and Enhanced ones and a Personal Voice first,
/// never the novelty or older robotic ones.
enum VoiceList {
    static func available(language: String = AVSpeechSynthesisVoice.currentLanguageCode()) -> [AVSpeechSynthesisVoice] {
        let prefix = String(language.prefix(2))
        let all = AVSpeechSynthesisVoice.speechVoices()
            .filter { $0.language.hasPrefix(prefix) && !isNovelty($0.identifier) }
            .sorted { a, b in
                let ap = isPersonal(a), bp = isPersonal(b)
                if ap != bp { return ap }
                let ar = a.language == language, br = b.language == language
                if ar != br { return ar }
                if a.quality != b.quality { return a.quality.rawValue > b.quality.rawValue }
                return a.name < b.name
            }
        let good = all.filter(isGood)
        guard good.isEmpty else { return good }
        var few = Array(all.prefix(3))
        if let system = AVSpeechSynthesisVoice(language: language), !isNovelty(system.identifier) {
            few.removeAll { $0.identifier == system.identifier }
            few.insert(system, at: 0)
        }
        return Array(few.prefix(3))
    }

    static func isPersonal(_ v: AVSpeechSynthesisVoice) -> Bool { v.voiceTraits.contains(.isPersonalVoice) }
    static func isGood(_ v: AVSpeechSynthesisVoice) -> Bool { isPersonal(v) || v.quality == .premium || v.quality == .enhanced }
    static func isNovelty(_ id: String) -> Bool { id.contains("speech.synthesis.voice.") || id.contains(".eloquence.") }

    /// Oliver, Apple's British voice, in the best version on this device. Nil until it's downloaded.
    static func oliver() -> AVSpeechSynthesisVoice? {
        AVSpeechSynthesisVoice.speechVoices().filter { $0.name == "Oliver" || $0.name.hasPrefix("Oliver ") }.max { $0.quality.rawValue < $1.quality.rawValue }
    }

    /// Apple's voice when one is needed: Oliver, or the best there is.
    @MainActor static func chosen() -> AVSpeechSynthesisVoice? {
        if best == nil { best = oliver() ?? available().first }
        return best
    }

    @MainActor private static var best: AVSpeechSynthesisVoice?
    /// A voice may have been downloaded since.
    @MainActor static func refresh() { best = nil }

    static func label(_ v: AVSpeechSynthesisVoice) -> String {
        if isPersonal(v) { return "\(v.name) (Personal Voice)" }
        // Apple's own name for some already says it: "Lee (Premium) (Premium)" (0.71).
        if v.name.hasSuffix(")") { return v.name }
        switch v.quality {
        case .premium: return "\(v.name) (Premium)"
        case .enhanced: return "\(v.name) (Enhanced)"
        default: return v.name
        }
    }
}

/// Added to a question that was spoken.
enum VoicePrompt {
    /// A question asked beside a list (0.37).
    static let onPage = """

    The reader is looking at that list while they talk with you. They may say an item's number or a few of its words. When they want to work through it \
    ("let's go through my actions"), take one item at a time, in their order: name it in a few words, say the one thing that matters about it, and ask what \
    to do: done, a new date, give it to someone, not an action, or skip. Then wait. After each answer, propose the change if there is one and go straight to \
    the next item. Don't repeat what's on screen, and stop when they say so.
    """

    static let driving = """


    THEY ARE DRIVING
    One to three short sentences, the most useful one first. Never ask them to look at, tap or read anything, or to pick up the phone. \
    If they ask for something long, give the point and say the rest is ready when they're parked.
    """

    static let text = """


    THE READER IS TALKING WITH YOU OUT LOUD
    Their message was spoken and turned into text, so a name or term may be misheard: work out what they meant, and ask \
    only if it matters. Your reply is read aloud as you write it.
    - Talk like a sharp, warm colleague. Lead with the answer. One to four short sentences unless they ask for more; \
    offer the rest rather than giving it all.
    - No lists, headings, Markdown, links or ids. Say dates and numbers the way a person would.
    - For a CHANGE, if the name or item may have been misheard, or more than one could fit, ask which one instead.
    - Before looking something up, say so in a few words ("Let me check.").
    - The app's own lines (FOLLOW-UPS, ACTION, CHANGE, drafts) still go at the end as described; they aren't read aloud.
    """
}

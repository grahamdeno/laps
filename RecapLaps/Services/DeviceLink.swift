import Foundation
import MultipeerConnectivity

/// What the recording device shows a companion device: the latest brief, what's being heard, and the notes.
struct LinkState: Codable, Equatable {
    var title: String
    var label: String
    var brief: BriefData?
    var hearing: String
    var working: Bool
    var listening: Bool
    var notes: [String]
    // The meeting desk (0.9.2): the whole meeting so far and the project around it. Optional so either side reads
    // the other's state if one is still on 0.9.1.
    var entries: [LinkEntry]? = nil
    var project: String? = nil
    var contextLine: String? = nil
    var suggested: String? = nil
    var choices: [String]? = nil
    var open: [LinkOpen]? = nil
    var speakers: [String]? = nil
    var saved: [String]? = nil
    var talking: [String]? = nil
    /// Something the recording device couldn't do with what the companion sent (a file it couldn't read).
    var notice: String? = nil
    /// The recording device reads briefs aloud, so the companion says where they play (0.9.5).
    var readsAloud: Bool? = nil
    // 0.31: the same meeting screen on the other device.
    var startedAt: Date? = nil
    var meeting: UUID? = nil
    /// Something wrong with what it's hearing ("Too quiet…"), in the recording device's words.
    var trouble: String? = nil
    var stops: [LinkStop]? = nil
    /// Notes already made into actions.
    var made: [String]? = nil
    // 0.53: the agenda and Note this.
    var items: [MeetingItem]? = nil
    /// The wrap-up so far, to read on this device (0.76).
    var wrap: WrapUp? = nil
    var noteOn: UUID? = nil
    var noteWriting: Bool? = nil
    var noteProblem: String? = nil

    /// The light part sent every second; the desk fields go separately, only when they change (Fable 0.9.2 #3).
    var light: LinkState {
        var s = self
        s.entries = nil; s.project = nil; s.contextLine = nil; s.suggested = nil; s.choices = nil
        s.open = nil; s.speakers = nil; s.saved = nil; s.talking = nil; s.stops = nil; s.made = nil
        s.items = nil; s.noteOn = nil; s.noteProblem = nil; s.wrap = nil
        return s
    }
    var desk: LinkDesk {
        LinkDesk(entries: entries ?? [], project: project, contextLine: contextLine, suggested: suggested, choices: choices ?? [],
                 open: open ?? [], speakers: speakers ?? [], saved: saved ?? [], talking: talking ?? [], stops: stops, made: made, items: items, noteOn: noteOn, noteProblem: noteProblem, wrap: wrap)
    }
    func with(_ d: LinkDesk?) -> LinkState {
        guard let d else { return self }
        var s = self
        s.entries = d.entries; s.project = d.project; s.contextLine = d.contextLine; s.suggested = d.suggested
        s.choices = d.choices; s.open = d.open; s.speakers = d.speakers; s.saved = d.saved; s.talking = d.talking
        s.stops = d.stops; s.made = d.made
        s.items = d.items; s.noteOn = d.noteOn; s.noteProblem = d.noteProblem; s.wrap = d.wrap
        return s
    }
}

/// The meeting desk's part of the state (0.9.2): sent when it changes or a device joins.
struct LinkDesk: Codable, Equatable {
    var entries: [LinkEntry]
    var project: String?
    var contextLine: String?
    var suggested: String?
    var choices: [String]
    var open: [LinkOpen]
    var speakers: [String]
    var saved: [String]
    var talking: [String]
    var stops: [LinkStop]? = nil
    var made: [String]? = nil
    var items: [MeetingItem]? = nil
    var noteOn: UUID? = nil
    var noteProblem: String? = nil
    var wrap: WrapUp? = nil
}

/// A place Brief me can reach back to.
struct LinkStop: Codable, Equatable, Identifiable {
    var id: String
    var at: Date
    var title: String
}

/// A brief or a question asked, as the companion shows it in the timeline.
struct LinkEntry: Codable, Equatable, Identifiable {
    var id: UUID
    var at: Date
    var label: String
    var question: String?
    var data: BriefData?
    var notes: [String]? = nil
    var error: String? = nil
    /// The user's thumb on it.
    var up: Bool? = nil
    var changes: [ChatChange]? = nil
}

/// Something still open on the meeting's project.
struct LinkOpen: Codable, Equatable, Identifiable {
    var text: String
    var kind: String
    var since: Date?
    var who: String?
    var answered: Bool
    var id: String { kind + ":" + text }
}

/// Messages between the recording device and a companion. Encrypted by Multipeer Connectivity.
enum LinkMessage: Codable, Equatable {
    case state(LinkState)
    case desk(LinkDesk)
    case briefMe
    case note(String)
    // From the companion (0.9.2).
    case makeAction(String)
    case setProject(String?)
    case answered(String, Bool)
    case ask(String, Bool)
    case speaker(String)
    case file(LinkFile)
    case save(String)
    // 0.31. An older version skips what it doesn't know.
    case briefFrom(String)
    case thumb(UUID, Bool?)
    case change(ChatChange)
    case retry(UUID)
    case end
    // 0.53
    case noteThis(UUID?)
    case onItem(UUID)
    case onItemNamed(String)
    case setNote(UUID, ItemNote)
    case moveNote(UUID, UUID)
    case agenda([MeetingItem])
    /// Its name, typed or from the calendar with when that meeting starts (0.62.1).
    case named(String, Date?)
    /// From the recording device: it's over. The meeting, or nil when nothing was kept.
    case ended(UUID?)

    static func encode(_ m: LinkMessage) -> Data? { try? JSONEncoder().encode(m) }
    static func decode(_ d: Data) -> LinkMessage? { try? JSONDecoder().decode(LinkMessage.self, from: d) }
}

/// A photo or file added on the companion: it goes to the recording device, which keeps it with the meeting.
struct LinkFile: Codable, Equatable {
    var name: String
    var type: String
    var data: Data
}

/// Links an iPad or Mac to a meeting recording on another device, directly over Wi-Fi or Bluetooth (like AirDrop).
/// No server and no internet. A device joins only with the 4-digit code shown on the recording device.
/// This is the only file allowed to use Multipeer Connectivity (privacy guard rule 5).
@MainActor
final class DeviceLink: NSObject, ObservableObject {
    static let shared = DeviceLink()
    /// A label with no meaning, so it doesn't name the app to others nearby (0.31). Info.plist lists the same one. Nothing is announced until the user taps
    /// Show on another device (his call, 2026-12-27: a code each time, no finding by itself).
    nonisolated static let serviceType = "nb7k2"

    enum Role { case idle, hosting, joining, joined }

    @Published private(set) var role: Role = .idle
    @Published private(set) var code = ""
    @Published private(set) var connectedNames: [String] = []
    @Published private(set) var nearby: [MCPeerID] = []
    @Published private(set) var state: LinkState?
    @Published var problem: String?

    private let me = MCPeerID(displayName: Platform.deviceWord)
    private var mc: MCSession?
    private var advertiser: MCNearbyServiceAdvertiser?
    private var browser: MCNearbyServiceBrowser?
    private weak var hostSession: MeetingSession?
    private var pushTimer: Timer?
    private var lastSent: LinkState?
    private var lastDesk: LinkDesk?
    private var ticks = 0
    /// The companion's last desk, merged into each light state.
    private var desk: LinkDesk?
    /// The companion's way back after a drop (0.9.2): the host it joined and the code that worked. Set only once
    /// the code was accepted, matched by the host's peer ID, and tried once per drop (Fable 0.9.2 #4).
    private var pendingHost: MCPeerID?
    private var pendingCode: String?
    private var rejoinPeer: MCPeerID?
    private var rejoinCode: String?
    private var rejoinTried = false
    /// What the companion added while the link was down, sent when it's back (0.9.2).
    private var waiting: [LinkMessage] = []
    @Published private(set) var waitingCount = 0
    /// Wrong codes since the code was shown; after `maxWrongCodes` a new code replaces it.
    private var wrongCodes = 0
    nonisolated static let maxWrongCodes = 5

    /// The meeting that just ended on the other device; an empty one was thrown away (0.31).
    struct Ended: Equatable {
        var id: UUID?
        var title: String
        /// What was written or added while the link was down and never reached it.
        var unsent: [String] = []
        /// The user closed it here while things still waited. Whether the meeting is over isn't known.
        var left = false
    }
    @Published var ended: Ended?
    /// The meeting that just ended here, and the larger device that was following it: its after-meeting steps opened there (0.76).
    private(set) var wentTo: (meeting: UUID, device: String)?

    /// An iPhone hands the steps to an iPad or Mac only when its summary can reach that device, which takes iCloud.
    nonisolated static func takesOver(from here: String, followers: [String], synced: Bool) -> String? {
        guard synced, here == "iPhone" else { return nil }
        return followers.first { $0 == "Mac" } ?? followers.first { $0 == "iPad" }
    }
    /// The link dropped and couldn't come back by itself: the code is asked for again, and what waited is kept.
    @Published private(set) var needsCode = false
    /// The device being followed. Others following the same recording are linked to this one too, and don't count.
    private var hostPeer: MCPeerID?

    // MARK: Recording device

    /// Shows a new code and lets a companion with that code join this meeting.
    func host(_ session: MeetingSession) {
        // Already showing this meeting: keep the code and any device that's connected.
        if role == .hosting, hostSession === session { return }
        stop()
        hostSession = session
        code = Self.newCode()
        let s = makeSession()
        let a = MCNearbyServiceAdvertiser(peer: me, discoveryInfo: nil, // the meeting's title is never announced to the network
                                          serviceType: Self.serviceType)
        a.delegate = self
        a.startAdvertisingPeer()
        advertiser = a
        mc = s
        role = .hosting
        pushTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in
            Task { @MainActor in DeviceLink.shared.pushState() }
        }
    }

    private func pushState() {
        guard role == .hosting, let s = hostSession, let mc, !mc.connectedPeers.isEmpty else { return }
        ticks += 1
        // The light state every second (what's heard changes); the desk every 3 seconds, or at once after a change
        // from the companion or a new device, and only when it differs.
        if lastDesk == nil || ticks % 3 == 0 {
            let d = Self.snapshot(s).desk
            if d != lastDesk, let data = LinkMessage.encode(.desk(d)) {
                try? mc.send(data, toPeers: mc.connectedPeers, with: .reliable)
                lastDesk = d
            }
        }
        let st = Self.lightSnapshot(s)
        guard st != lastSent, let data = LinkMessage.encode(.state(st)) else { return }
        try? mc.send(data, toPeers: mc.connectedPeers, with: .reliable)
        lastSent = st
    }

    /// The meeting is over: the other devices hear which one, then the link closes.
    func finish(_ session: MeetingSession, kept meeting: UUID?) {
        guard role == .hosting, hostSession === session else { return }
        if let mc, !mc.connectedPeers.isEmpty, let data = LinkMessage.encode(.ended(meeting)) { try? mc.send(data, toPeers: mc.connectedPeers, with: .reliable) }
        let old = mc
        wentTo = meeting.flatMap { id in Self.takesOver(from: Platform.deviceWord, followers: old?.connectedPeers.map(\.displayName) ?? [], synced: CloudSync.isOn).map { (id, $0) } }
        mc = nil
        old?.delegate = nil
        stop()
        // What was just sent needs a moment to leave.
        Task { try? await Task.sleep(nanoseconds: 1_500_000_000); retire(old) }
    }

    /// Sends the desk at the next tick (after the companion changed something).
    private func deskChanged() { lastDesk = nil }

    static func lightSnapshot(_ s: MeetingSession) -> LinkState {
        let lapBriefs = s.meeting.laps.compactMap { l in l.briefData.map { (l.endedAt, "Just now", $0) } }
        let rebriefs = s.meeting.rebriefs.compactMap { r in r.briefData.map { (r.createdAt, r.label, $0) } }
        let latest = (lapBriefs + rebriefs).max { $0.0 < $1.0 }
        let notes = s.meeting.laps.flatMap { $0.notes ?? [] } + s.pendingNotes
        let words = s.transcriber.settledPieces.joined(separator: " ")
        let tail = words.split(separator: " ").suffix(30).joined(separator: " ")
        var st = LinkState(title: s.meeting.title, label: latest?.1 ?? "Listening", brief: latest?.2,
                           hearing: [tail, s.transcriber.draft].filter { !$0.isEmpty }.joined(separator: " "),
                           working: !s.working.isEmpty, listening: s.isListening, notes: notes)
        st.notice = s.notice
        st.startedAt = s.meeting.startedAt
        st.meeting = s.meeting.id
        st.noteWriting = s.noteWriting ? true : nil
        st.trouble = trouble(s)
        #if os(iOS)
        st.readsAloud = AppSettings.speakBriefs ? true : nil
        #endif
        return st
    }

    static func snapshot(_ s: MeetingSession) -> LinkState {
        let lapBriefs = s.meeting.laps.compactMap { l in l.briefData.map { (l.endedAt, "Just now", $0) } }
        let rebriefs = s.meeting.rebriefs.compactMap { r in r.briefData.map { (r.createdAt, r.label, $0) } }
        let latest = (lapBriefs + rebriefs).max { $0.0 < $1.0 }
        let notes = s.meeting.laps.flatMap { $0.notes ?? [] } + s.pendingNotes
        let words = s.transcriber.settledPieces.joined(separator: " ")
        let tail = words.split(separator: " ").suffix(30).joined(separator: " ")
        var st = LinkState(title: s.meeting.title, label: latest?.1 ?? "Listening", brief: latest?.2,
                           hearing: [tail, s.transcriber.draft].filter { !$0.isEmpty }.joined(separator: " "),
                           working: !s.working.isEmpty, listening: s.isListening, notes: notes)
        let laps = s.meeting.laps.filter { $0.briefData != nil || $0.briefError != nil }.map { LinkEntry(id: $0.id, at: $0.endedAt, label: "Brief", data: $0.briefData, notes: $0.notes, error: $0.briefError) }
        let reb = s.meeting.rebriefs.filter { $0.briefData != nil || $0.error != nil }.map { LinkEntry(id: $0.id, at: $0.createdAt, label: $0.label, data: $0.briefData, error: $0.error) }
        let asks = (s.meeting.liveAsks ?? []).map { a in LinkEntry(id: a.id, at: a.askedAt, label: "You asked", question: a.question, data: a.answer, error: a.error, changes: a.changes) }
        st.entries = (laps + reb + asks).sorted { $0.at < $1.at }.map { e in
            var e = e
            e.up = s.store.learned.thumb(e.question == nil ? "brief" : "answer", e.id.uuidString)?.up
            return e
        }
        st.stops = s.stops.map { LinkStop(id: $0.id, at: $0.at, title: stopTitle($0)) }
        st.made = s.madeActions(notes)
        st.items = s.meeting.items
        st.noteOn = s.noteOn
        st.noteProblem = s.noteProblem
        st.project = s.focusProject ?? (s.coversAll ? MeetingFocus.allProjects : nil)
        st.wrap = s.meeting.wrap
        st.contextLine = s.contextLine
        st.suggested = s.suggestedProject
        st.choices = MeetingFocus.choices(projects: s.store.projects, meetings: s.store.keptMeetings)
        st.open = s.stillOpen.map { LinkOpen(text: $0.text, kind: $0.kind.rawValue, since: $0.since, who: $0.kind == .action ? $0.who : s.canAnswer($0), answered: s.isAnswered($0)) }
        st.speakers = s.speakerChoices
        st.saved = s.meeting.savedForLater
        st.talking = s.pendingSpeakers
        st.notice = s.notice
        st.startedAt = s.meeting.startedAt
        st.meeting = s.meeting.id
        st.noteWriting = s.noteWriting ? true : nil
        st.trouble = trouble(s)
        #if os(iOS)
        st.readsAloud = AppSettings.speakBriefs ? true : nil
        #endif
        return st
    }

    private static func trouble(_ s: MeetingSession) -> String? {
        guard !Demo.isOn, s.isListening else { return nil }
        if let p = s.transcriber.problem { return p }
        switch s.transcriber.hearing(at: Date()) {
        case .clear: return nil
        case .quiet: return "Too quiet. Move the \(Platform.deviceWord) closer."
        case .soundNoWords: return "Hearing sound, not words"
        }
    }

    static func stopTitle(_ s: MeetingSession.Stop) -> String {
        switch s {
        case .mark(let b): return "\u{201C}\(b.words)\u{201D}"
        case .lastBrief: return "Since your last brief"
        case .whole: return "The whole meeting"
        }
    }

    // MARK: Companion device

    /// Looks for devices recording a meeting nearby.
    func browse() {
        stop()
        ended = nil
        let s = makeSession()
        let b = MCNearbyServiceBrowser(peer: me, serviceType: Self.serviceType)
        b.delegate = self
        b.startBrowsingForPeers()
        browser = b
        mc = s
        role = .joining
    }

    func join(_ peer: MCPeerID, code: String) {
        guard let mc, let browser else { return }
        problem = nil
        pendingHost = peer
        pendingCode = code
        browser.invitePeer(peer, to: mc, withContext: Data(code.utf8), timeout: 20)
    }

    /// After a drop, the companion asks the same host again with the code that worked, once, on a fresh session
    /// (0.9.2). A host that restarted has a new code and a new peer ID, so this never sends the code elsewhere.
    fileprivate func rejoinIfKnown(_ peer: MCPeerID) {
        guard role == .joining, !rejoinTried, let target = rejoinPeer, peer == target, let code = rejoinCode,
              let browser else { return }
        rejoinTried = true
        retire(mc)
        let s = makeSession()
        mc = s
        pendingHost = peer
        pendingCode = code
        browser.invitePeer(peer, to: s, withContext: Data(code.utf8), timeout: 20)
    }

    /// The host said no or didn't answer: the companion stops trying and asks for the code again.
    fileprivate func inviteEnded(_ peer: MCPeerID) {
        guard role == .joining, peer == pendingHost else { return }
        let tried = pendingCode
        pendingHost = nil
        pendingCode = nil
        if rejoinTried, !needsCode {
            rejoinPeer = nil
            rejoinCode = nil
            problem = "Join again with the code on the recording device."
            needsCode = true
        } else if tried != nil {
            problem = "That code didn\u{2019}t work. Check it on the recording device."
        }
    }

    /// Sample screens: as if a meeting were recording on the user's iPhone.
    func pretend(_ s: MeetingSession, left: Bool = false) {
        guard Demo.isOn else { return }
        connectedNames = ["iPhone"]
        role = .joined
        state = Self.snapshot(s)
        if left {
            waiting = [.note("Ask Dana about the form"), .ask("Who approves the cutover?", false)]
            _ = leave()
        }
    }

    func briefMe() { send(.briefMe) }
    func addNote(_ text: String) { send(.note(text)) }
    func makeAction(_ text: String) { send(.makeAction(text)) }
    func setProject(_ p: String?) { send(.setProject(p)) }
    func setAnswered(_ text: String, _ on: Bool) { send(.answered(text, on)) }
    func ask(_ q: String, project: Bool) { send(.ask(q, project)) }
    func speaker(_ name: String) { send(.speaker(name)) }
    func save(_ text: String) { send(.save(text)) }
    func brief(from stop: String) { send(.briefFrom(stop)) }
    func thumb(_ entry: UUID, _ up: Bool?) { send(.thumb(entry, up)) }
    func keepChange(_ c: ChatChange) { send(.change(c)) }
    func retry(_ entry: UUID) { send(.retry(entry)) }
    func endMeeting() { send(.end) }
    func noteThis(_ another: UUID? = nil) { send(.noteThis(another)) }
    func onItem(_ id: UUID) { send(.onItem(id)) }
    func onItem(named line: String) { send(.onItemNamed(line)) }
    func setNote(_ id: UUID, _ n: ItemNote) { send(.setNote(id, n)) }
    func moveNote(_ from: UUID, to: UUID) { send(.moveNote(from, to)) }
    func setAgenda(_ items: [MeetingItem]) { send(.agenda(items)) }
    func name(_ title: String, start: Date? = nil) { send(.named(title, start)) }
    /// Photos go scaled (as the recording device keeps them); other files up to 5 MB, since the link is slow and a
    /// waiting file is held in memory (Fable 0.9.2 #10). Returns false with a reason in `problem`.
    @discardableResult
    func addFile(name: String, type: String, data: Data) -> Bool {
        if let jpeg = PhotoStore.scaledJPEG(data) {
            send(.file(LinkFile(name: name, type: "public.jpeg", data: jpeg)))
            return true
        }
        guard data.count <= Self.maxLinkFile else {
            problem = "That file is too big to send over the link (5 MB at most). Add it on the recording device."
            return false
        }
        send(.file(LinkFile(name: name, type: type, data: data)))
        return true
    }
    nonisolated static let maxLinkFile = 5_000_000

    /// Sends now, or keeps it until the link is back. A brief request or a speaker tap isn't kept (it would be
    /// stale), and at most 30 things wait.
    private func send(_ m: LinkMessage) {
        guard let mc, let host = hostPeer, mc.connectedPeers.contains(host), let data = LinkMessage.encode(m),
              (try? mc.send(data, toPeers: [host], with: .reliable)) != nil else {
            if role == .joined || role == .joining, Self.keepsWhileApart(m), waiting.count < 30 {
                waiting.append(m)
                waitingCount = waiting.count
            }
            return
        }
    }

    nonisolated static func keepsWhileApart(_ m: LinkMessage) -> Bool {
        switch m {
        case .briefMe, .briefFrom, .noteThis, .onItem, .retry, .end, .ended, .speaker, .state, .desk: return false
        default: return true
        }
    }

    /// The user closes the meeting here. True when things still waited: they're shown to copy before it closes.
    func leave() -> Bool {
        let left = Self.unsent(waiting)
        guard ended == nil, !left.isEmpty else { return false }
        let e = Ended(id: state?.meeting, title: state?.title ?? "", unsent: left, left: true)
        stop()
        ended = e
        return true
    }

    /// What the user wrote or added that never got through, in words they can read and copy. Taps (answered, a thumb) aren't listed.
    nonisolated static func unsent(_ list: [LinkMessage]) -> [String] {
        list.compactMap { m in
            switch m {
            case .note(let t), .makeAction(let t), .ask(let t, _), .save(let t): return t
            case .file(let f): return "Not added: \(f.name)"
            case .setNote(_, let n): return ([n.decision] + n.lines).joined(separator: "\n")
            case .onItemNamed(let t): return t
            case .agenda(let items): return items.map(\.name).joined(separator: "\n")
            default: return nil
            }
        }
    }

    private func flushWaiting() {
        guard let mc, !mc.connectedPeers.isEmpty, !waiting.isEmpty else { return }
        let list = waiting
        waiting = []
        waitingCount = 0
        for m in list { send(m) }
    }

    // MARK: Both

    func stop() {
        pushTimer?.invalidate()
        pushTimer = nil
        advertiser?.stopAdvertisingPeer()
        advertiser = nil
        browser?.stopBrowsingForPeers()
        browser = nil
        retire(mc)
        mc = nil
        hostSession = nil
        hostPeer = nil
        needsCode = false
        lastSent = nil
        lastDesk = nil
        desk = nil
        ticks = 0
        state = nil
        pendingHost = nil
        pendingCode = nil
        rejoinPeer = nil
        rejoinCode = nil
        rejoinTried = false
        waiting = []
        waitingCount = 0
        nearby = []
        connectedNames = []
        code = ""
        wrongCodes = 0
        problem = nil
        role = .idle
    }

    fileprivate func isCurrent(_ which: ObjectIdentifier) -> Bool { mc.map(ObjectIdentifier.init) == which }

    /// Closes a connection that's no longer used. It stops reporting here first, and is kept for a few seconds:
    /// it can still be calling back from its own thread, and letting it go in the middle of that closed the app
    /// (a crash report from 0.72 on the Mac; fixed in 0.75).
    private func retire(_ old: MCSession?) {
        guard let old else { return }
        old.delegate = nil
        old.disconnect()
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            withExtendedLifetime(old) {}
        }
    }

    private func makeSession() -> MCSession {
        let s = MCSession(peer: me, securityIdentity: nil, encryptionPreference: .required)
        s.delegate = self
        return s
    }

    nonisolated static func newCode() -> String { String(format: "%04d", Int.random(in: 0...9999)) }

    /// A companion's invitation carries the code it typed; only an exact match joins.
    nonisolated static func accepts(context: Data?, code: String) -> Bool {
        guard !code.isEmpty, let context, let typed = String(data: context, encoding: .utf8) else { return false }
        return typed.trimmingCharacters(in: .whitespaces) == code
    }

    fileprivate func handle(_ message: LinkMessage) {
        switch message {
        case .state(let s):
            guard role != .hosting else { return }
            // A 0.9.1 host sends everything in one state; a 0.9.2 host sends the desk on its own.
            // A code for another meeting was typed after a drop: what was written for the first must not land in this one.
            if let was = state?.meeting, let now = s.meeting, was != now {
                let unsent = Self.unsent(waiting)
                let title = state?.title ?? ""
                waiting = []
                waitingCount = 0
                if !unsent.isEmpty { stop(); ended = Ended(id: was, title: title, unsent: unsent); return }
            }
            state = s.entries != nil ? s : s.with(desk)
            flushWaiting()
        case .desk(let d):
            guard role != .hosting else { return }
            desk = d
            state = state?.with(d)
        case .briefMe:
            guard role == .hosting, let session = hostSession else { return }
            Task { await session.lap() }
        case .note(let t):
            guard role == .hosting else { return }
            hostSession?.addNote(t)
            deskChanged()
        case .makeAction(let t):
            guard role == .hosting else { return }
            hostSession?.makeAction(fromNote: t)
            deskChanged()
        case .setProject(let p):
            guard role == .hosting else { return }
            hostSession?.setProject(p)
            deskChanged()
        case .answered(let t, let on):
            guard role == .hosting, let s = hostSession, let i = s.stillOpen.first(where: { $0.text == t }) else { return }
            s.setAnswered(i, on)
            deskChanged()
        case .ask(let q, let project):
            guard role == .hosting else { return }
            hostSession?.ask(q, includePast: project)
            deskChanged()
        case .speaker(let name):
            guard role == .hosting else { return }
            hostSession?.tagSpeaker(name)
            deskChanged()
        case .file(let f):
            guard role == .hosting else { return }
            hostSession?.addFile(name: f.name, type: f.type, data: f.data)
            deskChanged()
        case .save(let t):
            guard role == .hosting else { return }
            hostSession?.toggleSaved(t)
            deskChanged()
        case .briefFrom(let id):
            guard role == .hosting, let s = hostSession, let stop = s.stops.first(where: { $0.id == id }) else { return }
            Task { await s.brief(from: stop) }
        case .thumb(let id, let up):
            guard role == .hosting else { return }
            hostSession?.rate(id, up)
            deskChanged()
        case .change(let c):
            guard role == .hosting else { return }
            hostSession?.keepChange(c)
            deskChanged()
        case .retry(let id):
            guard role == .hosting else { return }
            hostSession?.tryAgain(id)
            deskChanged()
        case .noteThis(let id):
            guard role == .hosting else { return }
            hostSession?.noteThis(another: id)
            deskChanged()
        case .onItem(let id):
            guard role == .hosting else { return }
            hostSession?.setItem(id)
            deskChanged()
        case .onItemNamed(let line):
            guard role == .hosting else { return }
            hostSession?.setItem(named: line)
            deskChanged()
        case .setNote(let id, let n):
            guard role == .hosting else { return }
            hostSession?.setNote(id, n)
            deskChanged()
        case .moveNote(let a, let b):
            guard role == .hosting else { return }
            hostSession?.moveNote(a, to: b)
            deskChanged()
        case .agenda(let items):
            guard role == .hosting else { return }
            hostSession?.setAgenda(items)
            deskChanged()
        case .named(let title, let start):
            guard role == .hosting, let s = hostSession else { return }
            if let start { s.use(CalendarReminders.shared.todaysMeetings().first { $0.title == title && abs($0.start.timeIntervalSince(start)) < 60 } ?? UpcomingMeeting(title: title, start: start, end: nil, people: 0)) } else { s.rename(title) }
            deskChanged()
        case .end:
            guard role == .hosting, let s = hostSession, s.isListening else { return }
            Task { await s.endFromAfar() }
        case .ended(let id):
            guard role != .hosting else { return }
            let title = state?.title ?? ""
            stop()
            ended = Ended(id: id, title: title)
        }
    }

    fileprivate func peersChanged(_ peer: MCPeerID, _ change: MCSessionState) {
        if role == .hosting {
            connectedNames = mc?.connectedPeers.map(\.displayName) ?? []
        } else if change == .connected, peer == pendingHost, role == .joining {
            hostPeer = peer
            // This connection sends its own desk, before its first state. An earlier meeting's must not show in this one.
            desk = nil
            connectedNames = [peer.displayName]
            role = .joined
            problem = nil
            // The code worked: keep it for a rejoin after a drop. What waited goes once it's clear this is the same meeting.
            if let c = pendingCode { rejoinPeer = peer; rejoinCode = c }
            pendingHost = nil
            pendingCode = nil
            rejoinTried = false
            needsCode = false
        } else if change == .notConnected, role == .joining {
            inviteEnded(peer)
        } else if change == .notConnected, role == .joined, peer == hostPeer {
            connectedNames = []
            problem = rejoinPeer == nil ? "Disconnected from the recording device." : "Reconnecting to the recording device\u{2026}"
            role = .joining
            rejoinTried = false
            if let p = nearby.first(where: { $0 == rejoinPeer }) { rejoinIfKnown(p) }
        }
        // A new companion gets the full state and desk.
        lastSent = nil
        lastDesk = nil
    }
}

extension DeviceLink: MCSessionDelegate {
    nonisolated func session(_ session: MCSession, peer peerID: MCPeerID, didChange state: MCSessionState) {
        // Only which connection it was, never the connection itself: it may be closing right now (see retire).
        let which = ObjectIdentifier(session)
        Task { @MainActor in
            guard DeviceLink.shared.isCurrent(which) else { return }
            DeviceLink.shared.peersChanged(peerID, state)
        }
    }

    nonisolated func session(_ session: MCSession, didReceive data: Data, fromPeer peerID: MCPeerID) {
        guard let m = LinkMessage.decode(data) else { return }
        let which = ObjectIdentifier(session)
        Task { @MainActor in
            let link = DeviceLink.shared
            // An older connection's last words aren't this one's, and only the recording device is followed.
            guard link.isCurrent(which), link.role == .hosting || peerID == link.hostPeer else { return }
            link.handle(m)
        }
    }

    nonisolated func session(_ session: MCSession, didReceive stream: InputStream, withName streamName: String, fromPeer peerID: MCPeerID) {}
    nonisolated func session(_ session: MCSession, didStartReceivingResourceWithName resourceName: String, fromPeer peerID: MCPeerID, with progress: Progress) {}
    nonisolated func session(_ session: MCSession, didFinishReceivingResourceWithName resourceName: String, fromPeer peerID: MCPeerID, at localURL: URL?, withError error: Error?) {}
}

extension DeviceLink: MCNearbyServiceAdvertiserDelegate {
    nonisolated func advertiser(_ advertiser: MCNearbyServiceAdvertiser, didReceiveInvitationFromPeer peerID: MCPeerID,
                                withContext context: Data?, invitationHandler: @escaping (Bool, MCSession?) -> Void) {
        Task { @MainActor in
            let link = DeviceLink.shared
            let ok = DeviceLink.accepts(context: context, code: link.code)
            invitationHandler(ok, ok ? link.mc : nil)
            if ok {
                link.wrongCodes = 0
            } else {
                link.wrongCodes += 1
                if link.wrongCodes >= DeviceLink.maxWrongCodes {
                    link.code = DeviceLink.newCode()
                    link.wrongCodes = 0
                    link.problem = "Several wrong codes were tried, so here's a new one."
                }
            }
        }
    }

    nonisolated func advertiser(_ advertiser: MCNearbyServiceAdvertiser, didNotStartAdvertisingPeer error: Error) {
        Task { @MainActor in DeviceLink.shared.problem = "Couldn't show this meeting to other devices. Check Local Network in Settings, Jonas." }
    }
}

extension DeviceLink: MCNearbyServiceBrowserDelegate {
    nonisolated func browser(_ browser: MCNearbyServiceBrowser, foundPeer peerID: MCPeerID, withDiscoveryInfo info: [String: String]?) {
        Task { @MainActor in
            let link = DeviceLink.shared
            if !link.nearby.contains(peerID) { link.nearby.append(peerID) }
            link.rejoinIfKnown(peerID)
        }
    }

    nonisolated func browser(_ browser: MCNearbyServiceBrowser, lostPeer peerID: MCPeerID) {
        Task { @MainActor in DeviceLink.shared.nearby.removeAll { $0 == peerID } }
    }

    nonisolated func browser(_ browser: MCNearbyServiceBrowser, didNotStartBrowsingForPeers error: Error) {
        Task { @MainActor in DeviceLink.shared.problem = "Couldn't look for nearby devices. Check Local Network in Settings, Jonas." }
    }
}

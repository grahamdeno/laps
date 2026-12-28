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
    /// The recording device: "iPhone". Sent only once linked.
    var device: String? = nil
    /// Something wrong with what it's hearing ("Too quiet…"), in the recording device's words.
    var trouble: String? = nil
    var stops: [LinkStop]? = nil
    /// Notes already made into actions.
    var made: [String]? = nil

    /// The light part sent every second; the desk fields go separately, only when they change (Fable 0.9.2 #3).
    var light: LinkState {
        var s = self
        s.entries = nil; s.project = nil; s.contextLine = nil; s.suggested = nil; s.choices = nil
        s.open = nil; s.speakers = nil; s.saved = nil; s.talking = nil; s.stops = nil; s.made = nil
        return s
    }
    var desk: LinkDesk {
        LinkDesk(entries: entries ?? [], project: project, contextLine: contextLine, suggested: suggested, choices: choices ?? [],
                 open: open ?? [], speakers: speakers ?? [], saved: saved ?? [], talking: talking ?? [], stops: stops, made: made)
    }
    func with(_ d: LinkDesk?) -> LinkState {
        guard let d else { return self }
        var s = self
        s.entries = d.entries; s.project = d.project; s.contextLine = d.contextLine; s.suggested = d.suggested
        s.choices = d.choices; s.open = d.open; s.speakers = d.speakers; s.saved = d.saved; s.talking = d.talking
        s.stops = d.stops; s.made = d.made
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
    /// The first thing a joining device says: "iPad".
    case hello(String)
    /// The meeting is on that device's screen, or was put away.
    case opened(Bool)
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
/// No server and no internet. The user's own devices know each other through a secret in iCloud Keychain and find each other by themselves (0.31,
/// `LinkPass`, `LinkSeal`); any other device joins only with the 4-digit code shown on the recording device.
/// This is the only file allowed to use Multipeer Connectivity (privacy guard rule 5).
@MainActor
final class DeviceLink: NSObject, ObservableObject {
    static let shared = DeviceLink()
    /// What's announced says nothing: a label with no meaning, random letters for a name, and it stops once a device has joined (his call, 2026-12-27).
    /// Info.plist lists the same label.
    nonisolated static let serviceType = "nb7k2"
    nonisolated static func newLetters() -> String { String((0..<3).map { _ in "ABCDEFGHJKLMNPQRSTUVWXYZ".randomElement() ?? "A" }) }

    /// Watching: looking for the user's own devices, with nothing on screen.
    enum Role { case idle, watching, hosting, joining, joined }

    @Published private(set) var role: Role = .idle
    @Published private(set) var code = ""
    @Published private(set) var connectedNames: [String] = []
    @Published private(set) var nearby: [MCPeerID] = []
    @Published private(set) var state: LinkState?
    @Published var problem: String?

    /// New letters for every recording and every search.
    private var me = MCPeerID(displayName: DeviceLink.newLetters())
    /// This device's letters, for someone picking it on a device that needs the code.
    var letters: String { me.displayName }
    /// The kind of device each one says it is, once linked.
    private var words: [MCPeerID: String] = [:]
    /// How long the signal runs with nobody joining. Nil: until a device that dropped is back.
    private var quietAt: Date?
    @Published private(set) var isSignalling = false
    nonisolated static let signalFor: TimeInterval = 120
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

    // The user's own devices (0.31).
    /// Its meeting screen is open here. Without it the link still runs, so the bar can name the meeting and opening is instant.
    @Published var isOpen = false {
        didSet { if isOpen != oldValue { send(.opened(isOpen)) } }
    }
    /// The devices with this meeting on their screen.
    private var openOn: Set<MCPeerID> = []
    /// The meeting that just ended on the other device; an empty one was thrown away.
    struct Ended: Equatable {
        var id: UUID?
        var title: String
        /// Notes written while the link was down that never reached it.
        var unsent: [String] = []
    }
    @Published var ended: Ended?
    private var hostNumber = Data()
    private var usedNumbers: Set<Data> = []
    private var seals: [MCPeerID: LinkSeal] = [:]
    /// Devices let in with the typed code: their messages aren't sealed, beyond what Apple's link does.
    private var byCode: Set<MCPeerID> = []
    /// The user's own devices recording nearby, with the number each announced.
    private var ownNearby: [MCPeerID: Data] = [:]
    private var hostPeer: MCPeerID?
    private var invitedAt = Date.distantPast
    private var watchTimer: Timer?
    private var secret: Data?

    /// The switch in Settings, Meetings.
    nonisolated static var findsOwn: Bool {
        get { UserDefaults.standard.object(forKey: "ownDevicesLink") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "ownDevicesLink") }
    }

    // MARK: Recording device

    /// Shows a new code and lets a companion with that code join this meeting.
    func host(_ session: MeetingSession) {
        // Already showing this meeting: keep the code and any device that's connected.
        if role != .hosting || hostSession !== session { openTo(session) } else { signal(for: Self.signalFor) }
        if code.isEmpty { code = Self.newCode() }
    }

    /// Lets the user's own devices find this meeting, when there are any (0.31). No code is shown.
    func hostForOwn(_ session: MeetingSession) {
        guard !Demo.isOn, ready() else { return }
        openTo(session)
    }

    /// Another device of the user's has the app, and the secret is here.
    private func ready() -> Bool {
        guard Self.findsOwn, !Keychain.otherDevices(than: Platform.deviceWord).isEmpty else { return false }
        secret = Keychain.ownDevicesSecret()
        return secret != nil
    }

    private func openTo(_ session: MeetingSession) {
        stop()
        hostSession = session
        if Self.findsOwn { secret = Keychain.ownDevicesSecret() }
        hostNumber = LinkPass.nonce()
        me = MCPeerID(displayName: Self.newLetters())
        mc = makeSession()
        role = .hosting
        signal(for: Self.signalFor)
        pushTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in
            Task { @MainActor in DeviceLink.shared.pushState() }
        }
    }

    /// Lets other devices find this recording, for a while or until one that dropped is back.
    private func signal(for time: TimeInterval?) {
        quietAt = time.map { Date().addingTimeInterval($0) }
        guard advertiser == nil else { return }
        let a = MCNearbyServiceAdvertiser(peer: me, discoveryInfo: secret.map { LinkPass.announce(hostNumber, secret: $0) }, serviceType: Self.serviceType)
        a.delegate = self
        a.startAdvertisingPeer()
        advertiser = a
        isSignalling = true
    }

    private func goQuiet() {
        advertiser?.stopAdvertisingPeer()
        advertiser = nil
        quietAt = nil
        isSignalling = false
    }

    private func pushState() {
        if role == .hosting, let q = quietAt, Date() > q { goQuiet() }
        guard role == .hosting, let s = hostSession, let mc, !mc.connectedPeers.isEmpty else { return }
        ticks += 1
        // The light state every second (what's heard changes); the desk every 3 seconds, or at once after a change
        // from the companion or a new device, and only when it differs.
        if lastDesk == nil || ticks % 3 == 0 {
            let d = Self.snapshot(s).desk
            if d != lastDesk {
                give(.desk(d))
                lastDesk = d
            }
        }
        let st = Self.lightSnapshot(s)
        guard st != lastSent else { return }
        give(.state(st))
        lastSent = st
    }

    /// From the recording device to each device following, sealed for the user's own.
    private func give(_ m: LinkMessage) {
        guard let mc, let data = LinkMessage.encode(m) else { return }
        for p in mc.connectedPeers {
            if seals[p] != nil { if let d = seals[p]?.seal(data) { try? mc.send(d, toPeers: [p], with: .reliable) } }
            else if byCode.contains(p) { try? mc.send(data, toPeers: [p], with: .reliable) }
        }
    }

    /// The meeting is over: the other devices hear which one, then the link closes.
    func finish(_ session: MeetingSession, kept meeting: UUID?) {
        guard role == .hosting, hostSession === session else { return }
        give(.ended(meeting))
        let old = mc
        mc = nil
        old?.delegate = nil
        stop()
        // What was just sent needs a moment to leave.
        Task { try? await Task.sleep(nanoseconds: 1_500_000_000); old?.disconnect() }
        watch()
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
        st.device = Platform.deviceWord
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
        st.project = s.focusProject
        st.contextLine = s.contextLine
        st.suggested = s.suggestedProject
        st.choices = MeetingFocus.choices(projects: s.store.projects, meetings: s.store.keptMeetings)
        st.open = s.stillOpen.map { LinkOpen(text: $0.text, kind: $0.kind.rawValue, since: $0.since, who: $0.who, answered: s.isAnswered($0)) }
        st.speakers = s.speakerChoices
        st.saved = s.meeting.savedForLater
        st.talking = s.pendingSpeakers
        st.notice = s.notice
        st.startedAt = s.meeting.startedAt
        st.meeting = s.meeting.id
        st.device = Platform.deviceWord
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

    /// Looks for the user's own devices while the app is in front (0.31). Asks to use the local network only once another of them has the app.
    func watch() {
        guard !Demo.isOn, role == .idle || role == .watching else { return }
        guard ready() else { if role == .watching { stop() }; return }
        if role == .watching, browser != nil { return }
        look(.watching)
    }

    /// Back in front: iOS drops the link while the app is away, so the search starts again. An open meeting stays on screen.
    func wake() {
        switch role {
        case .idle: watch()
        case .watching: stop(); watch()
        case .joining where hostPeer != nil: search()
        case .joined:
            if let h = hostPeer, mc?.connectedPeers.contains(h) != true { peersChanged(h, .notConnected) }
        default: break
        }
    }

    /// Turned off in Settings. A meeting on screen, or one being recorded, carries on.
    func stopWatching() {
        if role == .watching || role == .joined && !isOpen { stop() }
        if role == .hosting, code.isEmpty { goQuiet() }
    }

    /// Starts the search again without losing the meeting on screen or what's waiting to be sent.
    private func search() {
        browser?.stopBrowsingForPeers()
        nearby = []
        ownNearby = [:]
        pendingHost = nil
        let b = MCNearbyServiceBrowser(peer: me, serviceType: Self.serviceType)
        b.delegate = self
        b.startBrowsingForPeers()
        browser = b
    }

    /// Looks for devices recording a meeting nearby, on the page where a code is typed.
    func browse() {
        // One of the user's own is already linked, or being looked for: nothing to start over.
        if role == .joined || role == .joining || (role == .watching && browser != nil) { return }
        if Self.findsOwn { secret = Keychain.ownDevicesSecret() }
        look(.joining)
    }

    private func look(_ as_: Role) {
        let keep = secret
        stop()
        secret = keep
        me = MCPeerID(displayName: Self.newLetters())
        let s = makeSession()
        let b = MCNearbyServiceBrowser(peer: me, serviceType: Self.serviceType)
        b.delegate = self
        b.startBrowsingForPeers()
        browser = b
        mc = s
        role = as_
        watchTimer = Timer.scheduledTimer(withTimeInterval: 4, repeats: true) { _ in
            Task { @MainActor in DeviceLink.shared.tick() }
        }
    }

    private func tick() {
        // Linked, yet nothing came: start over.
        if role == .joined, state == nil, Date().timeIntervalSince(invitedAt) > 10, !isOpen { stop(); watch(); return }
        joinOwn()
    }

    /// Joins one of the user's own devices that's recording, without a code, and again after a drop.
    private func joinOwn() {
        guard role == .watching || role == .joining, let secret, let browser else { return }
        // The one it was following first; an invitation gets 20 seconds.
        guard pendingHost == nil || Date().timeIntervalSince(invitedAt) > 22,
              let (peer, host) = ownNearby.first(where: { $0.key == hostPeer }) ?? (hostPeer == nil ? ownNearby.first : nil) else { return }
        mc?.delegate = nil
        mc?.disconnect()
        let s = makeSession(), join = LinkPass.nonce()
        mc = s
        seals = [peer: LinkSeal(secret: secret, host: host, join: join, hosting: false)]
        pendingHost = peer
        pendingCode = nil
        invitedAt = Date()
        browser.invitePeer(peer, to: s, withContext: LinkPass.ticket(host: host, join: join, secret: secret), timeout: 20)
    }

    /// Needs no code.
    func isOwn(_ peer: MCPeerID) -> Bool { ownNearby[peer] != nil }

    fileprivate func found(_ peer: MCPeerID, _ info: [String: String]?) {
        if !nearby.contains(peer) { nearby.append(peer) }
        if let secret, let host = LinkPass.own(info, secret: secret) {
            ownNearby[peer] = host
            // Another recording began while this one's link was down: the first is over, and nothing meant for it may land in the second.
            if role == .joining, isOpen, let h = hostPeer, h != peer, let s = state {
                let unsent = waiting.compactMap { m -> String? in if case .note(let t) = m { return t } else { return nil } }
                stop()
                ended = Ended(id: s.meeting, title: s.title, unsent: unsent)
                watch()
                return
            }
            joinOwn()
        } else { rejoinIfKnown(peer) }
    }

    fileprivate func lost(_ peer: MCPeerID) {
        nearby.removeAll { $0 == peer }
        ownNearby[peer] = nil
    }

    func join(_ peer: MCPeerID, code: String) {
        guard let mc, let browser else { return }
        problem = nil
        // One of the user's own needs no code.
        if ownNearby[peer] != nil { hostPeer = peer; joinOwn(); return }
        seals[peer] = nil
        invitedAt = Date()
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
        mc?.disconnect()
        let s = makeSession()
        mc = s
        pendingHost = peer
        pendingCode = code
        browser.invitePeer(peer, to: s, withContext: Data(code.utf8), timeout: 20)
    }

    /// The host said no or didn't answer: the companion stops trying and asks for the code again.
    fileprivate func inviteEnded(_ peer: MCPeerID) {
        guard role == .joining || role == .watching, peer == pendingHost else { return }
        pendingHost = nil
        pendingCode = nil
        if rejoinTried {
            rejoinPeer = nil
            rejoinCode = nil
            problem = "Join again with the code on the recording device."
        }
    }

    /// Sample screens: as if a meeting were recording on the user's iPhone.
    func pretend(_ s: MeetingSession) {
        guard Demo.isOn else { return }
        connectedNames = ["iPhone"]
        role = .joined
        state = Self.snapshot(s)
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
        guard let mc, let host = hostPeer, mc.connectedPeers.contains(host), let plain = LinkMessage.encode(m),
              let data = seals[host] == nil ? plain : seals[host]?.seal(plain),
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
        case .hello, .opened, .briefMe, .briefFrom, .retry, .end, .ended, .speaker, .state, .desk: return false
        default: return true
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
        watchTimer?.invalidate()
        watchTimer = nil
        seals = [:]
        byCode = []
        ownNearby = [:]
        usedNumbers = []
        hostNumber = Data()
        hostPeer = nil
        invitedAt = .distantPast
        secret = nil
        goQuiet()
        words = [:]
        openOn = []
        browser?.stopBrowsingForPeers()
        browser = nil
        mc?.delegate = nil
        mc?.disconnect()
        mc = nil
        hostSession = nil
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

    /// Lets in one of the user's own devices: a good ticket for this recording, used once.
    private func letIn(_ peer: MCPeerID, _ context: Data?) -> Bool {
        guard let secret, let t = context, let join = LinkPass.check(t, host: hostNumber, secret: secret), usedNumbers.insert(join).inserted else { return false }
        seals[peer] = LinkSeal(secret: secret, host: hostNumber, join: join, hosting: true)
        byCode.remove(peer)
        return true
    }

    /// What arrived, once it's known who sent it: sealed from the user's own devices, plain only from one let in by the code.
    fileprivate func received(_ data: Data, from peer: MCPeerID) {
        var plain: Data? = data
        if seals[peer] != nil { plain = seals[peer]?.open(data) } else if role == .hosting ? !byCode.contains(peer) : peer != hostPeer { plain = nil }
        guard let plain, let m = LinkMessage.decode(plain) else { return }
        if case .hello(let w) = m {
            guard role == .hosting else { return }
            words[peer] = ["iPhone", "iPad", "Mac"].contains(w) ? w : "other device"
            nameThem()
            settleDown()
            return
        }
        if case .opened(let on) = m {
            guard role == .hosting else { return }
            if on { openOn.insert(peer) } else { openOn.remove(peer) }
            settleDown()
            return
        }
        handle(m)
    }

    fileprivate func handle(_ message: LinkMessage) {
        switch message {
        case .state(let s):
            // A 0.9.1 host sends everything in one state; a 0.9.2 host sends the desk on its own.
            state = s.entries != nil ? s : s.with(desk)
            if let d = s.device, connectedNames != [d] { connectedNames = [d] }
        case .desk(let d):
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
        case .end:
            guard role == .hosting, let s = hostSession, s.isListening else { return }
            Task { await s.endFromAfar() }
        case .hello, .opened: break
        case .ended(let id):
            guard role != .hosting else { return }
            let title = state?.title ?? ""
            let open = isOpen
            stop()
            if open { ended = Ended(id: id, title: title) }
            watch()
        }
    }

    fileprivate func peersChanged(_ peer: MCPeerID, _ change: MCSessionState) {
        if role == .hosting {
            // A device let in by neither the code nor the secret isn't one of these.
            let known = seals[peer] != nil || byCode.contains(peer)
            nameThem()
            if known, change == .connected { settleDown() }
            // One that was following dropped off: findable until it's back.
            // One that only had the bar (it went to sleep, say) gets the usual two minutes.
            if known, change == .notConnected, words[peer] != nil { signal(for: openOn.remove(peer) == nil ? Self.signalFor : nil) }
            // A new companion gets the full state and desk.
            lastSent = nil
            lastDesk = nil
            return
        }
        // Following: only the recording device counts, not others that follow it too.
        if change == .connected, peer == pendingHost, role != .joined {
            hostPeer = peer
            connectedNames = ["other device"]
            role = .joined
            problem = nil
            // The code worked: keep it for a rejoin after a drop.
            if let c = pendingCode { rejoinPeer = peer; rejoinCode = c }
            pendingHost = nil
            pendingCode = nil
            rejoinTried = false
            send(.hello(Platform.deviceWord))
            if isOpen, ended == nil { send(.opened(true)) }
            flushWaiting()
        } else if change == .notConnected, role == .joining || role == .watching {
            inviteEnded(peer)
        } else if change == .notConnected, role == .joined, peer == hostPeer {
            connectedNames = []
            guard isOpen else {
                // Nothing on screen: the bar goes, and it looks again.
                stop()
                watch()
                return
            }
            problem = "Reconnecting to the recording device\u{2026}"
            role = .joining
            rejoinTried = false
            search()
        }
    }

    /// Quiet once the meeting is open on another device, or all the user's kinds of device are linked: an idle Mac must not use up the iPad's chance.
    private func settleDown() {
        let linked = mc?.connectedPeers ?? []
        let kinds = Set(linked.compactMap { words[$0] }), want = Set(secret == nil ? [] : Keychain.otherDevices(than: Platform.deviceWord))
        if linked.contains(where: { openOn.contains($0) || byCode.contains($0) }) || (!want.isEmpty && want.isSubset(of: kinds)) { goQuiet() }
    }

    private func nameThem() {
        connectedNames = (mc?.connectedPeers ?? []).filter { seals[$0] != nil || byCode.contains($0) }.map { words[$0] ?? "other device" }
    }

    /// The meeting screen closed here. One of the user's own stays linked, so the bar can bring it back; a device that typed a code lets go.
    func putDown() {
        isOpen = false
        guard role != .hosting else { return }
        if role == .joined, let h = hostPeer, seals[h] != nil { return }
        stop()
        watch()
    }
}

extension DeviceLink: MCSessionDelegate {
    nonisolated func session(_ session: MCSession, peer peerID: MCPeerID, didChange state: MCSessionState) {
        Task { @MainActor in
            guard session === DeviceLink.shared.mc else { return }
            DeviceLink.shared.peersChanged(peerID, state)
        }
    }

    nonisolated func session(_ session: MCSession, didReceive data: Data, fromPeer peerID: MCPeerID) {
        Task { @MainActor in
            // An older connection's last words are not this one's.
            guard session === DeviceLink.shared.mc else { return }
            DeviceLink.shared.received(data, from: peerID)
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
            if LinkPass.isTicket(context) {
                let ok = link.role == .hosting && link.letIn(peerID, context)
                invitationHandler(ok, ok ? link.mc : nil)
                return
            }
            let ok = link.role == .hosting && DeviceLink.accepts(context: context, code: link.code)
            if ok { link.byCode.insert(peerID); link.seals[peerID] = nil }
            invitationHandler(ok, ok ? link.mc : nil)
            if link.code.isEmpty { return }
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
        Task { @MainActor in if !DeviceLink.shared.code.isEmpty { DeviceLink.shared.problem = "Couldn't show this meeting to other devices. Check Local Network in Settings, Jonas." } }
    }
}

extension DeviceLink: MCNearbyServiceBrowserDelegate {
    nonisolated func browser(_ browser: MCNearbyServiceBrowser, foundPeer peerID: MCPeerID, withDiscoveryInfo info: [String: String]?) {
        Task { @MainActor in
            guard browser === DeviceLink.shared.browser else { return }
            DeviceLink.shared.found(peerID, info)
        }
    }

    nonisolated func browser(_ browser: MCNearbyServiceBrowser, lostPeer peerID: MCPeerID) {
        Task { @MainActor in
            guard browser === DeviceLink.shared.browser else { return }
            DeviceLink.shared.lost(peerID)
        }
    }

    nonisolated func browser(_ browser: MCNearbyServiceBrowser, didNotStartBrowsingForPeers error: Error) {
        Task { @MainActor in if DeviceLink.shared.role != .watching { DeviceLink.shared.problem = "Couldn't look for nearby devices. Check Local Network in Settings, Jonas." } }
    }
}

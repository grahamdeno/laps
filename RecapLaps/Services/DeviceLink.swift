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

    /// The light part sent every second; the desk fields go separately, only when they change (Fable 0.9.2 #3).
    var light: LinkState {
        var s = self
        s.entries = nil; s.project = nil; s.contextLine = nil; s.suggested = nil; s.choices = nil
        s.open = nil; s.speakers = nil; s.saved = nil; s.talking = nil
        return s
    }
    var desk: LinkDesk {
        LinkDesk(entries: entries ?? [], project: project, contextLine: contextLine, suggested: suggested, choices: choices ?? [],
                 open: open ?? [], speakers: speakers ?? [], saved: saved ?? [], talking: talking ?? [])
    }
    func with(_ d: LinkDesk?) -> LinkState {
        guard let d else { return self }
        var s = self
        s.entries = d.entries; s.project = d.project; s.contextLine = d.contextLine; s.suggested = d.suggested
        s.choices = d.choices; s.open = d.open; s.speakers = d.speakers; s.saved = d.saved; s.talking = d.talking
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
}

/// A brief or a question asked, as the companion shows it in the timeline.
struct LinkEntry: Codable, Equatable, Identifiable {
    var id: UUID
    var at: Date
    var label: String
    var question: String?
    var data: BriefData?
    var notes: [String]? = nil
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
    nonisolated static let serviceType = "recaplaps"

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
        let laps = s.meeting.laps.compactMap { l in l.briefData.map { LinkEntry(id: l.id, at: l.endedAt, label: "Brief", data: $0, notes: l.notes) } }
        let reb = s.meeting.rebriefs.compactMap { r in r.briefData.map { LinkEntry(id: r.id, at: r.createdAt, label: r.label, data: $0) } }
        let asks = (s.meeting.liveAsks ?? []).map { a in LinkEntry(id: a.id, at: a.askedAt, label: "You asked", question: a.question, data: a.answer) }
        st.entries = (laps + reb + asks).sorted { $0.at < $1.at }
        st.project = s.focusProject
        st.contextLine = s.contextLine
        st.suggested = s.suggestedProject
        st.choices = MeetingFocus.choices(projects: s.store.projects, meetings: s.store.keptMeetings)
        st.open = s.stillOpen.map { LinkOpen(text: $0.text, kind: $0.kind.rawValue, since: $0.since, who: $0.who, answered: s.isAnswered($0)) }
        st.speakers = s.speakerChoices
        st.saved = s.meeting.savedForLater
        st.talking = s.pendingSpeakers
        st.notice = s.notice
        #if os(iOS)
        st.readsAloud = AppSettings.speakBriefs ? true : nil
        #endif
        return st
    }

    // MARK: Companion device

    /// Looks for devices recording a meeting nearby.
    func browse() {
        stop()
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
        mc?.disconnect()
        let s = makeSession()
        mc = s
        pendingHost = peer
        pendingCode = code
        browser.invitePeer(peer, to: s, withContext: Data(code.utf8), timeout: 20)
    }

    /// The host said no or didn't answer: the companion stops trying and asks for the code again.
    fileprivate func inviteEnded(_ peer: MCPeerID) {
        guard role == .joining, peer == pendingHost else { return }
        pendingHost = nil
        pendingCode = nil
        if rejoinTried {
            rejoinPeer = nil
            rejoinCode = nil
            problem = "Join again with the code on the recording device."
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
        guard let mc, !mc.connectedPeers.isEmpty, let data = LinkMessage.encode(m),
              (try? mc.send(data, toPeers: mc.connectedPeers, with: .reliable)) != nil else {
            if role == .joined || role == .joining, Self.keepsWhileApart(m), waiting.count < 30 {
                waiting.append(m)
                waitingCount = waiting.count
            }
            return
        }
    }

    nonisolated static func keepsWhileApart(_ m: LinkMessage) -> Bool {
        switch m {
        case .briefMe, .speaker, .state, .desk: return false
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
        advertiser?.stopAdvertisingPeer()
        advertiser = nil
        browser?.stopBrowsingForPeers()
        browser = nil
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

    fileprivate func handle(_ message: LinkMessage) {
        switch message {
        case .state(let s):
            // A 0.9.1 host sends everything in one state; a 0.9.2 host sends the desk on its own.
            state = s.entries != nil ? s : s.with(desk)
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
        }
    }

    fileprivate func peersChanged(_ peer: MCPeerID, _ change: MCSessionState) {
        connectedNames = mc?.connectedPeers.map(\.displayName) ?? []
        if role == .joining, !connectedNames.isEmpty {
            role = .joined
            problem = nil
            // The code worked: keep it for a rejoin after a drop.
            if let p = pendingHost, let c = pendingCode { rejoinPeer = p; rejoinCode = c }
            pendingHost = nil
            pendingCode = nil
            rejoinTried = false
            flushWaiting()
        } else if role == .joining, change == .notConnected {
            inviteEnded(peer)
        }
        if role == .joined, connectedNames.isEmpty {
            problem = rejoinPeer == nil ? "Disconnected from the recording device." : "Reconnecting to the recording device…"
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
        Task { @MainActor in DeviceLink.shared.peersChanged(peerID, state) }
    }

    nonisolated func session(_ session: MCSession, didReceive data: Data, fromPeer peerID: MCPeerID) {
        guard let m = LinkMessage.decode(data) else { return }
        Task { @MainActor in DeviceLink.shared.handle(m) }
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

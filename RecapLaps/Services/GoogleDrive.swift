import Combine
import CryptoKit
import Foundation
#if os(iOS)
import UIKit
#endif

/// Saves each meeting as a Google Doc in a "Jonas" folder of the user's own Google Drive, and keeps a few documents
/// current there (`LivingDocs`: one per project, open now, team reference), so Claude's Google Drive connector can find
/// them from any device. Saves only: nothing here starts a chat, talks to Claude or reads a document back.
/// Uses the narrowest Drive permission (drive.file): the app sees only files it created.
/// The only other file allowed to use the network (privacy guard rule 2), and the only one allowed Google's hosts.
@MainActor
final class GoogleDrive: ObservableObject {
    static let shared = GoogleDrive()

    static let scope = "https://www.googleapis.com/auth/drive.file"
    static let authURL = "https://accounts.google.com/o/oauth2/v2/auth"
    static let tokenURL = URL(string: "https://oauth2.googleapis.com/token")!
    static let filesURL = "https://www.googleapis.com/drive/v3/files"
    static let uploadURL = "https://www.googleapis.com/upload/drive/v3/files"
    static let folderName = "Jonas"
    private static let refreshAccount = "google-refresh-token"
    private static let onKey = "driveOn"
    private static let transcriptKey = "driveTranscripts"

    /// The OAuth client for iOS and macOS, set in project.yml. Empty means Drive isn't set up in this build.
    static var clientID: String {
        (Bundle.main.object(forInfoDictionaryKey: "GoogleClientID") as? String ?? "").trimmingCharacters(in: .whitespaces)
    }
    static var isConfigured: Bool { clientID.hasSuffix(".apps.googleusercontent.com") }
    /// Google's reversed client ID is the sign-in return address.
    static var callbackScheme: String {
        clientID.split(separator: ".").reversed().joined(separator: ".")
    }
    static var redirectURI: String { "\(callbackScheme):/oauth2redirect" }

    @Published private(set) var connected = Keychain.read(GoogleDrive.refreshAccount) != nil
    @Published private(set) var lastSaved: Date?
    @Published var problem: String?

    static var isOn: Bool {
        get { UserDefaults.standard.bool(forKey: onKey) }
        set { UserDefaults.standard.set(newValue, forKey: onKey) }
    }
    /// The PI plan, jobs, stories and maps too (0.23, product owner 2026-12-26: Drive is where other people and Claude can use them).
    static var includeWork: Bool {
        get { UserDefaults.standard.object(forKey: "driveIncludeWork") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "driveIncludeWork") }
    }
    /// Full transcripts in the Docs too. On by default from 0.9.5; a choice the user already made is kept.
    static var includeTranscripts: Bool {
        get { UserDefaults.standard.object(forKey: transcriptKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: transcriptKey) }
    }

    private var accessToken: String?
    private var accessExpires = Date.distantPast
    private var folderID: String?
    /// One search for the folder at a time, so two saves at once never make two folders.
    private var folderSearch: Task<String, Error>?
    private var watching: AnyCancellable?
    private var keeping: Task<Void, Never>?
    /// Goes up with every sign-in and disconnect, so work begun for one account never touches the next one's.
    private var connection = 0
    private var keepAgain = false
    private var verifier = ""

    // MARK: Sign-in (PKCE, no client secret)

    /// The Google sign-in page to open with the system's web sign-in sheet.
    func signInURL() -> URL? {
        guard Self.isConfigured else { return nil }
        verifier = Self.randomVerifier()
        var c = URLComponents(string: Self.authURL)!
        c.queryItems = [
            .init(name: "client_id", value: Self.clientID),
            .init(name: "redirect_uri", value: Self.redirectURI),
            .init(name: "response_type", value: "code"),
            .init(name: "scope", value: Self.scope),
            .init(name: "code_challenge", value: Self.challenge(for: verifier)),
            .init(name: "code_challenge_method", value: "S256"),
            .init(name: "access_type", value: "offline"),
            .init(name: "prompt", value: "consent"),
        ]
        return c.url
    }

    /// Finishes sign-in with the address Google returned to.
    func finishSignIn(callback: URL) async {
        guard let code = URLComponents(url: callback, resolvingAgainstBaseURL: false)?
            .queryItems?.first(where: { $0.name == "code" })?.value else {
            problem = "Google sign-in didn't finish."
            return
        }
        do {
            let t = try await token(["code": code, "code_verifier": verifier, "grant_type": "authorization_code",
                                     "redirect_uri": Self.redirectURI])
            guard let refresh = t.refresh_token else { throw DriveError.noRefresh }
            startFresh()
            Keychain.save(refresh, account: Self.refreshAccount)
            accessToken = t.access_token
            accessExpires = Date().addingTimeInterval(Double(t.expires_in ?? 3000) - 60)
            connected = true
            Self.isOn = true
            problem = nil
        } catch {
            problem = "Google sign-in didn't finish. Try again."
        }
    }

    func disconnect() {
        Keychain.delete(Self.refreshAccount)
        startFresh()
        accessToken = nil
        connected = false
        Self.isOn = false
    }

    /// A sign-in or disconnect: work under way stops, and nothing saved to one account counts as saved to another.
    private func startFresh() {
        connection += 1
        keeping?.cancel()
        keeping = nil
        folderSearch?.cancel()
        folderSearch = nil
        folderID = nil
        // Every document is saved again, but which projects had one is kept, so a page removed meanwhile is still marked.
        let d = UserDefaults.standard
        let known = d.dictionary(forKey: Self.livingKey) as? [String: String] ?? [:]
        d.set(known.mapValues { _ in "" }, forKey: Self.livingKey)
        d.removeObject(forKey: Self.livingCheckedKey)
        d.removeObject(forKey: Self.uploadedKey)
    }

    // MARK: Saving meetings

    /// After a meeting's summary is written: save it to Drive if that's on. Failures show in Settings, never block.
    func exportIfOn(_ meeting: Meeting, store: MeetingStore) {
        guard Self.isOn, connected, meeting.summary != nil else { return }
        let glossary = store.glossary
        let followUps = Self.followUps(meeting, store.discussions)
        Task { await save(meeting, glossary: glossary, followUps: followUps) }
    }

    /// Chats and discussions about one meeting (an action's chat, or Discuss this meeting), for its Doc. 0.9.1.
    nonisolated static func followUps(_ m: Meeting, _ all: [Discussion]) -> [Discussion] {
        // Follow-ups Jonas wrote by itself stay on the user's devices (0.20).
        all.map { d in var x = d; x.turns.removeAll { $0.question.hasPrefix(FollowUps.marker) }; return x }
            .filter { $0.scopeValue == .meeting(m.id) && $0.turns.contains { $0.answer != nil } }
            .sorted { $0.createdAt < $1.createdAt }
    }

    /// Discussions that aren't about one meeting, kept together in one "Jonas discussions" Doc. 0.9.1.
    func saveDiscussionsIfOn(_ store: MeetingStore) {
        guard Self.isOn, connected else { return }
        let list = store.askDiscussions.filter { d in
            if case .meeting = d.scopeValue { return false }
            return d.turns.contains { $0.answer != nil }
        }
        guard !list.isEmpty else { return }
        let meetings = store.keptMeetings
        Task {
            do {
                let token = try await validToken()
                let folder = try await folder(token: token)
                let existing = try await findDoc(key: "recapLapsDoc", value: "discussions", token: token)
                try await upload(html: MeetingDoc.discussionsHTML(list, meetings: meetings), name: "Jonas discussions",
                                 key: "recapLapsDoc", value: "discussions", folder: folder, existing: existing, token: token)
            } catch DriveError.signedOut {
                connected = false
                problem = "Google asked to sign in again. Tap Connect Google Drive."
            } catch {
                problem = "Couldn't save discussions to Google Drive just now. They'll be saved after the next one."
            }
        }
    }

    /// Creates or updates the meeting's Doc. Returns false on failure.
    @discardableResult
    func save(_ meeting: Meeting, glossary: [GlossaryTerm], followUps: [Discussion] = []) async -> Bool {
        do {
            let token = try await validToken()
            let folder = try await folder(token: token)
            let html = MeetingDoc.html(meeting, glossary: glossary, transcripts: Self.includeTranscripts, followUps: followUps)
            let name = MeetingDoc.name(meeting)
            let existing = try await findDoc(key: "recapLapsMeeting", value: meeting.id.uuidString, token: token)
            try await upload(html: html, name: name, key: "recapLapsMeeting", value: meeting.id.uuidString,
                             folder: folder, existing: existing, token: token)
            await saveAttachments(meeting, folder: folder, token: token)
            lastSaved = Date()
            problem = nil
            return true
        } catch DriveError.signedOut {
            connected = false
            problem = "Google asked to sign in again. Tap Connect Google Drive."
            return false
        } catch {
            problem = "Couldn't save to Google Drive just now. It will try again after the next meeting."
            return false
        }
    }

    /// Saves every kept meeting that has a summary (for turning this on with past meetings).
    func saveAll(_ meetings: [Meeting], glossary: [GlossaryTerm], discussions: [Discussion] = []) async -> Int {
        var n = 0
        for m in meetings where m.summary != nil {
            if await save(m, glossary: glossary, followUps: Self.followUps(m, discussions)) { n += 1 }
        }
        return n
    }

    // MARK: Documents kept current (0.9.9)

    private static let livingKey = "driveLivingDocs"            // what was last saved, by document
    private static let livingCheckedKey = "driveLivingChecked"  // when each was last saved
    private static let livingMissingKey = "driveLivingMissing"  // since when a project has been gone
    private static let livingCloudKey = "driveLivingFromCloud"  // the documents came from iCloud's copy

    /// Keeps the project, open now and team documents current: 20 seconds after the last change on this device or from
    /// another one, and when the app is put away. Started once, after iCloud has answered at launch.
    func keepCurrent(_ store: MeetingStore) {
        guard watching == nil else { return }
        watching = store.objectWillChange
            .debounce(for: .seconds(20), scheduler: DispatchQueue.main)
            .sink { [weak self, weak store] _ in
                Task { @MainActor [weak self, weak store] in
                    guard let self, let store else { return }
                    await self.saveCurrent(store)
                }
            }
        Task { await saveCurrent(store) }
    }

    /// As the app is put away: a change made a moment ago still gets saved.
    func saveBeforeLeaving(_ store: MeetingStore) {
        guard watching != nil, canSaveCurrent(store) else { return }
        #if os(iOS)
        guard leaving == .invalid else { return }
        leaving = UIApplication.shared.beginBackgroundTask { [weak self] in
            // iOS calls this on the main thread and wants the task ended before it returns.
            MainActor.assumeIsolated {
                self?.keeping?.cancel()
                self?.doneLeaving()
            }
        }
        Task {
            await saveCurrent(store)
            doneLeaving()
        }
        #else
        Task { await saveCurrent(store) }
        #endif
    }

    #if os(iOS)
    private var leaving = UIBackgroundTaskIdentifier.invalid
    private func doneLeaving() {
        guard leaving != .invalid else { return }
        UIApplication.shared.endBackgroundTask(leaving)
        leaving = .invalid
    }
    #endif

    /// Whether what's in memory is everything. Saving while pages or meetings are still arriving, being rebuilt, or read
    /// from an old copy because iCloud is away would empty good documents.
    func canSaveCurrent(_ store: MeetingStore) -> Bool {
        guard Self.isOn, connected, store.projectsReady, !store.stillArriving, !store.rebuildingProjects,
              !store.keptMeetings.isEmpty else { return false }
        switch CloudSync.shared.status {
        case .off: return true
        case .checking: return false
        case .on: return CloudSync.shared.listed
        case .unavailable: return !UserDefaults.standard.bool(forKey: Self.livingCloudKey)
        }
    }

    /// Saves the documents whose words changed since this device last saved them, and each at least once a day, in case
    /// a device that hadn't caught up with iCloud wrote an older one. A call made during a save waits for it, and the
    /// save goes round once more.
    func saveCurrent(_ store: MeetingStore) async {
        guard canSaveCurrent(store) else { return }
        if let keeping {
            keepAgain = true
            await keeping.value
            return
        }
        let mine = connection
        let run = Task {
            repeat {
                keepAgain = false
                guard canSaveCurrent(store), await saveChangedDocs(store, connection: mine) else { break }
            } while keepAgain && !Task.isCancelled
            if connection == mine { keeping = nil }
        }
        keeping = run
        await run.value
    }

    /// False when it had to stop: signed out, disconnected, or out of time.
    private func saveChangedDocs(_ store: MeetingStore, connection mine: Int) async -> Bool {
        let d = UserDefaults.standard
        var docs = LivingDocs.all(projects: store.projects, meetings: store.keptMeetings, people: store.people,
                                  glossary: store.glossary, signals: { store.statusSignals($0) },
                                  knowHow: store.knowHow)
        if !store.teamReadable { docs.removeAll { $0.id == LivingDocs.teamID } }
        var saved = d.dictionary(forKey: Self.livingKey) as? [String: String] ?? [:]
        var checked = d.dictionary(forKey: Self.livingCheckedKey) as? [String: Date] ?? [:]
        // Files not read yet must not look like empty ones.
        if Self.includeWork, store.workFilesReady {
            docs += LivingDocs.more(plan: store.piPlan, runs: store.work.runs, stories: store.made.stories, maps: store.mapBook.maps, before: Set(saved.keys))
        }
        let plan = LivingDocs.plan(docs, saved: saved, checked: checked,
                                   missing: d.dictionary(forKey: Self.livingMissingKey) as? [String: Date] ?? [:])
        d.set(plan.missing, forKey: Self.livingMissingKey)
        if CloudSync.shared.status == .on { d.set(true, forKey: Self.livingCloudKey) }
        guard !plan.save.isEmpty || !plan.retire.isEmpty else { return true }
        var failed = false
        let reader = AppSettings.userName
        do {
            let token = try await validToken()
            let folder = try await folder(token: token)
            for doc in plan.save + plan.retire {
                do {
                    let found = try await findAll(key: Self.livingTag, value: doc.id, token: token)
                    guard Self.isOn, connection == mine else { return false }   // turned off meanwhile
                    // A page no longer used is only marked so; it's never made anew.
                    if !found.isEmpty || plan.save.contains(doc) {
                        try await upload(html: doc.html(reader: reader), name: doc.name, key: Self.livingTag, value: doc.id,
                                         folder: folder, existing: found.first, token: token)
                    }
                    // Two devices can each make the first one: the oldest stays, the others stop reading as current.
                    for extra in found.dropFirst() {
                        guard Self.isOn, connection == mine else { return false }
                        try await upload(html: LivingDocs.spare.html(reader: reader), name: LivingDocs.spare.name, key: Self.livingTag,
                                         value: LivingDocs.spare.id, folder: folder, existing: extra, token: token)
                    }
                    guard connection == mine else { return false }
                    saved[doc.id] = doc.fingerprint
                    checked[doc.id] = Date()
                    d.set(saved, forKey: Self.livingKey)
                    d.set(checked, forKey: Self.livingCheckedKey)
                } catch DriveError.signedOut {
                    throw DriveError.signedOut
                } catch {
                    if Task.isCancelled { return false }
                    failed = true   // one document's trouble doesn't hold up the rest
                }
            }
            guard connection == mine else { return false }
            if !failed { lastSaved = Date() }
            problem = failed ? Self.livingProblem : nil
            return true   // a change made meanwhile still gets its turn
        } catch DriveError.signedOut {
            guard connection == mine else { return false }
            connected = false
            problem = "Google asked to sign in again. Tap Connect Google Drive."
        } catch {
            if connection == mine, !Task.isCancelled { problem = Self.livingProblem }
        }
        return false
    }
    private static let livingTag = "recapLapsLiving"
    private static let livingProblem = "Couldn't update your project documents in Google Drive just now. It will try again after the next change."

    // MARK: Drive calls

    enum DriveError: Error { case signedOut, noRefresh, http(Int) }

    private struct TokenReply: Decodable {
        let access_token: String
        let expires_in: Int?
        let refresh_token: String?
    }

    private func token(_ fields: [String: String]) async throws -> TokenReply {
        var r = URLRequest(url: Self.tokenURL)
        r.httpMethod = "POST"
        r.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var all = fields
        all["client_id"] = Self.clientID
        r.httpBody = Self.form(all).data(using: .utf8)
        let (data, resp) = try await URLSession.shared.data(for: r)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if code == 400 || code == 401 { throw DriveError.signedOut }
        guard code == 200 else { throw DriveError.http(code) }
        return try JSONDecoder().decode(TokenReply.self, from: data)
    }

    private func validToken() async throws -> String {
        if let t = accessToken, Date() < accessExpires { return t }
        guard let refresh = Keychain.read(Self.refreshAccount) else { throw DriveError.signedOut }
        let mine = connection
        let t = try await token(["refresh_token": refresh, "grant_type": "refresh_token"])
        guard connection == mine else { throw CancellationError() }
        accessToken = t.access_token
        accessExpires = Date().addingTimeInterval(Double(t.expires_in ?? 3000) - 60)
        return t.access_token
    }

    private func send(_ r: URLRequest) async throws -> Data {
        let (data, resp) = try await URLSession.shared.data(for: r)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if code == 401 { accessToken = nil; throw DriveError.signedOut }
        guard (200..<300).contains(code) else { throw DriveError.http(code) }
        return data
    }

    private struct FileList: Decodable { struct F: Decodable { let id: String }; let files: [F] }
    private struct FileID: Decodable { let id: String }

    /// The oldest match, so every device settles on the same one.
    private func search(_ q: String, token: String) async throws -> String? { try await searchAll(q, token: token).first }

    private func searchAll(_ q: String, token: String) async throws -> [String] {
        var c = URLComponents(string: Self.filesURL)!
        c.queryItems = [.init(name: "q", value: q), .init(name: "fields", value: "files(id)"), .init(name: "pageSize", value: "10"),
                        .init(name: "orderBy", value: "createdTime")]
        var r = URLRequest(url: c.url!)
        r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        return try JSONDecoder().decode(FileList.self, from: try await send(r)).files.map(\.id)
    }

    /// The "Jonas" folder this app made (any device), or a new one.
    private func folder(token: String) async throws -> String {
        if let folderID { return folderID }
        if let folderSearch { return try await folderSearch.value }
        let search = Task { try await findOrMakeFolder(token: token) }
        folderSearch = search
        let mine = connection
        defer { if connection == mine { folderSearch = nil } }
        let id = try await search.value
        guard connection == mine else { throw CancellationError() }
        folderID = id
        return id
    }

    private func findOrMakeFolder(token: String) async throws -> String {
        let q = "name = '\(Self.folderName)' and mimeType = 'application/vnd.google-apps.folder' and trashed = false"
        if let id = try await search(q, token: token) { return id }
        var r = URLRequest(url: URL(string: Self.filesURL + "?fields=id")!)
        r.httpMethod = "POST"
        r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.httpBody = try JSONSerialization.data(withJSONObject: ["name": Self.folderName,
                                                                 "mimeType": "application/vnd.google-apps.folder"])
        return try JSONDecoder().decode(FileID.self, from: try await send(r)).id
    }

    /// The Doc already saved (by any of the user's devices), found by a private tag: a meeting's id, or the
    /// discussions Doc.
    private func findDoc(key: String, value: String, token: String) async throws -> String? {
        try await findAll(key: key, value: value, token: token).first
    }

    private func findAll(key: String, value: String, token: String) async throws -> [String] {
        try await searchAll("appProperties has { key='\(key)' and value='\(value)' } and trashed = false", token: token)
    }

    /// Photos and files added during the meeting go into the same folder, once each (0.9.2).
    /// Up to 5 MB each (a simple upload); a file that fails is tried again next time and never fails the Doc's save.
    /// Uploaded ids are remembered on this device, and Drive is asked only about ones it doesn't know yet.
    private func saveAttachments(_ meeting: Meeting, folder: String, token: String) async {
        guard meeting.given == nil else { return }
        var done = Set(UserDefaults.standard.stringArray(forKey: Self.uploadedKey) ?? [])
        var items: [(id: UUID, name: String, mime: String, data: () -> Data?)] = (meeting.files ?? []).map { f in
            let mime = f.kind == .pdf ? "application/pdf" : "text/plain"
            let read: () -> Data? = { FileStore.data(f.id, ext: f.ext) }
            return (id: f.id, name: f.name, mime: mime, data: read)
        }
        for p in MeetingTopics.photos(meeting) {
            let read: () -> Data? = { PhotoStore.jpeg(p.id) }
            items.append((id: p.id, name: "Photo \(p.number) · \(MeetingDoc.name(meeting)).jpg", mime: "image/jpeg", data: read))
        }
        for item in items where !done.contains(item.id.uuidString) {
            do {
                if try await findDoc(key: "recapLapsFile", value: item.id.uuidString, token: token) == nil {
                    guard let data = item.data(), data.count <= Self.maxSimpleUpload else { continue }
                    try await uploadFile(data, name: item.name, mime: item.mime, id: item.id, folder: folder, token: token)
                }
                done.insert(item.id.uuidString)
            } catch {
                continue
            }
        }
        UserDefaults.standard.set(Array(done.suffix(2000)), forKey: Self.uploadedKey)
    }
    private static let uploadedKey = "driveUploadedAttachments"
    private static let maxSimpleUpload = 5_000_000

    /// A file as it is (not converted to a Google Doc), tagged so it's found and never uploaded twice.
    private func uploadFile(_ data: Data, name: String, mime: String, id: UUID, folder: String, token: String) async throws {
        let boundary = "recaplaps-\(UUID().uuidString)"
        let meta: [String: Any] = ["name": name, "mimeType": mime, "parents": [folder],
                                   "appProperties": ["recapLapsFile": id.uuidString]]
        var body = Data()
        body.append(Data("--\(boundary)\r\nContent-Type: application/json; charset=UTF-8\r\n\r\n".utf8))
        body.append(try JSONSerialization.data(withJSONObject: meta))
        body.append(Data("\r\n--\(boundary)\r\nContent-Type: \(mime)\r\n\r\n".utf8))
        body.append(data)
        body.append(Data("\r\n--\(boundary)--\r\n".utf8))
        var r = URLRequest(url: URL(string: "\(Self.uploadURL)?uploadType=multipart&fields=id")!)
        r.httpMethod = "POST"
        r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        r.setValue("multipart/related; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        r.httpBody = body
        _ = try await send(r)
    }

    private func upload(html: String, name: String, key: String, value: String, folder: String, existing: String?,
                        token: String) async throws {
        let boundary = "recaplaps-\(UUID().uuidString)"
        var meta: [String: Any] = ["name": name, "mimeType": "application/vnd.google-apps.document",
                                   "appProperties": [key: value]]
        if existing == nil { meta["parents"] = [folder] }
        var body = Data()
        func add(_ s: String) { body.append(Data(s.utf8)) }
        add("--\(boundary)\r\nContent-Type: application/json; charset=UTF-8\r\n\r\n")
        body.append(try JSONSerialization.data(withJSONObject: meta))
        add("\r\n--\(boundary)\r\nContent-Type: text/html; charset=UTF-8\r\n\r\n")
        add(html)
        add("\r\n--\(boundary)--\r\n")
        let url = existing.map { "\(Self.uploadURL)/\($0)?uploadType=multipart&fields=id" } ?? "\(Self.uploadURL)?uploadType=multipart&fields=id"
        var r = URLRequest(url: URL(string: url)!)
        r.httpMethod = existing == nil ? "POST" : "PATCH"
        r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        r.setValue("multipart/related; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        r.httpBody = body
        _ = try await send(r)
    }

    // MARK: Helpers

    nonisolated static func randomVerifier() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return base64url(Data(bytes))
    }

    nonisolated static func challenge(for verifier: String) -> String {
        base64url(Data(SHA256.hash(data: Data(verifier.utf8))))
    }

    nonisolated static func base64url(_ d: Data) -> String {
        d.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    nonisolated static func form(_ fields: [String: String]) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return fields.sorted { $0.key < $1.key }
            .map { "\($0.key)=\($0.value.addingPercentEncoding(withAllowedCharacters: allowed) ?? "")" }
            .joined(separator: "&")
    }
}

/// One meeting as a Google Doc: written so Claude's Drive search finds it by project, people and date.
enum MeetingDoc {
    static func name(_ m: Meeting) -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        var parts = [f.string(from: m.startedAt), m.title]
        if let p = m.record?.projects, !p.isEmpty { parts.append(p.prefix(3).joined(separator: ", ")) }
        return parts.joined(separator: " · ")
    }

    static func esc(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }

    /// A chat or discussion as Doc text: who asked what, Claude's answers, and any drafts with what Mail said.
    static func thread(_ d: Discussion, heading: String) -> String {
        var out = "<h3>\(esc(heading))</h3>"
        for t in d.turns where t.answer != nil {
            out += "<p><b>\(esc(t.askedAt.formatted(.dateTime.month(.abbreviated).day()))), you asked:</b> \(esc(t.question))</p>"
            out += (t.answer ?? "").components(separatedBy: .newlines).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
                .map { "<p>\(esc($0))</p>" }.joined()
            for dr in t.allDrafts {
                out += "<p><i>\(esc(dr.record()))</i></p>"
                let text = dr.kind == .meeting ? dr.meetingDetails : dr.body
                out += "<blockquote>" + text.components(separatedBy: .newlines).map { "<p>\(esc($0))</p>" }.joined() + "</blockquote>"
            }
        }
        return out
    }

    /// Discussions not about one meeting, newest first.
    static func discussionsHTML(_ list: [Discussion], meetings: [Meeting]) -> String {
        var out = "<html><body><h1>Jonas discussions</h1><p>Questions asked of your meetings, with the AI's answers.</p>"
        for d in list.sorted(by: { $0.updatedAt > $1.updatedAt }) {
            out += thread(d, heading: "\(d.title) (\(d.scopeValue.words(meetings)))")
        }
        return out + "</body></html>"
    }

    static func html(_ m: Meeting, glossary: [GlossaryTerm], transcripts: Bool, followUps: [Discussion] = []) -> String {
        func list(_ title: String, _ items: [String]) -> String {
            guard !items.isEmpty else { return "" }
            return "<h2>\(esc(title))</h2><ul>" + items.map { "<li>\(esc($0))</li>" }.joined() + "</ul>"
        }
        let when = m.startedAt.formatted(date: .complete, time: .shortened)
        let mins = Int(((m.endedAt ?? m.startedAt).timeIntervalSince(m.startedAt) / 60).rounded())
        var out = "<html><body><h1>\(esc(m.title))</h1>"
        out += "<p><b>Meeting record from Jonas.</b> \(esc(when)), \(mins) minutes. What's true now is in the Jonas project pages and Jonas · open now.</p>"
        if let p = m.record?.projects, !p.isEmpty { out += "<p><b>Projects:</b> \(esc(p.joined(separator: ", ")))</p>" }
        if let a = m.attendees, !a.isEmpty { out += "<p><b>Invited:</b> \(esc(a.joined(separator: ", ")))</p>" }
        let topics = MeetingTopics.topicsSoFar(m)
        if !topics.isEmpty { out += "<p><b>Topics:</b> \(esc(topics.joined(separator: ", ")))</p>" }
        if let s = m.summary {
            out += "<h2>Summary</h2>" + s.components(separatedBy: .newlines).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
                .map { "<p>\(esc($0))</p>" }.joined()
        }
        out += list("Decisions", m.record?.decisions ?? [])
        out += list("Notes for each item", (m.items ?? []).compactMap { i in i.note.map { "\(i.name): \($0.decision). \($0.lines.joined(separator: "; "))" } })
        let actions = (m.actions ?? []).map { a -> String in
            var t = a.text
            if let o = a.owner { t = "\(o): \(t)" }
            if let d = a.due { t += " (due \(d))" }
            if a.done { t += " (done)" }
            return t
        }
        out += list("Actions", actions)
        out += list("Open questions", m.record?.openQuestions ?? [])
        out += list("Risks", m.record?.risks ?? [])
        out += list("Questions asked during the meeting", (m.liveAsks ?? []).compactMap { a in a.answer.map { "\(a.question) \($0.what)" } })
        out += list("Photos", MeetingTopics.photos(m).map { p in p.label + (p.about.map { ": \($0)" } ?? "") })
        out += list("Files (in this Drive folder)", (m.files ?? []).map(\.name))
        out += list("Saved to raise later", m.savedForLater ?? [])
        let learned = glossary.filter { $0.addedFrom?.hasPrefix(m.title) == true }.map { "\($0.term): \($0.meaning)" }
        out += list("Terms from this meeting", learned)
        if !followUps.isEmpty {
            out += "<h2>Follow-ups</h2>"
            for d in followUps {
                let action = d.actionID.flatMap { id in m.actions?.first { $0.id == id }?.text }
                out += thread(d, heading: action.map { "Action: \($0)" } ?? "Discussion: \(d.title)")
            }
        }
        // Someone else's email or file stays out of Drive: only what was found in it goes (0.52).
        if transcripts, m.given == nil {
            out += "<h2>Transcript</h2>" + m.laps.map { "<p>\(esc($0.transcript))</p>" }.joined()
        }
        out += "</body></html>"
        return out
    }
}

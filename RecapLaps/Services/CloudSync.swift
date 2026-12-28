import Foundation

/// Keeps meetings, the glossary and the people list in the user's own private iCloud container, so iPhone, iPad
/// and Mac see the same meetings. Files only: Apple's iCloud Drive moves them; this app runs no server and sends
/// nothing anywhere itself. The Claude key isn't in these files: it syncs through iCloud Keychain (see Keychain).
@MainActor
final class CloudSync: ObservableObject {
    static let shared = CloudSync()
    nonisolated static let containerID = "iCloud.com.grahamdeno.recaplaps"
    private static let onKey = "syncOn"

    enum Status: Equatable {
        case off
        case checking
        case on
        case unavailable
    }

    @Published private(set) var status: Status = .checking

    /// On unless the user turned it off.
    static var isOn: Bool {
        get { UserDefaults.standard.object(forKey: onKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: onKey) }
    }

    /// iCloud has listed everything it holds and the store has read it since (0.9.9). Before that, few or no files can
    /// just mean a new device.
    private(set) var listed = false
    private var gathered = false

    private var query: NSMetadataQuery?
    private var observers: [NSObjectProtocol] = []
    private var reloadTask: Task<Void, Never>?
    private weak var store: MeetingStore?

    /// Points the store at iCloud when sync is on and iCloud is signed in; otherwise at the device's own folder.
    func start(store: MeetingStore) async {
        self.store = store
        guard Self.isOn else {
            stopQuery()
            store.use(MeetingStore.defaultDirectory())
            status = .off
            return
        }
        status = .checking
        // Apple asks that this call stay off the main thread: it can take a moment the first time.
        let container = await Task.detached(priority: .utility) {
            FileManager.default.url(forUbiquityContainerIdentifier: CloudSync.containerID)
        }.value
        guard let container else {
            store.use(MeetingStore.defaultDirectory())
            status = .unavailable
            return
        }
        let cloud = container.appendingPathComponent("Documents/Meetings", isDirectory: true)
        // A delete for good removes an attachment from iCloud too, whichever folder is in use (0.9.2).
        PhotoStore.cloudAttachments = cloud.appendingPathComponent("Attachments", isDirectory: true)
        store.use(cloud)
        guard store.directory.standardizedFileURL == cloud.standardizedFileURL else {
            status = .unavailable // copying into iCloud didn't finish; meetings stay on this device
            return
        }
        status = .on
        startQuery()
    }

    func setOn(_ on: Bool, store: MeetingStore) async {
        Self.isOn = on
        await start(store: store)
    }

    // MARK: Watching for changes from other devices

    private func startQuery() {
        guard query == nil else { return }
        let q = NSMetadataQuery()
        q.searchScopes = [NSMetadataQueryUbiquitousDocumentsScope]
        q.predicate = NSPredicate(format: "%K LIKE %@", NSMetadataItemFSNameKey, "*.json")
        let center = NotificationCenter.default
        for name in [Notification.Name.NSMetadataQueryDidFinishGathering, .NSMetadataQueryDidUpdate] {
            let all = name == .NSMetadataQueryDidFinishGathering
            observers.append(center.addObserver(forName: name, object: q, queue: .main) { _ in
                Task { @MainActor in
                    if all { CloudSync.shared.gathered = true }
                    CloudSync.shared.reloadSoon()
                }
            })
        }
        query = q
        q.start()
    }

    private func stopQuery() {
        query?.stop()
        query = nil
        gathered = false
        listed = false
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
    }

    /// Several files often land at once; reload once they settle.
    private func reloadSoon() {
        reloadTask?.cancel()
        reloadTask = Task {
            try? await Task.sleep(nanoseconds: 800_000_000)
            guard !Task.isCancelled else { return }
            // iCloud also says so when it takes in this device's own save. Reading everything again after every tap made the app slow to answer (0.32).
            guard gathered != listed || store?.hasNews != false else { return }
            listed = gathered   // before load, whose changes start a save to Drive
            store?.load()
        }
    }

    var statusText: String {
        switch status {
        case .off: return "Off. Meetings stay on this \(Platform.deviceWord)."
        case .checking: return "Checking iCloud…"
        case .on: return "On. Meetings are in your private iCloud and on your other devices."
        case .unavailable: return "iCloud isn't available. Sign in to iCloud and turn on iCloud Drive in the Settings app."
        }
    }
}

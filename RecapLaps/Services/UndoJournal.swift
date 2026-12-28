import Foundation

/// Watches what each change writes, so Recent changes still works after a restart (0.32). A tap saves its files and records its Undo in one go on the
/// main thread; everything written in that same go belongs to it. What the AI or another device writes comes at another time and is left out.
/// Kept on this device only, two weeks or 30 changes, and never sent anywhere.
@MainActor
final class UndoJournal {
    static let shared = UndoJournal()

    /// Nil: nothing is watched (tests, and the sample data).
    private(set) var file: URL?
    private weak var store: MeetingStore?
    private var wrote: [String: (before: Data?, after: Data)] = [:]
    private var before: Set<UUID> = []
    private var open = false
    private var kept: [KeptUndo.Entry] = []

    var isOn: Bool { file != nil }

    nonisolated static func defaultFile() -> URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("recent-changes.json")
    }

    /// Once, when the app starts: brings back the list and starts watching.
    func start(_ store: MeetingStore, file: URL = UndoJournal.defaultFile(), now: Date = Date()) {
        self.store = store
        self.file = file
        let oldest = now.addingTimeInterval(-Double(KeptUndo.days) * 86_400)
        kept = ((try? Data(contentsOf: file)).flatMap { try? MeetingStore.decoder.decode([KeptUndo.Entry].self, from: $0) } ?? []).filter { $0.at > oldest }
        UndoCenter.shared.bringBack(kept)
    }

    func stop() { file = nil; store = nil; kept = []; wrote = [:] }

    /// Before a file of the store's is written.
    func willWrite(_ url: URL, _ data: Data) {
        guard isOn else { return }
        begin()
        let name = url.lastPathComponent
        if let first = wrote[name] { wrote[name] = (before: first.before, after: data) }
        else { wrote[name] = (before: try? Data(contentsOf: url), after: data) }
    }

    /// A change was recorded: the files written around it are its own.
    func begin() {
        guard isOn, !open else { return }
        open = true
        before = Set(UndoCenter.shared.recent.map(\.id))
        DispatchQueue.main.async { MainActor.assumeIsolated { UndoJournal.shared.close() } }
    }

    /// The tap is over. One change recorded: it's kept with what was written. None, or several at once: there's no telling whose is whose.
    func close() {
        guard open else { return }
        open = false
        let files = wrote
        wrote = [:]
        let made = UndoCenter.shared.recent.filter { !before.contains($0.id) }
        guard made.count == 1, let e = made.first, !files.isEmpty else { return }
        let id = e.id, label = e.label, at = e.at
        Task.detached(priority: .utility) {
            let ops = KeptUndo.ops(files)
            await MainActor.run { if let ops { UndoJournal.shared.keep(.init(id: id, label: label, at: at, ops: ops)) } }
        }
    }

    private func keep(_ e: KeptUndo.Entry) {
        // Undone, or pushed off the list, while it was being worked out.
        guard UndoCenter.shared.recent.contains(where: { $0.id == e.id }) else { return }
        kept.append(e)
        listChanged()
    }

    /// Keeps only what Recent changes still shows.
    func listChanged() {
        guard let file else { return }
        let shown = Set(UndoCenter.shared.recent.map(\.id))
        kept = Array(kept.filter { shown.contains($0.id) }.sorted { $0.at > $1.at }.prefix(30))
        guard let data = try? MeetingStore.encoder.encode(kept) else { return }
        try? data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    /// Takes back a change from before the restart. False, and nothing touched, when something it changed has changed since.
    func putBack(_ id: UUID) -> Bool {
        guard let e = kept.first(where: { $0.id == id }), let store else { return false }
        return store.putBack(e.ops)
    }

    /// A meeting deleted for good is forgotten here too: any change that holds its words goes.
    func forget(_ meeting: UUID) {
        guard isOn else { return }
        let word = Data(meeting.uuidString.utf8)
        let gone = Set(kept.filter { e in e.ops.contains { $0.file.contains(meeting.uuidString) } || (try? MeetingStore.encoder.encode(e.ops))?.range(of: word) != nil }.map(\.id))
        guard !gone.isEmpty else { return }
        kept.removeAll { gone.contains($0.id) }
        UndoCenter.shared.drop(gone)
        listChanged()
    }
}

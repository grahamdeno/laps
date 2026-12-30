import Foundation
import MetricKit

/// When Jonas closed by itself or stopped answering (0.62.1): Apple hands the app its own report the next time it opens. It's kept on this device and goes nowhere unless the user shares it. It holds where in the
/// app's code it happened, never what was said or written.
@MainActor
final class CrashNotes: NSObject, ObservableObject {
    static let shared = CrashNotes()
    struct Note: Codable, Identifiable, Equatable { var id: UUID; var at: Date; var crash: Bool; var file: String }
    @Published private(set) var notes: [Note] = []
    private static let kept = 10

    nonisolated static var folder: URL { URL.applicationSupportDirectory.appendingPathComponent("Reports", isDirectory: true) }
    private static var list: URL { folder.appendingPathComponent("list.json") }

    func start() {
        guard !Demo.isOn else { return }
        notes = (try? Data(contentsOf: Self.list)).flatMap { try? JSONDecoder().decode([Note].self, from: $0) } ?? []
        MXMetricManager.shared.add(self)
        take(Self.found(MXMetricManager.shared.pastDiagnosticPayloads))
    }

    func url(_ n: Note) -> URL { Self.folder.appendingPathComponent(n.file) }
    func remove(_ n: Note) { try? FileManager.default.removeItem(at: url(n)); notes.removeAll { $0.id == n.id }; keep() }

    fileprivate struct Found: Sendable { var at: Date; var crash: Bool; var data: Data }
    nonisolated fileprivate static func found(_ payloads: [MXDiagnosticPayload]) -> [Found] {
        payloads.flatMap { p in
            (p.crashDiagnostics ?? []).map { Found(at: p.timeStampEnd, crash: true, data: $0.jsonRepresentation()) } + (p.hangDiagnostics ?? []).map { Found(at: p.timeStampEnd, crash: false, data: $0.jsonRepresentation()) }
        }
    }

    fileprivate func take(_ list: [Found]) {
        guard !list.isEmpty else { return }
        try? FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
        for f in list {
            let name = "Jonas \(f.crash ? "closed" : "stopped") \(Int(f.at.timeIntervalSince1970))-\(f.data.count).json"
            guard !notes.contains(where: { $0.file == name }) else { continue }
            guard (try? f.data.write(to: Self.folder.appendingPathComponent(name), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])) != nil else { continue }
            notes.insert(Note(id: UUID(), at: f.at, crash: f.crash, file: name), at: 0)
        }
        // A close matters more than a pause.
        notes.sort { $0.crash != $1.crash ? $0.crash : $0.at > $1.at }
        for n in notes.dropFirst(Self.kept) { try? FileManager.default.removeItem(at: url(n)) }
        notes = Array(notes.prefix(Self.kept))
        keep()
    }
    private func keep() { try? JSONEncoder().encode(notes).write(to: Self.list, options: .atomic) }
}

extension CrashNotes: MXMetricManagerSubscriber {
    nonisolated func didReceive(_ payloads: [MXDiagnosticPayload]) {
        let f = Self.found(payloads)
        Task { @MainActor in CrashNotes.shared.take(f) }
    }
    #if os(iOS)
    nonisolated func didReceive(_ payloads: [MXMetricPayload]) {}
    #endif
}

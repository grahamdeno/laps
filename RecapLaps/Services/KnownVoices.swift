import Foundation

/// People Jonas knows by voice (0.14): only ones the user turned on, one by one. Kept in the user's own Keychain, which Apple encrypts and
/// syncs between their devices, and nowhere else: not in the meetings, not in iCloud Drive, never to the AI, Google Drive or a log
/// (privacy guard rule 9). A voice is a list of numbers, not a recording.
@MainActor
final class KnownVoices: ObservableObject {
    static let shared = KnownVoices()
    private static let account = "known-voices"
    @Published private(set) var people: [KnownVoice] = []

    private init() { reload() }

    func reload() {
        guard let text = Keychain.readSynced(Self.account), let data = Data(base64Encoded: text),
              let list = try? JSONDecoder().decode([KnownVoice].self, from: data) else { return }
        people = list
    }

    func knows(_ name: String) -> Bool { people.contains { $0.id == KnowHow.plain(name) } }

    /// Learns a voice. What another device learned meanwhile stays.
    func learn(_ name: String, _ vector: [Float]) {
        guard !vector.isEmpty else { return }
        reload()
        people.removeAll { $0.id == KnowHow.plain(name) }
        people.append(KnownVoice(name: name, vector: vector, learnedAt: Date()))
        write()
    }

    func forget(_ name: String) {
        reload()
        people.removeAll { $0.id == KnowHow.plain(name) }
        write()
    }

    func forgetAll() {
        people = []
        Keychain.deleteSynced(Self.account)
    }

    private func write() {
        guard !people.isEmpty else { return forgetAll() }
        if let data = try? JSONEncoder().encode(people) { Keychain.saveSynced(data.base64EncodedString(), account: Self.account) }
    }
}

/// How the voices of meetings recorded since the app opened sound, so one can be turned on when it's named. In memory only: gone when the
/// app closes.
@MainActor
final class VoiceMemory {
    static let shared = VoiceMemory()
    private var heard: [UUID: [String: [Float]]] = [:]

    func keep(_ vectors: [String: [Float]], for meeting: UUID) { heard[meeting] = vectors }
    func vector(_ label: String, in meeting: UUID) -> [Float]? { heard[meeting]?[label] }
    func rename(_ from: String, _ to: String, in meeting: UUID) {
        guard let v = heard[meeting]?.removeValue(forKey: from) else { return }
        if heard[meeting]?[to] == nil { heard[meeting]?[to] = v }
    }
}

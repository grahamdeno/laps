import Foundation

/// The user's own name on every device of theirs (0.73, approved 2026-12-31). Kept as one of the marks in jobs.json, so it goes only where that file goes, their own private iCloud,
/// and an older version keeps it. The latest one wins.
extension WorkBook {
    private static let me = "me|"
    var myName: String? { marks.filter { $0.key.hasPrefix(Self.me) }.max { $0.at < $1.at }.map { String($0.key.dropFirst(Self.me.count)) }.flatMap { $0.isEmpty ? nil : $0 } }
    mutating func setMyName(_ name: String, now: Date = Date()) {
        marks.removeAll { $0.key.hasPrefix(Self.me) }
        if !name.isEmpty { marks.append(WorkMark(key: Self.me + name, on: true, at: now, until: nil)) }
    }
}

enum SharedName {
    enum Step: Equatable { case nothing, take(String), give(String) }
    /// `here`: this device's name. `last`: the one it last took or gave. `there`: the one the devices share.
    static func step(here: String, last: String?, there: String?) -> Step {
        guard let there else { return here.isEmpty ? .nothing : .give(here) }
        if here == there { return .nothing }
        // Changed on this device since: it's the newer one. Never shared from here: the one the others already use.
        if !here.isEmpty, let last, here != last { return .give(here) }
        return .take(there)
    }
}

extension MeetingStore {
    private static let lastKey = "sharedName"
    /// After the shared file is read, and when the name is changed here.
    func shareName() {
        guard !Demo.isOn, workReady else { return }
        let u = UserDefaults.standard, here = AppSettings.userName
        switch SharedName.step(here: here, last: u.string(forKey: Self.lastKey), there: work.myName) {
        case .nothing: if !here.isEmpty { u.set(here, forKey: Self.lastKey) }
        case .take(let n): AppSettings.userName = n; u.set(n, forKey: Self.lastKey); objectWillChange.send()
        case .give(let n): u.set(n, forKey: Self.lastKey); changeWork { $0.setMyName(n) }
        }
    }

    /// Undo put the earlier name back, or none: what's shared goes back with it, or it would only be taken again.
    func unshareName() {
        guard AppSettings.userName.isEmpty else { return shareName() }
        UserDefaults.standard.removeObject(forKey: Self.lastKey)
        guard !Demo.isOn, workReady else { return }
        changeWork { $0.setMyName("") }
    }
}

import Combine
import Foundation

/// An answer given on one device counts on all of them (0.84): "That's right" under what Jonas joined, a name settled, a gap that's fine, a meeting
/// nobody recorded, "Done for today". Each device kept its own before, so the iPad asked again what the iPhone had answered. Kept as marks in
/// jobs.json, like the user's own name, so an older version keeps them too.
enum SharedAnswers {
    struct Kind: Equatable {
        enum Shape { case lines, list, latest, moment }
        let key: String, shape: Shape
        /// Taken back here is taken back everywhere. A list that only drops its oldest hasn't taken anything back.
        var goesBack = false
    }
    static let kinds: [Kind] = [.init(key: "placedSeen", shape: .moment), .init(key: "namesSettled", shape: .lines, goesBack: true), .init(key: "inviteChecksDone", shape: .lines),
                                .init(key: "unrecordedSeen", shape: .list), .init(key: "dayDone", shape: .latest, goesBack: true)]
    static let start = "said:"
    static func prefix(_ k: Kind) -> String { start + k.key + "|" }

    struct Step: Equatable { var here: [String]; var on: [String] = []; var off: [String] = [] }

    /// `here`: this device's answers. `last`: what it had when it last looked. What's new here is given, what's new there is taken.
    static func step(_ k: Kind, here: [String], last: [String], marks: [WorkMark]) -> Step {
        let p = prefix(k), mine = marks.filter { $0.key.hasPrefix(p) }.sorted { $0.at < $1.at }
        let on = mine.filter(\.on).map { String($0.key.dropFirst(p.count)) }, off = Set(mine.filter { !$0.on }.map { String($0.key.dropFirst(p.count)) })
        let had = Set(last), now = Set(here), known = Set(on)
        let new = here.filter { !had.contains($0) && !known.contains($0) }
        let gone = k.goesBack ? last.filter { !now.contains($0) && known.contains($0) } : []
        var out = Step(here: here.filter { !off.contains($0) || new.contains($0) }, on: new, off: gone)
        for a in on where !now.contains(a) && !gone.contains(a) && (k.goesBack || !had.contains(a)) { out.here.append(a) }
        if k.shape == .latest || k.shape == .moment { out.here = out.here.max().map { [$0] } ?? [] }
        return out
    }

    static func read(_ k: Kind, _ u: UserDefaults) -> [String] {
        switch k.shape {
        case .lines: return (u.string(forKey: k.key) ?? "").split(separator: "\n").map(String.init)
        case .list: return u.stringArray(forKey: k.key) ?? []
        case .latest: return [u.string(forKey: k.key) ?? ""].filter { !$0.isEmpty }
        case .moment: return (u.object(forKey: k.key) as? Date).map { [String(Int($0.timeIntervalSince1970.rounded(.up)))] } ?? []
        }
    }
    static func write(_ k: Kind, _ v: [String], _ u: UserDefaults) {
        switch k.shape {
        case .lines: u.set(v.joined(separator: "\n"), forKey: k.key)
        case .list: u.set(v, forKey: k.key)
        case .latest: u.set(v.last ?? "", forKey: k.key)
        case .moment: if let n = v.last.flatMap(Double.init) { u.set(Date(timeIntervalSince1970: n), forKey: k.key) }
        }
    }

    @MainActor static var watch: AnyCancellable?
}

extension WorkBook {
    /// The newest 400 answers are enough; nothing older is asked about again.
    mutating func trimAnswers() {
        let said = marks.filter { $0.key.hasPrefix(SharedAnswers.start) }
        guard said.count > 400 else { return }
        let old = Set(said.sorted { $0.at < $1.at }.prefix(said.count - 400).map(\.key))
        marks.removeAll { old.contains($0.key) }
    }
}

extension MeetingStore {
    /// After the shared file is read, and a moment after an answer here.
    func shareAnswers() {
        guard !Demo.isOn, workReady else { return }
        let u = UserDefaults.standard
        var gives: [(String, Bool)] = [], took = false
        for k in SharedAnswers.kinds {
            let here = SharedAnswers.read(k, u), lastKey = "last:" + k.key
            let s = SharedAnswers.step(k, here: here, last: u.stringArray(forKey: lastKey) ?? [], marks: work.marks)
            if s.here != here { SharedAnswers.write(k, s.here, u); took = true }
            if u.stringArray(forKey: lastKey) ?? [] != s.here { u.set(s.here, forKey: lastKey) }
            gives += s.on.map { (SharedAnswers.prefix(k) + $0, true) } + s.off.map { (SharedAnswers.prefix(k) + $0, false) }
        }
        if !gives.isEmpty { changeWork { b in for g in gives { b.set(g.0, g.1) }; b.trimAnswers() } }
        if took { objectWillChange.send() }
        if SharedAnswers.watch == nil {
            SharedAnswers.watch = NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)
                .debounce(for: .seconds(1), scheduler: DispatchQueue.main).sink { [weak self] _ in self?.shareAnswers() }
        }
    }
}

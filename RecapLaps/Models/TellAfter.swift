import Foundation

/// Who a meeting's changes touch, once the user has said they're right (0.31): one line per person, with the words ready. Worked out on the device; the
/// app sends nothing.
enum TellAfter {
    enum Change: Equatable {
        /// A date that moved, and everyone it matters to, its owner first.
        case moved(title: String, from: Date?, to: Date, who: [String], project: String)
        /// Something somebody has now.
        case gave(text: String, due: Date?, who: String, project: String)
    }

    struct Person: Codable, Identifiable, Equatable {
        var who: String
        var why: String
        var words: String
        var subject: String
        var project: String
        /// When it was put off to Today.
        var at: Date? = nil
        var id: String { KnowHow.plain(who) }
        var tell: Tell { Tell(who: who, project: project, words: words, subject: subject) }
    }

    /// A name to write to: not a voice nobody has named, and not a group ("Contractors") (0.36). `plain` is `KnowHow.plain`.
    static func isSomeone(_ plain: String) -> Bool {
        let groups: Set<String> = ["", "unknown", "none", "someone", "team", "everyone", "voice", "speaker", "other speaker", "contractors", "contractor", "developers", "engineers", "admins", "vendors", "leads", "users", "members", "stakeholders", "others"]
        return !groups.contains(plain) && plain.range(of: #"^(voice|speaker) ?([0-9]+|[a-z])?$|\b(team|teams|contractors|group)$"#, options: .regularExpression) == nil
    }

    static func people(_ changes: [Change], isMe: (String) -> Bool, now: Date = Date()) -> [Person] {
        var order: [String] = [], names: [String: String] = [:], mine: [String: [Change]] = [:]
        func add(_ who: String, _ c: Change) {
            let k = KnowHow.plain(who)
            guard !isMe(who), isSomeone(k), mine[k]?.contains(c) != true else { return }
            if names[k] == nil { order.append(k); names[k] = who }
            mine[k, default: []].append(c)
        }
        for c in changes {
            switch c {
            case .moved(_, _, _, let who, _): for w in who { add(w, c) }
            case .gave(_, _, let who, _): add(who, c)
            }
        }
        return order.compactMap { k in
            guard let who = names[k], let list = mine[k] else { return nil }
            func day(_ d: Date) -> String { d.formatted(.dateTime.month(.wide).day()) }
            var says: [String] = [], why: [String] = [], projects: [String] = []
            for c in list {
                switch c {
                case .moved(let t, let from, let to, _, let p):
                    let it = Tell.the(t)
                    let s = from.map { "\(it) moves from \(day($0)) to \(day(to))." } ?? "\(it) is now set for \(day(to))."
                    says.append(says.isEmpty ? s : s.prefix(1).uppercased() + s.dropFirst())
                    why.append("\(t) moves to \(TodayTalk.day(to))")
                    projects.append(p)
                case .gave(let text, let due, _, let p):
                    let whole = text.trimmingCharacters(in: CharacterSet(charactersIn: ". \n")), thing = Tell.thing(text)
                    let when = due.map { ", due \(TodayTalk.near($0, now))" } ?? ""
                    let s = thing == whole ? "you have this one: \(Tell.lower(whole))\(when)." : "you have \(Tell.lower(thing))\(when)."
                    says.append(says.isEmpty ? s : s.prefix(1).uppercased() + s.dropFirst())
                    why.append(thing == whole ? "Has: \(Tell.lower(whole))" : "Has \(Tell.lower(thing))")
                    projects.append(p)
                }
            }
            let project = projects.first { !$0.isEmpty } ?? ""
            return Person(who: who, why: why.joined(separator: ". "), words: "\(Tell.first(who)), \(says.joined(separator: " ")) Does that still work for you?",
                          subject: (project.isEmpty ? "" : project + ": ") + (why.first ?? ""), project: project)
        }
    }

    /// The owner of a date, then others with open work on the project, at most four in all.
    static func touched(owner: String?, project: ProjectStatus?, actions: [ActionItem]) -> [String] {
        var out: [String] = []
        for n in [owner].compactMap({ $0 }) + actions.compactMap(\.owner) + (project?.open(.milestone).compactMap(\.roamOwner) ?? []) where !out.contains(where: { KnowHow.plain($0) == KnowHow.plain(n) }) { out.append(n) }
        return Array(out.prefix(4))
    }
}

/// People still to tell, put off to Today: on this device only, for three days.
@MainActor
final class TellLater: ObservableObject {
    static let shared = TellLater()
    private static let key = "tellLater"
    @Published private(set) var people: [TellAfter.Person] = []
    private let saved: UserDefaults

    init(saved: UserDefaults = .standard, now: Date = Date()) {
        self.saved = saved
        if !Demo.isOn, let d = saved.data(forKey: Self.key), let l = try? JSONDecoder().decode([TellAfter.Person].self, from: d) {
            people = l.filter { now.timeIntervalSince($0.at ?? .distantPast) < 3 * 86_400 }
        }
    }

    /// The newest words win for someone already waiting.
    func add(_ list: [TellAfter.Person], now: Date = Date()) {
        guard !list.isEmpty else { return }
        let ids = Set(list.map(\.id))
        people = people.filter { !ids.contains($0.id) } + list.map { p in var q = p; q.at = now; return q }
        keep()
    }
    func remove(_ id: String) { people.removeAll { $0.id == id }; keep() }
    func clear() { people = []; keep() }
    private func keep() { if !Demo.isOn { saved.set(try? JSONEncoder().encode(people), forKey: Self.key) } }
}

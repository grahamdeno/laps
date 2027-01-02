import Foundation

/// What the user or Jonas knows about someone beyond their team (0.76, drawing 85, approved 2026-12-31 with what it saves): who else they help and how much, whose customer they are, what they do in the user's words,
/// that it isn't known or doesn't matter, and who put them on their team. In knowhow.json with the teams.
struct PersonFacts: Codable, Equatable, Identifiable {
    struct Help: Codable, Equatable, Hashable {
        var team: String
        /// "a little", "about half" or "most of the time".
        var much: String?
        var project: String?
        static let amounts = ["a little", "about half", "most of the time"]
        var words: String { (much.map { $0 + " " } ?? "") + "on \(team)" + (project.map { ", for \($0)" } ?? "") }
    }
    enum Known: String, Codable {
        case notYet, noMatter
        init(from d: Decoder) throws { self = Known(rawValue: (try? d.singleValueContainer().decode(String.self)) ?? "") ?? .notYet }
    }
    /// `KnowHow.plain` of the name, so any way of writing it finds them.
    var id: String
    var name: String
    var says = ""
    var helps: [Help] = []
    var customerOf: String?
    var known: Known?
    /// Jonas put them on this team, and why. Gone once the user changes their team.
    var placedOn: String?
    var placedWhy: String?
    /// Away until this day, when the user says so (0.84): only the day, never why. Not in Drive or sent to the AI.
    var awayUntil: Date?
    var at = Date()

    init(_ name: String) { self.name = name; id = KnowHow.plain(name) }
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        name = try c.decode(String.self, forKey: .name)
        id = (try? c.decode(String.self, forKey: .id)) ?? KnowHow.plain(name)
        says = (try? c.decodeIfPresent(String.self, forKey: .says)) ?? ""
        helps = ((try? c.decodeIfPresent([Lossy<Help>].self, forKey: .helps)) ?? []).compactMap(\.value)
        customerOf = try? c.decodeIfPresent(String.self, forKey: .customerOf)
        known = try? c.decodeIfPresent(Known.self, forKey: .known)
        placedOn = try? c.decodeIfPresent(String.self, forKey: .placedOn)
        placedWhy = try? c.decodeIfPresent(String.self, forKey: .placedWhy)
        awayUntil = try? c.decodeIfPresent(Date.self, forKey: .awayUntil)
        at = (try? c.decodeIfPresent(Date.self, forKey: .at)) ?? .distantPast
    }
    var isEmpty: Bool { says.isEmpty && helps.isEmpty && customerOf == nil && known == nil && placedOn == nil && awayUntil == nil }
    func isAway(_ now: Date, calendar: Calendar = .current) -> Bool { awayUntil.map { calendar.startOfDay(for: now) < calendar.startOfDay(for: $0) } ?? false }
}

extension KnowHow {
    func facts(_ name: String) -> PersonFacts? { let k = Self.plain(name); return facts.first { $0.id == k } }
    mutating func setFacts(_ name: String, now: Date = Date(), _ change: (inout PersonFacts) -> Void) {
        var f = facts(name) ?? PersonFacts(name)
        change(&f)
        f.at = now
        facts.removeAll { $0.id == f.id }
        // Kept empty, so another device's older copy doesn't bring back what was taken out.
        facts.append(f)
    }

    /// Two names on one address: one person, written twice. The one on the user's list or a team stays; else the longer.
    static func joined(_ had: [Contact], _ found: [Contact], known: Set<String>) -> [(from: String, to: String)] {
        let old = Dictionary(had.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })
        var out: [(from: String, to: String)] = [], seen = Set<String>()
        for c in found {
            guard let was = old[c.id], c.name.contains(" "), was.contains(" "), PersonName.key(was) != PersonName.key(c.name),
                  // One name in common, so an address passed on to somebody new doesn't make two people one.
                  !Set(PersonName.key(was).split(separator: " ")).isDisjoint(with: PersonName.key(c.name).split(separator: " ")), seen.insert(c.id).inserted else { continue }
            let a = PersonName.clean(was), b = PersonName.clean(c.name), ka = known.contains(plain(a)), kb = known.contains(plain(b))
            // Both are people the user already has: that's theirs to say.
            guard !(ka && kb) else { continue }
            let to = ka ? a : kb ? b : a.count >= b.count ? a : b
            out.append((from: to == a ? b : a, to: to))
        }
        return out
    }
}

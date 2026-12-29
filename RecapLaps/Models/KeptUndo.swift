import Foundation

/// Undo that survives a restart (0.32). What a change did to each file is kept as the parts that differ, before and after. Taking it back changes only
/// those parts, and only while each is still what the change left: whatever was done since stays, and a line changed again since is never rolled back.
enum JSONPart: Codable, Equatable {
    case object([String: JSONPart]), array([JSONPart]), text(String), number(Double), flag(Bool), null

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let v = try? c.decode(Bool.self) { self = .flag(v) }
        else if let v = try? c.decode(Double.self) { self = .number(v) }
        else if let v = try? c.decode(String.self) { self = .text(v) }
        else if let v = try? c.decode([JSONPart].self) { self = .array(v) }
        else { self = .object(try c.decode([String: JSONPart].self)) }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .object(let v): try c.encode(v)
        case .array(let v): try c.encode(v)
        case .text(let v): try c.encode(v)
        case .number(let v): try c.encode(v)
        case .flag(let v): try c.encode(v)
        case .null: try c.encodeNil()
        }
    }
}

enum KeptUndo {
    /// One file a change touched, by name, so it's still found when the meetings move to iCloud. `before` nil: the change made the file.
    struct Op: Codable, Equatable {
        var file: String
        var before: JSONPart?
        var after: JSONPart
    }

    struct Entry: Codable, Equatable, Identifiable {
        var id: UUID
        var label: String
        var at: Date
        var ops: [Op]
    }

    static let days = 14
    /// When something was last changed: moves on with every save, so it never says two versions disagree.
    /// "uses": how often a feature was used is counted in the same tap; a later count must never stop an Undo (0.51).
    static let stamps: Set<String> = ["updatedAt", "changedAt", "lastChanged", "listAt", "payoffAt", "effortAt", "projectsAt", "nextNew", "uses"]
    private static let names = ["id", "key", "term", "name"]

    // MARK: What a change did

    /// Only what differs, with each line's id. Nil when nothing does.
    static func parts(_ before: JSONPart, _ after: JSONPart) -> (before: JSONPart, after: JSONPart)? {
        guard before != after else { return nil }
        switch (before, after) {
        case (.object(let b), .object(let a)):
            var pb: [String: JSONPart] = [:], pa: [String: JSONPart] = [:]
            for k in Set(b.keys).union(a.keys) {
                if let x = b[k], let y = a[k] {
                    if let d = parts(x, y) { pb[k] = d.before; pa[k] = d.after } else if names.contains(k) { pb[k] = x; pa[k] = y }
                } else {
                    pb[k] = b[k]; pa[k] = a[k]
                }
            }
            return (.object(pb), .object(pa))
        case (.array(let b), .array(let a)):
            guard let kb = keys(b, with: a), let ka = keys(a, with: b), sameOrder(kb, ka) else { return (before, after) }
            let inB = Dictionary(uniqueKeysWithValues: zip(kb, b)), inA = Dictionary(uniqueKeysWithValues: zip(ka, a))
            var pb: [JSONPart] = [], pa: [JSONPart] = []
            for (k, x) in zip(kb, b) {
                if let y = inA[k] { if let d = parts(x, y) { pb.append(d.before); pa.append(d.after) } } else { pb.append(x) }
            }
            for (k, y) in zip(ka, a) where inB[k] == nil { pa.append(y) }
            return (.array(pb), .array(pa))
        default:
            return (before, after)
        }
    }

    // MARK: Taking it out again

    /// `now` with the change taken out, or nil when something it touched has changed since.
    static func takeOut(_ before: JSONPart, _ after: JSONPart, from now: JSONPart, at stamp: String) -> JSONPart? {
        switch (before, after, now) {
        case (.object(let b), .object(let a), .object(var n)):
            for k in Set(b.keys).union(a.keys) {
                if stamps.contains(k) {
                    // Marked changed now, so another device takes the undone version as the newer one.
                    if case .text? = n[k], b[k] != a[k] { n[k] = .text(stamp) }
                    continue
                }
                if b[k] == a[k] { continue }
                if let x = b[k], let y = a[k], let z = n[k] {
                    guard let back = takeOut(x, y, from: z, at: stamp) else { return nil }
                    n[k] = back
                } else {
                    guard n[k] == a[k] else { return nil }
                    n[k] = b[k]
                }
            }
            return .object(n)
        case (.array(let b), .array(let a), .array(let n)):
            guard let kb = keys(b, with: a), let ka = keys(a, with: b), sameOrder(kb, ka), let kn = keys(n, with: a + b),
                  kb.isEmpty == false || ka.isEmpty == false else { return now == after ? before : nil }
            let inB = Dictionary(uniqueKeysWithValues: zip(kb, b)), inA = Dictionary(uniqueKeysWithValues: zip(ka, a)), inN = Set(kn)
            // Something it changed or added is gone: there's nothing left to put right.
            for k in ka where !inN.contains(k) { return nil }
            var out: [JSONPart] = []
            for (k, z) in zip(kn, n) {
                switch (inB[k], inA[k]) {
                case (let x?, let y?):
                    guard let back = takeOut(x, y, from: z, at: stamp) else { return nil }
                    out.append(back)
                case (nil, let y?):
                    guard same(z, y) else { return nil }
                default:
                    out.append(z)   // not part of this change, or taken away by it and there again
                }
            }
            for (k, x) in zip(kb, b) where inA[k] == nil && !inN.contains(k) { out.append(x) }
            return .array(out)
        default:
            return now == after ? before : nil
        }
    }

    /// The whole change, on every file it touched, or nil when any part of it can't come out.
    static func undo(_ ops: [Op], files: (String) -> Data?, at now: Date = Date()) -> [String: Data]? {
        let stamp = ISO8601DateFormatter().string(from: now)
        var out: [String: Data] = [:]
        for op in ops {
            guard let data = files(op.file), let value = try? JSONDecoder().decode(JSONPart.self, from: data) else { return nil }
            let back: JSONPart?
            if let before = op.before { back = takeOut(before, op.after, from: value, at: stamp) }
            else if op.file.hasPrefix("meeting-"), case .object(var m) = value, m["deletedAt"] == nil {
                m["deletedAt"] = .text(stamp)   // a meeting it brought in goes to Recently Deleted, as Undo always did
                back = .object(m)
            } else { back = nil }
            guard let back, let written = try? encoder.encode(back) else { return nil }
            out[op.file] = written
        }
        return out.isEmpty ? nil : out
    }

    /// What each file held before and after, as the parts that differ. Nil when a file can't be read as JSON.
    static func ops(_ files: [String: (before: Data?, after: Data)]) -> [Op]? {
        var out: [Op] = []
        for (name, f) in files.sorted(by: { $0.key < $1.key }) {
            guard let after = try? JSONDecoder().decode(JSONPart.self, from: f.after) else { return nil }
            guard let was = f.before else {
                // The meeting itself is in its file; only that it was made is kept here.
                guard name.hasPrefix("meeting-") else { return nil }
                out.append(Op(file: name, before: nil, after: .null)); continue
            }
            guard let before = try? JSONDecoder().decode(JSONPart.self, from: was) else { return nil }
            if let d = parts(before, after) { out.append(Op(file: name, before: d.before, after: d.after)) }
        }
        return out.isEmpty ? nil : out
    }

    static let encoder: JSONEncoder = { let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys]; return e }()

    // MARK: Lines in a list

    /// Each line's own name, when every line on both sides has one and no two share it. Nil: the list only makes sense whole.
    private static func keys(_ list: [JSONPart], with other: [JSONPart]) -> [String]? {
        let all = list + other
        if all.allSatisfy({ if case .text = $0 { return true } else { return false } }) {
            let k = list.compactMap { p -> String? in if case .text(let s) = p { return s } else { return nil } }
            return Set(k).count == k.count ? k : nil
        }
        func name(_ p: JSONPart, _ n: String) -> String? {
            guard case .object(let o) = p, case .text(let s)? = o[n] else { return nil }
            return s
        }
        for n in names where all.allSatisfy({ name($0, n) != nil }) {
            let k = list.compactMap { name($0, n) }
            if Set(k).count == k.count { return k }
        }
        return nil
    }

    /// The lines on both sides stand in the same order: a list the user put in another order is put back whole or not at all.
    private static func sameOrder(_ a: [String], _ b: [String]) -> Bool {
        let inA = Set(a), inB = Set(b)
        return a.filter(inB.contains) == b.filter(inA.contains)
    }

    /// The same but for when it was saved.
    private static func same(_ a: JSONPart, _ b: JSONPart) -> Bool { bare(a) == bare(b) }
    private static func bare(_ p: JSONPart) -> JSONPart {
        switch p {
        case .object(let o): return .object(o.filter { !stamps.contains($0.key) }.mapValues(bare))
        case .array(let l): return .array(l.map(bare))
        default: return p
        }
    }
}

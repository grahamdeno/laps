import CryptoKit
import Foundation

/// How the user's own devices know each other without a code (0.31, his yes 2026-12-27). They share a secret through iCloud Keychain. The secret itself is never
/// sent: a recording device announces a proof that it holds it, the other answers with its own, and everything after that is sealed with a key made fresh for
/// that one connection. A device without the secret can neither join, read, nor pretend.
enum LinkPass {
    static func nonce() -> Data { Data((0..<16).map { _ in UInt8.random(in: .min ... .max) }) }

    private static func proof(_ words: String, _ parts: [Data], _ secret: Data) -> Data {
        var d = Data(words.utf8)
        for p in parts { d.append(p) }
        return Data(HMAC<SHA256>.authenticationCode(for: d, using: SymmetricKey(data: secret)))
    }

    /// What a recording device says to the network: a random number and its proof. Never the meeting, a name or the secret.
    static func announce(_ host: Data, secret: Data) -> [String: String] {
        ["n": host.base64EncodedString(), "p": proof("host", [host], secret).base64EncodedString()]
    }

    /// The announcement's number, when one of the user's own devices made it.
    static func own(_ info: [String: String]?, secret: Data) -> Data? {
        guard let n = info?["n"].flatMap({ Data(base64Encoded: $0) }), n.count == 16, let p = info?["p"].flatMap({ Data(base64Encoded: $0) }),
              same(p, proof("host", [n], secret)) else { return nil }
        return n
    }

    /// What the joining device sends: its own number and its proof, tied to this recording. Its first byte can't start a typed code.
    static func ticket(host: Data, join: Data, secret: Data) -> Data { Data([1]) + join + proof("join", [host, join], secret) }

    static func isTicket(_ d: Data?) -> Bool { d?.count == 49 && d?.first == 1 }

    /// The joining device's number, when the ticket is good.
    static func check(_ ticket: Data, host: Data, secret: Data) -> Data? {
        guard isTicket(ticket) else { return nil }
        let all = [UInt8](ticket), join = Data(all[1..<17])
        return same(Data(all[17...]), proof("join", [host, join], secret)) ? join : nil
    }

    /// Takes the same time wherever they differ.
    private static func same(_ a: Data, _ b: Data) -> Bool {
        guard a.count == b.count else { return false }
        return zip(a, b).reduce(UInt8(0)) { $0 | ($1.0 ^ $1.1) } == 0
    }
}

/// Seals what goes over one connection, a different key each way, and refuses anything changed or sent twice.
struct LinkSeal {
    private let out: SymmetricKey
    private let into: SymmetricKey
    private var sent: UInt64 = 0
    private var newest: UInt64 = 0
    private var seen: Set<UInt64> = []

    init(secret: Data, host: Data, join: Data, hosting: Bool) {
        func key(_ way: String) -> SymmetricKey {
            HKDF<SHA256>.deriveKey(inputKeyMaterial: SymmetricKey(data: secret), salt: host + join, info: Data(way.utf8), outputByteCount: 32)
        }
        out = key(hosting ? "from host" : "from joiner")
        into = key(hosting ? "from joiner" : "from host")
    }

    mutating func seal(_ plain: Data) -> Data? {
        sent += 1
        let n = Self.bytes(sent)
        return (try? ChaChaPoly.seal(plain, using: out, authenticating: n)).map { n + $0.combined }
    }

    mutating func open(_ sealed: Data) -> Data? {
        let all = Data(sealed)
        guard all.count > 8 else { return nil }
        let head = Data(all.prefix(8)), n = head.reduce(UInt64(0)) { $0 << 8 | UInt64($1) }
        // A message can overtake a few others, but none is taken twice.
        guard n > 0, !seen.contains(n), newest <= 200 || n > newest - 200, let box = try? ChaChaPoly.SealedBox(combined: Data(all.dropFirst(8))),
              let plain = try? ChaChaPoly.open(box, using: into, authenticating: head) else { return nil }
        seen.insert(n)
        newest = max(newest, n)
        if seen.count > 400 { let floor = newest > 200 ? newest - 200 : 0; seen = seen.filter { $0 >= floor } }
        return plain
    }

    private static func bytes(_ n: UInt64) -> Data { Data((0..<8).reversed().map { UInt8(truncatingIfNeeded: n >> (UInt64($0) * 8)) }) }
}

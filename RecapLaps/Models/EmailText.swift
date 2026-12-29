import Foundation

/// The words of an email (0.52), from one dragged in or chosen as a file (.eml), or pasted with its header lines. Read on the device; attachments are left out.
struct EmailText: Equatable {
    var from: String?
    var subject: String?
    var sent: Date?
    var body: String

    // MARK: Pasted

    /// Only when the first lines are header lines ("From:", "Sent:", "Subject:"): anything else is ordinary words.
    static func pasted(_ s: String) -> EmailText? {
        var head: [String: String] = [:]
        let lines = s.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        var i = 0
        while i < lines.count, lines[i].trimmingCharacters(in: .whitespaces).isEmpty { i += 1 }
        while i < lines.count {
            let line = lines[i].trimmingCharacters(in: CharacterSet(charactersIn: " \t*"))
            if line.isEmpty { if head.isEmpty { return nil }; break }
            guard let c = line.firstIndex(of: ":") else { break }
            let key = line[..<c].lowercased().trimmingCharacters(in: CharacterSet(charactersIn: " *"))
            guard ["from", "sent", "date", "to", "cc", "subject", "importance", "reply-to"].contains(key) else { break }
            head[key] = line[line.index(after: c)...].trimmingCharacters(in: CharacterSet(charactersIn: " *"))
            i += 1
        }
        guard head["from"] != nil, head["subject"] != nil || head["sent"] != nil || head["date"] != nil else { return nil }
        return EmailText(from: name(head["from"]), subject: head["subject"], sent: date(head["sent"] ?? head["date"]),
                         body: lines[i...].joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines))
    }

    // MARK: A message file

    init?(eml data: Data) {
        guard let raw = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else { return nil }
        let part = Self.split(raw.replacingOccurrences(of: "\r\n", with: "\n"))
        guard part.head["from"] != nil, part.head["subject"] != nil || part.head["date"] != nil else { return nil }
        from = Self.name(part.head["from"].map(Self.word))
        subject = part.head["subject"].map(Self.word)
        sent = Self.date(part.head["date"])
        body = Self.words(part, depth: 0) ?? ""
    }

    init(from: String?, subject: String?, sent: Date?, body: String) { self.from = from; self.subject = subject; self.sent = sent; self.body = body }

    private typealias Part = (head: [String: String], body: String)

    private static func split(_ s: String) -> Part {
        let cut = s.range(of: "\n\n")
        var head: [String: String] = [:], last = ""
        for line in (cut.map { String(s[..<$0.lowerBound]) } ?? s).components(separatedBy: "\n") {
            if let f = line.first, f == " " || f == "\t", !last.isEmpty { head[last]! += " " + line.trimmingCharacters(in: .whitespaces); continue }
            guard let c = line.firstIndex(of: ":") else { continue }
            last = line[..<c].lowercased()
            if head[last] == nil { head[last] = line[line.index(after: c)...].trimmingCharacters(in: .whitespaces) } else { last = "" }
        }
        return (head, cut.map { String(s[$0.upperBound...]) } ?? "")
    }

    /// The plain words, else the web page's. Parts that are attachments are skipped.
    private static func words(_ p: Part, depth: Int) -> String? {
        let type = (p.head["content-type"] ?? "text/plain"), low = type.lowercased()
        if (p.head["content-disposition"] ?? "").lowercased().hasPrefix("attachment") { return nil }
        if low.hasPrefix("multipart/") {
            guard depth < 6, let mark = value("boundary", in: type) else { return nil }
            var plain: String?, page: String?
            for piece in p.body.components(separatedBy: "--" + mark).dropFirst() {
                if piece.hasPrefix("--") { break }
                let q = split(String(piece.drop { $0 == "\n" })), found = words(q, depth: depth + 1)
                if (q.head["content-type"] ?? "text/plain").lowercased().hasPrefix("text/html") { page = page ?? found } else { plain = plain ?? found }
            }
            return plain.flatMap { $0.isEmpty ? nil : $0 } ?? page
        }
        guard low.hasPrefix("text/") else { return nil }
        let set = (value("charset", in: type) ?? "utf-8").lowercased()
        let latin = set.hasPrefix("iso-8859") || set.hasPrefix("windows-125")
        func text(_ d: Data) -> String { (latin ? String(data: d, encoding: set.hasPrefix("windows") ? .windowsCP1252 : .isoLatin1) : String(data: d, encoding: .utf8)) ?? String(decoding: d, as: UTF8.self) }
        var out: String
        switch (p.head["content-transfer-encoding"] ?? "").lowercased() {
        case "base64": out = Data(base64Encoded: p.body, options: .ignoreUnknownCharacters).map(text) ?? ""
        case "quoted-printable": out = text(quoted(p.body))
        default: out = p.body
        }
        if low.hasPrefix("text/html") { out = plain(html: out) }
        return out.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func value(_ key: String, in header: String) -> String? {
        guard let r = header.range(of: key + "=", options: .caseInsensitive) else { return nil }
        let rest = header[r.upperBound...]
        if rest.first == "\"" { return rest.dropFirst().prefix { $0 != "\"" }.description }
        return rest.prefix { $0 != ";" && $0 != " " }.description
    }

    static func quoted(_ s: String) -> Data {
        var out = Data(), b = Array(s.utf8)[...]
        func hex(_ c: UInt8) -> UInt8? { switch c { case 48...57: return c - 48; case 65...70: return c - 55; case 97...102: return c - 87; default: return nil } }
        while let c = b.popFirst() {
            guard c == 61 else { out.append(c); continue }
            if b.first == 10 { b.removeFirst(); continue }                       // a line that goes on
            if b.count >= 2, let h = hex(b[b.startIndex]), let l = hex(b[b.startIndex + 1]) { out.append(h * 16 + l); b.removeFirst(2) } else { out.append(c) }
        }
        return out
    }

    /// Header words written as =?utf-8?Q?…?= or =?utf-8?B?…?=.
    static func word(_ s: String) -> String {
        guard let r = try? NSRegularExpression(pattern: #"=\?([^?]+)\?([QqBb])\?([^?]*)\?=(?:\s+(?==\?))?"#) else { return s }
        var out = "", at = s.startIndex
        for m in r.matches(in: s, range: NSRange(s.startIndex..., in: s)) {
            guard let all = Range(m.range, in: s), let e = Range(m.range(at: 2), in: s), let w = Range(m.range(at: 3), in: s) else { continue }
            out += s[at..<all.lowerBound]
            let d = s[e].lowercased() == "b" ? Data(base64Encoded: String(s[w])) ?? Data() : quoted(s[w].replacingOccurrences(of: "_", with: " "))
            out += String(data: d, encoding: .utf8) ?? String(data: d, encoding: .isoLatin1) ?? ""
            at = all.upperBound
        }
        return out + s[at...]
    }

    static func plain(html: String) -> String {
        var t = html.replacingOccurrences(of: #"(?is)<(script|style|head)\b.*?</\1>"#, with: "", options: .regularExpression)
        t = t.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        t = t.replacingOccurrences(of: #"(?i)<br\s*/?>|</(p|div|tr|li|h[1-6])>"#, with: "\n", options: .regularExpression)
        t = t.replacingOccurrences(of: #"(?i)<li[^>]*>"#, with: "- ", options: .regularExpression)
        t = t.replacingOccurrences(of: #"(?i)</t[dh]>"#, with: "  ", options: .regularExpression)
        t = t.replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
        for (a, b) in [("&nbsp;", " "), ("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&#39;", "'"), ("&rsquo;", "\u{2019}"), ("&lsquo;", "\u{2018}"), ("&ldquo;", "\u{201C}"), ("&rdquo;", "\u{201D}"), ("&ndash;", "\u{2013}"), ("&mdash;", "\u{2014}"), ("&amp;", "&")] {
            t = t.replacingOccurrences(of: a, with: b)
        }
        return t.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: "\n")
            .replacingOccurrences(of: #"\n{3,}"#, with: "\n\n", options: .regularExpression)
    }

    // MARK: Who and when

    /// The person's name; an address alone gives nothing, since addresses never go to the AI.
    static func name(_ s: String?) -> String? {
        guard var n = s else { return nil }
        if let a = n.firstIndex(of: "<") { n = String(n[..<a]) }
        n = n.replacingOccurrences(of: #"[\[(]?([a-z]+:)?[^\s\[(<]+@[^\s\])>]+[\])]?"#, with: "", options: .regularExpression).trimmingCharacters(in: CharacterSet(charactersIn: " \"'"))
        // "Shah, Ravi" is Ravi Shah.
        let two = n.components(separatedBy: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        if two.count == 2, !two[1].isEmpty, !two[0].contains(" ") { n = two[1] + " " + two[0] }
        return n.isEmpty ? nil : n
    }

    static func date(_ s: String?) -> Date? {
        guard let s = s?.replacingOccurrences(of: #"\s*\([^)]*\)\s*$"#, with: "", options: .regularExpression).replacingOccurrences(of: " at ", with: " ").replacingOccurrences(of: "\u{202F}", with: " ")
            .trimmingCharacters(in: .whitespaces), !s.isEmpty else { return nil }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        for p in ["EEE, d MMM yyyy HH:mm:ss Z", "d MMM yyyy HH:mm:ss Z", "EEE, d MMM yyyy HH:mm Z", "EEEE, MMMM d, yyyy h:mm a", "EEEE, MMMM d, yyyy h:mm:ss a", "MMMM d, yyyy h:mm:ss a zzz", "MMMM d, yyyy h:mm a", "MMM d, yyyy, h:mm a", "MMM d, yyyy h:mm a", "M/d/yyyy h:mm a", "M/d/yy, h:mm a", "M/d/yyyy h:mm:ss a"] {
            f.dateFormat = p
            if let d = f.date(from: s) { return d }
        }
        return nil
    }
}

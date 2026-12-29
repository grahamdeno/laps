import Compression
import Foundation

/// Reads the words and pictures in a Word file (0.52, approved 2026-12-29), on the device. A .docx is a zip of XML files.
struct ZipFile {
    private struct Entry { var method: Int, size: Int, full: Int, at: Int }
    private let data: Data
    private var entries: [String: Entry] = [:]
    static let most = 60_000_000

    init?(_ raw: Data) {
        data = Data(raw)
        guard data.count > 22, data.starts(with: [0x50, 0x4B]) else { return nil }
        // The list of files is at the end, after at most 64 KB of comment.
        guard let end = stride(from: data.count - 22, through: max(0, data.count - 65_557), by: -1).first(where: { four($0) == 0x0605_4B50 }) else { return nil }
        var at = four(end + 16)
        for _ in 0..<min(two(end + 10), 5000) {
            guard at + 46 <= data.count, four(at) == 0x0201_4B50 else { return nil }
            let name = two(at + 28), extra = two(at + 30), note = two(at + 32)
            guard at + 46 + name <= data.count else { return nil }
            entries[String(decoding: data[(at + 46)..<(at + 46 + name)], as: UTF8.self)] = Entry(method: two(at + 10), size: four(at + 20), full: four(at + 24), at: four(at + 42))
            at += 46 + name + extra + note
        }
        guard !entries.isEmpty else { return nil }
    }

    private func two(_ i: Int) -> Int { i >= 0 && i + 2 <= data.count ? Int(data[i]) | Int(data[i + 1]) << 8 : 0 }
    private func four(_ i: Int) -> Int { two(i) | two(i + 2) << 16 }

    func read(_ name: String) -> Data? {
        guard let e = entries[name], e.full > 0, e.full <= Self.most, e.at + 30 <= data.count, four(e.at) == 0x0403_4B50 else { return nil }
        let start = e.at + 30 + two(e.at + 26) + two(e.at + 28)
        guard e.size >= 0, start + e.size <= data.count else { return nil }
        let packed = data.subdata(in: start..<(start + e.size))
        if e.method == 0 { return packed }
        guard e.method == 8 else { return nil }
        var out = Data(count: e.full)
        let n = out.withUnsafeMutableBytes { o in
            packed.withUnsafeBytes { i -> Int in
                guard let to = o.bindMemory(to: UInt8.self).baseAddress, let from = i.bindMemory(to: UInt8.self).baseAddress else { return 0 }
                return compression_decode_buffer(to, e.full, from, packed.count, nil, COMPRESSION_ZLIB)
            }
        }
        return n == e.full ? out : nil
    }
}

struct DocxFile {
    struct Paragraph: Equatable {
        /// Split where the writer broke the line.
        var lines: [String] = [""]
        /// Pictures in it, by the name of their file inside.
        var pictures: [String] = []
        var text: String { lines.joined(separator: "\n") }
    }
    let paragraphs: [Paragraph]
    private let zip: ZipFile

    init?(_ data: Data) {
        guard let zip = ZipFile(data), let doc = zip.read("word/document.xml") else { return nil }
        self.zip = zip
        let reader = Reader(links: zip.read("word/_rels/document.xml.rels").map(Links.read) ?? [:])
        let xml = XMLParser(data: doc)
        xml.shouldResolveExternalEntities = false
        xml.delegate = reader
        guard xml.parse() || !reader.out.isEmpty else { return nil }
        paragraphs = reader.out
    }

    var text: String { paragraphs.map(\.text).joined(separator: "\n").replacingOccurrences(of: "\n{3,}", with: "\n\n", options: .regularExpression).trimmingCharacters(in: .whitespacesAndNewlines) }
    func picture(_ name: String) -> Data? { zip.read(name) }

    private final class Links: NSObject, XMLParserDelegate {
        var out: [String: String] = [:]
        static func read(_ d: Data) -> [String: String] {
            let l = Links(), x = XMLParser(data: d)
            x.shouldResolveExternalEntities = false
            x.delegate = l
            x.parse()
            return l.out
        }
        func parser(_ p: XMLParser, didStartElement e: String, namespaceURI: String?, qualifiedName: String?, attributes a: [String: String]) {
            // Only pictures kept in the file itself: a linked one is an address, and nothing here fetches.
            if let id = a["Id"], let t = a["Target"], a["TargetMode"] != "External", !t.contains("..") { out[id] = t.hasPrefix("/") ? String(t.dropFirst()) : "word/" + t }
        }
    }

    private final class Reader: NSObject, XMLParserDelegate {
        let links: [String: String]
        var out: [Paragraph] = []
        private var now = Paragraph(), depth = 0, inText = false, skip = 0
        init(links: [String: String]) { self.links = links }

        func parser(_ p: XMLParser, didStartElement e: String, namespaceURI: String?, qualifiedName: String?, attributes a: [String: String]) {
            // Word writes some things twice, the second for older versions; and deleted words stay in the file.
            if e == "mc:Fallback" || e == "w:del" { skip += 1 }
            guard skip == 0 else { return }
            switch e {
            case "w:p": depth += 1; if depth == 1 { now = Paragraph() }
            case "w:t": inText = true
            case "w:br", "w:cr": now.lines.append("")
            case "w:tab": now.lines[now.lines.count - 1] += " "
            case "a:blip": if let id = a["r:embed"], let f = links[id] { now.pictures.append(f) }
            default: break
            }
        }
        func parser(_ p: XMLParser, foundCharacters s: String) { if inText, skip == 0 { now.lines[now.lines.count - 1] += s } }
        func parser(_ p: XMLParser, didEndElement e: String, namespaceURI: String?, qualifiedName: String?) {
            if e == "mc:Fallback" || e == "w:del" { skip -= 1; return }
            guard skip == 0 else { return }
            if e == "w:t" { inText = false }
            if e == "w:p" { depth -= 1; if depth == 0 { out.append(now) } }
        }
    }
}

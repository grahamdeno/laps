import Foundation

/// Reads the words and numbers in an Excel workbook, .xlsx or .xlsm (0.63.1), on the device. Only what the cells show is read: a macro is never opened, let alone run, and a formula gives the value Excel last saved.
/// Hidden sheets are left out and counted, so nothing the user can't see is sent.
struct XlsxFile {
    struct Sheet: Equatable { var name: String; var rows: [[String]] }
    let sheets: [Sheet]
    let hidden: Int
    static let mostRows = 5_000

    init?(_ data: Data) {
        guard let zip = ZipFile(data), let book = zip.read("xl/workbook.xml") else { return nil }
        let b = Tags(book)
        let links = Dictionary(Tags(zip.read("xl/_rels/workbook.xml.rels") ?? Data()).all.filter { $0.name == "Relationship" && $0.at["TargetMode"] != "External" }.compactMap { t in t.at["Id"].flatMap { id in t.at["Target"].map { (id, $0) } } }, uniquingKeysWith: { a, _ in a })
        let shared = zip.read("xl/sharedStrings.xml").map(Shared.read) ?? []
        let dates = zip.read("xl/styles.xml").map(Self.dateStyles) ?? []
        let from1904 = b.all.contains { $0.name == "workbookPr" && ["1", "true"].contains($0.at["date1904"] ?? "") }
        var out: [Sheet] = [], away = 0
        for s in b.all where s.name == "sheet" {
            if let st = s.at["state"], st != "visible" { away += 1; continue }
            guard let id = s.at["r:id"], let t = links[id], !t.contains("..") else { continue }
            guard let xml = zip.read(t.hasPrefix("/") ? String(t.dropFirst()) : "xl/" + t) else { continue }
            let rows = Cells.read(xml, shared: shared, dates: dates, from1904: from1904)
            if !rows.isEmpty { out.append(Sheet(name: s.at["name"] ?? "Sheet", rows: rows)) }
        }
        guard !out.isEmpty || away > 0 || b.all.contains(where: { $0.name == "sheet" }) else { return nil }
        sheets = out
        hidden = away
    }

    /// Each sheet's name, then its rows, the cells apart by a bar.
    var text: String {
        let body = sheets.map { s in "SHEET: \(s.name)\n" + s.rows.map { $0.joined(separator: " | ") }.joined(separator: "\n") }.joined(separator: "\n\n")
        return body.isEmpty ? "" : body + (hidden == 0 ? "" : "\n\n[\(hidden) hidden \(hidden == 1 ? "sheet was" : "sheets were") left out]")
    }

    /// Which cell styles show a date: Excel keeps a date as a number of days.
    private static func dateStyles(_ d: Data) -> [Bool] {
        let t = Tags(d).all
        let own = Set(t.filter { $0.name == "numFmt" }.compactMap { f -> Int? in
            // Words in quotes and colours in brackets aren't part of the date.
            let code = (f.at["formatCode"] ?? "").replacingOccurrences(of: #""[^"]*"|\[[^\]]*\]|\\."#, with: "", options: .regularExpression).lowercased()
            return code.contains(where: { "ydh".contains($0) }) || code.contains("mmm") ? f.at["numFmtId"].flatMap(Int.init) : nil
        })
        return t.filter { $0.name == "xf" && $0.under == "cellXfs" }.map { x in
            let id = x.at["numFmtId"].flatMap(Int.init) ?? 0
            return (14...22).contains(id) || (45...47).contains(id) || own.contains(id)
        }
    }

    /// Days since Excel's start, as "2026-01-26", with the time when it has one. Excel thinks 1900 was a leap year.
    static func day(_ n: Double, from1904: Bool = false) -> String? {
        guard n >= 1 || from1904 && n >= 0, n < 200_000 else { return nil }
        let days = from1904 ? n - 24_107 : n < 60 ? n - 25_568 : n - 25_569
        let d = Date(timeIntervalSince1970: (days * 86_400).rounded())
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = n.truncatingRemainder(dividingBy: 1) < 0.00001 ? "yyyy-MM-dd" : "yyyy-MM-dd HH:mm"
        return f.string(from: d)
    }

    private final class Tags: NSObject, XMLParserDelegate {
        struct Tag { var name: String; var at: [String: String]; var under: String }
        var all: [Tag] = []
        private var path: [String] = []
        init(_ d: Data) { super.init(); let x = XMLParser(data: d); x.shouldResolveExternalEntities = false; x.delegate = self; x.parse() }
        func parser(_ p: XMLParser, didStartElement e: String, namespaceURI: String?, qualifiedName: String?, attributes a: [String: String]) { all.append(Tag(name: e, at: a, under: path.last ?? "")); path.append(e) }
        func parser(_ p: XMLParser, didEndElement e: String, namespaceURI: String?, qualifiedName: String?) { path.removeLast() }
    }

    private final class Shared: NSObject, XMLParserDelegate {
        var out: [String] = []
        private var now = "", inText = false, reading = 0
        static func read(_ d: Data) -> [String] { let s = Shared(), x = XMLParser(data: d); x.shouldResolveExternalEntities = false; x.delegate = s; x.parse(); return s.out }
        func parser(_ p: XMLParser, didStartElement e: String, namespaceURI: String?, qualifiedName: String?, attributes a: [String: String]) {
            // How a name is pronounced is kept beside it in some languages; it isn't in the cell.
            if e == "rPh" { reading += 1 } else if e == "si" { now = "" } else if e == "t" { inText = true }
        }
        func parser(_ p: XMLParser, foundCharacters s: String) { if inText, reading == 0 { now += s } }
        func parser(_ p: XMLParser, didEndElement e: String, namespaceURI: String?, qualifiedName: String?) {
            if e == "rPh" { reading -= 1 } else if e == "t" { inText = false } else if e == "si" { out.append(now) }
        }
    }

    private final class Cells: NSObject, XMLParserDelegate {
        let shared: [String], dates: [Bool], from1904: Bool
        var rows: [[String]] = []
        private var row: [String] = [], kind = "", style = 0, column = 0, value = "", inValue = false
        init(_ s: [String], _ d: [Bool], _ f: Bool) { shared = s; dates = d; from1904 = f }
        static func read(_ d: Data, shared: [String], dates: [Bool], from1904: Bool) -> [[String]] {
            let c = Cells(shared, dates, from1904), x = XMLParser(data: d)
            x.shouldResolveExternalEntities = false
            x.delegate = c
            x.parse()
            return c.rows
        }
        /// "C7" is the third column.
        static func column(_ r: String) -> Int? {
            var n = 0
            for u in r.uppercased().unicodeScalars { guard (65...90).contains(u.value) else { break }; n = n * 26 + Int(u.value) - 64; if n > 16_384 { return nil } }
            return n == 0 ? nil : n - 1
        }
        func parser(_ p: XMLParser, didStartElement e: String, namespaceURI: String?, qualifiedName: String?, attributes a: [String: String]) {
            switch e {
            case "row": row = []
            case "c": kind = a["t"] ?? ""; style = a["s"].flatMap(Int.init) ?? 0; column = a["r"].flatMap(Self.column) ?? row.count; value = ""
            case "v", "t": inValue = true
            default: break
            }
        }
        func parser(_ p: XMLParser, foundCharacters s: String) { if inValue { value += s } }
        func parser(_ p: XMLParser, didEndElement e: String, namespaceURI: String?, qualifiedName: String?) {
            switch e {
            case "v", "t": inValue = false
            case "c":
                let v = shown().replacingOccurrences(of: #"\s*\n\s*"#, with: " / ", options: .regularExpression).trimmingCharacters(in: .whitespaces)
                guard !v.isEmpty, column < 200 else { return }
                while row.count < column { row.append("") }
                if row.count == column { row.append(v) } else { row[column] = v }
            case "row":
                guard row.contains(where: { !$0.isEmpty }) else { return }
                rows.append(row)
                if rows.count >= XlsxFile.mostRows { p.abortParsing() }
            default: break
            }
        }
        private func shown() -> String {
            switch kind {
            case "s": return Int(value).flatMap { shared.indices.contains($0) ? shared[$0] : nil } ?? ""
            case "b": return value == "1" ? "Yes" : "No"
            case "", "n":
                guard let n = Double(value) else { return value }
                if dates.indices.contains(style), dates[style], let d = XlsxFile.day(n, from1904: from1904) { return d }
                // 0.1 + 0.2 is kept as 0.30000000000000004.
                return n == n.rounded() && abs(n) < 1e15 ? String(Int64(n)) : String(format: "%.6g", n).contains("e") ? value : trimmed(n)
            default: return value
            }
        }
        private func trimmed(_ n: Double) -> String {
            var s = String(format: "%.6f", n)
            while s.hasSuffix("0") { s.removeLast() }
            return s.hasSuffix(".") ? String(s.dropLast()) : s
        }
    }
}

/// A Word or Excel file as plain words, for wherever a file can be added.
enum OfficeText {
    static let types = ["docx", "xlsx", "xlsm"]
    /// Nil when it's neither. Empty when it has no words.
    static func read(_ data: Data) -> (words: String, what: String, detail: String)? {
        if let w = DocxFile(data) { return (w.text, "Word file", "Word") }
        if let x = XlsxFile(data) { return (x.text, "Excel file", "Excel, \(x.sheets.count) \(x.sheets.count == 1 ? "sheet" : "sheets")") }
        return nil
    }
}

import Foundation

/// Writes slides as a PowerPoint file (0.21), on the device. The look (theme, master, one layout) is a fixed part of the app, `deck-base.json`;
/// only the slides are written here.
enum SlideFile {
    static func data(_ deck: Deck, dates: [MakeDate], footer: String) -> Data? {
        guard let url = Bundle.main.url(forResource: "deck-base", withExtension: "json"), let raw = try? Data(contentsOf: url),
              let base = try? JSONDecoder().decode([String: String].self, from: raw) else { return nil }
        return Zip.data(files(deck.slides, dates: dates, footer: footer, base: base))
    }

    /// "Orion for leaders.pptx": letters, digits and spaces only, whatever the project is called.
    static func name(_ deck: Deck) -> String {
        let p = deck.project.map { $0.isLetter || $0.isNumber || $0 == "-" ? $0 : " " }
        let clean = String(p).split(separator: " ").joined(separator: " ")
        return "\(clean.isEmpty ? "Project" : clean) for \(deck.audience.rawValue.lowercased()).pptx"
    }

    // MARK: Pieces

    private static let ns = "xmlns:a=\"http://schemas.openxmlformats.org/drawingml/2006/main\" xmlns:r=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships\" xmlns:p=\"http://schemas.openxmlformats.org/presentationml/2006/main\""
    private static let head = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n"
    private static let margin = 762_000, width = 12_192_000 - 2 * 762_000

    static func esc(_ s: String) -> String {
        // Characters XML can't hold would stop PowerPoint from opening the file.
        let ok = String(String.UnicodeScalarView(s.unicodeScalars.filter { $0.value >= 0x20 && $0.value != 0xFFFE && $0.value != 0xFFFF }))
        return ok.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
    }

    private static func run(_ t: String, _ size: Int, _ color: String, bold: Bool = false) -> String {
        "<a:r><a:rPr lang=\"en-US\" sz=\"\(size * 100)\"\(bold ? " b=\"1\"" : "") dirty=\"0\"><a:solidFill><a:srgbClr val=\"\(color)\"/></a:solidFill><a:latin typeface=\"Calibri\"/></a:rPr><a:t>\(esc(t))</a:t></a:r>"
    }

    private static func para(_ runs: String, align: String = "l", after: Int = 0, bullet: Bool = false) -> String {
        let mark = bullet ? "<a:buFont typeface=\"Arial\"/><a:buChar char=\"&#8226;\"/>" : "<a:buNone/>"
        let indent = bullet ? " marL=\"342900\" indent=\"-342900\"" : " marL=\"0\" indent=\"0\""
        return "<a:p><a:pPr\(indent) algn=\"\(align)\"><a:spcAft><a:spcPts val=\"\(after * 100)\"/></a:spcAft>\(mark)</a:pPr>\(runs)</a:p>"
    }

    private static func box(_ id: Int, _ name: String, _ x: Int, _ y: Int, _ w: Int, _ h: Int, _ paras: String, anchor: String = "t", title: Bool = false) -> String {
        let kind = title ? "<p:cNvSpPr><a:spLocks noGrp=\"1\"/></p:cNvSpPr><p:nvPr><p:ph type=\"title\"/></p:nvPr>" : "<p:cNvSpPr txBox=\"1\"/><p:nvPr/>"
        return "<p:sp><p:nvSpPr><p:cNvPr id=\"\(id)\" name=\"\(name)\"/>\(kind)</p:nvSpPr><p:spPr><a:xfrm><a:off x=\"\(x)\" y=\"\(y)\"/><a:ext cx=\"\(w)\" cy=\"\(h)\"/></a:xfrm><a:prstGeom prst=\"rect\"><a:avLst/></a:prstGeom><a:noFill/></p:spPr>"
            + "<p:txBody><a:bodyPr wrap=\"square\" lIns=\"0\" tIns=\"0\" rIns=\"0\" bIns=\"0\" anchor=\"\(anchor)\"><a:normAutofit/></a:bodyPr><a:lstStyle/>\(paras)</p:txBody></p:sp>"
    }

    private static func shape(_ id: Int, _ name: String, _ kind: String, _ x: Int, _ y: Int, _ w: Int, _ h: Int, fill: String, line: String) -> String {
        "<p:sp><p:nvSpPr><p:cNvPr id=\"\(id)\" name=\"\(name)\"/><p:cNvSpPr/><p:nvPr/></p:nvSpPr><p:spPr><a:xfrm><a:off x=\"\(x)\" y=\"\(y)\"/><a:ext cx=\"\(w)\" cy=\"\(h)\"/></a:xfrm><a:prstGeom prst=\"\(kind)\"><a:avLst/></a:prstGeom>"
            + "<a:solidFill><a:srgbClr val=\"\(fill)\"/></a:solidFill><a:ln w=\"28575\"><a:solidFill><a:srgbClr val=\"\(line)\"/></a:solidFill></a:ln></p:spPr></p:sp>"
    }

    private static func slide(_ s: Slide, number: Int, dates: [MakeDate], footer: String) -> String {
        let cover = s.kind == .cover, ink = cover ? "FFFFFF" : "17181A", soft = cover ? "E6D3DC" : "5D6066"
        var out = ""
        if cover {
            out += box(2, "Title", margin, 2_150_000, width, 1_500_000, para(run(s.title, 44, ink, bold: true)), anchor: "b", title: true)
            out += box(3, "Subtitle", margin, 3_850_000, width, 900_000, para(run(s.points.first.map { [$0.lead, $0.text].compactMap { $0 }.joined(separator: " ") } ?? footer, 22, soft)))
        } else {
            out += box(2, "Title", margin, 560_000, width, 1_150_000, para(run(s.title, 34, ink, bold: true)), title: true)
            let size = s.points.count <= 3 ? 26 : 22
            let words = s.points.map { p in para((p.lead.map { run($0 + " ", size, ink, bold: true) } ?? "") + run(p.text, size, ink), after: 14, bullet: s.points.count > 1) }.joined()
            if s.kind == .dates, !dates.isEmpty {
                if !words.isEmpty { out += box(3, "Text", margin, 1_780_000, width, 1_700_000, words) }
                let step = width / dates.count, y = 4_000_000
                if dates.count > 1 { out += shape(4, "Line", "rect", margin + step / 2, y + 95_000, step * (dates.count - 1), 12_700, fill: "C9CCD2", line: "C9CCD2") }
                for (j, d) in dates.enumerated() {
                    out += shape(10 + 2 * j, "Date \(j + 1)", "ellipse", margin + step * j + step / 2 - 100_000, y, 200_000, 200_000, fill: d.past ? "4C0135" : "FFFFFF", line: "4C0135")
                    out += box(11 + 2 * j, "Label \(j + 1)", margin + step * j + 60_000, y + 330_000, step - 120_000, 1_500_000,
                               para(run(d.day, 20, ink, bold: true), align: "ctr", after: 2) + para(run(d.title, 16, soft), align: "ctr"))
                }
            } else if !words.isEmpty { out += box(3, "Text", margin, 1_900_000, width, 4_000_000, words) }
            out += box(40, "Footer", margin, 6_330_000, width - 900_000, 260_000, para(run(footer, 12, soft)))
            out += box(41, "Number", 12_192_000 - margin - 900_000, 6_330_000, 900_000, 260_000, para(run("\(number)", 12, soft), align: "r"))
        }
        let bg = "<p:bg><p:bgPr><a:solidFill><a:srgbClr val=\"\(cover ? "4C0135" : "FFFFFF")\"/></a:solidFill><a:effectLst/></p:bgPr></p:bg>"
        return head + "<p:sld \(ns)><p:cSld>\(bg)<p:spTree><p:nvGrpSpPr><p:cNvPr id=\"1\" name=\"\"/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr><p:grpSpPr/>\(out)</p:spTree></p:cSld><p:clrMapOvr><a:masterClrMapping/></p:clrMapOvr></p:sld>"
    }

    private static func rels(_ l: [(String, String, String)]) -> String {
        head + "<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\">"
            + l.map { "<Relationship Id=\"\($0.0)\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/\($0.1)\" Target=\"\($0.2)\"/>" }.joined() + "</Relationships>"
    }

    /// Every part of the file, the list of contents first.
    static func files(_ slides: [Slide], dates: [MakeDate], footer: String, base: [String: String]) -> [(name: String, text: String)] {
        let n = Array(1...max(1, slides.count)), ct = "application/vnd.openxmlformats-officedocument.presentationml."
        func part(_ name: String, _ type: String) -> String { "<Override PartName=\"\(name)\" ContentType=\"\(type)\"/>" }
        let contents = head + "<Types xmlns=\"http://schemas.openxmlformats.org/package/2006/content-types\"><Default Extension=\"rels\" ContentType=\"application/vnd.openxmlformats-package.relationships+xml\"/><Default Extension=\"xml\" ContentType=\"application/xml\"/>"
            + part("/ppt/presentation.xml", ct + "presentation.main+xml") + part("/ppt/slideMasters/slideMaster1.xml", ct + "slideMaster+xml") + part("/ppt/slideLayouts/slideLayout1.xml", ct + "slideLayout+xml")
            + part("/ppt/theme/theme1.xml", "application/vnd.openxmlformats-officedocument.theme+xml") + n.map { part("/ppt/slides/slide\($0).xml", ct + "slide+xml") }.joined() + "</Types>"
        var out: [(name: String, text: String)] = [("[Content_Types].xml", contents), ("_rels/.rels", rels([("rId1", "officeDocument", "ppt/presentation.xml")]))]
        out += base.sorted { $0.key < $1.key }.map { (name: $0.key, text: $0.value) }
        let first: [(String, String, String)] = [("rId1", "slideMaster", "slideMasters/slideMaster1.xml"), ("rId2", "theme", "theme/theme1.xml")]
        let rest: [(String, String, String)] = n.map { ("rId\($0 + 2)", "slide", "slides/slide\($0).xml") }
        out.append((name: "ppt/_rels/presentation.xml.rels", text: rels(first + rest)))
        out.append((name: "ppt/presentation.xml", text: head + "<p:presentation \(ns) saveSubsetFonts=\"1\"><p:sldMasterIdLst><p:sldMasterId id=\"2147483648\" r:id=\"rId1\"/></p:sldMasterIdLst><p:sldIdLst>"
            + n.map { "<p:sldId id=\"\(255 + $0)\" r:id=\"rId\($0 + 2)\"/>" }.joined() + "</p:sldIdLst><p:sldSz cx=\"12192000\" cy=\"6858000\"/><p:notesSz cx=\"6858000\" cy=\"9144000\"/></p:presentation>"))
        for (i, s) in zip(n, slides) {
            out.append((name: "ppt/slides/slide\(i).xml", text: slide(s, number: i, dates: dates, footer: footer)))
            out.append((name: "ppt/slides/_rels/slide\(i).xml.rels", text: rels([("rId1", "slideLayout", "../slideLayouts/slideLayout1.xml")])))
        }
        return out
    }
}

/// A plain zip, nothing squeezed: all an Office file needs.
enum Zip {
    private static let table: [UInt32] = (0..<256).map { i in (0..<8).reduce(UInt32(i)) { c, _ in c & 1 == 1 ? 0xEDB8_8320 ^ (c >> 1) : c >> 1 } }
    static func crc(_ d: Data) -> UInt32 { ~d.reduce(~UInt32(0)) { table[Int(($0 ^ UInt32($1)) & 0xFF)] ^ ($0 >> 8) } }

    static func data(_ files: [(name: String, text: String)]) -> Data {
        var out = Data(), list = Data()
        func two(_ v: Int, _ d: inout Data) { d.append(contentsOf: [UInt8(v & 0xFF), UInt8((v >> 8) & 0xFF)]) }
        func four(_ v: UInt32, _ d: inout Data) { for s in [0, 8, 16, 24] { d.append(UInt8((v >> UInt32(s)) & 0xFF)) } }
        for f in files {
            let name = Data(f.name.utf8), body = Data(f.text.utf8), sum = crc(body), at = UInt32(out.count)
            func common(_ d: inout Data) {
                two(20, &d); two(0x0800, &d); two(0, &d); two(0, &d); two(0x5A21, &d)   // UTF-8 names, stored, 2025-01-01
                four(sum, &d); four(UInt32(body.count), &d); four(UInt32(body.count), &d); two(name.count, &d); two(0, &d)
            }
            four(0x0403_4B50, &out); common(&out); out.append(name); out.append(body)
            four(0x0201_4B50, &list); two(20, &list); common(&list); two(0, &list); two(0, &list); two(0, &list); four(0, &list); four(at, &list); list.append(name)
        }
        let start = UInt32(out.count)
        out.append(list)
        four(0x0605_4B50, &out); two(0, &out); two(0, &out); two(files.count, &out); two(files.count, &out); four(UInt32(list.count), &out); four(start, &out); two(0, &out)
        return out
    }
}

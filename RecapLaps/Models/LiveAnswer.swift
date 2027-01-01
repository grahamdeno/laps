import Foundation

/// The part of a half-written reply that can be shown (0.27): what's only for the app (follow-ups, CHANGE lines, drafts, ids) stays out,
/// and so does the start of a line that may turn into one.
enum LiveAnswer {
    private static let stops = ["FOLLOW-UPS:", "FOLLOW UPS:", "DRAFT EMAIL", "DRAFT MEETING"]
    private static let held = stops + ["ACTION:", "CHANGE", "ITEM:", "MAYBE:"]
    private static let marks = CharacterSet(charactersIn: " \t\r*`#-•")

    static func shown(_ raw: String) -> String {
        let lines = raw.components(separatedBy: "\n")
        var out: [String] = []
        for (n, line) in lines.enumerated() {
            let t = line.trimmingCharacters(in: marks).uppercased()
            if stops.contains(where: { t.hasPrefix($0) }) { break }
            if TalkItem.isLine(line) { continue }
            if t.hasPrefix("ACTION:") || t.range(of: #"^CHANGE\W{0,4}(\{|$)"#, options: .regularExpression) != nil { continue }
            if n == lines.count - 1, t.isEmpty || held.contains(where: { $0.hasPrefix(t) }) { continue }
            out.append(line)
        }
        var text = out.joined(separator: "\n")
        for cut in [#"[ \t]*CHANGE\W{0,4}\{[^\n]*"#, #"[ \t]*[\[(]id:? [0-9A-Fa-f-]{36}[\])]"#, #"[ \t]*[\[(](id:? ?[0-9A-Fa-f-]*)?$"#] {
            text = text.replacingOccurrences(of: cut, with: "", options: .regularExpression)
        }
        text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        // Bold that has only just begun, so its stars never show.
        if text.components(separatedBy: "**").count % 2 == 0 { text = text.hasSuffix("**") ? String(text.dropLast(2)).trimmingCharacters(in: .whitespaces) : text + "**" }
        return text
    }

    static func isDrafting(_ raw: String) -> Bool {
        raw.components(separatedBy: "\n").contains { ["DRAFT EMAIL", "DRAFT MEETING"].contains(ActionChatReply.key($0)) }
    }

    /// Enough to start reading. A short "Let me look." before a lookup is never shown and taken away again.
    static func isEnough(_ text: String) -> Bool { text.count > 120 || text.contains("\n\n") }
}

/// An answer in lines the screen can set out: a list as a list, everything else as written (0.27).
enum AnswerLines {
    enum Line: Equatable {
        case text(String)
        case heading(String)
        /// `mark` is "•" or a number; `deep` for one inside another.
        case item(mark: String, text: String, deep: Bool)
        /// Someone's own words, and who said them where (0.31).
        case quote(String, from: String)
    }

    static func read(_ answer: String) -> [Line] {
        var out: [Line] = []
        var plain: [String] = []
        func close() {
            let t = plain.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            if !t.isEmpty { out.append(.text(t)) }
            plain = []
        }
        for line in answer.components(separatedBy: "\n") {
            let t = line.trimmingCharacters(in: .whitespaces)
            let deep = line.prefix { $0 == " " || $0 == "\t" }.count >= 2
            if t.isEmpty { close(); continue }
            if t.hasPrefix(">") {
                close()
                let words = t.drop { $0 == ">" || $0 == " " }
                guard !words.isEmpty else { continue }
                if case .quote(let said, let from)? = out.last, from.isEmpty { out[out.count - 1] = .quote(said, from: String(words)) } else { out.append(.quote(String(words), from: "")) }
            } else if let r = t.range(of: #"^#{1,6}\s+"#, options: .regularExpression) {
                close()
                out.append(.heading(String(t[r.upperBound...]).replacingOccurrences(of: "**", with: "")))
            } else if t.hasPrefix("**"), t.hasSuffix("**"), t.count > 4, t.components(separatedBy: "**").count == 3 {
                close()
                out.append(.heading(String(t.dropFirst(2).dropLast(2))))
            } else if let r = t.range(of: #"^[-•*]\s+"#, options: .regularExpression) {
                close()
                out.append(.item(mark: "•", text: String(t[r.upperBound...]), deep: deep))
            } else if let r = t.range(of: #"^\d{1,2}[.)]\s+"#, options: .regularExpression) {
                close()
                out.append(.item(mark: t[..<r.upperBound].trimmingCharacters(in: .whitespaces), text: String(t[r.upperBound...]), deep: deep))
            } else {
                plain.append(line)
            }
        }
        close()
        return out
    }
}

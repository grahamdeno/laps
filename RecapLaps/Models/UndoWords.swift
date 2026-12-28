import Foundation

/// What Undo calls a change (0.33): what was done, and to what. "Marked done: Order wood".
enum UndoWords {
    static func named(_ label: String, _ text: String) -> String {
        let t = short(text)
        guard !t.isEmpty, !label.contains(": "), !label.localizedCaseInsensitiveContains(t) else { return label }
        return "\(label): \(t)"
    }

    /// The first few words, whole.
    static func short(_ text: String, most: Int = 38) -> String {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard t.count > most else { return t.hasSuffix(".") ? String(t.dropLast()) : t }
        var out = ""
        for w in t.split(separator: " ") {
            if !out.isEmpty, out.count + w.count + 1 > most { break }
            out += (out.isEmpty ? "" : " ") + w
        }
        return String(out.prefix(most)).trimmingCharacters(in: CharacterSet(charactersIn: " ,;:.")) + "\u{2026}"
    }
}

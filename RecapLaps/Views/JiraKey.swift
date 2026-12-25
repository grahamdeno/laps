import SwiftUI

/// The mark for a Jira issue type, shown beside every key (0.11). Apple's symbols, in the colours people know the types by;
/// the type is always spoken, so neither the shape nor the colour is the only signal.
enum JiraIcon {
    static func symbol(_ type: String) -> String {
        switch type.trimmingCharacters(in: .whitespaces).lowercased() {
        case "initiative", "theme": return "flag.fill"
        case "epic": return "bolt.fill"
        case "story", "user story": return "bookmark.fill"
        case "task": return "checkmark.square.fill"
        case "sub-task", "subtask": return "checklist"
        case "bug", "defect": return "ladybug.fill"
        case "milestone": return "diamond.fill"
        case "risk": return "exclamationmark.triangle.fill"
        case "spike": return "magnifyingglass"
        case "feature", "capability": return "star.fill"
        // A type a team made up: still an item, with nothing claimed about it.
        default: return "square.fill"
        }
    }

    static func color(_ type: String) -> Color {
        switch type.trimmingCharacters(in: .whitespaces).lowercased() {
        case "story", "user story": return Theme.live
        case "bug", "defect", "risk": return Theme.warning
        case "epic", "initiative", "theme", "milestone": return Theme.accentText
        default: return Theme.inkSecondary
        }
    }

    /// The mark and the key as one text, so they never part at the end of a line. `tinted` false: on a filled ground.
    static func key(_ key: String, type: String?, tinted: Bool = true) -> Text {
        guard let type, !type.isEmpty else { return Text(key) }
        let mark = Text(Image(systemName: symbol(type))).accessibilityLabel(Text(type))
        return (tinted ? mark.foregroundColor(color(type)) : mark) + Text("\u{00A0}\(key)")
    }
}

extension JiraItem {
    var keyText: Text { JiraIcon.key(key, type: type) }
}

extension JiraBook {
    /// A key that may not be in the last import: then it's the key alone, never a guessed type.
    func keyText(_ key: String) -> Text { JiraIcon.key(key, type: item(key)?.type) }
}

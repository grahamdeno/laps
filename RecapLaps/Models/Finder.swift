import Foundation

/// Find or ask (0.12): one box over everything kept on the device. Nothing is sent to find something; asking goes to Ask as always.
enum Finder {
    struct Hit: Identifiable, Equatable {
        enum Kind: String, CaseIterable { case project = "Projects", person = "People", action = "Actions", question = "Questions and answers", risk = "Risks, dates and decisions", meeting = "Meetings", jira = "Jira", talk = "Earlier questions" }
        var id: String
        var kind: Kind
        var title: String
        var detail: String
        /// Where it opens: a project's name, a person's name, a Jira key.
        var name = ""
        var meetingID: UUID?
        /// What was said that matches, to open the meeting at (0.33).
        var said: String?
        /// What was said that matches, to open the meeting at (0.33).
        var said: String?
    }

    /// The first sentence that holds every word looked for, else the first with the whole phrase's first word.
    static func sentence(_ text: String, for query: String) -> String? {
        let want = words(query)
        guard !want.isEmpty else { return nil }
        var best: String?
        text.enumerateSubstrings(in: text.startIndex..., options: .bySentences) { s, _, _, stop in
            guard let s else { return }
            let low = s.lowercased()
            if want.allSatisfy({ low.contains($0) }) { best = s.trimmingCharacters(in: CharacterSet(charactersIn: "-*\u{2022} \n\t")); stop = true }
        }
        return best
    }

    static func words(_ query: String) -> [String] {
        query.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber && $0 != "-" }).map(String.init)
    }

    static func matches(_ text: String, _ want: [String]) -> Bool {
        let low = text.lowercased()
        return !want.isEmpty && want.allSatisfy { low.contains($0) }
    }

    /// Whether the words typed name one of the app's own places (0.32): each word typed starts a word of its title or of what else it's called.
    static func names(_ place: String, _ query: String) -> Bool {
        let want = words(query), have = words(place)
        return !want.isEmpty && want.allSatisfy { w in w.count > 1 && have.contains { $0.hasPrefix(w) } }
    }
}

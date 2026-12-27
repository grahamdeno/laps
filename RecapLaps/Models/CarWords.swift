import Foundation

/// What someone driving said, when it's one of the things the car's screen offers (0.29). Worked out on the device; anything else is a question.
enum CarWords {
    enum Command: Equatable { case morning, meeting, quiet, practice, stop }

    static func command(_ said: String) -> Command? {
        let words = said.lowercased().map { $0.isLetter || $0 == " " ? $0 : " " }
        let filler: Set = ["please", "jonas", "hey", "ok", "okay", "the", "my", "me", "a", "to", "give", "play", "start", "read", "let", "s", "do", "for", "tell", "what", "whats", "is", "has", "can", "you", "now", "some"]
        let list = String(words).split(separator: " ").map(String.init).filter { !filler.contains($0) }
        // A real question is longer than the name of one of these.
        guard !list.isEmpty, list.count <= 5 else { return nil }
        let t = list.joined(separator: " ")
        switch t {
        case "stop", "that s all", "thats all", "that all", "that enough", "thats enough", "enough", "never mind", "nevermind", "goodbye", "bye", "done", "thank", "thanks", "no thanks", "nothing", "no", "cancel", "quiet", "be quiet": return .stop
        case "morning", "morning update", "morning brief", "morning briefing", "update", "good morning", "morning out loud": return .morning
        case "next meeting", "ready next meeting", "get ready next meeting", "get ready", "prepare next meeting", "brief next meeting", "brief on next meeting", "get ready meeting": return .meeting
        case "went quiet", "gone quiet", "what went quiet", "went silent": return .quiet
        case "practice", "practice questions", "practice hard questions", "hard questions", "ask hard questions": return .practice
        default: return nil
        }
    }

    /// Enough quiet to be sure they've finished: a pause for breath is shorter. An answer in practice gets longer to think.
    static func isFinished(_ words: String, quiet: TimeInterval, thinking: Bool = false) -> Bool {
        !words.trimmingCharacters(in: .whitespaces).isEmpty && quiet > (thinking ? 2.8 : 1.5)
    }
}

/// What Jonas says in the car, from the records.
enum CarLines {
    static func quiet(_ items: [QuietItem], most: Int = 3) -> String {
        guard !items.isEmpty else { return "Nothing has gone quiet." }
        let few = items.prefix(most)
        let intro = items.count == 1 ? "One thing went quiet." : items.count <= most ? "\(items.count) things went quiet." : "\(items.count) things went quiet. The first \(most)."
        return ([intro] + few.map { MeetingBrief.ended($0.text) + " " + $0.why }).joined(separator: " ")
    }

    /// The meeting going on or up next.
    static func next(_ list: [UpcomingMeeting], now: Date = Date()) -> UpcomingMeeting? {
        list.filter { now.timeIntervalSince($0.start) < 10 * 60 }.min { $0.start < $1.start }
    }

    static func intro(_ m: UpcomingMeeting, now: Date = Date()) -> String {
        let n = Int((m.start.timeIntervalSince(now) / 60).rounded())
        if n < 0 { return "It started \(-n == 1 ? "a minute" : "\(-n) minutes") ago." }
        if n <= 1 { return "It starts now." }
        return n < 60 ? "It starts in \(n) minutes." : "It's at \(m.start.formatted(date: .omitted, time: .shortened))."
    }

    /// Which project to practice for: one off track, then at risk, then the one heard about last.
    static func practiceFor(_ pages: [ProjectStatus]) -> ProjectStatus? {
        func rank(_ p: ProjectStatus) -> Int { p.level == .offTrack ? 0 : p.level == .atRisk ? 1 : 2 }
        return pages.filter { p in p.items.contains { !$0.closed } }.min { a, b in rank(a) != rank(b) ? rank(a) < rank(b) : a.updatedAt > b.updatedAt }
    }
}

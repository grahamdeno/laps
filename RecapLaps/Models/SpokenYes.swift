import Foundation

/// A change confirmed out loud (0.37, approved 2026-12-28): only the one change just read back, only on a plain yes, never on silence, and with the same Undo as a tap.
enum SpokenYes {
    enum Answer: Equatable { case yes, no }

    /// The whole of what was said has to be the answer: "yes, and move the date" is something new to work out.
    static func read(_ said: String) -> Answer? {
        let words = said.lowercased().replacingOccurrences(of: "\u{2019}", with: "'").split { !$0.isLetter && $0 != "'" }.map(String.init)
        let plain = words.filter { !["please", "jonas", "um", "uh", "ok", "okay"].contains($0) }.joined(separator: " ")
        let yes: Set<String> = ["yes", "yeah", "yep", "yup", "yes do it", "do it", "yes do that", "do that", "go ahead", "yes go ahead", "confirm", "yes confirm", "correct", "that's right", "yes that's right", "sure", "yes yes"]
        let no: Set<String> = ["no", "nope", "no don't", "don't", "don't do that", "no thanks", "no thank you", "never mind", "leave it", "no leave it", "cancel", "cancel that"]
        if yes.contains(plain) || plain.isEmpty && words.contains(where: { $0.hasPrefix("ok") }) { return .yes }
        return no.contains(plain) ? .no : nil
    }

    /// The one change a yes can mean: the last answer's, when it's alone and in the records' own words. Several at once, or words the AI wrote, need a tap.
    static func meant(_ turn: Discussion.Turn?, now: (ChatChange) -> ChatChange) -> ChatChange? {
        let waiting = (turn?.changes ?? []).map(now).filter(\.isWaiting)
        guard waiting.count == 1, let c = waiting.first, !c.writtenByAI else { return nil }
        return c
    }
}

import Foundation

/// New words for a project's status, waiting for the user's yes (0.33).
struct OldStatus: Equatable { var project: String; var words: String }

enum StatusWords {
    /// "Cutover moved from Jan 9 to Jan 16." when the sentence there now is about that date. Nil when it isn't, or when nothing is said.
    static func offer(note: String, title: String, from was: Date?, to now: Date?, calendar: Calendar = .current) -> String? {
        guard let now, !note.isEmpty, was.map({ !calendar.isDate($0, inSameDayAs: now) }) ?? true else { return nil }
        let low = " " + note.lowercased().replacingOccurrences(of: "[^a-z0-9]+", with: " ", options: .regularExpression) + " "
        func says(_ d: Date) -> Bool {
            let day = calendar.component(.day, from: d)
            let short = d.formatted(.dateTime.month(.abbreviated)).lowercased(), long = d.formatted(.dateTime.month(.wide)).lowercased()
            return low.contains(" \(short) \(day) ") || low.contains(" \(long) \(day) ")
        }
        let words = title.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init).filter { $0.count > 4 }
        guard !says(now), was.map(says) == true || words.contains(where: { low.contains(" " + $0 + " ") }) else { return nil }
        func day(_ d: Date) -> String { d.formatted(.dateTime.month(.abbreviated).day()) }
        return was.map { "\(title) moved from \(day($0)) to \(day(now))." } ?? "\(title) is now set for \(day(now))."
    }
}

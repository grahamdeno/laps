import Foundation
import UserNotifications

/// Tells the reader when to pay attention: when their name or role is said, and after a long stretch without a brief.
/// Everything runs on the device from the words already heard; nothing extra goes to Claude. From 0.5.
enum SpeakUpCue {
    // MARK: Settings

    /// Cue when the reader's name or role is said. On by default.
    static var onName: Bool {
        get { UserDefaults.standard.object(forKey: "cueOnName") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "cueOnName") }
    }
    /// Other words that mean "you", comma-separated (a role, a nickname). Default: PM and program manager.
    static var extraWords: String {
        get { UserDefaults.standard.string(forKey: "cueWords") ?? "PM, program manager" }
        set { UserDefaults.standard.set(newValue, forKey: "cueWords") }
    }
    /// Minutes without a brief before a nudge; 0 turns it off. Default 8.
    static var nudgeMinutes: Int {
        get { UserDefaults.standard.object(forKey: "nudgeMinutes") as? Int ?? 8 }
        set { UserDefaults.standard.set(max(0, newValue), forKey: "nudgeMinutes") }
    }
    /// Minutes between automatic briefs; 0 turns it off. Off by default (each one is a Claude call).
    static var autoBriefMinutes: Int {
        get { UserDefaults.standard.object(forKey: "autoBriefMinutes") as? Int ?? 0 }
        set { UserDefaults.standard.set(max(0, newValue), forKey: "autoBriefMinutes") }
    }

    // MARK: Notification when the app is in the background (0.6)

    static let notificationKind = "nameCue"

    /// Asks once, at the start of a meeting, so a name heard while you're in another app can reach you.
    static func askPermissionIfNeeded() async {
        guard onName else { return }
        let c = UNUserNotificationCenter.current()
        if await c.notificationSettings().authorizationStatus == .notDetermined {
            _ = try? await c.requestAuthorization(options: [.alert, .sound])
        }
    }

    /// "Your name was just said" with the sentence, shown only while Jonas isn't on screen.
    static func notify(quote: String) {
        let content = UNMutableNotificationContent()
        content.title = "Your name was just said"
        content.body = "\u{201C}\(quote)\u{201D}"
        content.sound = .default
        content.threadIdentifier = notificationKind
        content.userInfo = ["kind": notificationKind]
        if #available(iOS 15.0, macOS 12.0, *) { content.interruptionLevel = .timeSensitive }
        let request = UNNotificationRequest(identifier: "nameCue-\(UUID().uuidString)", content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }

    // MARK: Matching

    /// The words to listen for: the first name from Settings plus the extra words.
    static func words(userName: String = AppSettings.userName, extra: String = extraWords) -> [String] {
        let first = userName.split(separator: " ").first.map(String.init) ?? ""
        return ([first] + extra.split(separator: ",").map(String.init))
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { $0.count >= 2 }
    }

    /// The sentence around the first whole-word match in newly heard text, or nil.
    static func match(in text: String, words: [String]) -> String? {
        guard !words.isEmpty, !text.isEmpty else { return nil }
        for w in words {
            let pattern = "\\b" + NSRegularExpression.escapedPattern(for: w) + "\\b"
            guard let r = text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) else { continue }
            let start = text[..<r.lowerBound].lastIndex(where: { ".?!".contains($0) }).map { text.index(after: $0) } ?? text.startIndex
            let end = text[r.upperBound...].firstIndex(where: { ".?!".contains($0) }).map { text.index(after: $0) } ?? text.endIndex
            let quote = text[start..<end].trimmingCharacters(in: .whitespaces)
            return quote.count > 140 ? "…" + String(quote.suffix(140)) : quote
        }
        return nil
    }
}

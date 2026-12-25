import Foundation

/// Microsoft's own link that opens a Teams chat with the words filled in (0.12). The app only makes the link; the system opens it when
/// the user taps, and the user sends, or doesn't. The one file allowed to name this address (scripts/privacy-guard.sh).
enum TeamsLink {
    static func chat(to address: String, message: String) -> URL? {
        guard address.contains("@") else { return nil }
        var c = URLComponents(string: "https://teams.microsoft.com/l/chat/0/0")
        c?.queryItems = [URLQueryItem(name: "users", value: address), URLQueryItem(name: "message", value: message)]
        // A plus sign would arrive as a space.
        let query = c?.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        c?.percentEncodedQuery = query
        return c?.url
    }
}

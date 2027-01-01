import Foundation

/// A photo or file sent with a message (0.78, drawing 99, approved 2027-01-01). The record is in discussions.json; the photo or file is in Attachments beside the meetings, so it's on the user's devices and in their own iCloud. It goes to
/// the AI with the message, never to Google Drive.
struct TurnAttachment: Codable, Equatable, Identifiable {
    var id = UUID()
    /// "photo", "pdf" or "text".
    var kind: String
    /// "Plan.pdf". Empty for a photo.
    var name = ""

    var isPhoto: Bool { kind == "photo" }
    var ext: String { kind == "photo" ? "jpg" : kind == "pdf" ? "pdf" : "txt" }
    var words: String { isPhoto ? "a photo" : name.isEmpty ? "a file" : name }

    static let most = 6
    /// How far back a follow-up still sees what was sent: "and the second box?"
    static let turnsBack = 4

    /// The newest earlier message with something attached, when it's recent enough to still be the subject.
    static func recent(_ turns: [Discussion.Turn]) -> [TurnAttachment] {
        turns.suffix(turnsBack).last { !($0.attached ?? []).isEmpty }?.attached ?? []
    }

    /// "Reading your photo", while the answer is on its way.
    static func reading(_ list: [TurnAttachment]) -> String? {
        guard let f = list.first else { return nil }
        if list.count > 1 { return list.allSatisfy(\.isPhoto) ? "Reading your \(list.count) photos" : "Reading what you sent" }
        return f.isPhoto ? "Reading your photo" : "Reading \(f.name.isEmpty ? "your file" : f.name)"
    }
}

extension GiveDraft {
    /// An item for the message box, by what it is.
    var trayName: String { !photos.isEmpty ? "Photo" : email != nil ? (email?.subject ?? "Email") : files.first?.name ?? "Words" }
}

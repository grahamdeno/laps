import Foundation

enum BriefModel: String, CaseIterable, Identifiable {
    case standard = "claude-sonnet-5-5"
    case fast = "claude-haiku-5-5"
    case deep = "claude-opus-5-5"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .standard: return "Best briefs (Sonnet)"
        case .fast: return "Faster, lower cost (Haiku)"
        case .deep: return "Deepest (Opus)"
        }
    }

    var name: String {
        switch self {
        case .standard: return "Sonnet"
        case .fast: return "Haiku"
        case .deep: return "Opus"
        }
    }

    var blurb: String {
        switch self {
        case .standard: return "Fast and sharp. Best for live briefs."
        case .fast: return "Fastest and lowest cost."
        case .deep: return "Deepest, a few seconds slower."
        }
    }
}

/// Small settings kept in UserDefaults. The Claude key is never stored here.
enum AppSettings {
    /// Opus writes the after-meeting summary and answers Ask, where a few extra seconds don't matter. On by default.
    static var opusForSummaries: Bool {
        get { UserDefaults.standard.object(forKey: "opusForSummaries") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "opusForSummaries") }
    }

    private static let modelKey = "briefModel"
    private static let pastKey = "pastMeetingCount"
    private static let speakKey = "speakBriefs"
    private static let nameKey = "userName"

    /// The reader's name, so briefs can tell when something is asked of them.
    /// The user's own rule for what counts as an action (0.8.3), sent with the summary as a plain instruction.
    /// It only decides Actions or Maybe; Claude is told never to leave anything out.
    static var actionRule: String {
        get { UserDefaults.standard.string(forKey: "actionRule") ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: "actionRule") }
    }

    /// The reader's work email, where an action chat's meeting details go so they can schedule it (0.9.1).
    /// On this device only; never sent to Anthropic or Drive.
    static var workEmail: String {
        get { UserDefaults.standard.string(forKey: "workEmail") ?? "" }
        set { UserDefaults.standard.set(newValue.trimmingCharacters(in: .whitespacesAndNewlines), forKey: "workEmail") }
    }

    static var userName: String {
        get { UserDefaults.standard.string(forKey: nameKey) ?? "" }
        set { UserDefaults.standard.set(newValue.trimmingCharacters(in: .whitespacesAndNewlines), forKey: nameKey) }
    }

    /// Read each brief aloud into headphones.
    static var speakBriefs: Bool {
        get { UserDefaults.standard.bool(forKey: speakKey) }
        set { UserDefaults.standard.set(newValue, forKey: speakKey) }
    }

    /// Tell voices apart while recording, and know people the user turned on (0.14). Both on this device.
    static var tellVoices: Bool {
        get { UserDefaults.standard.object(forKey: "tellVoices") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "tellVoices") }
    }
    static var knowVoices: Bool {
        get { UserDefaults.standard.object(forKey: "knowVoices") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "knowVoices") }
    }

    /// The voice Jonas speaks with (0.9.7). Nil: the best of Apple's voices on this device.
    static var voiceID: String? {
        get { UserDefaults.standard.string(forKey: "voiceID") }
        set { UserDefaults.standard.set(newValue, forKey: "voiceID") }
    }

    /// Briefs are read in Jonas's own voice, made on this device, instead of Apple's (0.69). Off until the user picks it; this device only.
    static var ownVoice: Bool {
        get { UserDefaults.standard.bool(forKey: "ownVoice") }
        set { UserDefaults.standard.set(newValue, forKey: "ownVoice") }
    }

    /// The voice that answers it in the morning out loud (0.24). Nil: the best one that sounds different.
    static var secondVoiceID: String? {
        get { UserDefaults.standard.string(forKey: "secondVoiceID") }
        set { UserDefaults.standard.set(newValue, forKey: "secondVoiceID") }
    }

    enum VoicePace: String, CaseIterable, Identifiable {
        case slower, normal, faster
        var id: String { rawValue }
        var label: String { rawValue.capitalized }
        /// Apple's normal rate is 0.5.
        var rate: Float { self == .slower ? 0.45 : self == .faster ? 0.56 : 0.5 }
    }

    static var voicePace: VoicePace {
        get { VoicePace(rawValue: UserDefaults.standard.string(forKey: "voicePace") ?? "") ?? .normal }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "voicePace") }
    }
    static var voiceRate: Float { voicePace.rate }

    /// Who's invited goes with briefs as first name and last initial (0.9.5). On by default.
    static var sendInvitees: Bool {
        get { UserDefaults.standard.object(forKey: "sendInvitees") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "sendInvitees") }
    }

    /// The calendar invite's description goes with briefs, without links, phone numbers and IDs (0.9.5). On by default.
    static var sendAgenda: Bool {
        get { UserDefaults.standard.object(forKey: "sendAgenda") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "sendAgenda") }
    }

    static var model: BriefModel {
        get { BriefModel(rawValue: UserDefaults.standard.string(forKey: modelKey) ?? "") ?? .standard }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: modelKey) }
    }

    /// How many past meeting summaries go with each brief.
    static var pastMeetingCount: Int {
        get { UserDefaults.standard.object(forKey: pastKey) as? Int ?? 5 }
        set { UserDefaults.standard.set(min(max(newValue, 0), 10), forKey: pastKey) }
    }
}

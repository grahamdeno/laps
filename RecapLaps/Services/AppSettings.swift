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
    /// The account Mail sends from, when it's set up on the device (0.83). Empty: Mail's own choice.
    static var sendFrom: String {
        get { address("sendFrom") }
        set { setAddress("sendFrom", newValue) }
    }
    /// The two addresses are typed once and follow the user's devices in iCloud Keychain, like the AI key. Never to the AI, Drive or a log.
    private static func address(_ key: String) -> String {
        let here = UserDefaults.standard.string(forKey: key) ?? ""
        return Demo.isOn ? here : Keychain.readSynced(key) ?? here
    }
    private static func setAddress(_ key: String, _ value: String) {
        let v = value.trimmingCharacters(in: .whitespacesAndNewlines)
        UserDefaults.standard.set(v, forKey: key)
        guard !Demo.isOn else { return }
        if v.isEmpty { Keychain.deleteSynced(key) } else { Keychain.saveSynced(v, account: key) }
    }
    static var workEmail: String {
        get { address("workEmail") }
        set { setAddress("workEmail", newValue) }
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

    /// Oliver, Apple's voice, speaks instead of Alfred (0.71, his ask 2026-12-31: Alfred is the only one, with Oliver as an option for now). This device only.
    static var oliver: Bool {
        get { UserDefaults.standard.bool(forKey: "oliverSpeaks") }
        set { UserDefaults.standard.set(newValue, forKey: "oliverSpeaks") }
    }

    enum VoicePace: String, CaseIterable, Identifiable {
        case slower, normal, faster
        var id: String { rawValue }
        var label: String { rawValue.capitalized }
        /// Apple's normal rate is 0.5.
        var rate: Float { self == .slower ? 0.45 : self == .faster ? 0.56 : 0.5 }
        /// How much faster or slower than its own pace Alfred speaks.
        var times: Double { Double(rate) / 0.5 }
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

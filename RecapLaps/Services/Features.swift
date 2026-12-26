import Foundation

/// Switches read where the store isn't at hand (0.22): copied here whenever jobs.json changes.
enum Features {
    static var paused: Bool { UserDefaults.standard.bool(forKey: "pauseEverything") }
    static func keep(_ b: WorkBook) { UserDefaults.standard.set(b.paused, forKey: "pauseEverything") }
}

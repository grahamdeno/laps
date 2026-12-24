import Foundation
import Security

/// Stores the user's Claude API key and, when used, the Google Drive sign-in.
/// - The Claude key syncs between the user's own devices through iCloud Keychain, which Apple encrypts end to end
///   (0.9.5), so it's pasted once. With iCloud Keychain off it simply stays on this device.
/// - The Google sign-in stays on this device only.
/// Neither is ever in code, logs, UserDefaults or files.
enum Keychain {
    private static let service = "com.grahamdeno.recaplaps"
    private static let account = "anthropic-api-key"

    private static func query(_ account: String, synced: Bool) -> [String: Any] {
        var q: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecUseDataProtectionKeychain as String: true,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        if synced { q[kSecAttrSynchronizable as String] = true }
        return q
    }

    private static func value(_ account: String, synced: Bool) -> String? {
        var q = query(account, synced: synced)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data, let text = String(data: data, encoding: .utf8), !text.isEmpty
        else { return nil }
        return text
    }

    private static func store(_ value: String, _ account: String, synced: Bool) -> Bool {
        guard let data = value.data(using: .utf8), !value.isEmpty else { return false }
        SecItemDelete(query(account, synced: synced) as CFDictionary)
        var q = query(account, synced: synced)
        q[kSecValueData as String] = data
        // A synced item can't be tied to one device; everything else is.
        q[kSecAttrAccessible as String] = synced ? kSecAttrAccessibleAfterFirstUnlock : kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(q as CFDictionary, nil) == errSecSuccess
    }

    // MARK: Claude key

    /// This device's own key when it has one that differs from the synced key, else the synced key.
    static func readAPIKey() -> String? {
        value(account, synced: false) ?? value(account, synced: true)
    }

    @discardableResult
    static func saveAPIKey(_ key: String) -> Bool {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        if store(trimmed, account, synced: true) {
            SecItemDelete(query(account, synced: false) as CFDictionary)
            return true
        }
        return store(trimmed, account, synced: false)
    }

    /// Removes the key here and, because it syncs, from the user's other devices.
    static func deleteAPIKey() {
        SecItemDelete(query(account, synced: false) as CFDictionary)
        SecItemDelete(query(account, synced: true) as CFDictionary)
    }

    enum KeyMove: Equatable { case nothing, share, dropLocal, keepBoth }

    /// What to do with a key saved before 0.9.5, which was on one device only: share it when no key is synced yet,
    /// drop the local copy when it's the same, and leave a different one alone (this device keeps using its own).
    static func move(local: String?, synced: String?) -> KeyMove {
        guard let local else { return .nothing }
        guard let synced else { return .share }
        return local == synced ? .dropLocal : .keepBoth
    }

    /// Run at launch. The local copy goes only once the synced one is safely saved.
    static func shareAPIKeyIfNeeded() {
        let local = value(account, synced: false)
        switch move(local: local, synced: value(account, synced: true)) {
        case .nothing, .keepBoth: break
        case .share:
            if let local, store(local, account, synced: true), value(account, synced: true) == local {
                SecItemDelete(query(account, synced: false) as CFDictionary)
            }
        case .dropLocal: SecItemDelete(query(account, synced: false) as CFDictionary)
        }
    }

    // MARK: Other secrets (Google Drive sign-in): this device only, never synced.

    static func read(_ account: String) -> String? { value(account, synced: false) }

    @discardableResult
    static func save(_ value: String, account: String) -> Bool { store(value, account, synced: false) }

    static func delete(_ account: String) { SecItemDelete(query(account, synced: false) as CFDictionary) }
}

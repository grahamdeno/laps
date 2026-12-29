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

    /// Updates in place, so a save that fails never leaves the devices without a key. `replace` false only adds.
    private static func store(_ value: String, _ account: String, synced: Bool, replace: Bool = true) -> Bool {
        guard let data = value.data(using: .utf8), !value.isEmpty else { return false }
        // A synced item can't be tied to one device; everything else is.
        let set: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: synced ? kSecAttrAccessibleAfterFirstUnlock : kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        let q = query(account, synced: synced)
        if replace {
            let status = SecItemUpdate(q as CFDictionary, set as CFDictionary)
            if status == errSecSuccess { return true }
            guard status == errSecItemNotFound else { return false }
        }
        return SecItemAdd(q.merging(set) { _, new in new } as CFDictionary, nil) == errSecSuccess
    }

    // MARK: Claude key

    /// This device's own key when it has one that differs from the synced key, else the synced key.
    static func readAPIKey() -> String? {
        value(account, synced: false) ?? value(account, synced: true)
    }

    /// Which key it is, without showing it: its last four characters, as the account's own list of keys does, and whether it's only on this device (0.35).
    static var keyWords: String? { words(own: value(account, synced: false), synced: value(account, synced: true)) }
    static func words(own: String?, synced: String?) -> String? {
        guard let key = own ?? synced, key.count > 12 else { return nil }
        return "Ends in \(key.suffix(4))" + (own != nil && synced != nil && own != synced ? ", on this device only. Your other devices use one that ends in \(synced?.suffix(4) ?? "")" : "")
    }

    /// This device keeps a key of its own while the user's other devices share another (0.45).
    static var hasOwnKey: Bool {
        guard let own = value(account, synced: false), let shared = value(account, synced: true) else { return false }
        return own != shared
    }
    /// Lets go of this device's own key, so it uses the shared one. The shared key isn't touched.
    static func useSharedKey() { if hasOwnKey { SecItemDelete(query(account, synced: false).merging([kSecAttrSynchronizable as String: false]) { _, new in new } as CFDictionary) } }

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

    /// Run at launch. Sharing only adds: a key another device shared first is never replaced. The local copy stays
    /// until a later launch finds the same key synced, so this device keeps working whichever key arrives.
    static func shareAPIKeyIfNeeded() {
        let local = value(account, synced: false)
        switch move(local: local, synced: value(account, synced: true)) {
        case .nothing, .keepBoth: break
        case .share:
            if let local { _ = store(local, account, synced: true, replace: false) }
        case .dropLocal: SecItemDelete(query(account, synced: false) as CFDictionary)
        }
    }

    // MARK: Private things that follow the user between devices: end to end encrypted by Apple, on the user's own devices only.

    static func readSynced(_ account: String) -> String? { value(account, synced: true) ?? value(account, synced: false) }

    @discardableResult
    static func saveSynced(_ value: String, account: String) -> Bool {
        store(value, account, synced: true) || store(value, account, synced: false)
    }

    static func deleteSynced(_ account: String) {
        SecItemDelete(query(account, synced: true) as CFDictionary)
        SecItemDelete(query(account, synced: false) as CFDictionary)
    }

    // MARK: Other secrets (Google Drive sign-in): this device only, never synced.

    static func read(_ account: String) -> String? { value(account, synced: false) }

    @discardableResult
    static func save(_ value: String, account: String) -> Bool { store(value, account, synced: false) }

    static func delete(_ account: String) { SecItemDelete(query(account, synced: false) as CFDictionary) }
}

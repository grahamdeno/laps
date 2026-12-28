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

    // MARK: The user's own devices finding each other (0.31): a random secret in iCloud Keychain, and which kinds of device have the app.

    private static let linkSecret = "own-devices-secret"
    private static func linkMark(_ word: String) -> String { "own-device-" + word }

    /// Says this kind of device has the app, and returns the others that do. With iCloud Keychain off there are none, and the code is used.
    static func otherDevices(than word: String) -> [String] {
        _ = store("1", linkMark(word), synced: true, replace: false)
        return ["iPhone", "iPad", "Mac"].filter { $0 != word && value(linkMark($0), synced: true) != nil }
    }

    /// The shared secret, made once. Adding never replaces one another device made first.
    static func ownDevicesSecret() -> Data? {
        if let s = value(linkSecret, synced: true).flatMap({ Data(base64Encoded: $0) }), s.count == 32 { return s }
        let made = Data((0..<32).map { _ in UInt8.random(in: .min ... .max) }).base64EncodedString()
        guard store(made, linkSecret, synced: true, replace: false) else { return nil }
        return value(linkSecret, synced: true).flatMap { Data(base64Encoded: $0) }
    }

    // MARK: Other secrets (Google Drive sign-in): this device only, never synced.

    static func read(_ account: String) -> String? { value(account, synced: false) }

    @discardableResult
    static func save(_ value: String, account: String) -> Bool { store(value, account, synced: false) }

    static func delete(_ account: String) { SecItemDelete(query(account, synced: false) as CFDictionary) }
}

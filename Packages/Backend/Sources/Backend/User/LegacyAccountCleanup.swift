import Foundation
#if canImport(Security)
import Security
#endif

/// Removes what the old sign-in feature left behind: the Reddit tokens it kept in the Keychain
/// and the cached account file (user, subscriptions, multireddits) in Documents.
/// The app no longer signs in, so these would only sit there holding account access.
public enum LegacyAccountCleanup {
    static let keychainService = "com.thomasricouard.RedditOs-reddit-token"
    static let accountFileName = "CurrentUserData"
    private static let doneKey = "RedditOS.legacyAccountCleanupDone"

    /// Runs once per install; later calls return straight away.
    public static func runOnce(defaults: UserDefaults = .standard) {
        guard !defaults.bool(forKey: doneKey) else { return }
        deleteKeychainTokens()
        if let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first {
            try? FileManager.default.removeItem(at: documents.appendingPathComponent(accountFileName))
        }
        defaults.set(true, forKey: doneKey)
    }

    static func deleteKeychainTokens() {
        #if canImport(Security)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            // Never ask for a password: if macOS won't let this build delete the old items
            // silently (say, a copy signed by someone else), they're left alone.
            kSecUseAuthenticationUI as String: kSecUseAuthenticationUIFail,
        ]
        // There were two items (the token and the refresh token). On macOS one call may delete
        // only the first match, so repeat until none are left.
        for _ in 0..<10 where SecItemDelete(query as CFDictionary) == errSecSuccess {}
        #endif
    }
}

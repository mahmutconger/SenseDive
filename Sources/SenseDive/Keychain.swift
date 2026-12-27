import Foundation
import Security

/// Keeps the API key in the login keychain. It is never written anywhere else.
enum Keychain {
    private static var item: [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: "io.github.mahmutconger.SenseDive", kSecAttrAccount: "Claude API"]
    }

    /// Does not read the key, so macOS has nothing to ask.
    static var hasKey: Bool { SecItemCopyMatching(item as CFDictionary, nil) == errSecSuccess }
    static func save(_ key: String) -> Bool {
        delete()
        return SecItemAdd(item.merging([kSecValueData: Data(key.utf8)]) { $1 } as CFDictionary, nil) == errSecSuccess
    }
    static func delete() { SecItemDelete(item as CFDictionary) }
    /// Can wait for the user: macOS asks after an update, because the app is not signed by a known developer.
    static func read() -> String? {
        var found: CFTypeRef?
        guard SecItemCopyMatching(item.merging([kSecReturnData: true]) { $1 } as CFDictionary, &found) == errSecSuccess,
              let data = found as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }
}

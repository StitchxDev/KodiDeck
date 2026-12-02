import Foundation
import Security

enum PasswordStore {
    private static func query(_ endpoint: URL, _ username: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "io.kodideck.remote.password",
         kSecAttrAccount as String: endpoint.absoluteString + "\n" + username]
    }

    static func read(_ endpoint: URL, _ username: String) throws -> String {
        var q = query(endpoint, username)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(q as CFDictionary, &item)
        if status == errSecItemNotFound { return "" }
        guard status == errSecSuccess, let data = item as? Data,
              let password = String(data: data, encoding: .utf8) else {
            throw DeckError("The saved Kodi password could not be read from Keychain. Enter it again.")
        }
        return password
    }

    static func save(_ password: String, for endpoint: URL, username: String) throws {
        let q = query(endpoint, username)
        if password.isEmpty {
            let status = SecItemDelete(q as CFDictionary)
            guard status == errSecSuccess || status == errSecItemNotFound else { throw DeckError("Could not remove the saved password from Keychain.") }
            return
        }
        let value = [kSecValueData as String: Data(password.utf8)]
        var status = SecItemUpdate(q as CFDictionary, value as CFDictionary)
        if status == errSecItemNotFound {
            var new = q.merging(value) { _, new in new }
            new[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            status = SecItemAdd(new as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw DeckError("Could not save the Kodi password in Keychain.") }
    }
}

import Foundation

enum PasswordStore {
    private static let passwordsKey = "kodiPasswords"
    private static let tmdbKey = "tmdbCredential"

    private static func accountKey(_ endpoint: URL, _ username: String) -> String {
        endpoint.absoluteString + "\n" + username
    }

    static func read(_ endpoint: URL, _ username: String, defaults: UserDefaults = .standard) -> String {
        let passwords = defaults.dictionary(forKey: passwordsKey) as? [String: String] ?? [:]
        return passwords[accountKey(endpoint, username)] ?? ""
    }

    static func save(_ password: String, for endpoint: URL, username: String, defaults: UserDefaults = .standard) {
        var passwords = defaults.dictionary(forKey: passwordsKey) as? [String: String] ?? [:]
        let key = accountKey(endpoint, username)
        if password.isEmpty {
            passwords.removeValue(forKey: key)
        } else {
            passwords[key] = password
        }
        if passwords.isEmpty {
            defaults.removeObject(forKey: passwordsKey)
        } else {
            defaults.set(passwords, forKey: passwordsKey)
        }
    }

    static func readTMDbKey(defaults: UserDefaults = .standard) -> String {
        defaults.string(forKey: tmdbKey) ?? ""
    }

    static func saveTMDbKey(_ key: String, defaults: UserDefaults = .standard) {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            defaults.removeObject(forKey: tmdbKey)
        } else {
            defaults.set(trimmed, forKey: tmdbKey)
        }
    }
}

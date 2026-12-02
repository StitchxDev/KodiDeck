import Foundation

struct TraktAppCredentials: Codable, Equatable, Sendable {
    static let defaultRedirectURI = "http://127.0.0.1:43829/callback"
    static let legacyDeviceRedirectURI = "urn:ietf:wg:oauth:2.0:oob"

    var clientID: String
    var clientSecret: String
    var redirectURI: String

    init(clientID: String, clientSecret: String = "", redirectURI: String = defaultRedirectURI) {
        self.clientID = clientID.trimmingCharacters(in: .whitespacesAndNewlines)
        self.clientSecret = clientSecret.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedRedirect = redirectURI.trimmingCharacters(in: .whitespacesAndNewlines)
        self.redirectURI = trimmedRedirect.isEmpty ? Self.defaultRedirectURI : trimmedRedirect
    }

    var usesPKCE: Bool { clientSecret.isEmpty }

    var loopbackCallbackPort: UInt16? {
        guard let url = URL(string: redirectURI),
              url.scheme?.lowercased() == "http",
              let host = url.host?.lowercased(),
              host == "127.0.0.1" || host == "localhost" || host == "::1",
              let port = url.port,
              port > 1024, port <= 65535 else {
            return nil
        }
        return UInt16(port)
    }

    var isValid: Bool {
        !clientID.isEmpty &&
        !clientID.contains(where: \.isWhitespace) &&
        !clientSecret.contains(where: \.isWhitespace) &&
        !redirectURI.contains(where: \.isWhitespace) &&
        URL(string: redirectURI) != nil
    }
}

struct TraktSession: Codable, Equatable, Sendable {
    var accessToken: String
    var refreshToken: String
    var expiresAt: Date
    var username: String?
    var userSlug: String?
    var isVIP: Bool

    init(
        accessToken: String,
        refreshToken: String,
        expiresAt: Date,
        username: String? = nil,
        userSlug: String? = nil,
        isVIP: Bool = false
    ) {
        self.accessToken = accessToken
        self.refreshToken = refreshToken
        self.expiresAt = expiresAt
        self.username = username
        self.userSlug = userSlug
        self.isVIP = isVIP
    }

    var needsRefresh: Bool {
        Date() >= expiresAt.addingTimeInterval(-300)
    }
}

enum PasswordStore {
    private static let passwordsKey = "kodiPasswords"
    private static let tmdbKey = "tmdbCredential"
    private static let traktCredentialsKey = "traktAppCredentials"
    private static let traktSessionKey = "traktSession"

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

    static func readTraktCredentials(defaults: UserDefaults = .standard) -> TraktAppCredentials? {
        guard let data = defaults.data(forKey: traktCredentialsKey),
              let decoded = try? JSONDecoder().decode(TraktAppCredentials.self, from: data),
              decoded.isValid else {
            return nil
        }
        return decoded
    }

    static func saveTraktCredentials(_ credentials: TraktAppCredentials?, defaults: UserDefaults = .standard) {
        guard let credentials, credentials.isValid, let data = try? JSONEncoder().encode(credentials) else {
            defaults.removeObject(forKey: traktCredentialsKey)
            return
        }
        defaults.set(data, forKey: traktCredentialsKey)
    }

    static func readTraktSession(defaults: UserDefaults = .standard) -> TraktSession? {
        guard let data = defaults.data(forKey: traktSessionKey),
              let decoded = try? JSONDecoder().decode(TraktSession.self, from: data),
              !decoded.accessToken.isEmpty else {
            return nil
        }
        return decoded
    }

    static func saveTraktSession(_ session: TraktSession?, defaults: UserDefaults = .standard) {
        guard let session, !session.accessToken.isEmpty, let data = try? JSONEncoder().encode(session) else {
            defaults.removeObject(forKey: traktSessionKey)
            return
        }
        defaults.set(data, forKey: traktSessionKey)
    }
}

import CryptoKit
import Foundation
import Network
import Security

struct TraktAuthError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

struct TraktPKCEChallenge: Equatable, Sendable {
    let codeVerifier: String
    let codeChallenge: String
    let state: String
    let authorizeURL: URL
}

struct TraktDeviceCode: Equatable, Sendable {
    let deviceCode: String
    let userCode: String
    let verificationURL: URL
    let expiresIn: Int
    let interval: Int
}

enum TraktDevicePollResult: Equatable, Sendable {
    case pending
    case slowDown(Int?)
    case authorized(TraktSession)
}

struct TraktUser: Equatable, Sendable {
    let username: String
    let slug: String
    let name: String?
    let isVIP: Bool
}

enum TraktListPrivacy: String, CaseIterable, Identifiable, Sendable {
    case privateList = "private"
    case friends = "friends"
    case publicList = "public"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .privateList: "Private"
        case .friends: "Friends"
        case .publicList: "Public"
        }
    }
}

struct TraktCustomList: Identifiable, Hashable, Sendable {
    var id: String { traktID > 0 ? String(traktID) : slug }
    let traktID: Int
    let slug: String
    let name: String
    let description: String
    let privacy: TraktListPrivacy
    var itemCount: Int
    let shareURL: URL?
    let sortBy: String?
    let updatedAt: String?

    var webURL: URL? { shareURL }
}

enum TraktMutationOutcome: Equatable, Sendable {
    case added
    case alreadyPresent
    case removed
    case notFound
}

struct TraktMediaIndex: Equatable, Sendable {
    private enum Identity: Hashable, Sendable {
        case trakt(Int), tmdb(Int), imdb(String), titleYear(String)
    }

    private var identities: [MediaKind: Set<Identity>] = [:]

    init(items: [Movie] = []) {
        for item in items {
            let kind = item.kind
            identities[kind, default: []].formUnion(Self.ids(for: item))
            if let key = Self.titleYearKey(title: item.displayTitle, year: item.displayYear) {
                identities[kind, default: []].insert(.titleYear(key))
            }
        }
    }

    private static func ids(for movie: Movie) -> [Identity] {
        var ids: [Identity] = []
        if let traktID = movie.traktID, traktID > 0 {
            ids.append(.trakt(traktID))
        }
        if let tmdbID = movie.effectiveTMDbID, tmdbID > 0 {
            ids.append(.tmdb(tmdbID))
        }
        if let imdbID = movie.effectiveIMDbID?.lowercased() {
            ids.append(.imdb(imdbID))
        }
        return ids
    }

    func contains(_ movie: Movie) -> Bool {
        guard let indexed = identities[movie.kind] else { return false }
        let ids = Self.ids(for: movie)
        if !ids.isEmpty { return !indexed.isDisjoint(with: ids) }
        guard let key = Self.titleYearKey(title: movie.displayTitle, year: movie.displayYear) else { return false }
        return indexed.contains(.titleYear(key))
    }

    static func matches(_ lhs: Movie, _ rhs: Movie) -> Bool {
        guard lhs.kind == rhs.kind else { return false }
        if let lTrakt = lhs.traktID, let rTrakt = rhs.traktID {
            return lTrakt == rTrakt
        }
        if let lTMDb = lhs.effectiveTMDbID, let rTMDb = rhs.effectiveTMDbID {
            return lTMDb == rTMDb
        }
        if let lIMDb = lhs.effectiveIMDbID?.lowercased(), let rIMDb = rhs.effectiveIMDbID?.lowercased() {
            return lIMDb == rIMDb
        }
        return titleYearKey(title: lhs.displayTitle, year: lhs.displayYear) != nil &&
            titleYearKey(title: lhs.displayTitle, year: lhs.displayYear) ==
            titleYearKey(title: rhs.displayTitle, year: rhs.displayYear)
    }

    private static func titleYearKey(title: String, year: Int?) -> String? {
        let normalized = title.trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: .current)
            .lowercased()
        guard !normalized.isEmpty else { return nil }
        return "\(normalized)|\(year.map(String.init) ?? "")"
    }
}

private extension MediaKind {
    var traktType: String { self == .movie ? "movie" : "show" }
}

enum TraktHTTP {
    static let authBaseURL = URL(string: "https://auth.trakt.tv")!
    static let apiBaseURL = URL(string: "https://api.trakt.tv")!

    static let userAgent: String = {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.2.0"
        return "KodiDeck/\(version) (io.kodideck.remote)"
    }()

    static let defaultSession: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 20
        config.httpShouldSetCookies = false
        return URLSession(configuration: config)
    }()

    static func makeRequest(
        baseURL: URL,
        path: String,
        method: String = "GET",
        query: [String: String] = [:],
        body: Any? = nil,
        clientID: String,
        accessToken: String? = nil
    ) throws -> URLRequest {
        let cleanPath = String(path.drop(while: { $0 == "/" }))
        var components = URLComponents(url: baseURL.appendingPathComponent(cleanPath), resolvingAgainstBaseURL: false)!
        if !query.isEmpty {
            components.queryItems = query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        }
        var request = URLRequest(url: components.url!)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("2", forHTTPHeaderField: "trakt-api-version")
        request.setValue(clientID, forHTTPHeaderField: "trakt-api-key")
        if let accessToken, !accessToken.isEmpty {
            request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        }
        if let body {
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        return request
    }

    static func oauthErrorMessage(from data: Data, fallback: String) -> String {
        if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            if let description = json["error_description"] as? String, !description.isEmpty {
                return description
            }
            if let error = json["error"] as? String, !error.isEmpty {
                return "\(fallback) (\(error))"
            }
        }
        return fallback
    }

    static func parseTokenSession(
        from data: Data,
        preserving existing: TraktSession? = nil
    ) throws -> TraktSession {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let accessToken = json["access_token"] as? String, !accessToken.isEmpty,
              let refreshToken = json["refresh_token"] as? String, !refreshToken.isEmpty else {
            throw DeckError("Trakt returned an incomplete OAuth token response.")
        }
        let expiresIn = TraktParsing.intValue(json["expires_in"]) ?? 7_776_000
        let createdAtSeconds = TraktParsing.doubleValue(json["created_at"]) ?? Date().timeIntervalSince1970
        let expiresAt = Date(timeIntervalSince1970: createdAtSeconds + Double(max(expiresIn, 60)))
        return TraktSession(
            accessToken: accessToken,
            refreshToken: refreshToken,
            expiresAt: expiresAt,
            username: existing?.username,
            userSlug: existing?.userSlug,
            isVIP: existing?.isVIP ?? false
        )
    }
}

struct TraktAuthService: Sendable {
    let credentials: TraktAppCredentials
    private let session: URLSession

    init(credentials: TraktAppCredentials, session: URLSession? = nil) {
        self.credentials = credentials
        self.session = session ?? TraktHTTP.defaultSession
    }

    func makePKCEChallenge() throws -> TraktPKCEChallenge {
        guard credentials.isValid else {
            throw DeckError("Enter a valid Trakt Client ID and Redirect URI.")
        }
        let codeVerifier = try Self.randomBase64URL(byteCount: 48)
        let digest = SHA256.hash(data: Data(codeVerifier.utf8))
        let codeChallenge = Self.base64URLEncode(Data(digest))
        let state = try Self.randomBase64URL(byteCount: 24)

        var components = URLComponents(url: TraktHTTP.authBaseURL.appendingPathComponent("oauth/authorize"), resolvingAgainstBaseURL: false)!
        components.queryItems = [
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "client_id", value: credentials.clientID),
            URLQueryItem(name: "redirect_uri", value: credentials.redirectURI),
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "code_challenge", value: codeChallenge),
            URLQueryItem(name: "code_challenge_method", value: "S256")
        ]
        guard let authorizeURL = components.url else {
            throw DeckError("Could not build the Trakt authorization URL.")
        }
        return TraktPKCEChallenge(
            codeVerifier: codeVerifier,
            codeChallenge: codeChallenge,
            state: state,
            authorizeURL: authorizeURL
        )
    }

    static func extractAuthorizationCode(from rawInput: String, expectedState: String?) throws -> String {
        let trimmed = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw DeckError("Paste the authorization code or callback URL from Trakt.")
        }

        let looksLikeURLOrQuery = trimmed.contains("://") || trimmed.hasPrefix("/") || trimmed.hasPrefix("?") || trimmed.contains("code=") || trimmed.contains("error=")
        if looksLikeURLOrQuery {
            let candidate = trimmed.contains("://")
                ? trimmed
                : (trimmed.hasPrefix("/") ? "http://localhost" + trimmed : "http://localhost/?" + trimmed.drop(while: { $0 == "?" }))
            guard let components = URLComponents(string: candidate) else {
                throw DeckError("Could not parse the Trakt callback URL.")
            }
            let items = components.queryItems ?? []
            if let error = items.first(where: { $0.name == "error" })?.value, !error.isEmpty {
                let desc = items.first(where: { $0.name == "error_description" })?.value
                if error == "access_denied" {
                    throw DeckError("Trakt authorization was denied.")
                }
                throw DeckError(desc?.isEmpty == false ? desc! : "Trakt authorization failed (\(error)).")
            }
            if let expectedState, !expectedState.isEmpty,
               let returnedState = items.first(where: { $0.name == "state" })?.value,
               returnedState != expectedState {
                throw DeckError("Trakt authorization state did not match. Start sign-in again.")
            }
            if let code = items.first(where: { $0.name == "code" })?.value?.trimmingCharacters(in: .whitespacesAndNewlines),
               !code.isEmpty {
                return code
            }
            throw DeckError("No authorization code was found in that Trakt redirect URL.")
        }

        guard !trimmed.contains(where: \.isWhitespace) else {
            throw DeckError("The pasted Trakt authorization code contains unexpected spaces.")
        }
        return trimmed
    }

    func exchangeAuthorizationCode(_ code: String, codeVerifier: String) async throws -> TraktSession {
        var body: [String: Any] = [
            "code": code,
            "client_id": credentials.clientID,
            "redirect_uri": credentials.redirectURI,
            "grant_type": "authorization_code",
            "code_verifier": codeVerifier
        ]
        if !credentials.clientSecret.isEmpty {
            body["client_secret"] = credentials.clientSecret
        }
        let request = try TraktHTTP.makeRequest(
            baseURL: TraktHTTP.authBaseURL,
            path: "/oauth/token",
            method: "POST",
            body: body,
            clientID: credentials.clientID
        )
        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 400 || status == 401 || status == 403 {
            throw TraktAuthError(message: TraktHTTP.oauthErrorMessage(
                from: data,
                fallback: "Trakt rejected the authorization code. Check your Client ID and Redirect URI."
            ))
        }
        guard (200..<300).contains(status) else {
            throw DeckError(TraktHTTP.oauthErrorMessage(from: data, fallback: "Trakt returned HTTP \(status) while exchanging the authorization code."))
        }
        return try TraktHTTP.parseTokenSession(from: data)
    }

    private static func randomBase64URL(byteCount: Int) throws -> String {
        var bytes = [UInt8](repeating: 0, count: byteCount)
        let status = SecRandomCopyBytes(kSecRandomDefault, byteCount, &bytes)
        guard status == errSecSuccess else {
            throw DeckError("Could not generate a secure PKCE verifier.")
        }
        return base64URLEncode(Data(bytes))
    }

    private static func base64URLEncode(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    func startDeviceAuth() async throws -> TraktDeviceCode {
        guard credentials.isValid, !credentials.clientSecret.isEmpty else {
            throw DeckError("Device Code sign-in requires both a Trakt Client ID and Client Secret. Use browser PKCE sign-in instead.")
        }
        let request = try TraktHTTP.makeRequest(
            baseURL: TraktHTTP.authBaseURL,
            path: "/oauth/device/code",
            method: "POST",
            body: ["client_id": credentials.clientID],
            clientID: credentials.clientID
        )
        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 401 || status == 403 {
            throw TraktAuthError(message: TraktHTTP.oauthErrorMessage(from: data, fallback: "Trakt rejected this Client ID. Check your Trakt API app settings."))
        }
        guard (200..<300).contains(status) else {
            throw DeckError(TraktHTTP.oauthErrorMessage(from: data, fallback: "Trakt returned HTTP \(status) while requesting an activation code."))
        }
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let deviceCode = json["device_code"] as? String, !deviceCode.isEmpty,
              let userCode = json["user_code"] as? String, !userCode.isEmpty else {
            throw DeckError("Trakt returned an unreadable device code response.")
        }
        let rawVerification = (json["verification_url"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let verificationURL = rawVerification.flatMap(URL.init(string:)) ?? URL(string: "https://trakt.tv/activate")!
        let expiresIn = max(TraktParsing.intValue(json["expires_in"]) ?? 600, 30)
        let interval = max(TraktParsing.intValue(json["interval"]) ?? 5, 1)
        return TraktDeviceCode(
            deviceCode: deviceCode,
            userCode: userCode,
            verificationURL: verificationURL,
            expiresIn: expiresIn,
            interval: interval
        )
    }

    func pollDeviceToken(deviceCode: String) async throws -> TraktDevicePollResult {
        let request = try TraktHTTP.makeRequest(
            baseURL: TraktHTTP.authBaseURL,
            path: "/oauth/device/token",
            method: "POST",
            body: [
                "code": deviceCode,
                "client_id": credentials.clientID,
                "client_secret": credentials.clientSecret
            ],
            clientID: credentials.clientID
        )
        let (data, response) = try await session.data(for: request)
        let httpResponse = response as? HTTPURLResponse
        let status = httpResponse?.statusCode ?? 0
        switch status {
        case 200..<300:
            let tokenSession = try TraktHTTP.parseTokenSession(from: data)
            return .authorized(tokenSession)
        case 400:
            return .pending
        case 429:
            let retry = httpResponse?.value(forHTTPHeaderField: "Retry-After").flatMap(Int.init)
            return .slowDown(retry)
        case 401, 403:
            throw TraktAuthError(message: TraktHTTP.oauthErrorMessage(from: data, fallback: "Trakt rejected your Client ID or Client Secret."))
        case 404:
            throw DeckError("The Trakt activation code was not recognized. Start sign-in again.")
        case 409:
            throw DeckError("This Trakt activation code was already used. Start sign-in again.")
        case 410:
            throw DeckError("The Trakt activation code expired. Start sign-in again.")
        case 418:
            throw DeckError("Trakt authorization was denied.")
        default:
            throw DeckError(TraktHTTP.oauthErrorMessage(from: data, fallback: "Trakt returned HTTP \(status) while checking authorization."))
        }
    }

    func refreshSession(using existing: TraktSession) async throws -> TraktSession {
        var body: [String: Any] = [
            "refresh_token": existing.refreshToken,
            "client_id": credentials.clientID,
            "redirect_uri": credentials.redirectURI,
            "grant_type": "refresh_token"
        ]
        if !credentials.clientSecret.isEmpty {
            body["client_secret"] = credentials.clientSecret
        }
        let request = try TraktHTTP.makeRequest(
            baseURL: TraktHTTP.authBaseURL,
            path: "/oauth/token",
            method: "POST",
            body: body,
            clientID: credentials.clientID
        )
        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 400 || status == 401 || status == 403 {
            throw TraktAuthError(message: TraktHTTP.oauthErrorMessage(
                from: data,
                fallback: "Your Trakt session expired or was revoked. Sign in to Trakt again."
            ))
        }
        guard (200..<300).contains(status) else {
            throw DeckError(TraktHTTP.oauthErrorMessage(from: data, fallback: "Trakt returned HTTP \(status) while refreshing your session."))
        }
        return try TraktHTTP.parseTokenSession(from: data, preserving: existing)
    }

    func revoke(accessToken: String) async {
        guard !accessToken.isEmpty else { return }
        var body: [String: Any] = [
            "token": accessToken,
            "client_id": credentials.clientID
        ]
        if !credentials.clientSecret.isEmpty {
            body["client_secret"] = credentials.clientSecret
        }
        guard let request = try? TraktHTTP.makeRequest(
            baseURL: TraktHTTP.authBaseURL,
            path: "/oauth/revoke",
            method: "POST",
            body: body,
            clientID: credentials.clientID
        ) else { return }
        _ = try? await session.data(for: request)
    }
}

final class TraktLoopbackServer: @unchecked Sendable {
    private let listener: NWListener
    private let expectedPath: String
    private let expectedState: String
    private let queue = DispatchQueue(label: "io.kodideck.trakt.loopback")
    private let stateLock = NSLock()
    private var readyContinuation: CheckedContinuation<Void, Error>?
    private var codeContinuation: CheckedContinuation<String, Error>?
    private var isReady = false
    private var finished = false

    init(redirectURI: String, expectedState: String) throws {
        guard let url = URL(string: redirectURI),
              url.scheme?.lowercased() == "http",
              let host = url.host?.lowercased(),
              host == "127.0.0.1" || host == "localhost" || host == "::1",
              let rawPort = url.port,
              rawPort > 1024, rawPort <= 65535,
              let port = NWEndpoint.Port(rawValue: UInt16(rawPort)) else {
            throw DeckError("Loopback sign-in requires an http://127.0.0.1:<port>/... redirect URI above port 1024.")
        }

        let params = NWParameters.tcp
        params.allowLocalEndpointReuse = true
        if host == "127.0.0.1" {
            params.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: port)
            self.listener = try NWListener(using: params)
        } else if host == "::1" {
            params.requiredLocalEndpoint = .hostPort(host: .ipv6(.loopback), port: port)
            self.listener = try NWListener(using: params)
        } else {
            self.listener = try NWListener(using: params, on: port)
        }

        let path = url.path.isEmpty ? "/" : url.path
        self.expectedPath = path
        self.expectedState = expectedState
    }

    func start() async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            let alreadyFinished: Bool = stateLock.withLock {
                if finished { return true }
                if isReady {
                    continuation.resume()
                    return false
                }
                self.readyContinuation = continuation
                return false
            }
            if alreadyFinished {
                continuation.resume(throwing: CancellationError())
                return
            }
            listener.stateUpdateHandler = { [weak self] state in
                guard let self else { return }
                switch state {
                case .ready:
                    let readyCont: CheckedContinuation<Void, Error>? = self.stateLock.withLock {
                        self.isReady = true
                        let current = self.readyContinuation
                        self.readyContinuation = nil
                        return current
                    }
                    readyCont?.resume()
                case .failed(let error):
                    self.complete(with: .failure(DeckError("Could not start local Trakt callback listener (\(error.localizedDescription)). You can paste the redirect URL below instead.")))
                default:
                    break
                }
            }
            listener.newConnectionHandler = { [weak self] connection in
                self?.handle(connection)
            }
            listener.start(queue: queue)
        }
    }

    func waitForCode() async throws -> String {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                stateLock.withLock {
                    if finished {
                        continuation.resume(throwing: CancellationError())
                        return
                    }
                    self.codeContinuation = continuation
                }
            }
        } onCancel: {
            stop()
        }
    }

    func stop() {
        complete(with: .failure(CancellationError()))
    }

    private func handle(_ connection: NWConnection) {
        if !Self.isLoopbackEndpoint(connection.endpoint) {
            connection.cancel()
            return
        }
        connection.start(queue: queue)
        receiveRequest(on: connection, buffer: Data())
    }

    private func receiveRequest(on connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 8192) { [weak self] data, _, isComplete, error in
            guard let self else {
                connection.cancel()
                return
            }
            var accumulated = buffer
            if let data { accumulated.append(data) }

            let headerDelimiter = Data("\r\n\r\n".utf8)
            if accumulated.range(of: headerDelimiter) != nil || isComplete || error != nil || accumulated.count >= 16384 {
                self.processHTTPRequest(accumulated, on: connection)
            } else {
                self.receiveRequest(on: connection, buffer: accumulated)
            }
        }
    }

    private func processHTTPRequest(_ data: Data, on connection: NWConnection) {
        guard let text = String(data: data, encoding: .utf8),
              let firstLine = text.components(separatedBy: "\r\n").first else {
            respond(on: connection, status: "400 Bad Request", title: "Invalid callback", message: "Return to Kodi Deck and paste the redirect URL manually.")
            return
        }

        let parts = firstLine.split(separator: " ")
        guard parts.count >= 2, parts[0] == "GET" else {
            respond(on: connection, status: "405 Method Not Allowed", title: "Unsupported request", message: "Return to Kodi Deck.")
            return
        }

        let target = String(parts[1])
        if target == "/favicon.ico" {
            respond(on: connection, status: "404 Not Found", title: "Not found", message: "")
            return
        }

        guard let components = URLComponents(string: "http://127.0.0.1" + target) else {
            respond(on: connection, status: "400 Bad Request", title: "Invalid callback", message: "Return to Kodi Deck.")
            return
        }

        let path = components.path.isEmpty ? "/" : components.path
        let hasOAuthParam = (components.queryItems ?? []).contains { $0.name == "code" || $0.name == "error" }
        guard path == expectedPath || hasOAuthParam else {
            respond(on: connection, status: "404 Not Found", title: "Waiting for Trakt", message: "Return to Kodi Deck.")
            return
        }

        do {
            let code = try TraktAuthService.extractAuthorizationCode(from: "http://127.0.0.1" + target, expectedState: expectedState)
            respond(
                on: connection,
                status: "200 OK",
                title: "Kodi Deck connected to Trakt",
                message: "You can close this browser tab and return to Kodi Deck."
            )
            complete(with: .success(code))
        } catch {
            respond(
                on: connection,
                status: "400 Bad Request",
                title: "Trakt sign-in did not finish",
                message: error.localizedDescription
            )
            complete(with: .failure(error))
        }
    }

    private func respond(on connection: NWConnection, status: String, title: String, message: String) {
        let escapedTitle = Self.escapeHTML(title)
        let escapedMessage = Self.escapeHTML(message)
        let html = """
        <!doctype html><html><head><meta charset="utf-8"><title>\(escapedTitle)</title></head>
        <body style="font-family:-apple-system,BlinkMacSystemFont,sans-serif;background:#131416;color:#f4f5f7;display:flex;align-items:center;justify-content:center;height:100vh;margin:0">
        <div style="text-align:center;max-width:420px;padding:24px"><h2 style="margin:0 0 10px;color:#c2f58c">\(escapedTitle)</h2>
        <p style="margin:0;color:#a8abb2;line-height:1.45">\(escapedMessage)</p></div></body></html>
        """
        let bodyData = Data(html.utf8)
        let header = "HTTP/1.1 \(status)\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(bodyData.count)\r\nConnection: close\r\n\r\n"
        var payload = Data(header.utf8)
        payload.append(bodyData)
        connection.send(content: payload, completion: .contentProcessed { _ in
            connection.cancel()
        })
    }

    private func complete(with result: Result<String, Error>) {
        let (readyCont, codeCont): (CheckedContinuation<Void, Error>?, CheckedContinuation<String, Error>?) = stateLock.withLock {
            guard !finished else { return (nil, nil) }
            finished = true
            let ready = readyContinuation
            readyContinuation = nil
            let code = codeContinuation
            codeContinuation = nil
            return (ready, code)
        }
        listener.cancel()
        if case .failure(let error) = result {
            readyCont?.resume(throwing: error)
        } else {
            readyCont?.resume()
        }
        codeCont?.resume(with: result)
    }

    private static func isLoopbackEndpoint(_ endpoint: NWEndpoint) -> Bool {
        guard case .hostPort(let host, _) = endpoint else { return true }
        switch host {
        case .ipv4(let addr):
            return addr == .loopback
        case .ipv6(let addr):
            return addr == .loopback || addr.rawValue.starts(with: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0xff, 0xff, 127, 0, 0, 1])
        case .name(let name, _):
            let lower = name.lowercased()
            return lower == "localhost" || lower == "127.0.0.1" || lower == "::1"
        @unknown default:
            return true
        }
    }

    private static func escapeHTML(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }
}

actor TraktClient {
    let credentials: TraktAppCredentials
    private(set) var traktSession: TraktSession
    private let urlSession: URLSession
    private let authService: TraktAuthService
    private let onSessionUpdated: @Sendable (TraktSession) async -> Void
    private var refreshTask: Task<TraktSession, Error>?

    init(
        credentials: TraktAppCredentials,
        session: TraktSession,
        urlSession: URLSession? = nil,
        onSessionUpdated: @escaping @Sendable (TraktSession) async -> Void = { _ in }
    ) {
        self.credentials = credentials
        self.traktSession = session
        let resolvedSession = urlSession ?? TraktHTTP.defaultSession
        self.urlSession = resolvedSession
        self.authService = TraktAuthService(credentials: credentials, session: resolvedSession)
        self.onSessionUpdated = onSessionUpdated
    }

    func currentSession() -> TraktSession {
        traktSession
    }

    func fetchProfile() async throws -> TraktUser {
        let (object, _) = try await requestJSON("/users/settings")
        guard let root = object as? [String: Any],
              let user = TraktParsing.parseUser(root["user"] as? [String: Any]) else {
            throw DeckError("Trakt returned an unreadable account profile.")
        }
        var updated = traktSession
        if updated.username != user.username || updated.userSlug != user.slug || updated.isVIP != user.isVIP {
            updated.username = user.username
            updated.userSlug = user.slug
            updated.isVIP = user.isVIP
            traktSession = updated
            await onSessionUpdated(updated)
        }
        return user
    }

    func fetchWatchlist() async throws -> [Movie] {
        let rows = try await getAllPages("/sync/watchlist", query: ["extended": "full"])
        return deduplicated(rows.compactMap(TraktParsing.parseMediaEntry))
    }

    func fetchLists() async throws -> [TraktCustomList] {
        let (object, _) = try await requestJSON("/users/me/lists")
        guard let rows = object as? [[String: Any]] else {
            throw DeckError("Trakt returned an unreadable list collection.")
        }
        return rows.compactMap(TraktParsing.parseCustomList)
    }

    func fetchListItems(listID: String) async throws -> [Movie] {
        let escaped = Self.escapePathSegment(listID)
        let rows = try await getAllPages("/users/me/lists/\(escaped)/items", query: ["extended": "full"])
        return deduplicated(rows.compactMap(TraktParsing.parseMediaEntry))
    }

    func createList(name: String, description: String = "", privacy: TraktListPrivacy = .privateList) async throws -> TraktCustomList {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else {
            throw DeckError("Enter a name for the Trakt list.")
        }
        var body: [String: Any] = [
            "name": trimmedName,
            "privacy": privacy.rawValue,
            "display_numbers": false,
            "allow_comments": true
        ]
        let trimmedDescription = description.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedDescription.isEmpty {
            body["description"] = trimmedDescription
        }
        let (object, _) = try await requestJSON("/users/me/lists", method: "POST", body: body)
        guard let dict = object as? [String: Any], let list = TraktParsing.parseCustomList(dict) else {
            throw DeckError("Trakt created the list, but returned an unreadable response.")
        }
        return list
    }

    func addToWatchlist(movie: Movie) async throws -> TraktMutationOutcome {
        try await mutateItem("/sync/watchlist", item: movie, removing: false)
    }

    func removeFromWatchlist(movie: Movie) async throws -> TraktMutationOutcome {
        try await mutateItem("/sync/watchlist/remove", item: movie, removing: true)
    }

    func addToList(listID: String, movie: Movie) async throws -> TraktMutationOutcome {
        let escaped = Self.escapePathSegment(listID)
        return try await mutateItem("/users/me/lists/\(escaped)/items", item: movie, removing: false)
    }

    func removeFromList(listID: String, movie: Movie) async throws -> TraktMutationOutcome {
        let escaped = Self.escapePathSegment(listID)
        return try await mutateItem("/users/me/lists/\(escaped)/items/remove", item: movie, removing: true)
    }

    private func mutateItem(_ path: String, item: Movie, removing: Bool) async throws -> TraktMutationOutcome {
        let payload = TraktParsing.requestPayload(for: item)
        guard !payload.isEmpty else {
            throw DeckError("Missing details needed to match “\(item.displayTitle)” on Trakt.")
        }
        let key = item.kind.traktType + "s"
        let (object, _) = try await requestJSON(path, method: "POST", body: [key: [payload]])
        guard let summary = object as? [String: Any] else {
            throw DeckError("Trakt returned an unreadable update summary.")
        }
        let notFound = (summary["not_found"] as? [String: Any])?[key] as? [[String: Any]] ?? []
        if removing {
            let deleted = TraktParsing.intValue((summary["deleted"] as? [String: Any])?[key]) ?? 0
            if deleted > 0 { return .removed }
            return notFound.isEmpty ? .removed : .notFound
        } else {
            let added = TraktParsing.intValue((summary["added"] as? [String: Any])?[key]) ?? 0
            let existing = TraktParsing.intValue((summary["existing"] as? [String: Any])?[key]) ?? 0
            if added > 0 { return .added }
            if existing > 0 { return .alreadyPresent }
            if !notFound.isEmpty {
                throw DeckError("Trakt could not match “\(item.displayTitle)” in its \(item.kind.singular) database.")
            }
            return .added
        }
    }

    private func getAllPages(_ path: String, query: [String: String]) async throws -> [[String: Any]] {
        var page = 1
        var totalPages = 1
        var collected = [[String: Any]]()
        let limit = 250

        repeat {
            var pagedQuery = query
            pagedQuery["page"] = String(page)
            pagedQuery["limit"] = String(limit)
            let (object, headers) = try await requestJSON(path, query: pagedQuery)
            guard let items = object as? [[String: Any]] else {
                throw DeckError("Trakt returned an unreadable list response.")
            }
            collected.append(contentsOf: items)
            if let pageCountHeader = Self.headerValue("X-Pagination-Page-Count", in: headers),
               let parsedCount = Int(pageCountHeader), parsedCount >= 1 {
                totalPages = parsedCount
            } else {
                totalPages = items.count == limit ? page + 1 : page
            }
            if items.isEmpty { break }
            page += 1
        } while page <= totalPages && page <= 50

        return collected
    }

    private func deduplicated(_ movies: [Movie]) -> [Movie] {
        var seen = Set<String>()
        return movies.filter { seen.insert($0.id).inserted }
    }

    private func validAccessToken(forceRefresh: Bool = false) async throws -> String {
        if !forceRefresh && !traktSession.needsRefresh {
            return traktSession.accessToken
        }
        if let refreshTask {
            return try await refreshTask.value.accessToken
        }
        let task = Task<TraktSession, Error> {
            try await authService.refreshSession(using: traktSession)
        }
        refreshTask = task
        defer { refreshTask = nil }
        let refreshed = try await task.value
        traktSession = refreshed
        await onSessionUpdated(refreshed)
        return refreshed.accessToken
    }

    private func requestJSON(
        _ path: String,
        method: String = "GET",
        query: [String: String] = [:],
        body: Any? = nil,
        retriedAuth: Bool = false,
        retriedRateLimit: Bool = false
    ) async throws -> (Any, [AnyHashable: Any]) {
        let token = try await validAccessToken()
        let request = try TraktHTTP.makeRequest(
            baseURL: TraktHTTP.apiBaseURL,
            path: path,
            method: method,
            query: query,
            body: body,
            clientID: credentials.clientID,
            accessToken: token
        )
        let (data, response) = try await urlSession.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw DeckError("Trakt returned an invalid response.")
        }
        let status = http.statusCode

        if status == 401 {
            if !retriedAuth {
                _ = try await validAccessToken(forceRefresh: true)
                return try await requestJSON(
                    path,
                    method: method,
                    query: query,
                    body: body,
                    retriedAuth: true,
                    retriedRateLimit: retriedRateLimit
                )
            }
            throw TraktAuthError(message: "Trakt rejected your session. Sign in to Trakt again.")
        }

        if status == 429 && !retriedRateLimit {
            let retryAfter = Self.headerValue("Retry-After", in: http.allHeaderFields).flatMap(Double.init) ?? 1.0
            let delay = min(max(retryAfter, 0.5), 5.0)
            try await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            return try await requestJSON(
                path,
                method: method,
                query: query,
                body: body,
                retriedAuth: retriedAuth,
                retriedRateLimit: true
            )
        }

        switch status {
        case 200..<300:
            guard let json = try? JSONSerialization.jsonObject(with: data) else {
                throw DeckError("Trakt returned an unreadable response.")
            }
            return (json, http.allHeaderFields)
        case 403:
            throw TraktAuthError(message: TraktHTTP.oauthErrorMessage(
                from: data,
                fallback: "Trakt refused access (HTTP 403). Check your Trakt Client ID."
            ))
        case 404:
            throw DeckError("The requested Trakt list or item was not found.")
        case 420:
            throw DeckError("Trakt account limit reached (free Trakt accounts cap list counts and items). Remove items or upgrade to Trakt VIP.")
        case 423:
            throw DeckError("Your Trakt account is locked. Visit trakt.tv to review your account.")
        case 426:
            throw DeckError("This Trakt action requires Trakt VIP.")
        default:
            throw DeckError(TraktHTTP.oauthErrorMessage(from: data, fallback: "Trakt returned HTTP \(status)."))
        }
    }

    private static func headerValue(_ name: String, in headers: [AnyHashable: Any]) -> String? {
        for (key, value) in headers {
            if String(describing: key).caseInsensitiveCompare(name) == .orderedSame {
                return String(describing: value).trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        return nil
    }

    private static func escapePathSegment(_ value: String) -> String {
        value.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? value
    }
}

enum TraktParsing {
    static func parseUser(_ json: [String: Any]?) -> TraktUser? {
        guard let json,
              let username = nonEmptyString(json["username"]) else { return nil }
        let ids = json["ids"] as? [String: Any] ?? [:]
        let slug = nonEmptyString(ids["slug"]) ?? username
        let name = nonEmptyString(json["name"])
        let isVIP = (json["vip"] as? Bool == true) || (json["vip_ep"] as? Bool == true)
        return TraktUser(username: username, slug: slug, name: name, isVIP: isVIP)
    }

    static func parseCustomList(_ json: [String: Any]) -> TraktCustomList? {
        guard let name = nonEmptyString(json["name"]) else { return nil }
        let ids = json["ids"] as? [String: Any] ?? [:]
        let traktID = intValue(ids["trakt"]) ?? 0
        let slug = nonEmptyString(ids["slug"]) ?? (traktID > 0 ? String(traktID) : name.lowercased())
        let privacy = TraktListPrivacy(rawValue: nonEmptyString(json["privacy"]) ?? "private") ?? .privateList
        let description = (json["description"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let itemCount = max(intValue(json["item_count"]) ?? 0, 0)
        let shareURL = nonEmptyString(json["share_link"]).flatMap(URL.init(string:))
        return TraktCustomList(
            traktID: traktID,
            slug: slug,
            name: name,
            description: description,
            privacy: privacy,
            itemCount: itemCount,
            shareURL: shareURL,
            sortBy: nonEmptyString(json["sort_by"]),
            updatedAt: nonEmptyString(json["updated_at"])
        )
    }

    static func parseMediaEntry(_ entry: [String: Any]) -> Movie? {
        let type = nonEmptyString(entry["type"]) ?? (entry["movie"] != nil ? "movie" : "show")
        guard let kind = MediaKind.allCases.first(where: { $0.traktType == type }),
              let movieJSON = entry[type] as? [String: Any],
              let title = nonEmptyString(movieJSON["title"]) else { return nil }

        let ids = movieJSON["ids"] as? [String: Any] ?? [:]
        let traktID = intValue(ids["trakt"]).flatMap { $0 > 0 ? $0 : nil }
        let slug = nonEmptyString(ids["slug"])
        let tmdbID = intValue(ids["tmdb"]).flatMap { $0 > 0 ? $0 : nil }
        let rawIMDb = nonEmptyString(ids["imdb"])
        let imdbID = rawIMDb.flatMap { $0.hasPrefix("tt") ? $0 : nil }
        let year = intValue(movieJSON["year"]).flatMap { $0 > 1880 ? $0 : nil }

        let overview = (movieJSON["overview"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let tagline = (movieJSON["tagline"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let released = kind == .movie
            ? nonEmptyString(movieJSON["released"]) ?? ""
            : nonEmptyString(movieJSON["first_aired"]).map { String($0.prefix(10)) } ?? ""
        let runtime = intValue(movieJSON["runtime"]).flatMap { $0 > 0 ? $0 : nil }
        let rating = doubleValue(movieJSON["rating"])
        let votes = intValue(movieJSON["votes"]) ?? 0
        let genres = (movieJSON["genres"] as? [String] ?? [])
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "-", with: " ").capitalized }
            .filter { !$0.isEmpty }
        let certification = nonEmptyString(movieJSON["certification"])
        let listedAt = nonEmptyString(entry["listed_at"])

        let traktInfo: TraktMovieInfo?
        if !tagline.isEmpty || !released.isEmpty || runtime != nil || (rating != nil && votes > 0) || !genres.isEmpty || certification != nil || listedAt != nil {
            traktInfo = TraktMovieInfo(
                tagline: tagline,
                releaseDate: released,
                runtimeMinutes: runtime,
                rating: rating,
                voteCount: votes,
                genres: genres,
                certification: certification,
                listedAt: listedAt
            )
        } else {
            traktInfo = nil
        }

        let stableID: String
        let prefix = "trakt://\(type)"
        if let traktID {
            stableID = "\(prefix)/\(traktID)"
        } else if let tmdbID {
            stableID = "\(prefix)/tmdb/\(tmdbID)"
        } else if let slug {
            stableID = "\(prefix)/slug/\(slug)"
        } else if let imdbID {
            stableID = "\(prefix)/imdb/\(imdbID)"
        } else {
            let encodedTitle = title.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? title
            stableID = "\(prefix)/title/\(encodedTitle)/\(year ?? 0)"
        }

        return Movie(
            title: title,
            year: year,
            plot: overview,
            sourcePath: stableID,
            tmdbID: tmdbID,
            imdbID: imdbID,
            traktID: traktID,
            traktSlug: slug,
            traktInfo: traktInfo,
            kind: kind
        )
    }

    static func requestPayload(for movie: Movie) -> [String: Any] {
        var ids: [String: Any] = [:]
        if let traktID = movie.traktID, traktID > 0 { ids["trakt"] = traktID }
        if let imdbID = movie.effectiveIMDbID { ids["imdb"] = imdbID }
        if let tmdbID = movie.effectiveTMDbID, tmdbID > 0 { ids["tmdb"] = tmdbID }
        if let traktSlug = movie.traktSlug, !traktSlug.isEmpty { ids["slug"] = traktSlug }

        var payload: [String: Any] = [:]
        let title = movie.displayTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        if !title.isEmpty { payload["title"] = title }
        if let year = movie.displayYear, year > 1880 { payload["year"] = year }
        if !ids.isEmpty { payload["ids"] = ids }
        return payload
    }

    static func intValue(_ value: Any?) -> Int? {
        guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() else { return nil }
        return number.intValue
    }

    static func doubleValue(_ value: Any?) -> Double? {
        guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() else { return nil }
        return number.doubleValue
    }

    static func nonEmptyString(_ value: Any?) -> String? {
        guard let text = value as? String else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

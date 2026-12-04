import CryptoKit
import Foundation

// Run with: swiftc KodiDeck/Addons.swift KodiDeck/Connection.swift KodiDeck/KodiClient.swift KodiDeck/TMDbClient.swift KodiDeck/TraktClient.swift Tests/TraktChecks.swift -o /tmp/kodi-trakt-checks && /tmp/kodi-trakt-checks
private final class TraktFixture: URLProtocol {
    static var respond: (URLRequest, Data) throws -> (Int, [String: String], Any) = { _, _ in
        throw DeckError("Unexpected Trakt request")
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        do {
            var body = request.httpBody ?? Data()
            if body.isEmpty, let stream = request.httpBodyStream {
                stream.open()
                defer { stream.close() }
                var buffer = [UInt8](repeating: 0, count: 1024)
                while true {
                    let count = stream.read(&buffer, maxLength: buffer.count)
                    guard count >= 0 else { throw DeckError("Failed reading request body stream") }
                    if count == 0 { break }
                    body.append(contentsOf: buffer.prefix(count))
                }
            }
            let (status, headers, payload) = try Self.respond(request, body)
            let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers)!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: try JSONSerialization.data(withJSONObject: payload))
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}

private actor SessionRecorder {
    var updates: [TraktSession] = []
    func record(_ session: TraktSession) {
        updates.append(session)
    }
}

@main
struct TraktChecks {
    static func expect(_ ok: Bool, _ message: String) throws {
        if !ok { throw DeckError(message) }
    }

    static func fixtureSession() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [TraktFixture.self]
        return URLSession(configuration: config)
    }

    static func jsonObject(_ data: Data) -> [String: Any] {
        (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
    }

    static func main() async throws {
        // 1. Credential & session persistence
        let suiteName = "io.kodideck.trakt.checks.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let invalidCreds = TraktAppCredentials(clientID: "  ", clientSecret: "")
        try expect(!invalidCreds.isValid, "Reject blank client ID")
        PasswordStore.saveTraktCredentials(invalidCreds, defaults: defaults)
        try expect(PasswordStore.readTraktCredentials(defaults: defaults) == nil, "Do not save invalid Trakt credentials")

        let pkceCreds = TraktAppCredentials(clientID: " pkce-client-999 ", redirectURI: "")
        try expect(
            pkceCreds.isValid &&
            pkceCreds.usesPKCE &&
            pkceCreds.clientID == "pkce-client-999" &&
            pkceCreds.clientSecret.isEmpty &&
            pkceCreds.redirectURI == "http://127.0.0.1:43829/callback" &&
            pkceCreds.loopbackCallbackPort == 43829,
            "Support secretless PKCE credentials and default loopback callback"
        )
        PasswordStore.saveTraktCredentials(pkceCreds, defaults: defaults)
        try expect(PasswordStore.readTraktCredentials(defaults: defaults) == pkceCreds, "Persist PKCE Trakt credentials")

        let creds = TraktAppCredentials(clientID: " trakt-client-123 ", clientSecret: " trakt-secret-456 ", redirectURI: TraktAppCredentials.legacyDeviceRedirectURI)
        try expect(creds.isValid && !creds.usesPKCE && creds.clientID == "trakt-client-123" && creds.redirectURI == TraktAppCredentials.legacyDeviceRedirectURI, "Trim legacy credentials")
        PasswordStore.saveTraktCredentials(creds, defaults: defaults)
        try expect(PasswordStore.readTraktCredentials(defaults: defaults) == creds, "Persist legacy Trakt app credentials")

        let initialSession = TraktSession(
            accessToken: "tok-1",
            refreshToken: "ref-1",
            expiresAt: Date().addingTimeInterval(3600),
            username: "alice",
            userSlug: "alice",
            isVIP: true
        )
        PasswordStore.saveTraktSession(initialSession, defaults: defaults)
        try expect(PasswordStore.readTraktSession(defaults: defaults) == initialSession, "Persist Trakt session")
        PasswordStore.saveTraktSession(nil, defaults: defaults)
        try expect(PasswordStore.readTraktSession(defaults: defaults) == nil, "Clear Trakt session")

        let urlSession = fixtureSession()
        let pkceAuth = TraktAuthService(credentials: pkceCreds, session: urlSession)

        // 1b. PKCE challenge, callback parsing, loopback listener, token exchange, and secretless refresh/revoke
        let challenge = try pkceAuth.makePKCEChallenge()
        let expectedDigest = Data(SHA256.hash(data: Data(challenge.codeVerifier.utf8)))
        let expectedChallenge = expectedDigest.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        try expect((43...128).contains(challenge.codeVerifier.count), "PKCE code_verifier length within RFC 7636 bounds")
        try expect(challenge.codeChallenge == expectedChallenge, "PKCE S256 code_challenge matches SHA-256 of verifier")
        let authURLParts = URLComponents(url: challenge.authorizeURL, resolvingAgainstBaseURL: false)!
        try expect(authURLParts.host == "auth.trakt.tv" && authURLParts.path == "/oauth/authorize", "PKCE authorize URL host/path")
        try expect(authURLParts.queryItems?.contains(URLQueryItem(name: "code_challenge_method", value: "S256")) == true, "PKCE S256 query parameter")
        try expect(authURLParts.queryItems?.contains(URLQueryItem(name: "client_id", value: "pkce-client-999")) == true, "PKCE client_id query parameter")

        let extractedFromURL = try TraktAuthService.extractAuthorizationCode(
            from: "http://127.0.0.1:43829/callback?code=pkce-code-777&state=\(challenge.state)",
            expectedState: challenge.state
        )
        try expect(extractedFromURL == "pkce-code-777", "Extract code from full callback URL")
        try expect(try TraktAuthService.extractAuthorizationCode(from: "raw-code-888", expectedState: challenge.state) == "raw-code-888", "Accept raw authorization code")
        do {
            _ = try TraktAuthService.extractAuthorizationCode(from: "http://127.0.0.1:43829/callback?code=bad&state=wrong", expectedState: challenge.state)
            throw DeckError("Expected state mismatch error")
        } catch {}

        // Real loopback HTTP callback round-trip
        let loopbackURI = "http://127.0.0.1:43831/callback"
        let loopbackServer = try TraktLoopbackServer(redirectURI: loopbackURI, expectedState: challenge.state)
        try await loopbackServer.start()
        async let receivedLoopbackCode = loopbackServer.waitForCode()
        let directSession = URLSession(configuration: .ephemeral)
        let (callbackHTML, callbackResponse) = try await directSession.data(from: URL(string: "\(loopbackURI)?code=loop-code-555&state=\(challenge.state)")!)
        try expect((callbackResponse as? HTTPURLResponse)?.statusCode == 200, "Loopback callback returns 200 OK")
        try expect(String(data: callbackHTML, encoding: .utf8)?.contains("Kodi Deck connected to Trakt") == true, "Loopback callback confirmation HTML")
        try expect(try await receivedLoopbackCode == "loop-code-555", "Loopback listener extracted authorization code")

        TraktFixture.respond = { request, body in
            let url = request.url!
            let json = jsonObject(body)
            if url.path == "/oauth/token" && (json["grant_type"] as? String) == "authorization_code" {
                try expect(json["client_secret"] == nil, "Omit client_secret in PKCE token exchange")
                try expect(json["code_verifier"] as? String == challenge.codeVerifier, "Send code_verifier")
                try expect(json["code"] as? String == "loop-code-555", "Send authorization code")
                return (200, [:], [
                    "access_token": "pkce-acc-1",
                    "refresh_token": "pkce-ref-1",
                    "expires_in": 86400,
                    "created_at": Date().timeIntervalSince1970
                ])
            }
            if url.path == "/oauth/token" && (json["grant_type"] as? String) == "refresh_token" {
                try expect(json["client_secret"] == nil, "Omit client_secret in PKCE token refresh")
                try expect(json["refresh_token"] as? String == "pkce-ref-1", "Send PKCE refresh token")
                return (200, [:], [
                    "access_token": "pkce-acc-2",
                    "refresh_token": "pkce-ref-2",
                    "expires_in": 86400,
                    "created_at": Date().timeIntervalSince1970
                ])
            }
            if url.path == "/oauth/revoke" {
                try expect(json["client_secret"] == nil && json["token"] as? String == "pkce-acc-2", "Omit client_secret in PKCE token revoke")
                return (200, [:], [:])
            }
            throw DeckError("Unexpected PKCE auth path \(url.path)")
        }
        let pkceSession = try await pkceAuth.exchangeAuthorizationCode("loop-code-555", codeVerifier: challenge.codeVerifier)
        try expect(pkceSession.accessToken == "pkce-acc-1", "PKCE authorization code exchange succeeded")
        let pkceRefreshed = try await pkceAuth.refreshSession(using: pkceSession)
        try expect(pkceRefreshed.accessToken == "pkce-acc-2" && pkceRefreshed.refreshToken == "pkce-ref-2", "PKCE secretless token refresh succeeded")
        await pkceAuth.revoke(accessToken: pkceRefreshed.accessToken)

        let auth = TraktAuthService(credentials: creds, session: urlSession)

        // 2. Device code auth flow
        TraktFixture.respond = { request, body in
            try expect(request.url?.absoluteString == "https://auth.trakt.tv/oauth/device/code", "Use auth.trakt.tv for device code")
            try expect(request.value(forHTTPHeaderField: "trakt-api-key") == "trakt-client-123", "Send trakt-api-key header")
            try expect(request.value(forHTTPHeaderField: "trakt-api-version") == "2", "Send trakt-api-version header")
            try expect((request.value(forHTTPHeaderField: "User-Agent") ?? "").contains("KodiDeck/"), "Send descriptive User-Agent")
            let json = jsonObject(body)
            try expect(json["client_id"] as? String == "trakt-client-123", "Device code body client_id")
            return (200, [:], [
                "device_code": "dev-xyz",
                "user_code": "ABCD-1234",
                "verification_url": "https://trakt.tv/activate",
                "expires_in": 600,
                "interval": 5
            ])
        }
        let code = try await auth.startDeviceAuth()
        try expect(code.userCode == "ABCD-1234" && code.deviceCode == "dev-xyz" && code.interval == 5, "Parse device code response")

        var pollAttempts = 0
        TraktFixture.respond = { request, body in
            try expect(request.url?.absoluteString == "https://auth.trakt.tv/oauth/device/token", "Use auth.trakt.tv for device token")
            let json = jsonObject(body)
            try expect(json["code"] as? String == "dev-xyz", "Send device_code under 'code' key")
            try expect(json["client_secret"] as? String == "trakt-secret-456", "Send client_secret")
            pollAttempts += 1
            if pollAttempts == 1 { return (400, [:], ["error": "authorization_pending"]) }
            if pollAttempts == 2 { return (429, ["Retry-After": "9"], ["error": "slow_down"]) }
            return (200, [:], [
                "access_token": "acc-fresh",
                "refresh_token": "ref-fresh",
                "expires_in": 86400,
                "created_at": Date().timeIntervalSince1970
            ])
        }
        try expect(try await auth.pollDeviceToken(deviceCode: code.deviceCode) == .pending, "400 maps to pending")
        try expect(try await auth.pollDeviceToken(deviceCode: code.deviceCode) == .slowDown(9), "429 maps to slowDown")
        let authorized = try await auth.pollDeviceToken(deviceCode: code.deviceCode)
        guard case .authorized(let signedInSession) = authorized, signedInSession.accessToken == "acc-fresh" else {
            throw DeckError("Expected authorized token session")
        }

        // 3. Single-flight token refresh under concurrent API calls
        let recorder = SessionRecorder()
        let expiringSession = TraktSession(
            accessToken: "acc-expired",
            refreshToken: "ref-single-use",
            expiresAt: Date().addingTimeInterval(-60),
            username: "alice",
            userSlug: "alice"
        )
        let lock = NSLock()
        var refreshCount = 0
        TraktFixture.respond = { request, body in
            let url = request.url!
            if url.host == "auth.trakt.tv" && url.path == "/oauth/token" {
                let json = jsonObject(body)
                try expect(json["grant_type"] as? String == "refresh_token", "Refresh grant_type")
                try expect(json["refresh_token"] as? String == "ref-single-use", "Refresh token sent")
                try expect(json["redirect_uri"] as? String == TraktAppCredentials.legacyDeviceRedirectURI, "Redirect URI sent on refresh")
                lock.withLock { refreshCount += 1 }
                return (200, [:], [
                    "access_token": "acc-rotated",
                    "refresh_token": "ref-rotated",
                    "expires_in": 86400,
                    "created_at": Date().timeIntervalSince1970
                ])
            }
            try expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer acc-rotated", "API call uses refreshed bearer token")
            if url.path == "/users/settings" {
                return (200, [:], [
                    "user": ["username": "alice", "vip": true, "ids": ["slug": "alice"]]
                ])
            }
            if url.path == "/users/me/lists" {
                return (200, [:], [
                    [
                        "name": "Weekend Picks",
                        "description": "Sci-fi and thrillers",
                        "privacy": "private",
                        "share_link": "https://trakt.tv/users/alice/lists/weekend-picks",
                        "item_count": 2,
                        "ids": ["trakt": 777, "slug": "weekend-picks"]
                    ]
                ])
            }
            throw DeckError("Unexpected URL \(url.absoluteString)")
        }

        let client = TraktClient(credentials: creds, session: expiringSession, urlSession: urlSession) { updated in
            await recorder.record(updated)
        }
        async let userCall = client.fetchProfile()
        async let listsCall = client.fetchLists()
        let (user, lists) = try await (userCall, listsCall)
        try expect(lock.withLock { refreshCount == 1 }, "Single-flight refresh executes exactly once across concurrent calls")
        try expect(user.username == "alice" && user.isVIP, "Parsed user profile")
        try expect(lists.count == 1 && lists[0].id == "777" && lists[0].name == "Weekend Picks", "Parsed custom lists")
        let updates = await recorder.updates
        try expect(updates.last?.refreshToken == "ref-rotated" && updates.last?.isVIP == true, "Recorded rotated token and profile")

        // 4. Paginated mixed-media Watchlist and custom list items
        let show: [String: Any] = [
            "type": "show",
            "show": [
                "title": "Severance", "year": 2022, "first_aired": "2022-02-18T02:00:00.000Z",
                "ids": ["trakt": 17, "slug": "severance", "tmdb": 157336]
            ]
        ]
        TraktFixture.respond = { request, _ in
            let components = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)!
            let page = components.queryItems?.first(where: { $0.name == "page" })?.value ?? "1"
            if components.path == "/sync/watchlist" {
                if page == "1" {
                    return (200, ["X-Pagination-Page-Count": "2"], [
                        [
                            "listed_at": "2026-01-10T10:00:00.000Z",
                            "type": "movie",
                            "movie": [
                                "title": "Interstellar",
                                "year": 2014,
                                "tagline": "Mankind was born on Earth.",
                                "overview": "Explorers travel through a wormhole.",
                                "released": "2014-11-07",
                                "runtime": 169,
                                "rating": 8.6,
                                "votes": 10000,
                                "genres": ["science-fiction", "drama"],
                                "certification": "PG-13",
                                "ids": ["trakt": 17, "slug": "interstellar-2014", "imdb": "tt0816692", "tmdb": 157336]
                            ]
                        ],
                        show,
                        ["type": "episode", "episode": ["title": "Good News About Hell"], "show": show["show"]!]
                    ])
                } else {
                    return (200, ["X-Pagination-Page-Count": "2"], [
                        [
                            "listed_at": "2026-01-11T10:00:00.000Z",
                            "type": "movie",
                            "movie": [
                                "title": "Arrival",
                                "year": 2016,
                                "ids": ["trakt": 22, "slug": "arrival-2016", "imdb": "tt2543164", "tmdb": 329865]
                            ]
                        ]
                    ])
                }
            }
            if components.path == "/users/me/lists/777/items" {
                return (200, ["X-Pagination-Page-Count": "1"], [
                    [
                        "rank": 1,
                        "type": "movie",
                        "movie": [
                            "title": "Dune: Part Two",
                            "year": 2024,
                            "ids": ["trakt": 154817, "slug": "dune-part-two-2024", "imdb": "tt15239678", "tmdb": 693134]
                        ]
                    ],
                    show
                ])
            }
            throw DeckError("Unexpected path \(components.path)")
        }

        let watchlist = try await client.fetchWatchlist()
        try expect(watchlist.map(\.displayTitle) == ["Interstellar", "Severance", "Arrival"], "Paginated Watchlist preserves movie and show order and skips episodes")
        try expect(watchlist[0].displayRuntime == "2h 49m" && watchlist[0].displayGenres == ["Science Fiction", "Drama"] && watchlist[0].displayCertification == "PG-13", "Parsed Trakt extended metadata")
        try expect(watchlist[1].kind == .tvShow && watchlist[1].traktInfo?.releaseDate == "2022-02-18", "Parsed TV show and first air date")
        try expect(watchlist[0].id != watchlist[1].id && watchlist[1].traktWebURL?.path == "/shows/severance", "TV shows have separate IDs and link to their Trakt show page")

        let listItems = try await client.fetchListItems(listID: "777")
        try expect(listItems.map(\.kind) == [.movie, .tvShow] && listItems[0].traktID == 154817, "Fetched movies and TV shows in a custom list")

        // 5. Watchlist / list membership matching & add-on playback URLs
        let watchlistIndex = TraktMediaIndex(items: watchlist)
        let kodiInterstellar = Movie(title: "Interstellar", year: 2014, plot: "", sourcePath: "plugin://plugin.video.pov/?mode=play_media&tmdb_id=157336", tmdbID: 157336)
        let kodiDifferentID = Movie(title: "Arrival", year: 2016, plot: "", sourcePath: "plugin://plugin.video.pov/?mode=play_media&tmdb_id=999999", tmdbID: 999999)
        let kodiNoID = Movie(title: "Arrival", year: 2016, plot: "", sourcePath: "plugin://plugin.video.pov/?mode=play_media&title=Arrival")
        try expect(watchlistIndex.contains(kodiInterstellar), "Matches search movie by TMDb ID")
        try expect(!watchlistIndex.contains(kodiDifferentID), "Does not false-match different TMDb ID with same title")
        try expect(watchlistIndex.contains(kodiNoID), "Falls back to normalized title + year when IDs are absent")
        let kodiShow = Movie(title: "Severance", year: 2022, plot: "", sourcePath: "plugin://show", tmdbID: 157336, kind: .tvShow)
        let sameTitleMovie = Movie(title: "Severance", year: 2022, plot: "", sourcePath: "plugin://movie")
        let movieIndex = TraktMediaIndex(items: [watchlist[0]])
        try expect(watchlistIndex.contains(kodiShow) && !movieIndex.contains(kodiShow), "TV membership checks only matches other TV shows by ID")
        try expect(!watchlistIndex.contains(sameTitleMovie) && !TraktMediaIndex.matches(watchlist[0], kodiShow), "Identity and title fallback never match across media kinds")

        try expect(kodiInterstellar.playbackPath(for: .umbrella) == kodiInterstellar.sourcePath, "Preserve original Kodi plugin sourcePath")
        let traktUmbrellaPath = watchlist[0].playbackPath(for: .umbrella)
        try expect(traktUmbrellaPath.hasPrefix("plugin://plugin.video.umbrella/?") && traktUmbrellaPath.contains("action=play") && traktUmbrellaPath.contains("tmdb=157336") && traktUmbrellaPath.contains("select=0"), "Build Umbrella playback path for Trakt movie")
        let traktPOVPath = watchlist[0].playbackPath(for: .pov)
        try expect(traktPOVPath.hasPrefix("plugin://plugin.video.pov/?") && traktPOVPath.contains("mode=play_media") && traktPOVPath.contains("tmdb_id=157336") && traktPOVPath.contains("autoplay=false"), "Build POV playback path for Trakt movie")

        // 6. Mutations (add/remove watchlist, create list, add/remove list items, 420 limit error)
        TraktFixture.respond = { request, body in
            let path = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)!.path
            let json = jsonObject(body)
            switch (request.httpMethod, path) {
            case ("POST", "/sync/watchlist"):
                let movies = json["movies"] as? [[String: Any]] ?? []
                let ids = movies.first?["ids"] as? [String: Any] ?? [:]
                try expect((ids["tmdb"] as? Int) == 550, "Watchlist add payload sends TMDb ID")
                return (201, [:], ["added": ["movies": 1], "existing": ["movies": 0], "not_found": ["movies": []]])
            case ("POST", "/sync/watchlist/remove"):
                return (200, [:], ["deleted": ["movies": 1], "not_found": ["movies": []]])
            case ("POST", "/users/me/lists"):
                try expect(json["name"] as? String == "Date Night" && json["privacy"] as? String == "friends", "Create list payload")
                return (201, [:], [
                    "name": "Date Night",
                    "description": "Cozy picks",
                    "privacy": "friends",
                    "item_count": 0,
                    "ids": ["trakt": 888, "slug": "date-night"]
                ])
            case ("POST", "/users/me/lists/888/items"):
                return (201, [:], ["added": ["movies": 0], "existing": ["movies": 1], "not_found": ["movies": []]])
            case ("POST", "/users/me/lists/888/items/remove"):
                return (200, [:], ["deleted": ["movies": 1], "not_found": ["movies": []]])
            default:
                throw DeckError("Unexpected mutation \(request.httpMethod ?? "") \(path)")
            }
        }

        let fightClub = Movie(title: "Fight Club", year: 1999, plot: "", sourcePath: "plugin://plugin.video.pov/?mode=play_media&tmdb_id=550", tmdbID: 550)
        try expect(try await client.addToWatchlist(movie: fightClub) == .added, "Watchlist add outcome")
        try expect(try await client.removeFromWatchlist(movie: fightClub) == .removed, "Watchlist remove outcome")
        let createdList = try await client.createList(name: "Date Night", description: "Cozy picks", privacy: .friends)
        try expect(createdList.id == "888" && createdList.privacy == .friends, "Created list response")
        try expect(try await client.addToList(listID: createdList.id, movie: fightClub) == .alreadyPresent, "Detect already-existing list item")
        try expect(try await client.removeFromList(listID: createdList.id, movie: fightClub) == .removed, "List remove outcome")

        TraktFixture.respond = { request, body in
            let json = jsonObject(body)
            let shows = json["shows"] as? [[String: Any]] ?? []
            let ids = shows.first?["ids"] as? [String: Any] ?? [:]
            try expect(request.httpMethod == "POST" && json["movies"] == nil && ids["tmdb"] as? Int == 157336, "TV mutation uses the shows key and show IDs")
            switch request.url!.path {
            case "/sync/watchlist":
                return (201, [:], ["added": ["shows": 1], "existing": ["shows": 0]])
            case "/sync/watchlist/remove":
                return (200, [:], ["deleted": ["shows": 1], "not_found": ["shows": []]])
            case "/users/me/lists/888/items":
                return (201, [:], ["added": ["shows": 0], "existing": ["shows": 1]])
            case "/users/me/lists/888/items/remove":
                return (200, [:], ["deleted": ["shows": 0], "not_found": ["shows": shows]])
            default:
                throw DeckError("Unexpected TV show mutation")
            }
        }
        try expect(try await client.addToWatchlist(movie: kodiShow) == .added, "Add a TV show to the Watchlist")
        try expect(try await client.removeFromWatchlist(movie: kodiShow) == .removed, "Remove a TV show from the Watchlist")
        try expect(try await client.addToList(listID: createdList.id, movie: kodiShow) == .alreadyPresent, "Detect a TV show already on a custom list")
        try expect(try await client.removeFromList(listID: createdList.id, movie: kodiShow) == .notFound, "Detect a TV show missing from a custom list")

        TraktFixture.respond = { _, _ in (420, [:], ["error": "account_limit_exceeded"]) }
        do {
            _ = try await client.createList(name: "Overflow")
            throw DeckError("Expected DeckError on HTTP 420")
        } catch let error as DeckError {
            try expect(error.message.contains("limit"), "Helpful HTTP 420 limit message")
        }

        print("Passed Trakt storage, device auth, token refresh, pagination, matching, and list mutation checks")
    }
}

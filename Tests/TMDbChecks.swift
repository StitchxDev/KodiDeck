import Foundation

// Run with: swiftc KodiDeck/Addons.swift KodiDeck/KodiClient.swift KodiDeck/TMDbClient.swift Tests/TMDbChecks.swift -o /tmp/kodi-deck-tmdb-checks && /tmp/kodi-deck-tmdb-checks
private final class TMDbFixture: URLProtocol {
    static var respond: (URLRequest) throws -> (Int, [String: Any]) = { _ in
        throw DeckError("Unexpected TMDb request")
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        do {
            let (status, payload) = try Self.respond(request)
            let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: "HTTP/1.1", headerFields: nil)!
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

@main
struct TMDbChecks {
    static func expect(_ ok: Bool, _ message: String) throws {
        if !ok { throw DeckError(message) }
    }

    static func fixtureSession() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [TMDbFixture.self]
        return URLSession(configuration: config)
    }

    static func main() async throws {
        // 1. Credential detection
        try expect(TMDbCredential(rawValue: "   ") == nil, "Reject empty credential")
        try expect(TMDbCredential(rawValue: "bad key") == nil, "Reject whitespace credential")
        try expect(TMDbCredential(rawValue: "0123456789abcdef0123456789abcdef") == .apiKey("0123456789abcdef0123456789abcdef"), "Detect v3 API key")
        try expect(TMDbCredential(rawValue: "Bearer header.payload.sig") == .bearerToken("header.payload.sig"), "Strip Bearer prefix and detect JWT")

        // 2. Kodi image:// fallback unwrapping & JSON boolean vs integer safety
        let wrapped = "image://https%3A%2F%2Fimage.tmdb.org%2Ft%2Fp%2Fw500%2Fposter.jpg/"
        try expect(Addon.tmdbImageURL(from: wrapped)?.absoluteString == "https://image.tmdb.org/t/p/w500/poster.jpg", "Unwrap Kodi TMDb art URL")
        try expect(Addon.tmdbImageURL(from: "http://image.tmdb.org/t/p/w500/poster.jpg") == nil, "Require HTTPS for art URL")
        try expect(Addon.tmdbImageURL(from: "special://home/userdata/thumb.jpg") == nil, "Ignore non-TMDb art URL")
        try expect(TMDbClient.parseMovie(["id": true, "title": "Bool ID"]) == nil, "Reject JSON boolean ID")
        try expect(Addon.pov.movie(from: ["file": "plugin://plugin.video.pov/?mode=play_media", "title": "Bool TMDB", "uniqueid": ["tmdb": true]])?.tmdbID == nil, "Reject JSON boolean tmdbID")
        try expect(Addon.pov.movie(from: ["file": "plugin://plugin.video.pov/?mode=play_media", "title": "Int TMDB", "uniqueid": ["tmdb": 1]])?.tmdbID == 1, "Accept integer tmdbID = 1")

        let session = fixtureSession()

        // 3. Verification with API key vs Bearer token + 401 handling
        let apiClient = TMDbClient(credential: .apiKey("test-key-32chars"), language: "en-US", cache: TMDbCache(), session: session)
        TMDbFixture.respond = { request in
            let components = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)!
            try expect(components.path == "/3/authentication", "Auth path")
            try expect(components.queryItems?.contains(URLQueryItem(name: "api_key", value: "test-key-32chars")) == true, "API key query param")
            try expect(request.value(forHTTPHeaderField: "Authorization") == nil, "No Bearer header for API key")
            return (200, ["success": true])
        }
        try await apiClient.verify()

        let tokenClient = TMDbClient(credential: .bearerToken("jwt.token.value"), language: "fr-FR", cache: TMDbCache(), session: session)
        TMDbFixture.respond = { request in
            let components = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)!
            try expect(components.queryItems?.contains(where: { $0.name == "api_key" }) != true, "No api_key query param for Bearer token")
            try expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer jwt.token.value", "Bearer auth header")
            return (401, ["success": false, "status_message": "Invalid token"])
        }
        do {
            try await tokenClient.verify()
            throw DeckError("Expected TMDbAuthError on 401")
        } catch is TMDbAuthError {}

        // 4. Direct movie lookup + parsing + language fallback + caching
        var requests = [String]()
        TMDbFixture.respond = { request in
            let components = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)!
            let lang = components.queryItems?.first(where: { $0.name == "language" })?.value ?? ""
            requests.append("\(components.path)?language=\(lang)")
            try expect(components.path == "/3/movie/550", "Direct movie details path")
            if lang == "fr-FR" {
                return (200, [
                    "id": 550,
                    "title": "Fight Club",
                    "original_title": "Fight Club",
                    "overview": "",
                    "tagline": "Chaos",
                    "release_date": "1999-10-15",
                    "runtime": 139,
                    "vote_average": 8.43,
                    "vote_count": 28000,
                    "genres": [["id": 18, "name": "Drama"], ["id": 53, "name": "Thriller"]],
                    "poster_path": "/pB8BM7pdSp6B6Ih7QZ4DrQ3PmJK.jpg",
                    "backdrop_path": "/hZkgoQYus5vegHoetLkCJzb17zJ.jpg",
                    "imdb_id": "tt0137523",
                    "credits": [
                        "cast": [
                            ["name": "Edward Norton", "order": 1],
                            ["name": "Brad Pitt", "order": 0],
                            ["name": "Helena Bonham Carter", "order": 2]
                        ],
                        "crew": [
                            ["name": "David Fincher", "job": "Director"]
                        ]
                    ],
                    "release_dates": [
                        "results": [
                            [
                                "iso_3166_1": "US",
                                "release_dates": [
                                    ["certification": "R", "type": 3],
                                    ["certification": "18", "type": 5]
                                ]
                            ]
                        ]
                    ]
                ])
            } else {
                return (200, [
                    "id": 550,
                    "title": "Fight Club",
                    "overview": "An insomniac office worker forms an underground fight club.",
                    "release_date": "1999-10-15",
                    "runtime": 139,
                    "vote_average": 8.43,
                    "vote_count": 28000
                ])
            }
        }

        let fightClubInput = Movie(title: "Fight Club", year: 1999, plot: "", sourcePath: "plugin://plugin.video.pov/?tmdb_id=550", tmdbID: 550)
        guard let fightClub = try await tokenClient.movie(for: fightClubInput) else {
            throw DeckError("Expected direct TMDb movie result")
        }
        try expect(requests == ["/3/movie/550?language=fr-FR", "/3/movie/550?language=en-US"], "Language fallback to en-US")
        try expect(fightClub.overview == "An insomniac office worker forms an underground fight club.", "English overview fallback")
        try expect(fightClub.formattedRuntime == "2h 19m", "Formatted runtime")
        try expect(fightClub.formattedRating == "8.4", "Formatted rating")
        try expect(fightClub.certification == "R", "Theatrical certification")
        try expect(fightClub.director == "David Fincher", "Director extraction")
        try expect(fightClub.cast == ["Brad Pitt", "Edward Norton", "Helena Bonham Carter"], "Ordered cast extraction")
        try expect(fightClub.posterThumbnailURL?.absoluteString == "https://image.tmdb.org/t/p/w342/pB8BM7pdSp6B6Ih7QZ4DrQ3PmJK.jpg", "Poster URL")
        try expect(fightClub.backdropURL?.absoluteString == "https://image.tmdb.org/t/p/w780/hZkgoQYus5vegHoetLkCJzb17zJ.jpg", "Backdrop URL")

        requests.removeAll()
        let cachedHit = try await tokenClient.movie(for: fightClubInput)
        try expect(cachedHit == fightClub && requests.isEmpty, "Cache hit makes zero requests")

        // 5. Fallback: stale tmdbID (404) -> IMDb /find lookup -> /movie/{id}
        TMDbFixture.respond = { request in
            let path = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)!.path
            switch path {
            case "/3/movie/999999":
                return (404, ["status_message": "Not found"])
            case "/3/find/tt1160419":
                return (200, ["movie_results": [["id": 438631, "title": "Dune"]]])
            case "/3/movie/438631":
                return (200, [
                    "id": 438631,
                    "title": "Dune",
                    "overview": "Paul Atreides travels to Arrakis.",
                    "release_date": "2021-09-15",
                    "runtime": 155,
                    "vote_average": 7.8,
                    "vote_count": 11000,
                    "poster_path": "/d5NXSklXo0qyIYkgV94XAgMIckC.jpg",
                    "imdb_id": "tt1160419"
                ])
            default:
                throw DeckError("Unexpected path \(path)")
            }
        }
        let duneByIMDb = Movie(title: "Dune", year: 2021, plot: "", sourcePath: "plugin://plugin.video.umbrella/?imdb=tt1160419", tmdbID: 999999, imdbID: "tt1160419")
        let dune = try await apiClient.movie(for: duneByIMDb)
        try expect(dune?.id == 438631 && dune?.year == 2021, "IMDb fallback after 404")

        // 6. Fallback: title + year search (retries without year, strips (YYYY), picks best candidate)
        var searchPaths = [String]()
        TMDbFixture.respond = { request in
            let components = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)!
            searchPaths.append(components.path)
            if components.path == "/3/search/movie" {
                let query = components.queryItems?.first(where: { $0.name == "query" })?.value
                let year = components.queryItems?.first(where: { $0.name == "year" })?.value
                try expect(query == "The Matrix", "Stripped year from search title")
                if year == "1998" {
                    return (200, ["results": []])
                }
                return (200, ["results": [
                    ["id": 604, "title": "The Matrix Reloaded", "release_date": "2003-05-15", "popularity": 45.0, "vote_count": 9000],
                    ["id": 603, "title": "The Matrix", "release_date": "1999-03-31", "popularity": 72.0, "vote_count": 24000]
                ]])
            } else if components.path == "/3/movie/603" {
                return (200, [
                    "id": 603,
                    "title": "The Matrix",
                    "overview": "A computer hacker learns about the true nature of reality.",
                    "release_date": "1999-03-31",
                    "runtime": 136,
                    "vote_average": 8.2,
                    "vote_count": 24000,
                    "poster_path": "/f89U3ADr1oiB1s9GkdPOEpXUk5H.jpg"
                ])
            }
            throw DeckError("Unexpected path \(components.path)")
        }
        let matrixInput = Movie(title: "The Matrix (1998)", year: nil, plot: "", sourcePath: "plugin://plugin.video.pov/?mode=play_media&title=The+Matrix")
        let matrix = try await apiClient.movie(for: matrixInput)
        try expect(matrix?.id == 603 && searchPaths == ["/3/search/movie", "/3/search/movie", "/3/movie/603"], "Title search fallback and year retry")

        // A movie and a TV show can have the same TMDb ID.
        let showDetails: [String: Any] = [
            "id": 550, "name": "Example Series", "original_name": "Original Series",
            "first_air_date": "2020-03-01", "overview": "A series synopsis", "episode_run_time": [45],
            "content_ratings": ["results": [["iso_3166_1": "US", "rating": "TV-14"]]],
            "external_ids": ["imdb_id": "tt7654321"], "poster_path": "/show.jpg"
        ]
        searchPaths.removeAll()
        TMDbFixture.respond = { request in
            let components = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)!
            let query = components.queryItems ?? []
            searchPaths.append(components.path)
            switch components.path {
            case "/3/tv/550":
                try expect(query.contains(URLQueryItem(name: "append_to_response", value: "credits,content_ratings,external_ids")), "TV detail fields")
                return (200, showDetails)
            case "/3/find/tt9999999":
                return (200, ["movie_results": [["id": 603]], "tv_results": []])
            case "/3/search/tv":
                try expect(query.contains(URLQueryItem(name: "query", value: "Original Series")), "Search by series name")
                try expect(query.contains(URLQueryItem(name: "first_air_date_year", value: "2020")), "Year of first airing")
                return (200, ["results": [
                    ["id": 9, "name": "Another Series", "first_air_date": "2020-04-01"],
                    ["id": 550, "name": "Example Series", "original_name": "Original Series", "first_air_date": "2020-03-01"]
                ]])
            default:
                throw DeckError("Unexpected TV lookup path \(components.path)")
            }
        }
        let directShow = Movie(title: "Example Series", year: 2020, plot: "", sourcePath: "show/550", tmdbID: 550, kind: .tvShow)
        let show = try await tokenClient.movie(for: directShow)
        try expect(show?.title == "Example Series" && show?.year == 2020, "Use TV details with an overlapping movie ID")
        try expect(show?.formattedRuntime == "45m" && show?.certification == "TV-14", "TV runtime and content rating")
        try expect(show?.imdbID == "tt7654321" && show?.webURL?.path == "/tv/550", "TV detail links")
        try expect(show?.posterThumbnailURL?.path == "/t/p/w342/show.jpg", "TV poster URL")
        try expect(try await tokenClient.movie(for: fightClubInput) == fightClub, "TV lookup leaves cached movie intact")
        try expect(try await tokenClient.movie(for: directShow) == show && searchPaths == ["/3/tv/550"], "Separate cached TV result")

        let showByTitle = Movie(title: "Original Series (2020)", year: nil, plot: "", sourcePath: "show/fallback", imdbID: "tt9999999", kind: .tvShow)
        try expect(try await apiClient.movie(for: showByTitle)?.id == 550, "TV search fallback after movie-only IMDb result")
        try expect(searchPaths == ["/3/tv/550", "/3/find/tt9999999", "/3/search/tv", "/3/tv/550"], "TV lookup endpoint sequence")

        print("Passed TMDb credential, parsing, caching, fallback lookup, and artwork URL checks")
    }
}

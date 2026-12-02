import Foundation

enum TMDbCredential: Equatable, Sendable {
    case apiKey(String)
    case bearerToken(String)

    init?(rawValue: String) {
        var trimmed = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.lowercased().hasPrefix("bearer ") {
            trimmed = String(trimmed.dropFirst(7)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard !trimmed.isEmpty, !trimmed.contains(where: { $0.isWhitespace }) else { return nil }
        // TMDb v3 API keys are short alphanumeric strings; Read Access Tokens are JWTs containing dots.
        if trimmed.contains(".") || trimmed.count > 64 {
            self = .bearerToken(trimmed)
        } else {
            self = .apiKey(trimmed)
        }
    }

    var rawValue: String {
        switch self {
        case .apiKey(let value), .bearerToken(let value): value
        }
    }
}

struct TMDbMovie: Hashable, Sendable {
    let id: Int
    let title: String
    let originalTitle: String?
    let overview: String
    let tagline: String
    let releaseDate: String
    let year: Int?
    let runtimeMinutes: Int?
    let voteAverage: Double?
    let voteCount: Int
    let genres: [String]
    let certification: String?
    let director: String?
    let cast: [String]
    let posterPath: String?
    let backdropPath: String?
    let imdbID: String?

    var posterThumbnailURL: URL? { Self.imageURL(posterPath, size: "w342") }
    var posterLargeURL: URL? { Self.imageURL(posterPath, size: "w500") }
    var backdropURL: URL? { Self.imageURL(backdropPath, size: "w780") }
    var webURL: URL? { URL(string: "https://www.themoviedb.org/movie/\(id)") }
    var imdbURL: URL? {
        guard let imdbID, imdbID.hasPrefix("tt") else { return nil }
        return URL(string: "https://www.imdb.com/title/\(imdbID)/")
    }

    var formattedRuntime: String? {
        guard let runtimeMinutes, runtimeMinutes > 0 else { return nil }
        let hours = runtimeMinutes / 60
        let minutes = runtimeMinutes % 60
        if hours > 0 && minutes > 0 { return "\(hours)h \(minutes)m" }
        if hours > 0 { return "\(hours)h" }
        return "\(minutes)m"
    }

    var formattedRating: String? {
        guard voteCount > 0, let voteAverage, voteAverage > 0 else { return nil }
        return String(format: "%.1f", voteAverage)
    }

    var formattedReleaseDate: String? {
        guard !releaseDate.isEmpty else { return nil }
        if let date = Self.inputDateFormatter.date(from: releaseDate) {
            return Self.displayDateFormatter.string(from: date)
        }
        return releaseDate
    }

    private static let inputDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    private static let displayDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        return formatter
    }()

    private static func imageURL(_ path: String?, size: String) -> URL? {
        guard let raw = path?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else { return nil }
        let normalized = raw.hasPrefix("/") ? raw : "/" + raw
        return URL(string: "https://image.tmdb.org/t/p/\(size)\(normalized)")
    }
}

struct TMDbAuthError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

actor TMDbCache {
    static let shared = TMDbCache()

    private var byTMDbID: [Int: TMDbMovie] = [:]
    private var byIMDbID: [String: TMDbMovie] = [:]
    private var byTitleYear: [String: TMDbMovie] = [:]

    func movie(tmdbID: Int?, imdbID: String?, title: String, year: Int?) -> TMDbMovie? {
        if let tmdbID, let hit = byTMDbID[tmdbID] { return hit }
        if let imdbID, !imdbID.isEmpty, let hit = byIMDbID[imdbID] { return hit }
        return byTitleYear[Self.searchKey(title: title, year: year)]
    }

    func store(_ movie: TMDbMovie, requestedTitle: String? = nil, requestedYear: Int? = nil) {
        byTMDbID[movie.id] = movie
        if let imdbID = movie.imdbID, !imdbID.isEmpty {
            byIMDbID[imdbID] = movie
        }
        if let requestedTitle {
            byTitleYear[Self.searchKey(title: requestedTitle, year: requestedYear)] = movie
        }
        byTitleYear[Self.searchKey(title: movie.title, year: movie.year)] = movie
    }

    private static func searchKey(title: String, year: Int?) -> String {
        let normalized = title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return "\(normalized)|\(year.map(String.init) ?? "")"
    }
}

struct TMDbClient: Sendable {
    private static let baseURL = URL(string: "https://api.themoviedb.org/3")!
    private static let transport: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 15
        config.httpShouldSetCookies = false
        return URLSession(configuration: config)
    }()

    let credential: TMDbCredential
    let language: String
    let cache: TMDbCache
    private let session: URLSession

    init(
        credential: TMDbCredential,
        language: String = Self.preferredLanguage(),
        cache: TMDbCache = .shared,
        session: URLSession? = nil
    ) {
        self.credential = credential
        self.language = language
        self.cache = cache
        self.session = session ?? Self.transport
    }

    static func preferredLanguage() -> String {
        guard let raw = Locale.preferredLanguages.first, !raw.isEmpty else { return "en-US" }
        let parts = raw.split(separator: "-")
        if parts.count >= 2 { return "\(parts[0])-\(parts[1])" }
        if raw == "en" { return "en-US" }
        return raw
    }

    func verify() async throws {
        guard let object = try await get("/authentication") else {
            throw DeckError("TMDb returned an unexpected verification response.")
        }
        if let success = object["success"] as? Bool, !success {
            let reason = object["status_message"] as? String ?? "TMDb rejected this API key or Read Access Token."
            throw TMDbAuthError(message: reason)
        }
    }

    func movie(for item: Movie) async throws -> TMDbMovie? {
        if let cached = await cache.movie(tmdbID: item.tmdbID, imdbID: item.imdbID, title: item.title, year: item.year) {
            return cached
        }

        if let tmdbID = item.tmdbID, let direct = try await fetchDetails(id: tmdbID) {
            await cache.store(direct, requestedTitle: item.title, requestedYear: item.year)
            return direct
        }

        if let imdbID = item.imdbID, imdbID.hasPrefix("tt"), let foundID = try await findMovieID(imdbID: imdbID),
           let fromIMDb = try await fetchDetails(id: foundID) {
            await cache.store(fromIMDb, requestedTitle: item.title, requestedYear: item.year)
            return fromIMDb
        }

        let (cleanedTitle, inferredYear) = Self.strippedTitleAndYear(from: item.title)
        let targetYear = (item.year ?? 0) > 1880 ? item.year : inferredYear
        if let matchedID = try await searchMovieID(title: cleanedTitle, year: targetYear),
           let fromSearch = try await fetchDetails(id: matchedID) {
            await cache.store(fromSearch, requestedTitle: item.title, requestedYear: item.year)
            return fromSearch
        }

        return nil
    }

    private func fetchDetails(id: Int) async throws -> TMDbMovie? {
        guard let json = try await get(
            "/movie/\(id)",
            query: ["language": language, "append_to_response": "credits,release_dates"],
            allowNotFound: true
        ) else { return nil }

        var parsed = Self.parseMovie(json)
        if let movie = parsed, movie.overview.isEmpty, language != "en-US" {
            if let fallback = try await get(
                "/movie/\(id)",
                query: ["language": "en-US", "append_to_response": "credits,release_dates"],
                allowNotFound: true
            ), let english = Self.parseMovie(fallback) {
                parsed = TMDbMovie(
                    id: movie.id,
                    title: movie.title.isEmpty ? english.title : movie.title,
                    originalTitle: movie.originalTitle ?? english.originalTitle,
                    overview: english.overview,
                    tagline: movie.tagline.isEmpty ? english.tagline : movie.tagline,
                    releaseDate: movie.releaseDate.isEmpty ? english.releaseDate : movie.releaseDate,
                    year: movie.year ?? english.year,
                    runtimeMinutes: movie.runtimeMinutes ?? english.runtimeMinutes,
                    voteAverage: movie.voteAverage ?? english.voteAverage,
                    voteCount: max(movie.voteCount, english.voteCount),
                    genres: movie.genres.isEmpty ? english.genres : movie.genres,
                    certification: movie.certification ?? english.certification,
                    director: movie.director ?? english.director,
                    cast: movie.cast.isEmpty ? english.cast : movie.cast,
                    posterPath: movie.posterPath ?? english.posterPath,
                    backdropPath: movie.backdropPath ?? english.backdropPath,
                    imdbID: movie.imdbID ?? english.imdbID
                )
            }
        }
        return parsed
    }

    private func findMovieID(imdbID: String) async throws -> Int? {
        let encoded = imdbID.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? imdbID
        guard let json = try await get(
            "/find/\(encoded)",
            query: ["external_source": "imdb_id", "language": language],
            allowNotFound: true
        ) else { return nil }
        let results = json["movie_results"] as? [[String: Any]] ?? []
        return Self.intValue(results.first?["id"])
    }

    private func searchMovieID(title: String, year: Int?) async throws -> Int? {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        var query = ["query": trimmed, "include_adult": "false", "language": language]
        if let year, year > 1880 { query["year"] = String(year) }
        var candidates = (try await get("/search/movie", query: query)?["results"] as? [[String: Any]]) ?? []

        if candidates.isEmpty, year != nil {
            query.removeValue(forKey: "year")
            candidates = (try await get("/search/movie", query: query)?["results"] as? [[String: Any]]) ?? []
        }

        return Self.bestMatchID(in: candidates, title: trimmed, year: year)
    }

    private func get(
        _ path: String,
        query: [String: String] = [:],
        allowNotFound: Bool = false,
        retryOnRateLimit: Bool = true
    ) async throws -> [String: Any]? {
        var components = URLComponents(url: Self.baseURL.appendingPathComponent(String(path.drop(while: { $0 == "/" }))), resolvingAgainstBaseURL: false)!
        var items = query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        if case .apiKey(let key) = credential {
            items.append(URLQueryItem(name: "api_key", value: key))
        }
        if !items.isEmpty { components.queryItems = items }

        var request = URLRequest(url: components.url!)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if case .bearerToken(let token) = credential {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }

        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0

        if status == 401 || status == 403 {
            throw TMDbAuthError(message: "TMDb rejected the saved API key or Read Access Token. Update it in TMDb settings.")
        }
        if status == 404 && allowNotFound { return nil }
        if status == 429 && retryOnRateLimit {
            let retryAfter = (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Retry-After").flatMap(Double.init) ?? 0.8
            let delay = min(max(retryAfter, 0.3), 2.5)
            try await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            return try await get(path, query: query, allowNotFound: allowNotFound, retryOnRateLimit: false)
        }
        guard (200..<300).contains(status) else {
            throw DeckError("TMDb returned HTTP \(status).")
        }
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw DeckError("TMDb returned an unreadable response.")
        }
        return object
    }

    static func parseMovie(_ json: [String: Any]) -> TMDbMovie? {
        guard let id = intValue(json["id"]), id > 0 else { return nil }
        let title = (json["title"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return nil }

        let rawOriginal = (json["original_title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let originalTitle = (rawOriginal?.isEmpty == false && rawOriginal != title) ? rawOriginal : nil
        let overview = (json["overview"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let tagline = (json["tagline"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let releaseDate = (json["release_date"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let year = releaseDate.count >= 4 ? Int(releaseDate.prefix(4)).flatMap { $0 > 1880 ? $0 : nil } : nil
        let runtime = intValue(json["runtime"]).flatMap { $0 > 0 ? $0 : nil }
        let voteAverage = doubleValue(json["vote_average"])
        let voteCount = intValue(json["vote_count"]) ?? 0
        let genres = (json["genres"] as? [[String: Any]] ?? [])
            .compactMap { ($0["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        let credits = json["credits"] as? [String: Any] ?? [:]
        let crew = credits["crew"] as? [[String: Any]] ?? []
        var directors = [String]()
        for member in crew where (member["job"] as? String) == "Director" {
            if let name = (member["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
               !name.isEmpty, !directors.contains(name) {
                directors.append(name)
            }
        }
        let director = directors.isEmpty ? nil : directors.joined(separator: ", ")

        let castMembers = (credits["cast"] as? [[String: Any]] ?? [])
            .sorted {
                (intValue($0["order"]) ?? Int.max) < (intValue($1["order"]) ?? Int.max)
            }
            .compactMap { ($0["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let topCast = Array(castMembers.prefix(5))

        let releaseDates = json["release_dates"] as? [String: Any] ?? [:]
        let certification = extractCertification(from: releaseDates["results"] as? [[String: Any]] ?? [])

        let posterPath = (json["poster_path"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let backdropPath = (json["backdrop_path"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let rawIMDb = (json["imdb_id"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let imdbID = (rawIMDb?.isEmpty == false) ? rawIMDb : nil

        return TMDbMovie(
            id: id,
            title: title,
            originalTitle: originalTitle,
            overview: overview,
            tagline: tagline,
            releaseDate: releaseDate,
            year: year,
            runtimeMinutes: runtime,
            voteAverage: voteAverage,
            voteCount: voteCount,
            genres: genres,
            certification: certification,
            director: director,
            cast: topCast,
            posterPath: posterPath?.isEmpty == true ? nil : posterPath,
            backdropPath: backdropPath?.isEmpty == true ? nil : backdropPath,
            imdbID: imdbID
        )
    }

    private static func extractCertification(from countries: [[String: Any]]) -> String? {
        var preferredCodes = [String]()
        if let local = Locale.current.region?.identifier, !local.isEmpty {
            preferredCodes.append(local.uppercased())
        }
        if !preferredCodes.contains("US") { preferredCodes.append("US") }

        let pickCert = { (entries: [[String: Any]]) -> String? in
            // Prefer theatrical (3), then digital/limited/physical/premiere, then any non-empty cert.
            let priority = [3, 2, 4, 5, 6, 1]
            let sorted = entries.sorted { lhs, rhs in
                let lt = intValue(lhs["type"]) ?? 99
                let rt = intValue(rhs["type"]) ?? 99
                let li = priority.firstIndex(of: lt) ?? Int.max
                let ri = priority.firstIndex(of: rt) ?? Int.max
                return li < ri
            }
            return sorted
                .compactMap { ($0["certification"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) }
                .first { !$0.isEmpty }
        }

        for code in preferredCodes {
            if let country = countries.first(where: { ($0["iso_3166_1"] as? String)?.uppercased() == code }),
               let cert = pickCert(country["release_dates"] as? [[String: Any]] ?? []) {
                return cert
            }
        }
        for country in countries {
            if let cert = pickCert(country["release_dates"] as? [[String: Any]] ?? []) {
                return cert
            }
        }
        return nil
    }

    static func strippedTitleAndYear(from rawTitle: String) -> (String, Int?) {
        let trimmed = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasSuffix(")"), let open = trimmed.lastIndex(of: "("), open > trimmed.startIndex else {
            return (trimmed, nil)
        }
        let inside = trimmed[trimmed.index(after: open)..<trimmed.index(before: trimmed.endIndex)]
        if inside.count == 4, let year = Int(inside), (1880...2100).contains(year) {
            let base = trimmed[..<open].trimmingCharacters(in: .whitespacesAndNewlines)
            if !base.isEmpty { return (base, year) }
        }
        return (trimmed, nil)
    }

    private static func bestMatchID(in candidates: [[String: Any]], title: String, year: Int?) -> Int? {
        let target = normalizeTitle(title)
        var best: (id: Int, score: Double)?

        for candidate in candidates {
            guard let id = intValue(candidate["id"]), id > 0 else { continue }
            let candTitle = normalizeTitle(candidate["title"] as? String ?? "")
            let candOriginal = normalizeTitle(candidate["original_title"] as? String ?? "")
            let release = candidate["release_date"] as? String ?? ""
            let candYear = release.count >= 4 ? Int(release.prefix(4)) : nil
            let popularity = doubleValue(candidate["popularity"]) ?? 0
            let votes = intValue(candidate["vote_count"]) ?? 0

            var score = min(popularity, 100) * 0.2 + (votes > 50 ? 10 : 0)
            if candTitle == target || candOriginal == target {
                score += 100
            } else if candTitle.contains(target) || target.contains(candTitle) {
                score += 20
            }
            if let year, let candYear {
                let diff = abs(year - candYear)
                if diff == 0 { score += 80 }
                else if diff == 1 { score += 35 }
                else { score -= 40 }
            }
            if best == nil || score > best!.score {
                best = (id, score)
            }
        }
        return best?.id
    }

    private static func normalizeTitle(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: .current)
            .lowercased()
    }

    private static func intValue(_ value: Any?) -> Int? {
        guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() else { return nil }
        return number.intValue
    }

    private static func doubleValue(_ value: Any?) -> Double? {
        guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() else { return nil }
        return number.doubleValue
    }
}

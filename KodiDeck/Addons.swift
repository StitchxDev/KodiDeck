import Foundation

enum MediaKind: String, CaseIterable, Identifiable, Sendable {
    case movie, tvShow

    var id: Self { self }
    var title: String { self == .movie ? "Movies" : "TV Shows" }
    var singular: String { self == .movie ? "movie" : "TV show" }
    var tmdbPath: String { self == .movie ? "movie" : "tv" }
}

enum MediaFormatting {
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

    static func runtime(_ minutes: Int?) -> String? {
        guard let minutes, minutes > 0 else { return nil }
        let hours = minutes / 60
        let remaining = minutes % 60
        if hours > 0 && remaining > 0 { return "\(hours)h \(remaining)m" }
        if hours > 0 { return "\(hours)h" }
        return "\(remaining)m"
    }

    static func rating(_ average: Double?, votes: Int) -> String? {
        guard votes > 0, let average, average > 0 else { return nil }
        return String(format: "%.1f", average)
    }

    static func releaseDate(_ raw: String) -> String? {
        guard !raw.isEmpty else { return nil }
        if let date = inputDateFormatter.date(from: raw) {
            return displayDateFormatter.string(from: date)
        }
        return raw
    }
}

struct TraktMovieInfo: Hashable, Sendable {
    let tagline: String
    let releaseDate: String
    let runtimeMinutes: Int?
    let rating: Double?
    let voteCount: Int
    let genres: [String]
    let certification: String?
    let listedAt: String?

    var formattedRuntime: String? { MediaFormatting.runtime(runtimeMinutes) }
    var formattedRating: String? { MediaFormatting.rating(rating, votes: voteCount) }
    var formattedReleaseDate: String? { MediaFormatting.releaseDate(releaseDate) }
}

struct Movie: Identifiable, Hashable {
    var id: String { sourcePath }
    let kind: MediaKind
    let title: String
    let year: Int?
    let plot: String
    let sourcePath: String
    let tmdbID: Int?
    let imdbID: String?
    let traktID: Int?
    let traktSlug: String?
    let fallbackPosterURL: URL?
    let fallbackBackdropURL: URL?
    var traktInfo: TraktMovieInfo?
    var tmdb: TMDbMovie?

    init(
        title: String,
        year: Int?,
        plot: String,
        sourcePath: String,
        tmdbID: Int? = nil,
        imdbID: String? = nil,
        traktID: Int? = nil,
        traktSlug: String? = nil,
        fallbackPosterURL: URL? = nil,
        fallbackBackdropURL: URL? = nil,
        traktInfo: TraktMovieInfo? = nil,
        tmdb: TMDbMovie? = nil,
        kind: MediaKind = .movie
    ) {
        self.kind = kind
        self.title = title
        self.year = year
        self.plot = plot
        self.sourcePath = sourcePath
        self.tmdbID = tmdbID
        self.imdbID = imdbID
        self.traktID = traktID
        self.traktSlug = traktSlug
        self.fallbackPosterURL = fallbackPosterURL
        self.fallbackBackdropURL = fallbackBackdropURL
        self.traktInfo = traktInfo
        self.tmdb = tmdb
    }

    var displayTitle: String {
        if let tmdbTitle = tmdb?.title, !tmdbTitle.isEmpty { return tmdbTitle }
        return title
    }

    var displayYear: Int? {
        if let tmdbYear = tmdb?.year, tmdbYear > 1880 { return tmdbYear }
        if let year, year > 0 { return year }
        return nil
    }

    var displayPlot: String {
        if let overview = tmdb?.overview, !overview.isEmpty { return overview }
        return plot
    }

    var posterThumbnailURL: URL? { tmdb?.posterThumbnailURL ?? fallbackPosterURL }
    var posterLargeURL: URL? { tmdb?.posterLargeURL ?? fallbackPosterURL }
    var backdropURL: URL? { tmdb?.backdropURL ?? fallbackBackdropURL }
    var effectiveTMDbID: Int? { tmdb?.id ?? tmdbID }
    var effectiveIMDbID: String? {
        let candidate = tmdb?.imdbID ?? imdbID
        guard let candidate, candidate.hasPrefix("tt") else { return nil }
        return candidate
    }

    var displayRating: String? { tmdb?.formattedRating ?? traktInfo?.formattedRating }
    var displayVoteCount: Int {
        if let tmdb, tmdb.voteCount > 0 { return tmdb.voteCount }
        return traktInfo?.voteCount ?? 0
    }
    var displayCertification: String? { tmdb?.certification ?? traktInfo?.certification }
    var displayRuntime: String? { tmdb?.formattedRuntime ?? traktInfo?.formattedRuntime }
    var displayGenres: [String] {
        if let genres = tmdb?.genres, !genres.isEmpty { return genres }
        return traktInfo?.genres ?? []
    }
    var displayReleaseDate: String? { tmdb?.formattedReleaseDate ?? traktInfo?.formattedReleaseDate }
    var displayTagline: String? {
        if let tagline = tmdb?.tagline, !tagline.isEmpty { return tagline }
        if let tagline = traktInfo?.tagline, !tagline.isEmpty { return tagline }
        return nil
    }
    var traktWebURL: URL? {
        if let traktSlug, !traktSlug.isEmpty,
           let encoded = traktSlug.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) {
            return URL(string: "https://trakt.tv/\(kind == .movie ? "movies" : "shows")/\(encoded)")
        }
        if let imdb = effectiveIMDbID,
           let encoded = imdb.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) {
            return URL(string: "https://trakt.tv/search/imdb/\(encoded)")
        }
        if let tmdbID = effectiveTMDbID {
            return URL(string: "https://trakt.tv/search/tmdb/\(tmdbID)?id_type=\(kind == .movie ? "movie" : "show")")
        }
        return nil
    }

    func playbackPath(for addon: Addon) -> String {
        if sourcePath.hasPrefix("plugin://") { return sourcePath }
        return addon.playbackPath(title: displayTitle, year: displayYear, tmdbID: effectiveTMDbID, imdbID: effectiveIMDbID)
    }
}

enum Addon: String, CaseIterable, Identifiable {
    case pov = "POV", umbrella = "Umbrella", redLight = "Red Light", fenLight = "Fen Light"
    var id: String { "plugin.video." + rawValue.lowercased().replacingOccurrences(of: " ", with: "") }

    private func path(_ pairs: [(String, String)]) -> String {
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")
        let query = pairs.map { key, value in
            (key.addingPercentEncoding(withAllowedCharacters: allowed) ?? "") + "=" +
                (value.addingPercentEncoding(withAllowedCharacters: allowed) ?? "")
        }.joined(separator: "&")
        return "plugin://\(id)/?\(query)"
    }

    func searchPath(_ query: String, kind: MediaKind = .movie) -> String {
        if self == .umbrella {
            return path([("action", kind == .movie ? "movieSearchterm" : "tvSearchterm"), ("name", query)])
        }
        if kind == .tvShow {
            return path([("mode", "build_tvshow_list"), ("action", "tmdb_tv_search"), ("query", query)])
        }
        return path([("mode", "build_movie_list"), ("action", "tmdb_movies_search"), ("query", query)])
    }

    func playbackPath(title: String, year: Int?, tmdbID: Int?, imdbID: String?) -> String {
        buildPlaybackPath(
            baseParams: [:],
            title: title,
            year: year,
            tmdb: tmdbID.map(String.init) ?? "",
            imdb: imdbID
        )
    }

    private func buildPlaybackPath(
        baseParams: [String: String],
        title: String,
        year: Int?,
        tmdb: String,
        imdb: String?
    ) -> String {
        var params = baseParams
        let mode = self == .umbrella ? "action" : "mode"
        let play = self == .pov ? "play_media" : self == .umbrella ? "play" : "playback.media"
        params[mode] = play
        if params["title"] == nil { params["title"] = title }
        if let year, year > 0 { params["year"] = String(year) }
        if self == .umbrella {
            params["select"] = "0"
            if !tmdb.isEmpty { params["tmdb"] = tmdb }
            if params["imdb"] == nil, let imdb, !imdb.isEmpty { params["imdb"] = imdb }
        } else {
            params["autoplay"] = "false"
            params["media_type"] = "movie"
            if self == .pov { params["mediatype"] = "movie" }
            if !tmdb.isEmpty { params["tmdb_id"] = tmdb }
            if params["query"] == nil { params["query"] = title }
        }
        return path(params.sorted { $0.key < $1.key })
    }

    func movie(from row: [String: Any], kind: MediaKind = .movie) -> Movie? {
        let link = row["file"] as? String ?? ""
        guard let parts = URLComponents(string: link), parts.scheme == "plugin", parts.host == id else { return nil }
        // Kodi add-ons use Python's parse_qs, where a literal plus in a query represents a space.
        let items = URLComponents(string: link.replacingOccurrences(of: "+", with: "%20"))?.queryItems ?? []
        var params = [String: String]()
        for item in items { params[item.name] = item.value }
        let ids = row["uniqueid"] as? [String: Any] ?? [:]
        let tmdbID = [ids["tmdb"], params["tmdb_id"], params["tmdb"]].compactMap(Self.positiveInt).first
        let tmdb = tmdbID.map(String.init) ?? Self.nonEmptyString(ids["tmdb"]) ?? Self.nonEmptyString(params["tmdb_id"]) ?? Self.nonEmptyString(params["tmdb"]) ?? ""
        let imdbID = [ids["imdb"] as? String, row["imdbnumber"] as? String, params["imdb"], params["imdb_id"]]
            .compactMap(Self.nonEmptyString).first { $0.hasPrefix("tt") }
        let mode = self == .umbrella ? "action" : "mode"
        let play = self == .pov ? "play_media" : self == .umbrella ? "play" : "playback.media"
        let originalPlayback = params[mode] == play
        let isMovie = row["type"] as? String == "movie" || params["media_type"] == "movie" || params["mediatype"] == "movie"
        if kind == .movie, !originalPlayback && !(isMovie && Int(tmdb) != nil) { return nil }
        let title = [row["title"] as? String, params["title"], row["label"] as? String].compactMap { $0 }.first { !$0.isEmpty } ?? ""
        guard !title.isEmpty else { return nil }
        let year = row["year"] as? Int ?? Int(params["year"] ?? "")
        let art = row["art"] as? [String: Any] ?? [:]
        let fallbackPoster = Self.tmdbImageURL(from: art["poster"] as? String ?? art["thumb"] as? String)
        let fallbackBackdrop = Self.tmdbImageURL(from: art["fanart"] as? String ?? art["landscape"] as? String)

        let sourcePath: String
        if kind == .tvShow {
            let isShow = [row["type"] as? String, params["media_type"], params["mediatype"]].contains("tvshow")
            switch (self, params[mode], isShow) {
            case (.umbrella, "seasons", _), (.umbrella, "episodes", _),
                 (_, "build_season_list", _), (_, "build_episode_list", _):
                sourcePath = link
            case (.pov, "smart_play_media", _), (_, "extras_menu_choice", true):
                guard let tmdbID else { return nil }
                sourcePath = path([("mode", "build_season_list"), ("tmdb_id", String(tmdbID))])
            default:
                return nil
            }
        } else {
            sourcePath = buildPlaybackPath(
                baseParams: originalPlayback ? params : [:],
                title: title,
                year: year,
                tmdb: tmdb,
                imdb: ids["imdb"] as? String ?? row["imdbnumber"] as? String
            )
        }
        return Movie(
            title: title,
            year: year,
            plot: row["plot"] as? String ?? "",
            sourcePath: sourcePath,
            tmdbID: tmdbID,
            imdbID: imdbID,
            fallbackPosterURL: fallbackPoster,
            fallbackBackdropURL: fallbackBackdrop,
            kind: kind
        )
    }

    private static func positiveInt(_ value: Any?) -> Int? {
        if let text = value as? String {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            return Int(trimmed).flatMap { $0 > 0 ? $0 : nil }
        }
        if let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() {
            return number.intValue > 0 ? number.intValue : nil
        }
        return nil
    }

    private static func nonEmptyString(_ value: Any?) -> String? {
        guard let text = value as? String else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    static func tmdbImageURL(from raw: String?) -> URL? {
        guard var text = nonEmptyString(raw) else { return nil }
        if text.hasPrefix("image://") {
            text = String(text.dropFirst("image://".count))
            if text.hasSuffix("/") { text.removeLast() }
            text = text.removingPercentEncoding ?? text
        }
        guard let url = URL(string: text),
              url.scheme?.lowercased() == "https",
              url.host?.lowercased() == "image.tmdb.org" else { return nil }
        return url
    }
}

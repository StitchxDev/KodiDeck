import Foundation

struct Movie: Identifiable, Hashable {
    var id: String { sourcePath }
    let title: String
    let year: Int?
    let plot: String
    let sourcePath: String
    let tmdbID: Int?
    let imdbID: String?
    let fallbackPosterURL: URL?
    let fallbackBackdropURL: URL?
    var tmdb: TMDbMovie?

    init(
        title: String,
        year: Int?,
        plot: String,
        sourcePath: String,
        tmdbID: Int? = nil,
        imdbID: String? = nil,
        fallbackPosterURL: URL? = nil,
        fallbackBackdropURL: URL? = nil,
        tmdb: TMDbMovie? = nil
    ) {
        self.title = title
        self.year = year
        self.plot = plot
        self.sourcePath = sourcePath
        self.tmdbID = tmdbID
        self.imdbID = imdbID
        self.fallbackPosterURL = fallbackPosterURL
        self.fallbackBackdropURL = fallbackBackdropURL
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

    func searchPath(_ query: String) -> String {
        if self == .umbrella { return path([("action", "movieSearchterm"), ("name", query)]) }
        return path([("mode", "build_movie_list"), ("action", "tmdb_movies_search"), ("query", query)])
    }

    func movie(from row: [String: Any]) -> Movie? {
        let link = row["file"] as? String ?? ""
        guard let parts = URLComponents(string: link), parts.scheme == "plugin", parts.host == id else { return nil }
        // Kodi add-ons use Python's parse_qs, where a literal plus in a query represents a space.
        let items = URLComponents(string: link.replacingOccurrences(of: "+", with: "%20"))?.queryItems ?? []
        var params = [String: String]()
        for item in items { params[item.name] = item.value }
        let ids = row["uniqueid"] as? [String: Any] ?? [:]
        let tmdbID = [ids["tmdb"], params["tmdb_id"], params["tmdb"]].compactMap(Self.positiveInt).first
        let tmdb = tmdbID.map(String.init) ?? Self.nonEmptyString(ids["tmdb"]) ?? Self.nonEmptyString(params["tmdb_id"]) ?? Self.nonEmptyString(params["tmdb"]) ?? ""
        let rawIMDb = [ids["imdb"] as? String, row["imdbnumber"] as? String, params["imdb"]].compactMap(Self.nonEmptyString).first
        let imdbID = rawIMDb.flatMap { $0.hasPrefix("tt") ? $0 : nil }
        let mode = self == .umbrella ? "action" : "mode"
        let play = self == .pov ? "play_media" : self == .umbrella ? "play" : "playback.media"
        let originalPlayback = params[mode] == play
        let isMovie = row["type"] as? String == "movie" || params["media_type"] == "movie" || params["mediatype"] == "movie"
        guard originalPlayback || (isMovie && Int(tmdb) != nil) else { return nil }
        let title = [row["title"] as? String, params["title"], row["label"] as? String].compactMap { $0 }.first { !$0.isEmpty } ?? ""
        guard !title.isEmpty else { return nil }
        let year = row["year"] as? Int ?? Int(params["year"] ?? "")
        let art = row["art"] as? [String: Any] ?? [:]
        let fallbackPoster = Self.tmdbImageURL(from: art["poster"] as? String ?? art["thumb"] as? String)
        let fallbackBackdrop = Self.tmdbImageURL(from: art["fanart"] as? String ?? art["landscape"] as? String)

        // Keep add-on-specific identifiers and metadata from the actual play item.
        if !originalPlayback { params = [:] }
        params[mode] = play
        if params["title"] == nil { params["title"] = title }
        if let year, year > 0 { params["year"] = String(year) }
        if self == .umbrella {
            params["select"] = "0"
            if !tmdb.isEmpty { params["tmdb"] = tmdb }
            if params["imdb"] == nil { params["imdb"] = ids["imdb"] as? String ?? row["imdbnumber"] as? String }
        } else {
            params["autoplay"] = "false"
            params["media_type"] = "movie"
            if self == .pov { params["mediatype"] = "movie" }
            if !tmdb.isEmpty { params["tmdb_id"] = tmdb }
            if params["query"] == nil { params["query"] = title }
        }
        return Movie(
            title: title,
            year: year,
            plot: row["plot"] as? String ?? "",
            sourcePath: path(params.sorted { $0.key < $1.key }),
            tmdbID: tmdbID,
            imdbID: imdbID,
            fallbackPosterURL: fallbackPoster,
            fallbackBackdropURL: fallbackBackdrop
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

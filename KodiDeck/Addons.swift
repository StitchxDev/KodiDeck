import Foundation

struct Movie: Identifiable {
    var id: String { sourcePath }
    let title: String
    let year: Int?
    let plot: String
    let sourcePath: String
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
        let tmdb = (ids["tmdb"].map { String(describing: $0) }) ?? params["tmdb_id"] ?? params["tmdb"] ?? ""
        let mode = self == .umbrella ? "action" : "mode"
        let play = self == .pov ? "play_media" : self == .umbrella ? "play" : "playback.media"
        let originalPlayback = params[mode] == play
        let isMovie = row["type"] as? String == "movie" || params["media_type"] == "movie" || params["mediatype"] == "movie"
        guard originalPlayback || (isMovie && Int(tmdb) != nil) else { return nil }
        let title = [row["title"] as? String, params["title"], row["label"] as? String].compactMap { $0 }.first { !$0.isEmpty } ?? ""
        guard !title.isEmpty else { return nil }
        let year = row["year"] as? Int ?? Int(params["year"] ?? "")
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
        return Movie(title: title, year: year, plot: row["plot"] as? String ?? "",
                     sourcePath: path(params.sorted { $0.key < $1.key }))
    }
}

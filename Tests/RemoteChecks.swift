import Foundation

// Run with the swiftc command in the README. The URL protocol keeps every request in memory.
private final class KodiFixture: URLProtocol {
    static var respond: (URLRequest, [String: Any]) throws -> (Int, [String: Any]) = { _, _ in
        throw DeckError("Unexpected request")
    }
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        do {
            var body = request.httpBody ?? Data()
            if body.isEmpty, let stream = request.httpBodyStream {
                stream.open()
                defer { stream.close() }
                var bytes = [UInt8](repeating: 0, count: 1024)
                while true {
                    let read = stream.read(&bytes, maxLength: bytes.count)
                    guard read >= 0 else { throw DeckError("Failed reading fixture request") }
                    if read == 0 { break }
                    body.append(contentsOf: bytes.prefix(read))
                }
            }
            guard let rpc = try JSONSerialization.jsonObject(with: body) as? [String: Any] else {
                throw DeckError("Missing request body")
            }
            let (status, fields) = try Self.respond(request, rpc)
            var reply = fields
            reply["id"] = rpc["id"]
            reply["jsonrpc"] = "2.0"
            let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: "HTTP/1.1", headerFields: nil)!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: try JSONSerialization.data(withJSONObject: reply))
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
            client?.urlProtocol(self, didFailWithError: error)
        }
    }
    override func stopLoading() {}
}

@main
struct RemoteChecks {
    static func expect(_ ok: Bool, _ message: String) throws {
        if !ok { throw DeckError(message) }
    }

    static func main() async throws {
        let endpoint = try KodiAddress("firestick.home").url
        try expect(endpoint.absoluteString == "http://firestick.home:8080/jsonrpc", "Default port")
        try expect(try KodiAddress("https://my-kodi.test/vpn/jsonrpc/").url.path == "/vpn/jsonrpc", "Proxy prefix")
        try expect(try KodiAddress("[fd00::1]:8090").url.port == 8090, "IPv6")
        for invalid in ["", "http://user:password@firestick", "ftp://firestick", "http://kodi:65536", "http://kodi?test=2"] {
            try expect((try? KodiAddress(invalid)) == nil, "Unexpectedly accepted \(invalid)")
        }
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [KodiFixture.self]
        let client = KodiClient(endpoint: endpoint, username: "kodi", password: "example", session: URLSession(configuration: config))
        let title = "Mélodie + Moon & Stars (2020)"
        for addon in Addon.allCases {
            var methods = [String]()
            KodiFixture.respond = { request, rpc in
                try expect(request.url == endpoint && request.httpMethod == "POST", "Kodi endpoint")
                try expect(request.value(forHTTPHeaderField: "Authorization") == "Basic a29kaTpleGFtcGxl", "HTTP credentials")
                let params = rpc["params"] as! [String: Any]
                let method = rpc["method"] as! String
                methods.append(method)
                switch method {
                case "JSONRPC.Ping": return (200, ["result": "pong"])
                case "Addons.GetAddons":
                    try expect(params["enabled"] as? Bool == true, "Add-on discovery")
                    return (200, ["result": ["addons": [["addonid": addon.id]]]])
                case "Files.GetDirectory":
                    let url = URLComponents(string: params["directory"] as! String)!
                    let items = url.queryItems!
                    try expect(url.host == addon.id, "Wrong search add-on")
                    try expect(items.contains(URLQueryItem(name: addon == .umbrella ? "name" : "query", value: title)), "Search title encoding")
                    try expect(items.contains(URLQueryItem(name: "action", value: addon == .umbrella ? "movieSearchterm" : "tmdb_movies_search")), "Search action")
                    let route = addon == .umbrella ? "action=play&tmdb=42&select=1" :
                        "mode=\(addon == .pov ? "play_media" : "playback.media")&tmdb_id=42&autoplay=true"
                    let rows: [[String: Any]] = [
                        ["file": "plugin://\(addon.id)/?" + route + "&meta=A%2BB+%26+C", "title": title, "year": 2020,
                         "uniqueid": ["imdb": "tt1234567"],
                         "art": ["poster": "image://https%3A%2F%2Fimage.tmdb.org%2Ft%2Fp%2Fw500%2Ftest.jpg/"]],
                        ["file": "plugin://\(addon.id)/?page=2", "label": "Next page"],
                        ["file": "plugin://unrelated/?mode=play_media", "title": "Wrong add-on"]
                    ]
                    return (200, ["result": ["files": rows]])
                case "Player.Open":
                    let target = (params["item"] as! [String: String])["file"]!
                    let url = URLComponents(string: target)!
                    let items = url.queryItems!
                    try expect(url.host == addon.id, "Wrong playback add-on")
                    let flag = addon == .umbrella ? "select" : "autoplay"
                    try expect(items.filter { $0.name == flag }.map(\.value) == [addon == .umbrella ? "0" : "false"], "Source selection override")
                    try expect(items.contains(URLQueryItem(name: addon == .umbrella ? "tmdb" : "tmdb_id", value: "42")), "Movie identity")
                    try expect(items.contains(URLQueryItem(name: "meta", value: "A+B & C")), "Preserve add-on metadata")
                    return (200, ["result": "OK"])
                default: throw DeckError("Unexpected RPC method")
                }
            }
            try await client.ping()
            try expect(try await client.enabledAddons() == [addon.id], "Enabled add-on IDs")
            let results = try await client.movies(in: addon, query: title)
            try expect(results.count == 1 && results[0].title == title && results[0].year == 2020, "Result filtering")
            try expect(results[0].tmdbID == 42 && results[0].imdbID == "tt1234567", "Preserved movie identifiers")
            try expect(results[0].posterThumbnailURL?.absoluteString == "https://image.tmdb.org/t/p/w500/test.jpg", "Fallback poster URL extraction")
            try await client.openResult(results[0], in: addon)
            try expect(methods == ["JSONRPC.Ping", "Addons.GetAddons", "Files.GetDirectory", "Player.Open"], "Unexpected command sequence")
            print("Passed search and source selection for \(addon.rawValue)")

            let folderRoute: String
            switch addon {
            case .umbrella:
                folderRoute = "action=seasons&tmdb=42&tvshowtitle=M%C3%A9lodie+%2B+Moon&art=A%2BB"
            case .redLight:
                folderRoute = "mode=build_episode_list&tmdb_id=42&season=all&search_results=true"
            case .pov, .fenLight:
                folderRoute = "mode=build_season_list&tmdb_id=42"
            }
            let showPath = "plugin://\(addon.id)/?\(folderRoute)"
            let show: [String: Any] = [
                "file": showPath, "filetype": "directory", "title": title, "year": 2020,
                "uniqueid": ["imdb": "tt1234567"], "plot": "A TV series synopsis"
            ]
            methods.removeAll()
            KodiFixture.respond = { _, rpc in
                let params = rpc["params"] as! [String: Any]
                let method = rpc["method"] as! String
                methods.append(method)
                switch method {
                case "Files.GetDirectory":
                    let url = URLComponents(string: params["directory"] as! String)!
                    let items = url.queryItems!
                    try expect(url.host == addon.id, "Wrong TV search add-on")
                    try expect(items.contains(URLQueryItem(name: addon == .umbrella ? "name" : "query", value: title)), "TV search title encoding")
                    try expect(items.contains(URLQueryItem(name: "action", value: addon == .umbrella ? "tvSearchterm" : "tmdb_tv_search")), "TV search action")
                    if addon != .umbrella {
                        try expect(items.contains(URLQueryItem(name: "mode", value: "build_tvshow_list")), "TV search mode")
                    }
                    let rows = [show, show,
                                ["file": "plugin://\(addon.id)/?page=2", "label": "Next page"],
                                ["file": "plugin://unrelated/?\(folderRoute)", "title": "Wrong add-on"]]
                    return (200, ["result": ["files": rows]])
                case "GUI.ActivateWindow":
                    try expect(params["window"] as? String == "videos", "Open Kodi Videos window")
                    let expectedPath = methods.count == 2 ? showPath : addon.searchPath(title, kind: .tvShow)
                    try expect(params["parameters"] as? [String] == [expectedPath, "return"], "Open the show folder or search the selected add-on")
                    return (200, ["result": "OK"])
                default: throw DeckError("Unexpected TV search RPC method")
                }
            }
            let shows = try await client.search(in: addon, query: title, kind: .tvShow)
            try expect(shows.count == 1 && shows[0].kind == .tvShow && shows[0].title == title, "TV search result filtering")
            try expect(shows[0].year == 2020 && shows[0].plot == "A TV series synopsis", "Preserve show metadata")
            try expect(shows[0].tmdbID == 42 && shows[0].imdbID == "tt1234567", "Preserve show identifiers")
            try await client.openResult(shows[0], in: addon)
            let savedShow = Movie(title: title, year: 2020, plot: "", sourcePath: "trakt://show/42", kind: .tvShow)
            try await client.openResult(savedShow, in: addon)
            try expect(methods == ["Files.GetDirectory", "GUI.ActivateWindow", "GUI.ActivateWindow"], "TV command sequence")
            print("Passed TV search and episode browsing for \(addon.rawValue)")
        }

        let smartPlayShow = Addon.pov.movie(from: [
            "file": "plugin://plugin.video.pov/?mode=smart_play_media&tmdb_id=42", "title": title
        ], kind: .tvShow)
        try expect(smartPlayShow?.sourcePath == "plugin://plugin.video.pov/?mode=build_season_list&tmdb_id=42", "Open a show with smart play enabled in the season browser")
        let showExtras = Addon.fenLight.movie(from: [
            "file": "plugin://plugin.video.fenlight/?mode=extras_menu_choice&media_type=tvshow&tmdb_id=42", "title": title
        ], kind: .tvShow)
        try expect(showExtras?.sourcePath == "plugin://plugin.video.fenlight/?mode=build_season_list&tmdb_id=42", "Open the season browser when a show has an extras route")

        KodiFixture.respond = { _, _ in (401, [:]) }
        do { try await client.ping(); throw DeckError("Expected an authentication error") }
        catch let error as DeckError { try expect(error.message.contains("refused access"), "Authentication error reporting") }
        KodiFixture.respond = { _, _ in (200, ["error": ["code": -32602, "message": "Invalid params"]]) }
        do { try await client.ping(); throw DeckError("Expected a Kodi error") }
        catch let error as DeckError { try expect(error.message.contains("Invalid params"), "RPC error reporting") }

        let suiteName = "io.kodideck.remote.checks.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        PasswordStore.save("example", for: endpoint, username: "kodi", defaults: defaults)
        try expect(PasswordStore.read(endpoint, "kodi", defaults: defaults) == "example", "App data password save/read")
        PasswordStore.save("", for: endpoint, username: "kodi", defaults: defaults)
        try expect(PasswordStore.read(endpoint, "kodi", defaults: defaults).isEmpty, "App data password removal")
        PasswordStore.saveTMDbKey("tmdb-test-key", defaults: defaults)
        try expect(PasswordStore.readTMDbKey(defaults: defaults) == "tmdb-test-key", "App data TMDb key save/read")
        PasswordStore.saveTMDbKey("", defaults: defaults)
        try expect(PasswordStore.readTMDbKey(defaults: defaults).isEmpty, "App data TMDb key removal")

        print("Passed endpoint, authentication, app data storage, and RPC error checks")
    }
}

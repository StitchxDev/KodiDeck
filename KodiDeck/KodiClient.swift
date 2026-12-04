import Foundation

struct DeckError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

struct KodiAddress {
    let url: URL

    init(_ input: String) throws {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let qualified = text.contains("://") ? text : "http://" + text
        guard var parts = URLComponents(string: qualified),
              ["http", "https"].contains(parts.scheme?.lowercased() ?? ""),
              let host = parts.host, !host.isEmpty, !host.contains(where: { $0.isWhitespace }),
              parts.user == nil, parts.password == nil, parts.query == nil, parts.fragment == nil,
              parts.port.map({ (1...65535).contains($0) }) ?? true else {
            throw DeckError("Enter a Kodi hostname or IP address with its HTTP port.")
        }
        if !text.contains("://"), parts.port == nil { parts.port = 8080 }
        var path = parts.percentEncodedPath
        while path.hasSuffix("/") { path.removeLast() }
        if !path.hasSuffix("/jsonrpc") { path += "/jsonrpc" }
        parts.percentEncodedPath = path
        guard let url = parts.url else { throw DeckError("Check the Kodi address.") }
        self.url = url
    }
}

private final class NoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

struct KodiClient {
    private static let transport: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.urlCredentialStorage = nil
        config.httpShouldSetCookies = false
        return URLSession(configuration: config, delegate: NoRedirect(), delegateQueue: nil)
    }()
    let endpoint: URL
    let username: String
    let password: String
    private let session: URLSession

    init(endpoint: URL, username: String, password: String, session: URLSession? = nil) {
        self.endpoint = endpoint
        self.username = username
        self.password = password
        self.session = session ?? Self.transport
    }

    @discardableResult
    func call(_ method: String, _ params: [String: Any] = [:], timeout: TimeInterval = 12) async throws -> Any {
        let id = UUID().uuidString
        var request = URLRequest(url: endpoint, timeoutInterval: timeout)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if !username.isEmpty || !password.isEmpty {
            let auth = Data("\(username):\(password)".utf8).base64EncodedString()
            request.setValue("Basic " + auth, forHTTPHeaderField: "Authorization")
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "jsonrpc": "2.0", "id": id, "method": method, "params": params
        ])
        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 401 || status == 403 { throw DeckError("Kodi refused access. Check the HTTP username, password and permissions.") }
        guard (200..<300).contains(status) else { throw DeckError("Kodi returned HTTP \(status). Check the server address and port.") }
        guard let reply = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              reply["jsonrpc"] as? String == "2.0", reply["id"] as? String == id else {
            throw DeckError("This address did not return the expected Kodi JSON-RPC response.")
        }
        if let error = reply["error"] as? [String: Any] {
            throw DeckError("\(method) failed. \(error["message"] as? String ?? "Kodi rejected the request.")")
        }
        guard let result = reply["result"] else { throw DeckError("Kodi returned an incomplete reply.") }
        return result
    }

    func ping() async throws {
        guard try await call("JSONRPC.Ping") as? String == "pong" else { throw DeckError("Kodi did not answer the connection test.") }
    }

    func enabledAddons() async throws -> Set<String> {
        let result = try await call("Addons.GetAddons", ["type": "xbmc.python.pluginsource", "enabled": true])
        guard let object = result as? [String: Any] else { throw DeckError("Could not read installed add-ons.") }
        return Set((object["addons"] as? [[String: Any]] ?? []).compactMap { $0["addonid"] as? String })
    }

    func movies(in addon: Addon, query: String) async throws -> [Movie] {
        try await search(in: addon, query: query, kind: .movie)
    }

    func search(in addon: Addon, query: String, kind: MediaKind) async throws -> [Movie] {
        let result = try await call("Files.GetDirectory", [
            "directory": addon.searchPath(query, kind: kind), "media": "video", "properties": ["title", "year", "plot", "uniqueid", "imdbnumber", "art"]
        ], timeout: 60)
        guard let object = result as? [String: Any] else { throw DeckError("The add-on returned an unreadable directory.") }
        let rows = object["files"] as? [[String: Any]] ?? []
        var seen = Set<String>()
        let results = rows.compactMap { addon.movie(from: $0, kind: kind) }.filter { seen.insert($0.id).inserted }
        if !rows.isEmpty && results.isEmpty { throw DeckError("\(addon.rawValue) returned no compatible \(kind.singular) links. Use Browse on TV to see its results.") }
        return results
    }

    func openVideoDirectory(_ path: String) async throws {
        try await call("GUI.ActivateWindow", ["window": "videos", "parameters": [path, "return"]])
    }

    func requestSources(_ movie: Movie) async throws {
        try await call("Player.Open", ["item": ["file": movie.sourcePath]])
    }

    func requestSources(_ movie: Movie, in addon: Addon) async throws {
        try await call("Player.Open", ["item": ["file": movie.playbackPath(for: addon)]])
    }

    func openResult(_ item: Movie, in addon: Addon) async throws {
        if item.kind == .tvShow {
            let source = URLComponents(string: item.sourcePath)
            let path = source?.scheme == "plugin" && source?.host == addon.id
                ? item.sourcePath
                : addon.searchPath(item.displayTitle, kind: .tvShow)
            try await openVideoDirectory(path)
        } else {
            try await requestSources(item, in: addon)
        }
    }

    func kodiFocus() async throws -> String {
        let result = try await call("XBMC.GetInfoLabels", ["labels": ["System.CurrentWindow", "System.CurrentControl", "ListItem.Label"]])
        let values = result as? [String: String] ?? [:]
        let labels = ["System.CurrentWindow", "System.CurrentControl", "ListItem.Label"].compactMap { values[$0] }.filter { !$0.isEmpty }
        return NSOrderedSet(array: labels).array.compactMap { $0 as? String }.joined(separator: " · ")
    }
}

import SwiftUI

@MainActor
final class DeckModel: ObservableObject {
    @Published private(set) var client: KodiClient?
    @Published private(set) var installed = Set<String>()
    @Published private(set) var connecting = false
    @Published private(set) var searching = false
    @Published private(set) var launching = false
    @Published private(set) var results: [Movie] = []
    @Published private(set) var searched = false
    @Published private(set) var focus = ""
    @Published private(set) var hasTMDbKey = false
    @Published private(set) var enrichingTMDb = false
    @Published private(set) var enrichingIDs = Set<String>()
    @Published var notice = ""
    @Published var tmdbError = ""
    @Published var connectionError = ""
    @Published var showConnection = false
    @Published var showTMDbSettings = false
    @Published var selectedMovieID: String?
    @Published var addon: Addon = .pov {
        didSet {
            guard addon != oldValue else { return }
            clearSearch()
            UserDefaults.standard.set(addon.rawValue, forKey: "addon")
        }
    }
    @Published var query = "" { didSet { if query != oldValue { clearSearch() } } }

    var address: String { UserDefaults.standard.string(forKey: "address") ?? "" }
    var username: String { UserDefaults.standard.string(forKey: "username") ?? "kodi" }
    var ready: Bool { client != nil && installed.contains(addon.id) }
    var selectedMovie: Movie? {
        guard let selectedMovieID else { return nil }
        return results.first { $0.id == selectedMovieID }
    }

    private var searchTask: Task<Void, Never>?
    private var enrichTask: Task<Void, Never>?
    private var remoteTail: Task<Void, Never>?
    private var tmdbClient: TMDbClient?
    @Published private(set) var generation = UUID()
    private var revision = UUID()
    private var restored = false

    init() {
        addon = Addon(rawValue: UserDefaults.standard.string(forKey: "addon") ?? "") ?? .pov
    }

    func restore() async {
        guard !restored else { return }
        restored = true
        loadSavedTMDbCredential()
        guard !address.isEmpty, let endpoint = try? KodiAddress(address).url else { return }
        let password = PasswordStore.read(endpoint, username)
        await connect(address: address, user: username, password: password, save: false)
    }

    private func loadSavedTMDbCredential() {
        let saved = PasswordStore.readTMDbKey()
        if let credential = TMDbCredential(rawValue: saved) {
            tmdbClient = TMDbClient(credential: credential)
            hasTMDbKey = true
        } else {
            tmdbClient = nil
            hasTMDbKey = false
        }
    }

    func saveTMDbCredential(_ raw: String) async throws {
        guard let credential = TMDbCredential(rawValue: raw) else {
            throw DeckError("Enter a valid TMDb API key or Read Access Token.")
        }
        let candidate = TMDbClient(credential: credential)
        do {
            try await candidate.verify()
        } catch {
            if let urlError = error as? URLError {
                throw DeckError("Could not reach TMDb (\(urlError.localizedDescription)). Check your internet connection.")
            }
            throw error
        }
        PasswordStore.saveTMDbKey(credential.rawValue)
        tmdbClient = candidate
        hasTMDbKey = true
        tmdbError = ""
        showTMDbSettings = false
        enrichCurrentResults()
    }

    func clearTMDbCredential() {
        PasswordStore.saveTMDbKey("")
        enrichTask?.cancel()
        tmdbClient = nil
        hasTMDbKey = false
        tmdbError = ""
        enrichingTMDb = false
        enrichingIDs.removeAll()
        for index in results.indices {
            results[index].tmdb = nil
        }
    }

    func connect(address: String, user: String, password: String, save: Bool = true) async {
        guard !connecting else { return }
        connecting = true
        connectionError = ""
        defer { connecting = false }
        do {
            let endpoint = try KodiAddress(address).url
            let candidate = KodiClient(endpoint: endpoint, username: user, password: password)
            try await candidate.ping()
            let addons = try await candidate.enabledAddons()
            if save {
                PasswordStore.save(password, for: endpoint, username: user)
                UserDefaults.standard.set(address.trimmingCharacters(in: .whitespacesAndNewlines), forKey: "address")
                UserDefaults.standard.set(user, forKey: "username")
            }
            generation = UUID()
            clearSearch()
            launching = false
            focus = ""
            installed = addons
            client = candidate
            if !addons.contains(addon.id), let first = Addon.allCases.first(where: { addons.contains($0.id) }) { addon = first }
            showConnection = false
        } catch {
            connectionError = Self.describe(error)
        }
    }

    private static func describe(_ error: Error) -> String {
        if let network = error as? URLError {
            if network.code == .notConnectedToInternet {
                return "macOS blocked or could not reach the local network (\(network.localizedDescription)). Check System Settings → Privacy & Security → Local Network and enable Kodi Deck (if running a rebuilt app, toggle it off and back on). If a VPN is active on your Mac, allow local network access or enter the Fire Stick’s LAN IP manually."
            }
            return "\(network.localizedDescription) Check Kodi’s HTTP settings and the Fire Stick’s LAN IP in Flint → Clients. From another network, check the Mac’s route to the Flint LAN."
        }
        return error.localizedDescription
    }

    private func clearSearch() {
        searchTask?.cancel()
        enrichTask?.cancel()
        revision = UUID()
        searching = false
        enrichingTMDb = false
        enrichingIDs.removeAll()
        searched = false
        results = []
        selectedMovieID = nil
        notice = ""
        tmdbError = ""
    }

    func search() {
        let title = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard ready, let client, !title.isEmpty else { return }
        clearSearch()
        let version = revision, provider = addon
        searching = true
        searchTask = Task {
            defer { if revision == version { searching = false } }
            do {
                let found = try await client.movies(in: provider, query: title)
                guard revision == version else { return }
                results = found
                searched = true
                startEnrichment(version: version)
            } catch {
                guard revision == version else { return }
                notice = Self.describe(error)
            }
        }
    }

    func enrichCurrentResults() {
        guard !results.isEmpty else { return }
        startEnrichment(version: revision)
    }

    private func startEnrichment(version: UUID) {
        enrichTask?.cancel()
        tmdbError = ""
        guard let tmdbClient else {
            enrichingTMDb = false
            enrichingIDs.removeAll()
            return
        }
        let pending = results.filter { $0.tmdb == nil }
        guard !pending.isEmpty else {
            enrichingTMDb = false
            enrichingIDs.removeAll()
            return
        }

        enrichingTMDb = true
        enrichingIDs = Set(pending.map(\.id))

        enrichTask = Task {
            defer {
                if revision == version {
                    enrichingTMDb = false
                    enrichingIDs.removeAll()
                }
            }

            enum Outcome {
                case loaded(String, TMDbMovie?)
                case authFailure(String)
                case error(String, String)
            }

            await withTaskGroup(of: Outcome.self) { group in
                var iterator = pending.makeIterator()
                let maxConcurrent = 6

                func enqueueNext() {
                    guard !Task.isCancelled, let next = iterator.next() else { return }
                    group.addTask {
                        do {
                            let details = try await tmdbClient.movie(for: next)
                            return .loaded(next.id, details)
                        } catch let auth as TMDbAuthError {
                            return .authFailure(auth.message)
                        } catch is CancellationError {
                            return .loaded(next.id, nil)
                        } catch {
                            return .error(next.id, error.localizedDescription)
                        }
                    }
                }

                for _ in 0..<maxConcurrent { enqueueNext() }

                while let outcome = await group.next() {
                    guard !Task.isCancelled, revision == version else {
                        group.cancelAll()
                        return
                    }
                    switch outcome {
                    case .loaded(let movieID, let details):
                        enrichingIDs.remove(movieID)
                        if let details, let idx = results.firstIndex(where: { $0.id == movieID }) {
                            results[idx].tmdb = details
                        }
                        enqueueNext()
                    case .authFailure(let message):
                        tmdbError = message
                        enrichingIDs.removeAll()
                        group.cancelAll()
                        return
                    case .error(let movieID, let message):
                        enrichingIDs.remove(movieID)
                        if tmdbError.isEmpty { tmdbError = "TMDb info unavailable: \(message)" }
                        enqueueNext()
                    }
                }
            }
        }
    }

    func sources(_ movie: Movie) {
        guard let client, !launching, ready else { return }
        let current = generation, version = revision, provider = addon
        launching = true
        Task {
            defer { if generation == current { launching = false } }
            do {
                try await client.requestSources(movie)
                if revision == version { notice = "Requested sources for \(movie.displayTitle) in \(provider.rawValue). Use the remote to choose on the TV." }
            } catch { if revision == version { notice = Self.describe(error) } }
        }
    }

    func send(_ method: String, _ params: [String: Any] = [:]) {
        guard let client else { return }
        let prior = remoteTail, current = generation
        remoteTail = Task {
            await prior?.value
            guard current == generation else { return }
            do { try await client.call(method, params) }
            catch { if current == generation { notice = Self.describe(error) } }
        }
    }

    func observeTV() async {
        guard let client else { return }
        let current = generation
        while !Task.isCancelled && current == generation {
            do {
                let label = try await client.kodiFocus()
                guard !Task.isCancelled, current == generation else { return }
                focus = label
            } catch {
                guard !Task.isCancelled, current == generation else { return }
                if error is URLError {
                    generation = UUID()
                    self.client = nil
                    focus = ""
                    clearSearch()
                    connectionError = Self.describe(error)
                    return
                }
                focus = "Kodi focus unavailable"
            }
            try? await Task.sleep(nanoseconds: 3_000_000_000)
        }
    }
}

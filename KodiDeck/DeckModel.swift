import SwiftUI

enum DeckTab: String, CaseIterable, Identifiable {
    case search = "Search"
    case watchlist = "Watchlist"
    case lists = "Lists"

    var id: String { rawValue }
}

struct MovieDetailTarget: Identifiable, Hashable {
    enum Source: Hashable {
        case search
        case watchlist
        case list(String)
    }

    let movie: Movie
    let source: Source

    var id: String { "\(source)-\(movie.id)" }
}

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

    @Published private(set) var hasTraktAuth = false
    @Published private(set) var traktNeedsReauth = false
    @Published private(set) var traktUsername: String?
    @Published private(set) var traktIsVIP = false
    @Published private(set) var loadingTrakt = false
    @Published private(set) var loadingTraktListIDs = Set<String>()
    @Published private(set) var watchlistItems: [Movie] = []
    @Published private(set) var traktLists: [TraktCustomList] = []
    @Published private(set) var traktListItems: [String: [Movie]] = [:]
    @Published private(set) var watchlistIndex = TraktMediaIndex()
    @Published private(set) var traktListIndexes: [String: TraktMediaIndex] = [:]
    @Published private(set) var mutatingWatchlistIDs = Set<String>()
    @Published private(set) var mutatingListOperations = Set<String>()

    @Published var activeTab: DeckTab = .search {
        didSet {
            guard activeTab != oldValue else { return }
            enrichActiveCollection()
        }
    }
    @Published var selectedTraktListID: String?
    @Published var notice = ""
    @Published var tmdbError = ""
    @Published var traktError = ""
    @Published var connectionError = ""
    @Published var showConnection = false
    @Published var showTMDbSettings = false
    @Published var showTraktSettings = false
    @Published var showNewTraktList = false
    @Published var pendingListMovie: Movie?
    @Published var detailTarget: MovieDetailTarget?

    @Published var addon: Addon = .pov {
        didSet {
            guard addon != oldValue else { return }
            clearSearch(clearNotice: activeTab == .search)
            UserDefaults.standard.set(addon.rawValue, forKey: "addon")
        }
    }
    @Published var query = "" { didSet { if query != oldValue { clearSearch() } } }
    @Published var searchKind: MediaKind = .movie {
        didSet {
            guard searchKind != oldValue else { return }
            if ready, !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                search()
            } else {
                clearSearch()
            }
        }
    }

    var address: String { UserDefaults.standard.string(forKey: "address") ?? "" }
    var username: String { UserDefaults.standard.string(forKey: "username") ?? "kodi" }
    var ready: Bool { client != nil && installed.contains(addon.id) }

    var selectedTraktList: TraktCustomList? {
        guard let selectedTraktListID else { return traktLists.first }
        return traktLists.first { $0.id == selectedTraktListID } ?? traktLists.first
    }

    var activeTraktListItems: [Movie] {
        guard let list = selectedTraktList else { return [] }
        return traktListItems[list.id] ?? []
    }

    var selectedMovie: Movie? {
        guard let detailTarget else { return nil }
        switch detailTarget.source {
        case .search:
            return results.first { $0.id == detailTarget.movie.id } ?? detailTarget.movie
        case .watchlist:
            return watchlistItems.first { $0.id == detailTarget.movie.id } ?? detailTarget.movie
        case .list(let listID):
            return traktListItems[listID]?.first { $0.id == detailTarget.movie.id } ?? detailTarget.movie
        }
    }

    private var searchTask: Task<Void, Never>?
    private var enrichTask: Task<Void, Never>?
    private var remoteTail: Task<Void, Never>?
    private var traktRefreshTask: Task<Void, Never>?
    private var tmdbClient: TMDbClient?
    private var traktClient: TraktClient?
    @Published private(set) var generation = UUID()
    private var traktGeneration = UUID()
    private var revision = UUID()
    private var enrichRevision = UUID()
    private var restored = false

    init() {
        addon = Addon(rawValue: UserDefaults.standard.string(forKey: "addon") ?? "") ?? .pov
    }

    func restore() async {
        guard !restored else { return }
        restored = true
        loadSavedTMDbCredential()
        loadSavedTraktSession()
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
        enrichActiveCollection()
    }

    func clearTMDbCredential() {
        PasswordStore.saveTMDbKey("")
        enrichTask?.cancel()
        enrichRevision = UUID()
        tmdbClient = nil
        hasTMDbKey = false
        tmdbError = ""
        enrichingTMDb = false
        enrichingIDs.removeAll()
        for index in results.indices { results[index].tmdb = nil }
        for index in watchlistItems.indices { watchlistItems[index].tmdb = nil }
        for listID in traktListItems.keys {
            guard var items = traktListItems[listID] else { continue }
            for index in items.indices { items[index].tmdb = nil }
            traktListItems[listID] = items
        }
    }

    // MARK: - Trakt Session & Sync

    private func loadSavedTraktSession() {
        guard let credentials = PasswordStore.readTraktCredentials(),
              let session = PasswordStore.readTraktSession() else {
            traktClient = nil
            hasTraktAuth = false
            return
        }
        configureTraktClient(credentials: credentials, session: session)
        refreshTraktData()
    }

    private func configureTraktClient(credentials: TraktAppCredentials, session: TraktSession) {
        traktClient = TraktClient(
            credentials: credentials,
            session: session,
            onSessionUpdated: { updated in
                await MainActor.run {
                    PasswordStore.saveTraktSession(updated)
                    self.traktUsername = updated.username
                    self.traktIsVIP = updated.isVIP
                }
            }
        )
        hasTraktAuth = true
        traktNeedsReauth = false
        traktUsername = session.username
        traktIsVIP = session.isVIP
        traktError = ""
    }

    func completeTraktSignIn(credentials: TraktAppCredentials, session: TraktSession) async {
        PasswordStore.saveTraktCredentials(credentials)
        PasswordStore.saveTraktSession(session)
        traktGeneration = UUID()
        configureTraktClient(credentials: credentials, session: session)
        await performTraktRefresh()
        showTraktSettings = false
    }

    func signOutTrakt(clearCredentials: Bool = false) async {
        traktRefreshTask?.cancel()
        traktGeneration = UUID()
        let activeClient = traktClient
        let credentials = PasswordStore.readTraktCredentials()
        let currentSession = await activeClient?.currentSession() ?? PasswordStore.readTraktSession()

        PasswordStore.saveTraktSession(nil)
        if clearCredentials {
            PasswordStore.saveTraktCredentials(nil)
        }
        traktClient = nil
        hasTraktAuth = false
        traktNeedsReauth = false
        traktUsername = nil
        traktIsVIP = false
        loadingTrakt = false
        loadingTraktListIDs.removeAll()
        watchlistItems = []
        traktLists = []
        traktListItems = [:]
        watchlistIndex = TraktMediaIndex()
        traktListIndexes = [:]
        mutatingWatchlistIDs.removeAll()
        mutatingListOperations.removeAll()
        selectedTraktListID = nil
        traktError = ""
        if let target = detailTarget, target.source != .search {
            detailTarget = nil
        }

        if let credentials, let token = currentSession?.accessToken {
            Task {
                await TraktAuthService(credentials: credentials).revoke(accessToken: token)
            }
        }
    }

    func refreshTraktData() {
        traktRefreshTask?.cancel()
        traktRefreshTask = Task {
            await performTraktRefresh()
        }
    }

    private func performTraktRefresh() async {
        guard let traktClient else { return }
        let currentGen = traktGeneration
        loadingTrakt = true
        traktError = ""
        defer { if traktGeneration == currentGen { loadingTrakt = false } }

        do {
            async let profileTask = traktClient.fetchProfile()
            async let watchlistTask = traktClient.fetchWatchlist()
            async let listsTask = traktClient.fetchLists()

            let (user, watchlist, lists) = try await (profileTask, watchlistTask, listsTask)
            guard !Task.isCancelled, traktGeneration == currentGen else { return }

            traktUsername = user.username
            traktIsVIP = user.isVIP
            watchlistItems = watchlist
            watchlistIndex = TraktMediaIndex(items: watchlist)
            traktLists = lists

            let validIDs = Set(lists.map(\.id))
            if let currentSelected = selectedTraktListID, validIDs.contains(currentSelected) {
                selectedTraktListID = currentSelected
            } else {
                selectedTraktListID = lists.first?.id
            }

            for staleID in Array(traktListItems.keys) where !validIDs.contains(staleID) {
                traktListItems.removeValue(forKey: staleID)
                traktListIndexes.removeValue(forKey: staleID)
            }

            await loadCustomListItems(lists: Array(lists.prefix(20)), client: traktClient, gen: currentGen)
            guard !Task.isCancelled, traktGeneration == currentGen else { return }

            if activeTab != .search {
                enrichActiveCollection()
            }
        } catch let authError as TraktAuthError {
            guard traktGeneration == currentGen else { return }
            handleTraktAuthFailure(authError.message)
        } catch is CancellationError {
            return
        } catch {
            guard traktGeneration == currentGen else { return }
            traktError = Self.describeTraktError(error)
        }
    }

    private func loadCustomListItems(lists: [TraktCustomList], client: TraktClient, gen: UUID) async {
        guard !lists.isEmpty else { return }
        let ids = lists.map(\.id)
        loadingTraktListIDs.formUnion(ids)
        defer {
            if traktGeneration == gen {
                loadingTraktListIDs.subtract(ids)
            }
        }

        await withTaskGroup(of: (String, Result<[Movie], Error>).self) { group in
            var iterator = lists.makeIterator()
            let maxConcurrent = 3

            func enqueueNext() {
                guard !Task.isCancelled, let list = iterator.next() else { return }
                let listID = list.id
                group.addTask {
                    do {
                        let movies = try await client.fetchListItems(listID: listID)
                        return (listID, .success(movies))
                    } catch {
                        return (listID, .failure(error))
                    }
                }
            }

            for _ in 0..<maxConcurrent { enqueueNext() }

            while let (listID, result) = await group.next() {
                guard !Task.isCancelled, traktGeneration == gen else {
                    group.cancelAll()
                    return
                }
                loadingTraktListIDs.remove(listID)
                switch result {
                case .success(let movies):
                    traktListItems[listID] = movies
                    traktListIndexes[listID] = TraktMediaIndex(items: movies)
                case .failure(let error):
                    if let authError = error as? TraktAuthError {
                        group.cancelAll()
                        handleTraktAuthFailure(authError.message)
                        return
                    }
                    if traktError.isEmpty {
                        traktError = Self.describeTraktError(error)
                    }
                }
                enqueueNext()
            }
        }
    }

    func selectTraktList(_ listID: String) {
        selectedTraktListID = listID
        if traktListItems[listID] == nil, let traktClient {
            let currentGen = traktGeneration
            loadingTraktListIDs.insert(listID)
            Task {
                defer {
                    if traktGeneration == currentGen {
                        loadingTraktListIDs.remove(listID)
                    }
                }
                do {
                    let movies = try await traktClient.fetchListItems(listID: listID)
                    guard traktGeneration == currentGen else { return }
                    traktListItems[listID] = movies
                    traktListIndexes[listID] = TraktMediaIndex(items: movies)
                    if activeTab == .lists, selectedTraktListID == listID {
                        enrichActiveCollection()
                    }
                } catch let authError as TraktAuthError {
                    guard traktGeneration == currentGen else { return }
                    handleTraktAuthFailure(authError.message)
                } catch {
                    guard traktGeneration == currentGen else { return }
                    traktError = Self.describeTraktError(error)
                }
            }
        } else if activeTab == .lists {
            enrichActiveCollection()
        }
    }

    func isInWatchlist(_ movie: Movie) -> Bool {
        watchlistIndex.contains(movie)
    }

    func isInList(_ listID: String, movie: Movie) -> Bool {
        traktListIndexes[listID]?.contains(movie) ?? false
    }

    func listCount(for movie: Movie) -> Int {
        traktLists.reduce(0) { count, list in
            count + ((traktListIndexes[list.id]?.contains(movie) ?? false) ? 1 : 0)
        }
    }

    func isMutatingWatchlist(_ movie: Movie) -> Bool {
        mutatingWatchlistIDs.contains(movie.id)
    }

    func isMutatingList(_ listID: String, movie: Movie) -> Bool {
        mutatingListOperations.contains("\(listID)|\(movie.id)")
    }

    func beginCreateList(for movie: Movie? = nil) {
        guard hasTraktAuth else {
            showTraktSettings = true
            return
        }
        pendingListMovie = movie
        showNewTraktList = true
    }

    func toggleWatchlist(_ movie: Movie) {
        guard hasTraktAuth, let traktClient else {
            showTraktSettings = true
            return
        }
        let movieID = movie.id
        guard !mutatingWatchlistIDs.contains(movieID) else { return }

        let removing = isInWatchlist(movie)
        let currentGen = traktGeneration
        mutatingWatchlistIDs.insert(movieID)
        traktError = ""

        Task {
            defer {
                if traktGeneration == currentGen {
                    mutatingWatchlistIDs.remove(movieID)
                }
            }
            do {
                let outcome = removing
                    ? try await traktClient.removeFromWatchlist(movie: movie)
                    : try await traktClient.addToWatchlist(movie: movie)
                guard traktGeneration == currentGen else { return }

                if removing {
                    watchlistItems.removeAll { TraktMediaIndex.matches($0, movie) || $0.id == movie.id }
                    watchlistIndex = TraktMediaIndex(items: watchlistItems)
                    notice = "Removed “\(movie.displayTitle)” from your Trakt watchlist."
                } else {
                    if !watchlistItems.contains(where: { TraktMediaIndex.matches($0, movie) || $0.id == movie.id }) {
                        watchlistItems.insert(movie, at: 0)
                    }
                    watchlistIndex = TraktMediaIndex(items: watchlistItems)
                    notice = outcome == .alreadyPresent
                        ? "“\(movie.displayTitle)” is already on your Trakt watchlist."
                        : "Added “\(movie.displayTitle)” to your Trakt watchlist."
                }
            } catch let authError as TraktAuthError {
                guard traktGeneration == currentGen else { return }
                handleTraktAuthFailure(authError.message)
            } catch {
                guard traktGeneration == currentGen else { return }
                traktError = Self.describeTraktError(error)
            }
        }
    }

    func toggleMovie(_ movie: Movie, in list: TraktCustomList) {
        guard hasTraktAuth, let traktClient else {
            showTraktSettings = true
            return
        }
        let key = "\(list.id)|\(movie.id)"
        guard !mutatingListOperations.contains(key) else { return }

        let removing = isInList(list.id, movie: movie)
        let currentGen = traktGeneration
        mutatingListOperations.insert(key)
        traktError = ""

        Task {
            defer {
                if traktGeneration == currentGen {
                    mutatingListOperations.remove(key)
                }
            }
            do {
                let outcome = removing
                    ? try await traktClient.removeFromList(listID: list.id, movie: movie)
                    : try await traktClient.addToList(listID: list.id, movie: movie)
                guard traktGeneration == currentGen else { return }

                applyListMutation(listID: list.id, listName: list.name, movie: movie, removing: removing, outcome: outcome)
            } catch let authError as TraktAuthError {
                guard traktGeneration == currentGen else { return }
                handleTraktAuthFailure(authError.message)
            } catch {
                guard traktGeneration == currentGen else { return }
                traktError = Self.describeTraktError(error)
            }
        }
    }

    func createTraktList(name: String, description: String, privacy: TraktListPrivacy) async throws {
        guard let traktClient else {
            throw DeckError("Connect your Trakt account first.")
        }
        let currentGen = traktGeneration
        let created = try await traktClient.createList(name: name, description: description, privacy: privacy)
        guard traktGeneration == currentGen else { return }

        traktLists.insert(created, at: 0)
        traktListItems[created.id] = []
        traktListIndexes[created.id] = TraktMediaIndex()
        selectedTraktListID = created.id

        if let movie = pendingListMovie {
            pendingListMovie = nil
            let outcome = try await traktClient.addToList(listID: created.id, movie: movie)
            guard traktGeneration == currentGen else { return }
            applyListMutation(listID: created.id, listName: created.name, movie: movie, removing: false, outcome: outcome)
            notice = "Created “\(created.name)” and added “\(movie.displayTitle)”."
        } else {
            notice = "Created Trakt list “\(created.name)”."
        }
        showNewTraktList = false
    }

    private func applyListMutation(
        listID: String,
        listName: String,
        movie: Movie,
        removing: Bool,
        outcome: TraktMutationOutcome
    ) {
        var existing = traktListItems[listID] ?? []
        if removing {
            existing.removeAll { TraktMediaIndex.matches($0, movie) || $0.id == movie.id }
            traktListItems[listID] = existing
            traktListIndexes[listID] = TraktMediaIndex(items: existing)
            if outcome == .removed, let idx = traktLists.firstIndex(where: { $0.id == listID }) {
                traktLists[idx].itemCount = max(traktLists[idx].itemCount - 1, 0)
            }
            notice = "Removed “\(movie.displayTitle)” from \(listName)."
        } else {
            if !existing.contains(where: { TraktMediaIndex.matches($0, movie) || $0.id == movie.id }) {
                existing.insert(movie, at: 0)
            }
            traktListItems[listID] = existing
            traktListIndexes[listID] = TraktMediaIndex(items: existing)
            if outcome == .added, let idx = traktLists.firstIndex(where: { $0.id == listID }) {
                traktLists[idx].itemCount += 1
            }
            notice = outcome == .alreadyPresent
                ? "“\(movie.displayTitle)” is already in \(listName)."
                : "Added “\(movie.displayTitle)” to \(listName)."
        }
    }

    private func handleTraktAuthFailure(_ message: String) {
        PasswordStore.saveTraktSession(nil)
        traktClient = nil
        hasTraktAuth = false
        traktNeedsReauth = true
        traktError = message
    }

    // MARK: - Kodi Connection & Search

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

    private static func describeTraktError(_ error: Error) -> String {
        if let network = error as? URLError {
            return "Could not reach Trakt (\(network.localizedDescription)). Check your internet connection."
        }
        return error.localizedDescription
    }

    private func clearSearch(clearNotice: Bool = true) {
        searchTask?.cancel()
        if activeTab == .search {
            enrichTask?.cancel()
            enrichingTMDb = false
            enrichingIDs.removeAll()
        }
        revision = UUID()
        searching = false
        searched = false
        results = []
        if detailTarget?.source == .search {
            detailTarget = nil
        }
        if clearNotice {
            notice = ""
        }
        tmdbError = ""
    }

    func search() {
        let title = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard ready, let client, !title.isEmpty else { return }
        clearSearch()
        let version = revision, provider = addon, kind = searchKind
        searching = true
        searchTask = Task {
            defer { if revision == version { searching = false } }
            do {
                let found = try await client.search(in: provider, query: title, kind: kind)
                guard revision == version else { return }
                results = found
                searched = true
                if activeTab == .search {
                    startEnrichment(for: found)
                }
            } catch {
                guard revision == version else { return }
                notice = Self.describe(error)
            }
        }
    }

    func enrichActiveCollection() {
        switch activeTab {
        case .search:
            startEnrichment(for: results)
        case .watchlist:
            startEnrichment(for: watchlistItems)
        case .lists:
            startEnrichment(for: activeTraktListItems)
        }
    }

    private func startEnrichment(for movies: [Movie]) {
        enrichTask?.cancel()
        let currentEnrich = UUID()
        enrichRevision = currentEnrich
        tmdbError = ""
        guard let tmdbClient else {
            enrichingTMDb = false
            enrichingIDs.removeAll()
            return
        }
        let pending = movies.filter { $0.tmdb == nil }
        guard !pending.isEmpty else {
            enrichingTMDb = false
            enrichingIDs.removeAll()
            return
        }

        enrichingTMDb = true
        enrichingIDs = Set(pending.map(\.id))

        enrichTask = Task {
            defer {
                if enrichRevision == currentEnrich {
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
                    guard !Task.isCancelled, enrichRevision == currentEnrich else {
                        group.cancelAll()
                        return
                    }
                    switch outcome {
                    case .loaded(let movieID, let details):
                        enrichingIDs.remove(movieID)
                        if let details {
                            applyTMDbDetails(details, movieID: movieID)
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

    private func applyTMDbDetails(_ details: TMDbMovie, movieID: String) {
        if let idx = results.firstIndex(where: { $0.id == movieID }) {
            results[idx].tmdb = details
        }
        if let idx = watchlistItems.firstIndex(where: { $0.id == movieID }) {
            watchlistItems[idx].tmdb = details
        }
        for listID in traktListItems.keys {
            if var items = traktListItems[listID], let idx = items.firstIndex(where: { $0.id == movieID }) {
                items[idx].tmdb = details
                traktListItems[listID] = items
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
                try await client.openResult(movie, in: provider)
                if generation == current && (activeTab != .search || revision == version) {
                    notice = movie.kind == .movie
                        ? "Requested sources for \(movie.displayTitle) in \(provider.rawValue). Use the remote to choose on the TV."
                        : "Opened \(provider.rawValue) for \(movie.displayTitle). Use the remote to browse episodes on the TV."
                }
            } catch {
                if generation == current && (activeTab != .search || revision == version) {
                    notice = Self.describe(error)
                }
            }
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

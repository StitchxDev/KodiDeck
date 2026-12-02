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
    @Published var notice = ""
    @Published var connectionError = ""
    @Published var showConnection = false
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
    private var searchTask: Task<Void, Never>?
    private var remoteTail: Task<Void, Never>?
    @Published private(set) var generation = UUID()
    private var revision = UUID()
    private var restored = false

    init() {
        addon = Addon(rawValue: UserDefaults.standard.string(forKey: "addon") ?? "") ?? .pov
    }

    func restore() async {
        guard !restored else { return }
        restored = true
        guard !address.isEmpty, let endpoint = try? KodiAddress(address).url else { return }
        do {
            let password = try PasswordStore.read(endpoint, username)
            await connect(address: address, user: username, password: password, save: false)
        } catch { connectionError = error.localizedDescription }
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
                try PasswordStore.save(password, for: endpoint, username: user)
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
            return "\(network.localizedDescription) Check Kodi’s HTTP settings and the Fire Stick’s LAN IP in Flint → Clients. From another network, check the Mac’s route to the Flint LAN."
        }
        return error.localizedDescription
    }

    private func clearSearch() {
        searchTask?.cancel()
        revision = UUID()
        searching = false
        searched = false
        results = []
        notice = ""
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
            } catch {
                guard revision == version else { return }
                notice = Self.describe(error)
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
                if revision == version { notice = "Requested sources for \(movie.title) in \(provider.rawValue). Use the remote to choose on the TV." }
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

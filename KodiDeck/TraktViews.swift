import SwiftUI

struct DeckEmptyState<Accessory: View>: View {
    let symbol: String
    let title: String
    let message: String
    @ViewBuilder let accessory: () -> Accessory

    var body: some View {
        VStack(spacing: 12) {
            ZStack {
                ForEach(0..<3) { ring in
                    Circle().stroke(Ink.mint.opacity(0.17 - Double(ring) * 0.05), lineWidth: 1)
                        .frame(width: CGFloat(52 + ring * 16), height: CGFloat(52 + ring * 16))
                }
                Image(systemName: symbol).font(.system(size: 21, weight: .medium)).foregroundStyle(Ink.mint)
            }.frame(height: 88).accessibilityHidden(true)
            Text(title).font(.system(size: 20, weight: .semibold))
            Text(message).foregroundStyle(Ink.muted).multilineTextAlignment(.center).frame(maxWidth: 350)
            accessory()
        }.padding(18).frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct TMDbSetupBanner: View {
    @ObservedObject var model: DeckModel

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "photo.on.rectangle.angled").foregroundStyle(Ink.mint)
            Text("Add a free TMDb key to show cover art, ratings, runtime, and cast.")
                .font(.callout).foregroundStyle(Ink.muted)
            Spacer()
            Button("Set up TMDb") { model.showTMDbSettings = true }.controlSize(.small)
        }
        .padding(.horizontal, 12).padding(.vertical, 9)
        .background(Ink.panel, in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Ink.line))
    }
}

struct AddonPickerMenu: View {
    @ObservedObject var model: DeckModel

    var body: some View {
        Menu {
            ForEach(Addon.allCases) { addon in
                let available = model.client == nil || model.installed.contains(addon.id)
                Button {
                    model.addon = addon
                } label: {
                    if model.addon == addon {
                        Label(addon.rawValue, systemImage: "checkmark")
                    } else {
                        Text(addon.rawValue)
                    }
                }
                .disabled(!available)
            }
        } label: {
            HStack(spacing: 5) {
                Text("Add-on: \(model.addon.rawValue)")
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 9))
            }
            .font(.system(size: 12, weight: .medium))
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .foregroundStyle(Ink.muted)
            .background(Ink.panel, in: Capsule())
            .overlay(Capsule().strokeBorder(Ink.line))
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help("Select which Kodi add-on opens sources for movies in this view")
    }
}

struct TraktWatchlistView: View {
    @ObservedObject var model: DeckModel
    @State private var filterText = ""

    private var filteredMovies: [Movie] {
        let query = filterText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return model.watchlistMovies }
        return model.watchlistMovies.filter {
            $0.displayTitle.localizedCaseInsensitiveContains(query) ||
            ($0.displayYear.map(String.init)?.contains(query) ?? false)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 10) {
                Text("Watchlist").font(.system(size: 37, weight: .bold)).tracking(-1.4)
                Spacer()
                if model.hasTraktAuth {
                    AddonPickerMenu(model: model)
                    Button {
                        model.refreshTraktData()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .disabled(model.loadingTrakt)
                    .help("Refresh Watchlist from Trakt")
                    .accessibilityLabel("Refresh Trakt Watchlist")
                }
            }

            if !model.hasTraktAuth {
                DeckEmptyState(
                    symbol: "bookmark.square",
                    title: model.traktNeedsReauth ? "Reconnect your Trakt account" : "Connect your Trakt account",
                    message: "Sign in with Trakt to browse your Watchlist, add movies from search results, and launch sources on Kodi."
                ) {
                    Button(model.traktNeedsReauth ? "Reconnect Trakt" : "Connect Trakt") {
                        model.showTraktSettings = true
                    }
                    .buttonStyle(AccentButton())
                }
            } else if model.loadingTrakt && model.watchlistMovies.isEmpty {
                DeckEmptyState(
                    symbol: "bookmark",
                    title: "Loading Watchlist…",
                    message: "Fetching your Trakt Watchlist movies."
                ) {
                    ProgressView().controlSize(.small)
                }
            } else if model.watchlistMovies.isEmpty {
                DeckEmptyState(
                    symbol: "bookmark",
                    title: "Your Watchlist is empty",
                    message: "Click the bookmark icon on any movie in Search to add it to your Trakt Watchlist."
                ) {
                    Button("Go to Search") { model.activeTab = .search }
                        .buttonStyle(AccentButton())
                }
            } else {
                filterRow(placeholder: "Filter watchlist", text: $filterText)

                HStack {
                    SmallHeading(countHeading(filtered: filteredMovies.count, total: model.watchlistMovies.count))
                    Spacer()
                    if model.loadingTrakt {
                        HStack(spacing: 6) {
                            ProgressView().controlSize(.mini)
                            Text("Syncing Trakt…").font(.caption).foregroundStyle(Ink.muted)
                        }
                    } else if model.enrichingTMDb {
                        HStack(spacing: 6) {
                            ProgressView().controlSize(.mini)
                            Text("Loading TMDb info…").font(.caption).foregroundStyle(Ink.muted)
                        }
                    }
                }

                if !model.hasTMDbKey {
                    TMDbSetupBanner(model: model)
                }

                if filteredMovies.isEmpty {
                    DeckEmptyState(
                        symbol: "magnifyingglass",
                        title: "No matches",
                        message: "No Watchlist movies match “\(filterText)”."
                    ) {
                        Button("Clear filter") { filterText = "" }
                    }
                } else {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 10) {
                            ForEach(filteredMovies) { movie in
                                MovieResultRow(
                                    model: model,
                                    movie: movie,
                                    onSelectSources: { model.sources(movie) },
                                    onInspect: {
                                        model.detailTarget = MovieDetailTarget(movie: movie, source: .watchlist)
                                    }
                                )
                            }
                        }
                    }
                }
            }
        }
    }
}

struct TraktListsView: View {
    @ObservedObject var model: DeckModel
    @State private var filterText = ""

    private var activeList: TraktCustomList? { model.selectedTraktList }
    private var listMovies: [Movie] { model.activeTraktListMovies }

    private var filteredMovies: [Movie] {
        let query = filterText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return listMovies }
        return listMovies.filter {
            $0.displayTitle.localizedCaseInsensitiveContains(query) ||
            ($0.displayYear.map(String.init)?.contains(query) ?? false)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 10) {
                Text("Trakt lists").font(.system(size: 37, weight: .bold)).tracking(-1.4)
                Spacer()
                if model.hasTraktAuth {
                    AddonPickerMenu(model: model)
                    Button {
                        model.beginCreateList()
                    } label: {
                        Label("New list", systemImage: "plus")
                    }
                    .help("Create a new Trakt list")

                    Button {
                        model.refreshTraktData()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .disabled(model.loadingTrakt)
                    .help("Refresh lists from Trakt")
                    .accessibilityLabel("Refresh Trakt lists")
                }
            }

            if !model.hasTraktAuth {
                DeckEmptyState(
                    symbol: "list.bullet.rectangle",
                    title: model.traktNeedsReauth ? "Reconnect your Trakt account" : "Connect your Trakt account",
                    message: "Sign in with Trakt to browse your custom lists, organize movies from search results, and launch sources on Kodi."
                ) {
                    Button(model.traktNeedsReauth ? "Reconnect Trakt" : "Connect Trakt") {
                        model.showTraktSettings = true
                    }
                    .buttonStyle(AccentButton())
                }
            } else if model.loadingTrakt && model.traktLists.isEmpty {
                DeckEmptyState(
                    symbol: "list.bullet.rectangle",
                    title: "Loading Trakt lists…",
                    message: "Fetching your personal Trakt lists."
                ) {
                    ProgressView().controlSize(.small)
                }
            } else if model.traktLists.isEmpty {
                DeckEmptyState(
                    symbol: "list.bullet.rectangle",
                    title: "No Trakt lists yet",
                    message: "Create a custom list to collect movies from your searches or Trakt."
                ) {
                    Button("Create Trakt list") { model.beginCreateList() }
                        .buttonStyle(AccentButton())
                }
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 7) {
                        ForEach(model.traktLists) { list in
                            let active = activeList?.id == list.id
                            Button {
                                filterText = ""
                                model.selectTraktList(list.id)
                            } label: {
                                HStack(spacing: 5) {
                                    Text(list.name)
                                    Text("\(list.itemCount)")
                                        .font(.system(size: 10, weight: .semibold).monospacedDigit())
                                        .foregroundStyle(active ? Ink.mint.opacity(0.9) : Ink.muted.opacity(0.8))
                                }
                                .font(.system(size: 12, weight: .semibold))
                                .padding(.horizontal, 12).padding(.vertical, 7)
                                .foregroundStyle(active ? Ink.mint : Ink.muted)
                                .background(active ? Ink.mint.opacity(0.09) : Ink.panel, in: Capsule())
                                .overlay(Capsule().strokeBorder(active ? Ink.mint.opacity(0.5) : Ink.line))
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(active ? .isSelected : [])
                        }
                    }
                }

                if let activeList {
                    listHeaderDetails(activeList)

                    if !listMovies.isEmpty {
                        filterRow(placeholder: "Filter \(activeList.name)", text: $filterText)
                    }

                    Divider()

                    let isLoadingSelected = model.loadingTraktListIDs.contains(activeList.id)
                    if isLoadingSelected && listMovies.isEmpty {
                        DeckEmptyState(
                            symbol: "film.stack",
                            title: "Loading \(activeList.name)…",
                            message: "Fetching movies in this Trakt list."
                        ) {
                            ProgressView().controlSize(.small)
                        }
                    } else if listMovies.isEmpty {
                        DeckEmptyState(
                            symbol: "film.stack",
                            title: "No movies in \(activeList.name)",
                            message: "Add movies to this list from Search results or your Watchlist."
                        ) {
                            Button("Search movies") { model.activeTab = .search }
                                .buttonStyle(AccentButton())
                        }
                    } else {
                        HStack {
                            SmallHeading(countHeading(filtered: filteredMovies.count, total: listMovies.count))
                            Spacer()
                            if isLoadingSelected {
                                HStack(spacing: 6) {
                                    ProgressView().controlSize(.mini)
                                    Text("Updating list…").font(.caption).foregroundStyle(Ink.muted)
                                }
                            } else if model.enrichingTMDb {
                                HStack(spacing: 6) {
                                    ProgressView().controlSize(.mini)
                                    Text("Loading TMDb info…").font(.caption).foregroundStyle(Ink.muted)
                                }
                            }
                        }

                        if !model.hasTMDbKey {
                            TMDbSetupBanner(model: model)
                        }

                        if filteredMovies.isEmpty {
                            DeckEmptyState(
                                symbol: "magnifyingglass",
                                title: "No matches",
                                message: "No movies in \(activeList.name) match “\(filterText)”."
                            ) {
                                Button("Clear filter") { filterText = "" }
                            }
                        } else {
                            ScrollView {
                                LazyVStack(alignment: .leading, spacing: 10) {
                                    ForEach(filteredMovies) { movie in
                                        MovieResultRow(
                                            model: model,
                                            movie: movie,
                                            currentList: activeList,
                                            onSelectSources: { model.sources(movie) },
                                            onInspect: {
                                                model.detailTarget = MovieDetailTarget(
                                                    movie: movie,
                                                    source: .list(activeList.id)
                                                )
                                            }
                                        )
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private func listHeaderDetails(_ list: TraktCustomList) -> some View {
        HStack(spacing: 10) {
            Text(list.privacy.label.uppercased())
                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                .foregroundStyle(Ink.muted)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Ink.panel, in: RoundedRectangle(cornerRadius: 4))
                .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Ink.line))

            if !list.description.isEmpty {
                Text(list.description)
                    .font(.callout)
                    .foregroundStyle(Ink.muted)
                    .lineLimit(1)
            }

            Spacer()

            if let webURL = list.webURL {
                Link("Open on Trakt ↗", destination: webURL)
                    .font(.caption)
            }
        }
    }
}

private func filterRow(placeholder: String, text: Binding<String>) -> some View {
    HStack(spacing: 8) {
        Image(systemName: "line.3.horizontal.decrease")
            .foregroundStyle(Ink.muted)
        TextField(placeholder, text: text)
            .textFieldStyle(.plain)
            .font(.system(size: 13))
        if !text.wrappedValue.isEmpty {
            Button {
                text.wrappedValue = ""
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(Ink.muted)
            }
            .buttonStyle(.plain)
        }
    }
    .padding(.horizontal, 10)
    .padding(.vertical, 7)
    .background(Ink.panel, in: RoundedRectangle(cornerRadius: 8))
    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Ink.line))
}

private func countHeading(filtered: Int, total: Int) -> String {
    if filtered == total {
        return "\(total) \(total == 1 ? "movie" : "movies")"
    }
    return "\(filtered) of \(total) movies"
}

import AppKit
import SwiftUI

@main
struct KodiDeckApp: App {
    @StateObject private var model = DeckModel()

    var body: some Scene {
        Window("Kodi Deck", id: "deck") {
            DeckView(model: model)
                .frame(minWidth: 840, minHeight: 650)
                .preferredColorScheme(.dark)
                .task { await model.restore() }
        }
        .defaultSize(width: 1020, height: 740)
        .commands {
            CommandMenu("Remote") {
                ForEach(NavigationKey.allCases) { key in
                    Button(key.label) { model.send(key.method) }
                        .keyboardShortcut(key.shortcut, modifiers: [.command, .option])
                        .disabled(model.client == nil)
                }
                Divider()
                Button("Connection…") { model.showConnection = true }
                    .keyboardShortcut(",", modifiers: .command)
                Button("TMDb Settings…") { model.showTMDbSettings = true }
                    .keyboardShortcut(",", modifiers: [.command, .shift])
                Button("Trakt Account…") { model.showTraktSettings = true }
                    .keyboardShortcut("t", modifiers: [.command, .shift])
            }
        }
    }
}

enum Ink {
    static let base = Color(red: 0.075, green: 0.077, blue: 0.088)
    static let panel = Color(red: 0.107, green: 0.111, blue: 0.125)
    static let raised = Color(red: 0.153, green: 0.158, blue: 0.176)
    static let line = Color.white.opacity(0.10)
    static let mint = Color(red: 0.76, green: 0.96, blue: 0.55)
    static let muted = Color(red: 0.66, green: 0.67, blue: 0.70)
}

struct SmallHeading: View {
    let title: String
    init(_ title: String) { self.title = title }
    var body: some View {
        Text(title.uppercased()).font(.system(size: 10, weight: .semibold, design: .monospaced))
            .tracking(1.25).foregroundStyle(Ink.muted)
    }
}

struct DeckView: View {
    @ObservedObject var model: DeckModel

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 11) {
                appLogo
                Text("Kodi Deck").font(.system(size: 18, weight: .bold))
                Spacer()
                Button { model.showTraktSettings = true } label: {
                    HStack(spacing: 7) {
                        Circle().fill(traktDotColor).frame(width: 7, height: 7)
                        Text(traktButtonLabel)
                        Image(systemName: "list.bullet.rectangle")
                    }.font(.system(size: 12)).padding(.horizontal, 12).padding(.vertical, 8)
                        .background(Ink.raised, in: Capsule())
                }.buttonStyle(.plain).help("Configure Trakt account for Watchlist and custom lists")
                Button { model.showTMDbSettings = true } label: {
                    HStack(spacing: 7) {
                        Circle().fill(model.hasTMDbKey ? Ink.mint : Ink.muted).frame(width: 7, height: 7)
                        Text(model.hasTMDbKey ? "TMDb" : "Add TMDb key")
                        Image(systemName: "key")
                    }.font(.system(size: 12)).padding(.horizontal, 12).padding(.vertical, 8)
                        .background(Ink.raised, in: Capsule())
                }.buttonStyle(.plain).help("Configure TMDb API key for cover art and movie info")
                Button { model.showConnection = true } label: {
                    HStack(spacing: 8) {
                        Circle().fill(model.client == nil ? Ink.muted : Ink.mint).frame(width: 7, height: 7)
                        Text(model.connecting ? "Connecting…" : model.client?.endpoint.host ?? "Connect to Kodi")
                        Image(systemName: "slider.horizontal.3")
                    }.padding(.horizontal, 12).padding(.vertical, 8)
                        .background(Ink.raised, in: Capsule())
                }.buttonStyle(.plain).disabled(model.connecting)
            }.padding(.horizontal, 25).frame(height: 63)
            Rectangle().fill(Ink.line).frame(height: 1)
            HStack(spacing: 0) {
                leftPanel
                Rectangle().fill(Ink.line).frame(width: 1)
                RemoteView(model: model).frame(width: 286)
            }
        }
        .background(Ink.base)
        .tint(Ink.mint)
        .sheet(isPresented: $model.showConnection) { ConnectionSheet(model: model) }
        .sheet(isPresented: $model.showTMDbSettings) { TMDbSheet(model: model) }
        .sheet(isPresented: $model.showTraktSettings) { TraktSheet(model: model) }
        .sheet(isPresented: $model.showNewTraktList) { NewTraktListSheet(model: model) }
        .sheet(item: $model.detailTarget) { _ in
            if let movie = model.selectedMovie {
                MovieDetailSheet(model: model, movie: movie) {
                    model.sources(movie)
                }
            }
        }
        .task(id: model.generation) { await model.observeTV() }
    }

    private var traktDotColor: Color {
        if model.hasTraktAuth { return Ink.mint }
        if model.traktNeedsReauth { return .orange }
        return Ink.muted
    }

    private var traktButtonLabel: String {
        if model.hasTraktAuth {
            return model.traktUsername.map { "@\($0)" } ?? "Trakt"
        }
        return model.traktNeedsReauth ? "Reconnect Trakt" : "Connect Trakt"
    }

    @ViewBuilder
    private var appLogo: some View {
        if let image = Bundle.main.url(forResource: "AppLogo", withExtension: "png").flatMap(NSImage.init(contentsOf:))
            ?? NSApp.applicationIconImage {
            Image(nsImage: image)
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .frame(width: 34, height: 34)
        } else {
            Image(systemName: "dot.radiowaves.right").font(.system(size: 21, weight: .bold))
                .foregroundStyle(Ink.base).frame(width: 33, height: 33)
                .background(Ink.mint, in: RoundedRectangle(cornerRadius: 9))
        }
    }

    private var leftPanel: some View {
        VStack(alignment: .leading, spacing: 16) {
            tabBar
            statusBanners
            switch model.activeTab {
            case .search:
                searchContent
            case .watchlist:
                TraktWatchlistView(model: model)
            case .lists:
                TraktListsView(model: model)
            }
        }
        .padding(25)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var tabBar: some View {
        HStack(spacing: 8) {
            ForEach(DeckTab.allCases) { tab in
                let active = model.activeTab == tab
                Button {
                    model.activeTab = tab
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: tabSymbol(tab))
                            .font(.system(size: 11, weight: .semibold))
                        Text(tabTitle(tab))
                    }
                    .font(.system(size: 12, weight: .semibold))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .foregroundStyle(active ? Ink.mint : Ink.muted)
                    .background(active ? Ink.mint.opacity(0.09) : Ink.panel, in: Capsule())
                    .overlay(Capsule().strokeBorder(active ? Ink.mint.opacity(0.5) : Ink.line))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(active ? .isSelected : [])
            }
            Spacer()
        }
    }

    private func tabSymbol(_ tab: DeckTab) -> String {
        switch tab {
        case .search: "magnifyingglass"
        case .watchlist: "bookmark.fill"
        case .lists: "list.bullet.rectangle"
        }
    }

    private func tabTitle(_ tab: DeckTab) -> String {
        switch tab {
        case .search:
            return "Search"
        case .watchlist:
            return model.hasTraktAuth ? "Watchlist (\(model.watchlistItems.count))" : "Watchlist"
        case .lists:
            return model.hasTraktAuth ? "Lists (\(model.traktLists.count))" : "Lists"
        }
    }

    @ViewBuilder
    private var statusBanners: some View {
        if !model.notice.isEmpty {
            HStack(spacing: 8) {
                Label(model.notice, systemImage: "info.circle")
                    .foregroundStyle(Ink.mint).font(.callout).textSelection(.enabled)
                Spacer()
                Button { model.notice = "" } label: {
                    Image(systemName: "xmark").font(.caption).foregroundStyle(Ink.muted)
                }
                .buttonStyle(.plain)
            }
        }
        if !model.traktError.isEmpty {
            HStack(spacing: 10) {
                Label(model.traktError, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange).font(.callout).textSelection(.enabled)
                Spacer()
                Button("Trakt settings") { model.showTraktSettings = true }
                    .controlSize(.small)
                Button { model.traktError = "" } label: {
                    Image(systemName: "xmark").font(.caption).foregroundStyle(Ink.muted)
                }
                .buttonStyle(.plain)
            }
        }
        if !model.tmdbError.isEmpty {
            HStack(spacing: 10) {
                Label(model.tmdbError, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange).font(.callout).textSelection(.enabled)
                Spacer()
                Button("TMDb settings") { model.showTMDbSettings = true }
                    .controlSize(.small)
                Button { model.tmdbError = "" } label: {
                    Image(systemName: "xmark").font(.caption).foregroundStyle(Ink.muted)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var searchContent: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Search movies and TV").font(.system(size: 37, weight: .bold)).tracking(-1.4)
            Picker("Search type", selection: $model.searchKind) {
                ForEach(MediaKind.allCases) { kind in
                    Text(kind.title).tag(kind)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize(horizontal: true, vertical: false)
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").foregroundStyle(Ink.muted)
                TextField("Search by \(model.searchKind.singular) title", text: $model.query)
                    .textFieldStyle(.plain).font(.system(size: 15)).onSubmit { model.search() }
                Button("Search") { model.search() }
                    .buttonStyle(AccentButton()).disabled(!model.ready || model.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || model.searching)
            }.padding(8).padding(.leading, 6).background(Ink.panel, in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Ink.line))
            VStack(alignment: .leading, spacing: 9) {
                HStack {
                    SmallHeading("Search add-on")
                    Spacer()
                    if model.ready {
                        Button("Browse on TV") {
                            let title = model.query.trimmingCharacters(in: .whitespacesAndNewlines)
                            let path = title.isEmpty ? "plugin://\(model.addon.id)/" : model.addon.searchPath(title, kind: model.searchKind)
                            model.send("GUI.ActivateWindow", ["window": "videos", "parameters": [path, "return"]])
                        }.controlSize(.small).help("Open this add-on or title search in Kodi")
                    }
                }
                HStack(spacing: 7) {
                    ForEach(Addon.allCases) { addon in
                        let active = model.addon == addon
                        let available = model.client == nil || model.installed.contains(addon.id)
                        Button {
                            model.addon = addon
                            if !model.query.isEmpty { model.search() }
                        } label: {
                            Text(addon.rawValue).font(.system(size: 12, weight: .semibold))
                                .padding(.horizontal, 12).padding(.vertical, 7)
                                .foregroundStyle(active ? Ink.mint : Ink.muted)
                                .background(active ? Ink.mint.opacity(0.09) : Ink.panel, in: Capsule())
                                .overlay(Capsule().strokeBorder(active ? Ink.mint.opacity(0.5) : Ink.line))
                        }.buttonStyle(.plain).disabled(!available)
                            .help(available ? "Search \(addon.rawValue)" : "\(addon.rawValue) is not enabled on this Kodi device")
                            .accessibilityAddTraits(active ? .isSelected : [])
                    }
                }
            }
            Divider()
            if model.client == nil {
                DeckEmptyState(
                    symbol: "tv",
                    title: "Connect your Fire Stick",
                    message: model.connectionError.isEmpty ? "Connect to Kodi to search its add-ons and control the TV." : model.connectionError
                ) {
                    Button("Set up connection") { model.showConnection = true }.buttonStyle(AccentButton())
                        .disabled(model.connecting)
                }
            } else if !model.ready {
                DeckEmptyState(
                    symbol: "puzzlepiece.extension",
                    title: "No supported add-ons enabled",
                    message: "Enable POV, Umbrella, Red Light or Fen Light in Kodi, then reconnect."
                ) { EmptyView() }
            } else if model.searching {
                DeckEmptyState(
                    symbol: "magnifyingglass",
                    title: "Searching \(model.addon.rawValue)…",
                    message: model.query
                ) { ProgressView().controlSize(.small) }
            } else if model.results.isEmpty {
                DeckEmptyState(
                    symbol: model.searchKind == .movie ? "film.stack" : "tv",
                    title: model.searched ? "No \(model.searchKind.singular)s found" : "Find a \(model.searchKind.singular)",
                    message: model.searched ? "Try a different title or add-on." : "Enter a title to search \(model.addon.rawValue)."
                ) { EmptyView() }
            } else {
                HStack {
                    SmallHeading("\(model.results.count) \(model.results.count == 1 ? "result" : "results")")
                    Spacer()
                    if model.enrichingTMDb {
                        HStack(spacing: 6) {
                            ProgressView().controlSize(.mini)
                            Text("Loading TMDb info…").font(.caption).foregroundStyle(Ink.muted)
                        }
                    }
                }
                if !model.hasTMDbKey {
                    TMDbSetupBanner(model: model)
                }
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        ForEach(model.results) { movie in
                            MovieResultRow(
                                model: model,
                                movie: movie,
                                onSelectSources: { model.sources(movie) },
                                onInspect: { model.detailTarget = MovieDetailTarget(movie: movie, source: .search) }
                            )
                        }
                    }
                }
            }
        }
    }
}

struct AccentButton: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 12, weight: .bold)).foregroundStyle(Ink.base)
            .padding(.horizontal, 13).padding(.vertical, 8)
            .background(Ink.mint, in: RoundedRectangle(cornerRadius: 6))
            .opacity(enabled ? (configuration.isPressed ? 0.75 : 1) : 0.4)
    }
}

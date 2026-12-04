import SwiftUI

private extension MediaKind {
    var resultAction: String { self == .movie ? "Select sources" : "Open on TV" }
}

struct MovieResultRow: View {
    @ObservedObject var model: DeckModel
    let movie: Movie
    var currentList: TraktCustomList? = nil
    let onSelectSources: () -> Void
    let onInspect: () -> Void

    private var isEnriching: Bool { model.enrichingIDs.contains(movie.id) }
    private var inWatchlist: Bool { model.isInWatchlist(movie) }
    private var listMembershipCount: Int { model.listCount(for: movie) }
    private var mutatingWatchlist: Bool { model.isMutatingWatchlist(movie) }

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Button(action: onInspect) {
                TMDbArtwork(
                    url: movie.posterThumbnailURL,
                    cornerRadius: 7,
                    isLoadingMetadata: isEnriching && movie.posterThumbnailURL == nil
                )
                .frame(width: 68, height: 102)
            }
            .buttonStyle(.plain)
            .help("View \(movie.kind.singular) details")
            .accessibilityLabel("\(movie.displayTitle) poster, view details")

            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .top, spacing: 10) {
                    Button(action: onInspect) {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(alignment: .firstTextBaseline, spacing: 7) {
                                Text(movie.displayTitle)
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundStyle(.primary)
                                    .multilineTextAlignment(.leading)
                                if let year = movie.displayYear {
                                    Text(String(year))
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(Ink.muted)
                                }
                            }
                            metadataLine
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    HStack(spacing: 7) {
                        Button(action: onInspect) {
                            Image(systemName: "info.circle")
                                .font(.system(size: 13))
                        }
                        .buttonStyle(.borderless)
                        .foregroundStyle(Ink.muted)
                        .help("View \(movie.kind.singular) details")
                        .accessibilityLabel("Details for \(movie.displayTitle)")

                        watchlistButton
                        listPickerMenu

                        if let currentList {
                            let mutatingCurrent = model.isMutatingList(currentList.id, movie: movie)
                            Button {
                                model.toggleMovie(movie, in: currentList)
                            } label: {
                                if mutatingCurrent {
                                    ProgressView().controlSize(.mini)
                                } else {
                                    Image(systemName: "minus.circle")
                                        .font(.system(size: 13))
                                }
                            }
                            .buttonStyle(.borderless)
                            .foregroundStyle(Ink.muted)
                            .disabled(mutatingCurrent)
                            .help("Remove from \(currentList.name)")
                            .accessibilityLabel("Remove \(movie.displayTitle) from \(currentList.name)")
                        }

                        Button(movie.kind.resultAction, action: onSelectSources)
                            .disabled(model.launching || !model.ready)
                            .help(selectSourcesHelp)
                    }
                    .fixedSize(horizontal: true, vertical: false)
                }

                if !movie.displayPlot.isEmpty {
                    Text(movie.displayPlot)
                        .font(.callout)
                        .foregroundStyle(Ink.muted)
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if let credits = creditsLine {
                    Text(credits)
                        .font(.caption)
                        .foregroundStyle(Ink.muted.opacity(0.85))
                        .lineLimit(1)
                }
            }
        }
        .padding(13)
        .background(Ink.panel, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Ink.line))
    }

    private var selectSourcesHelp: String {
        if model.client == nil { return "Connect to Kodi to open this title on your TV" }
        if !model.ready { return "\(model.addon.rawValue) is not enabled on this Kodi device" }
        return movie.kind == .movie
            ? "Open source picker in \(model.addon.rawValue) on Kodi"
            : "Browse episodes in \(model.addon.rawValue) on Kodi"
    }

    private var watchlistButton: some View {
        Button {
            model.toggleWatchlist(movie)
        } label: {
            if mutatingWatchlist {
                ProgressView()
                    .controlSize(.mini)
                    .frame(width: 15, height: 15)
            } else {
                Image(systemName: inWatchlist ? "bookmark.fill" : "bookmark")
                    .font(.system(size: 13))
            }
        }
        .buttonStyle(.borderless)
        .foregroundStyle(inWatchlist ? Ink.mint : Ink.muted)
        .disabled(mutatingWatchlist)
        .help(watchlistHelp)
        .accessibilityLabel(watchlistHelp)
    }

    private var watchlistHelp: String {
        if !model.hasTraktAuth { return "Connect Trakt to add titles to your Watchlist" }
        return inWatchlist ? "Remove \(movie.displayTitle) from Trakt Watchlist" : "Add \(movie.displayTitle) to Trakt Watchlist"
    }

    private var listPickerMenu: some View {
        Menu {
            TraktListMenuContent(model: model, movie: movie)
        } label: {
            HStack(spacing: 3) {
                Image(systemName: listMembershipCount > 0 ? "text.badge.checkmark" : "text.badge.plus")
                    .font(.system(size: 13))
                if listMembershipCount > 0 {
                    Text("\(listMembershipCount)")
                        .font(.system(size: 10, weight: .bold).monospacedDigit())
                }
            }
            .foregroundStyle(listMembershipCount > 0 ? Ink.mint : Ink.muted)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help(model.hasTraktAuth ? "Add or remove from Trakt lists" : "Connect Trakt to add titles to your lists")
        .accessibilityLabel("Trakt lists for \(movie.displayTitle)")
    }

    @ViewBuilder
    private var metadataLine: some View {
        let rating = movie.displayRating
        let cert = movie.displayCertification
        let runtime = movie.displayRuntime
        let genres = movie.displayGenres
        let hasBadges = rating != nil || cert != nil || runtime != nil || !genres.isEmpty
        if hasBadges {
            HStack(spacing: 7) {
                if let rating {
                    Label(rating, systemImage: "star.fill")
                        .font(.system(size: 11, weight: .semibold).monospacedDigit())
                        .foregroundStyle(Ink.mint)
                        .labelStyle(CompactBadgeLabelStyle())
                }
                if let cert {
                    Text(cert)
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.primary.opacity(0.85))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(Ink.raised, in: RoundedRectangle(cornerRadius: 4))
                        .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Ink.line))
                }
                if let runtime {
                    Text(runtime)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(Ink.muted)
                }
                if !genres.isEmpty {
                    Text(genres.prefix(3).joined(separator: " · "))
                        .font(.caption)
                        .foregroundStyle(Ink.muted)
                        .lineLimit(1)
                }
            }
        } else if isEnriching {
            Text("Fetching TMDb details…")
                .font(.caption)
                .foregroundStyle(Ink.muted.opacity(0.75))
        }
    }

    private var creditsLine: String? {
        guard let tmdb = movie.tmdb else { return nil }
        var parts = [String]()
        if let director = tmdb.director, !director.isEmpty {
            parts.append("Dir. \(director)")
        }
        if !tmdb.cast.isEmpty {
            parts.append(tmdb.cast.prefix(3).joined(separator: ", "))
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

struct TraktListMenuContent: View {
    @ObservedObject var model: DeckModel
    let movie: Movie

    var body: some View {
        if !model.hasTraktAuth {
            Button("Connect Trakt to add to lists…") {
                model.showTraktSettings = true
            }
        } else {
            if model.traktLists.isEmpty {
                Text("No custom lists yet")
            } else {
                ForEach(model.traktLists) { list in
                    let member = model.isInList(list.id, movie: movie)
                    let mutating = model.isMutatingList(list.id, movie: movie)
                    Button {
                        model.toggleMovie(movie, in: list)
                    } label: {
                        if member {
                            Label(list.name, systemImage: "checkmark")
                        } else {
                            Text(list.name)
                        }
                    }
                    .disabled(mutating)
                }
            }
            Divider()
            Button {
                model.beginCreateList(for: movie)
            } label: {
                Label("New list…", systemImage: "plus")
            }
        }
    }
}

private struct CompactBadgeLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 3) {
            configuration.icon.font(.system(size: 9))
            configuration.title
        }
    }
}

struct MovieDetailSheet: View {
    @ObservedObject var model: DeckModel
    let movie: Movie
    let onSelectSources: () -> Void
    @Environment(\.dismiss) private var dismiss

    private var inWatchlist: Bool { model.isInWatchlist(movie) }
    private var mutatingWatchlist: Bool { model.isMutatingWatchlist(movie) }
    private var listMembershipCount: Int { model.listCount(for: movie) }

    var body: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .topTrailing) {
                backdropHeader
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 22))
                        .foregroundStyle(.white.opacity(0.85), Ink.base.opacity(0.75))
                        .padding(14)
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.cancelAction)
                .accessibilityLabel("Close \(movie.kind.singular) details")
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HStack(alignment: .top, spacing: 18) {
                        TMDbArtwork(url: movie.posterLargeURL, cornerRadius: 9)
                            .frame(width: 122, height: 183)
                            .shadow(color: .black.opacity(0.45), radius: 10, y: 4)

                        VStack(alignment: .leading, spacing: 8) {
                            Text(movie.displayTitle)
                                .font(.system(size: 24, weight: .bold))
                                .textSelection(.enabled)

                            if let original = movie.tmdb?.originalTitle {
                                Text(original)
                                    .font(.callout)
                                    .foregroundStyle(Ink.muted)
                            }

                            if let tagline = movie.displayTagline {
                                Text("“\(tagline)”")
                                    .font(.callout.italic())
                                    .foregroundStyle(Ink.mint.opacity(0.9))
                            }

                            detailFacts

                            if !movie.displayGenres.isEmpty {
                                Text(movie.displayGenres.joined(separator: " · "))
                                    .font(.callout)
                                    .foregroundStyle(Ink.muted)
                            }

                            VStack(alignment: .leading, spacing: 9) {
                                HStack(spacing: 10) {
                                    Button(movie.kind.resultAction) {
                                        onSelectSources()
                                        dismiss()
                                    }
                                    .buttonStyle(AccentButton())
                                    .disabled(model.launching || !model.ready)

                                    Button {
                                        model.toggleWatchlist(movie)
                                    } label: {
                                        HStack(spacing: 5) {
                                            if mutatingWatchlist {
                                                ProgressView().controlSize(.mini)
                                            } else {
                                                Image(systemName: inWatchlist ? "bookmark.fill" : "bookmark")
                                            }
                                            Text(inWatchlist ? "In Watchlist" : "Watchlist")
                                        }
                                        .font(.system(size: 12, weight: .medium))
                                        .padding(.horizontal, 11)
                                        .padding(.vertical, 7)
                                        .foregroundStyle(inWatchlist ? Ink.mint : .primary)
                                        .background(inWatchlist ? Ink.mint.opacity(0.12) : Ink.raised, in: RoundedRectangle(cornerRadius: 6))
                                        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(inWatchlist ? Ink.mint.opacity(0.45) : Ink.line))
                                    }
                                    .buttonStyle(.plain)
                                    .disabled(mutatingWatchlist)

                                    Menu {
                                        TraktListMenuContent(model: model, movie: movie)
                                    } label: {
                                        HStack(spacing: 5) {
                                            Image(systemName: listMembershipCount > 0 ? "text.badge.checkmark" : "text.badge.plus")
                                            Text(listMembershipCount > 0 ? "Lists (\(listMembershipCount))" : "Add to list")
                                        }
                                        .font(.system(size: 12, weight: .medium))
                                        .padding(.horizontal, 11)
                                        .padding(.vertical, 7)
                                        .foregroundStyle(listMembershipCount > 0 ? Ink.mint : .primary)
                                        .background(listMembershipCount > 0 ? Ink.mint.opacity(0.12) : Ink.raised, in: RoundedRectangle(cornerRadius: 6))
                                        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(listMembershipCount > 0 ? Ink.mint.opacity(0.45) : Ink.line))
                                    }
                                    .menuStyle(.borderlessButton)
                                    .fixedSize()
                                }

                                HStack(spacing: 12) {
                                    if let tmdbURL = movie.tmdb?.webURL {
                                        Link("TMDb ↗", destination: tmdbURL)
                                            .font(.callout)
                                    }
                                    if let imdbURL = movie.tmdb?.imdbURL ?? movie.effectiveIMDbID.flatMap({ URL(string: "https://www.imdb.com/title/\($0)/") }) {
                                        Link("IMDb ↗", destination: imdbURL)
                                            .font(.callout)
                                    }
                                    if let traktURL = movie.traktWebURL {
                                        Link("Trakt ↗", destination: traktURL)
                                            .font(.callout)
                                    }
                                }
                            }
                            .padding(.top, 4)
                        }
                    }

                    if !movie.displayPlot.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            SmallHeading("Overview")
                            Text(movie.displayPlot)
                                .font(.body)
                                .foregroundStyle(.primary.opacity(0.92))
                                .fixedSize(horizontal: false, vertical: true)
                                .textSelection(.enabled)
                        }
                    }

                    if let tmdb = movie.tmdb, (tmdb.director != nil || !tmdb.cast.isEmpty) {
                        Divider()
                        VStack(alignment: .leading, spacing: 10) {
                            SmallHeading("Credits")
                            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 6) {
                                if let director = tmdb.director {
                                    GridRow {
                                        Text("Director").foregroundStyle(Ink.muted)
                                        Text(director).textSelection(.enabled)
                                    }
                                }
                                if !tmdb.cast.isEmpty {
                                    GridRow {
                                        Text("Cast").foregroundStyle(Ink.muted)
                                        Text(tmdb.cast.joined(separator: ", ")).textSelection(.enabled)
                                    }
                                }
                            }
                            .font(.callout)
                        }
                    }

                    Divider()

                    HStack {
                        Text("Add-on: \(model.addon.rawValue)")
                        if let tmdbID = movie.effectiveTMDbID {
                            Text("· TMDb #\(tmdbID)")
                        }
                        if let traktID = movie.traktID {
                            Text("· Trakt #\(traktID)")
                        }
                        Spacer()
                        if movie.tmdb != nil {
                            Text("Metadata & artwork via TMDB")
                        } else if movie.traktInfo != nil {
                            Text("Metadata via Trakt")
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(Ink.muted)
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 24)
                .padding(.top, movie.backdropURL == nil ? 8 : 0)
            }
        }
        .frame(width: 580, height: 560)
        .background(Ink.panel)
    }

    @ViewBuilder
    private var backdropHeader: some View {
        if let backdropURL = movie.backdropURL {
            ZStack(alignment: .bottom) {
                TMDbArtwork(url: backdropURL, cornerRadius: 0, placeholderSymbol: "film.stack", showBorder: false)
                    .frame(maxWidth: .infinity, minHeight: 158, maxHeight: 158)
                LinearGradient(
                    colors: [Ink.panel.opacity(0.05), Ink.panel.opacity(0.65), Ink.panel],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: 100)
            }
            .frame(height: 158)
        } else {
            Rectangle()
                .fill(LinearGradient(colors: [Ink.raised, Ink.panel], startPoint: .top, endPoint: .bottom))
                .frame(height: 44)
        }
    }

    @ViewBuilder
    private var detailFacts: some View {
        HStack(spacing: 10) {
            if let release = movie.displayReleaseDate {
                Text(release).font(.callout.monospacedDigit()).foregroundStyle(Ink.muted)
            } else if let year = movie.displayYear {
                Text(String(year)).font(.callout.monospacedDigit()).foregroundStyle(Ink.muted)
            }
            if let cert = movie.displayCertification {
                Text(cert)
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Ink.raised, in: RoundedRectangle(cornerRadius: 4))
                    .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Ink.line))
            }
            if let runtime = movie.displayRuntime {
                Text(runtime).font(.callout.monospacedDigit()).foregroundStyle(Ink.muted)
            }
            if let rating = movie.displayRating {
                HStack(spacing: 4) {
                    Image(systemName: "star.fill").font(.system(size: 11)).foregroundStyle(Ink.mint)
                    Text(rating).font(.callout.weight(.semibold).monospacedDigit()).foregroundStyle(Ink.mint)
                    if movie.displayVoteCount > 0 {
                        Text("(\(movie.displayVoteCount.formatted()))")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(Ink.muted)
                    }
                }
            }
        }
    }
}

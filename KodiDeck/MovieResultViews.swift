import SwiftUI

struct MovieSelection: Identifiable, Hashable {
    let id: String
}

struct MovieResultRow: View {
    let movie: Movie
    let isEnriching: Bool
    let launching: Bool
    let onSelectSources: () -> Void
    let onInspect: () -> Void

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
            .help("View movie details")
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

                    HStack(spacing: 6) {
                        Button(action: onInspect) {
                            Image(systemName: "info.circle")
                                .font(.system(size: 13))
                        }
                        .buttonStyle(.borderless)
                        .foregroundStyle(Ink.muted)
                        .help("Movie details")
                        .accessibilityLabel("Details for \(movie.displayTitle)")

                        Button("Select sources", action: onSelectSources)
                            .disabled(launching)
                    }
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

    @ViewBuilder
    private var metadataLine: some View {
        let tmdb = movie.tmdb
        let hasBadges = tmdb?.formattedRating != nil || tmdb?.certification != nil || tmdb?.formattedRuntime != nil || !(tmdb?.genres.isEmpty ?? true)
        if hasBadges {
            HStack(spacing: 7) {
                if let rating = tmdb?.formattedRating {
                    Label(rating, systemImage: "star.fill")
                        .font(.system(size: 11, weight: .semibold).monospacedDigit())
                        .foregroundStyle(Ink.mint)
                        .labelStyle(CompactBadgeLabelStyle())
                }
                if let cert = tmdb?.certification {
                    Text(cert)
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.primary.opacity(0.85))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(Ink.raised, in: RoundedRectangle(cornerRadius: 4))
                        .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Ink.line))
                }
                if let runtime = tmdb?.formattedRuntime {
                    Text(runtime)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(Ink.muted)
                }
                if let genres = tmdb?.genres, !genres.isEmpty {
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

private struct CompactBadgeLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 3) {
            configuration.icon.font(.system(size: 9))
            configuration.title
        }
    }
}

struct MovieDetailSheet: View {
    let movie: Movie
    let addonName: String
    let launching: Bool
    let onSelectSources: () -> Void
    @Environment(\.dismiss) private var dismiss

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
                .accessibilityLabel("Close movie details")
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

                            if let tagline = movie.tmdb?.tagline, !tagline.isEmpty {
                                Text("“\(tagline)”")
                                    .font(.callout.italic())
                                    .foregroundStyle(Ink.mint.opacity(0.9))
                            }

                            detailFacts

                            if let genres = movie.tmdb?.genres, !genres.isEmpty {
                                Text(genres.joined(separator: " · "))
                                    .font(.callout)
                                    .foregroundStyle(Ink.muted)
                            }

                            HStack(spacing: 10) {
                                Button("Select sources") {
                                    onSelectSources()
                                    dismiss()
                                }
                                .buttonStyle(AccentButton())
                                .disabled(launching)

                                if let tmdbURL = movie.tmdb?.webURL {
                                    Link("TMDb ↗", destination: tmdbURL)
                                        .font(.callout)
                                }
                                if let imdbURL = movie.tmdb?.imdbURL ?? movie.effectiveIMDbID.flatMap({ URL(string: "https://www.imdb.com/title/\($0)/") }) {
                                    Link("IMDb ↗", destination: imdbURL)
                                        .font(.callout)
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
                        Text("Add-on: \(addonName)")
                        if let tmdbID = movie.effectiveTMDbID {
                            Text("· TMDb #\(tmdbID)")
                        }
                        Spacer()
                        if movie.tmdb != nil {
                            Text("Metadata & artwork via TMDB")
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
        .frame(width: 560, height: 540)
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
        let tmdb = movie.tmdb
        HStack(spacing: 10) {
            if let release = tmdb?.formattedReleaseDate {
                Text(release).font(.callout.monospacedDigit()).foregroundStyle(Ink.muted)
            } else if let year = movie.displayYear {
                Text(String(year)).font(.callout.monospacedDigit()).foregroundStyle(Ink.muted)
            }
            if let cert = tmdb?.certification {
                Text(cert)
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Ink.raised, in: RoundedRectangle(cornerRadius: 4))
                    .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Ink.line))
            }
            if let runtime = tmdb?.formattedRuntime {
                Text(runtime).font(.callout.monospacedDigit()).foregroundStyle(Ink.muted)
            }
            if let rating = tmdb?.formattedRating {
                HStack(spacing: 4) {
                    Image(systemName: "star.fill").font(.system(size: 11)).foregroundStyle(Ink.mint)
                    Text(rating).font(.callout.weight(.semibold).monospacedDigit()).foregroundStyle(Ink.mint)
                    if let votes = tmdb?.voteCount, votes > 0 {
                        Text("(\(votes.formatted()))")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(Ink.muted)
                    }
                }
            }
        }
    }
}

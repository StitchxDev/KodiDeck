import SwiftUI

@main
struct KodiDeckApp: App {
    @StateObject private var model = DeckModel()

    var body: some Scene {
        Window("Kodi Deck", id: "deck") {
            DeckView(model: model)
                .frame(minWidth: 810, minHeight: 630)
                .preferredColorScheme(.dark)
                .task { await model.restore() }
        }
        .defaultSize(width: 990, height: 730)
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
                Image(systemName: "dot.radiowaves.right").font(.system(size: 21, weight: .bold))
                    .foregroundStyle(Ink.base).frame(width: 33, height: 33)
                    .background(Ink.mint, in: RoundedRectangle(cornerRadius: 9))
                Text("Kodi Deck").font(.system(size: 18, weight: .bold))
                Spacer()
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
                moviePanel
                Rectangle().fill(Ink.line).frame(width: 1)
                RemoteView(model: model).frame(width: 286)
            }
        }
        .background(Ink.base)
        .tint(Ink.mint)
        .sheet(isPresented: $model.showConnection) { ConnectionSheet(model: model) }
        .task(id: model.generation) { await model.observeTV() }
    }

    private var moviePanel: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Movie search").font(.system(size: 37, weight: .bold)).tracking(-1.4)
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").foregroundStyle(Ink.muted)
                TextField("Search by movie title", text: $model.query)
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
                            let path = title.isEmpty ? "plugin://\(model.addon.id)/" : model.addon.searchPath(title)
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
            if !model.notice.isEmpty {
                Label(model.notice, systemImage: "info.circle")
                    .foregroundStyle(Ink.mint).font(.callout).textSelection(.enabled)
            }
            if model.client == nil {
                empty("tv", "Connect your Fire Stick",
                      model.connectionError.isEmpty ? "Connect to Kodi to search its add-ons and control the TV." : model.connectionError) {
                    Button("Set up connection") { model.showConnection = true }.buttonStyle(AccentButton())
                        .disabled(model.connecting)
                }
            } else if !model.ready {
                empty("puzzlepiece.extension", "No supported add-ons enabled", "Enable POV, Umbrella, Red Light or Fen Light in Kodi, then reconnect.") { EmptyView() }
            } else if model.searching {
                empty("magnifyingglass", "Searching \(model.addon.rawValue)…", model.query) { ProgressView().controlSize(.small) }
            } else if model.results.isEmpty {
                empty("film.stack", model.searched ? "No movies found" : "Find a movie",
                      model.searched ? "Try a different title or add-on." : "Search for a title, then open its source picker on the TV.") { EmptyView() }
            } else {
                SmallHeading("\(model.results.count) movie results")
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 9) {
                        ForEach(model.results) { movie in
                            VStack(alignment: .leading, spacing: 7) {
                                HStack(alignment: .firstTextBaseline) {
                                    Text(movie.title).font(.headline)
                                    if let year = movie.year, year > 0 { Text(String(year)).font(.caption.monospacedDigit()).foregroundStyle(Ink.muted) }
                                    Spacer()
                                    Button("Select sources") { model.sources(movie) }.disabled(model.launching)
                                }
                                if !movie.plot.isEmpty { Text(movie.plot).font(.callout).foregroundStyle(Ink.muted).lineLimit(2) }
                            }.padding(13).background(Ink.panel, in: RoundedRectangle(cornerRadius: 9))
                        }
                    }
                }
            }
        }.padding(25).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func empty<Accessory: View>(_ symbol: String, _ title: String, _ message: String,
                                        @ViewBuilder accessory: () -> Accessory) -> some View {
        VStack(spacing: 12) {
            ZStack {
                ForEach(0..<3) { ring in
                    Circle().stroke(Ink.mint.opacity(0.17 - Double(ring) * 0.05), lineWidth: 1)
                        .frame(width: CGFloat(52 + ring * 16), height: CGFloat(52 + ring * 16))
                }
                Image(systemName: symbol).font(.system(size: 21, weight: .medium)).foregroundStyle(Ink.mint)
            }.frame(height: 88).accessibilityHidden(true)
            Text(title).font(.system(size: 20, weight: .semibold))
            Text(message).foregroundStyle(Ink.muted).multilineTextAlignment(.center).frame(maxWidth: 335)
            accessory()
        }.padding(18).frame(maxWidth: .infinity, maxHeight: .infinity)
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

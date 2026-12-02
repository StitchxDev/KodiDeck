import AppKit
import SwiftUI

final class ArtworkCache: @unchecked Sendable {
    static let shared = ArtworkCache()

    private let memory = NSCache<NSURL, NSImage>()
    private let session: URLSession
    private let lock = NSLock()
    private var inFlight: [URL: Task<NSImage?, Never>] = [:]

    private init() {
        memory.countLimit = 200
        let config = URLSessionConfiguration.default
        config.urlCache = URLCache(memoryCapacity: 32 * 1024 * 1024, diskCapacity: 120 * 1024 * 1024)
        config.requestCachePolicy = .returnCacheDataElseLoad
        config.timeoutIntervalForRequest = 20
        session = URLSession(configuration: config)
    }

    func cachedImage(for url: URL) -> NSImage? {
        memory.object(forKey: url as NSURL)
    }

    func loadImage(from url: URL) async -> NSImage? {
        if let hit = cachedImage(for: url) { return hit }
        guard url.scheme?.lowercased() == "https" else { return nil }

        let task: Task<NSImage?, Never> = lock.withLock {
            if let existing = inFlight[url] { return existing }
            let created = Task<NSImage?, Never> { [session, memory] in
                defer {
                    self.lock.withLock { _ = self.inFlight.removeValue(forKey: url) }
                }
                do {
                    let (data, response) = try await session.data(from: url)
                    let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                    guard (200..<300).contains(status), !Task.isCancelled,
                          let image = NSImage(data: data) else { return nil }
                    memory.setObject(image, forKey: url as NSURL)
                    return image
                } catch {
                    return nil
                }
            }
            inFlight[url] = created
            return created
        }

        return await task.value
    }
}

struct TMDbArtwork: View {
    let url: URL?
    var cornerRadius: CGFloat = 7
    var placeholderSymbol: String = "film"
    var isLoadingMetadata: Bool = false
    var showBorder: Bool = true

    @State private var loadedURL: URL?
    @State private var loadedImage: NSImage?
    @State private var fetching = false

    private var activeImage: NSImage? {
        guard let url else { return nil }
        if loadedURL == url, let loadedImage { return loadedImage }
        return ArtworkCache.shared.cachedImage(for: url)
    }

    var body: some View {
        Ink.raised
            .overlay {
                if let image = activeImage {
                    Image(nsImage: image)
                        .resizable()
                        .scaledToFill()
                        .transition(.opacity)
                } else if fetching || isLoadingMetadata {
                    ProgressView()
                        .controlSize(.small)
                        .opacity(0.65)
                } else {
                    Image(systemName: placeholderSymbol)
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(Ink.muted.opacity(0.55))
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
            .overlay {
                if showBorder {
                    RoundedRectangle(cornerRadius: cornerRadius)
                        .strokeBorder(Ink.line)
                }
            }
        .task(id: url) {
            guard let url else {
                loadedURL = nil
                loadedImage = nil
                fetching = false
                return
            }
            if let cached = ArtworkCache.shared.cachedImage(for: url) {
                loadedURL = url
                loadedImage = cached
                fetching = false
                return
            }
            fetching = true
            let image = await ArtworkCache.shared.loadImage(from: url)
            guard !Task.isCancelled else { return }
            fetching = false
            loadedURL = url
            loadedImage = image
        }
    }
}

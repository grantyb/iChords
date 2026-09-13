import SwiftUI

/// Artwork is downloaded once, when a song is added, and kept on the phone from then on.
/// Album art never changes for a given URL, so nothing is invalidated. Files live in
/// Application Support rather than Caches so the system won't reclaim them, and a
/// cached image is read synchronously, letting views draw it on their first frame.
@MainActor
final class ImageCache {
    static let shared = ImageCache()

    private let memory = NSCache<NSURL, UIImage>()
    private let directory: URL
    /// In-flight downloads, so the same artwork is fetched once however many views ask.
    private var downloads: [URL: Task<UIImage?, Never>] = [:]

    private init() {
        memory.countLimit = 300
        directory = URL.applicationSupportDirectory.appending(path: "Artwork")
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    /// The stored image, from memory or straight off disk. Nil only if it was never
    /// downloaded, in which case a view should ask `image(for:)` to fetch it.
    func stored(_ url: URL) -> UIImage? {
        if let image = memory.object(forKey: url as NSURL) { return image }
        guard let data = try? Data(contentsOf: fileURL(for: url)), let image = UIImage(data: data) else { return nil }
        return store(image, for: url)
    }

    func image(for url: URL) async -> UIImage? {
        if let image = stored(url) { return image }
        if let download = downloads[url] { return await download.value }
        let download = Task { await fetch(url) }
        downloads[url] = download
        let image = await download.value
        downloads[url] = nil
        return image
    }

    /// Downloads the artwork now so it is on the phone before it's ever displayed.
    func prefetch(_ url: URL?) {
        guard let url, stored(url) == nil else { return }
        Task { _ = await image(for: url) }
    }

    private func fetch(_ url: URL) async -> UIImage? {
        guard let data = try? await URLSession.shared.data(from: url).0,
              let image = UIImage(data: data) else { return nil }
        try? data.write(to: fileURL(for: url), options: .atomic)
        return store(image, for: url)
    }

    @discardableResult
    private func store(_ image: UIImage, for url: URL) -> UIImage {
        memory.setObject(image, forKey: url as NSURL)
        return image
    }

    /// A file name safe for any URL: a hash of it, which is enough since we never enumerate.
    private func fileURL(for url: URL) -> URL {
        directory.appending(path: String(format: "%016llx", UInt64(bitPattern: Int64(url.absoluteString.stableHash))))
    }
}

private extension String {
    /// A hash that is stable across launches, unlike `hashValue`.
    var stableHash: Int {
        var hash = 5381
        for byte in utf8 { hash = (hash &* 33) &+ Int(byte) }
        return hash
    }
}

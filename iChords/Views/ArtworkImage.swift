import SwiftUI

/// Album art drawn from `ImageCache`. Anything downloaded before is read straight off
/// the phone on the first frame, so the library shows its covers immediately at launch;
/// only artwork never seen before is fetched, and then kept.
struct ArtworkImage<Placeholder: View>: View {
    let url: URL?
    var contentMode: ContentMode = .fill
    @ViewBuilder let placeholder: () -> Placeholder

    /// The image together with the URL it was loaded for. The two have to travel
    /// together: rows and headers are reused as their song changes, so an image held
    /// on its own outlives the URL it belongs to and the old cover stays on screen.
    @State private var loaded: Loaded?

    private struct Loaded {
        let url: URL
        let image: UIImage
    }

    var body: some View {
        content
            .task(id: url) { await load() }
    }

    @ViewBuilder
    private var content: some View {
        if let image = currentImage {
            Image(uiImage: image).resizable().aspectRatio(contentMode: contentMode)
        } else {
            placeholder()
        }
    }

    /// The loaded image if it is this URL's, otherwise whatever the cache already
    /// holds, which is what lets a known cover draw on the very first frame.
    private var currentImage: UIImage? {
        if let loaded, loaded.url == url { return loaded.image }
        return url.flatMap { ImageCache.shared.stored($0) }
    }

    private func load() async {
        guard let url else { return }
        if let image = ImageCache.shared.stored(url) {
            loaded = Loaded(url: url, image: image)
            return
        }
        // A prefetch of the same artwork may have landed it while this was in flight.
        let fetched = await ImageCache.shared.image(for: url)
        if let image = fetched ?? ImageCache.shared.stored(url) {
            loaded = Loaded(url: url, image: image)
        }
    }
}

extension ArtworkImage where Placeholder == Color {
    /// The common case: a plain surface-coloured square while the art loads.
    init(url: URL?, contentMode: ContentMode = .fill) {
        self.init(url: url, contentMode: contentMode) { Color(.tertiarySystemBackground) }
    }
}

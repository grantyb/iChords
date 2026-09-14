import SwiftUI

/// Album art drawn from `ImageCache`. Anything downloaded before is read straight off
/// the phone on the first frame, so the library shows its covers immediately at launch;
/// only artwork never seen before is fetched, and then kept.
struct ArtworkImage<Placeholder: View>: View {
    let url: URL?
    var contentMode: ContentMode = .fill
    @ViewBuilder let placeholder: () -> Placeholder

    @State private var image: UIImage?

    var body: some View {
        content
            .task(id: url) { await load() }
    }

    @ViewBuilder
    private var content: some View {
        if let image = image ?? storedImage {
            Image(uiImage: image).resizable().aspectRatio(contentMode: contentMode)
        } else {
            placeholder()
        }
    }

    private var storedImage: UIImage? { url.flatMap { ImageCache.shared.stored($0) } }

    private func load() async {
        guard let url, image == nil, storedImage == nil else { return }
        image = await ImageCache.shared.image(for: url)
    }
}

extension ArtworkImage where Placeholder == Color {
    /// The common case: a plain surface-coloured square while the art loads.
    init(url: URL?, contentMode: ContentMode = .fill) {
        self.init(url: url, contentMode: contentMode) { Color(.tertiarySystemBackground) }
    }
}

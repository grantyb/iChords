import SwiftUI

/// The chord sheet's header: the sleeve at full width, dissolving into the page over
/// its lower third, with the song's names and chords sitting in the quiet the fade
/// leaves behind. Nothing is laid over the artwork, so the type takes ordinary label
/// colours and the header reads the same in either appearance.
struct SongHeroHeader: View {
    let song: Song
    let parsed: ParsedSong
    let chords: [String]
    let onChordTap: (String) -> Void
    let onArtworkTap: (ArtworkPresentation) -> Void
    let onEditDetails: () -> Void

    /// How far the names hang below the sleeve. The header is this plus the sleeve,
    /// which is as wide as the screen and square — about 54% of a 6.3" phone.
    private static let namesDrop: CGFloat = 68

    private var artworkUrl: URL? { song.artworkUrl.flatMap(URL.init) }

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            cover.padding(.bottom, Self.namesDrop)
            names
        }
        .padding(.bottom, 8)
    }

    // MARK: - Cover

    @ViewBuilder
    private var cover: some View {
        if let artworkUrl {
            Color.clear
                .aspectRatio(1, contentMode: .fit)
                .overlay { ArtworkImage(url: artworkUrl) }
                .clipped()
                .mask { dissolve }
                .overlay { artworkTapTarget(artworkUrl) }
        }
    }

    /// Opaque down to a little past half, then away to nothing, so the sleeve's lower
    /// edge never draws a line across the screen.
    private var dissolve: LinearGradient {
        LinearGradient(
            stops: [
                .init(color: .black, location: 0),
                .init(color: .black, location: 0.55),
                .init(color: .black.opacity(0), location: 1),
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    /// Measures the sleeve's screen frame at the moment of the tap so the viewer
    /// zooms out of exactly where it is.
    private func artworkTapTarget(_ url: URL) -> some View {
        GeometryReader { proxy in
            Color.clear.contentShape(.rect).onTapGesture {
                onArtworkTap(ArtworkPresentation(url: url, sourceFrame: proxy.frame(in: .global)))
            }
        }
    }

    // MARK: - Names

    private var names: some View {
        VStack(alignment: .leading, spacing: 10) {
            titles
            chordPalette
        }
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Either name opens the rename alert.
    private var titles: some View {
        VStack(alignment: .leading, spacing: 2) {
            Button(action: onEditDetails) {
                Text(parsed.title ?? song.title)
                    .font(.title2.bold())
                    .lineLimit(2)
            }
            .accessibilityHint("Edit the song's title")
            Button(action: onEditDetails) {
                Text(parsed.artist ?? song.artist)
                    .font(.headline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .accessibilityHint("Edit the artist's name")
        }
        .buttonStyle(.plain)
        .multilineTextAlignment(.leading)
    }

    @ViewBuilder
    private var chordPalette: some View {
        if !chords.isEmpty {
            FlowLayout(spacing: 4) {
                ForEach(chords, id: \.self) { chord in
                    ChordChip(symbol: chord) { onChordTap(chord) }
                }
            }
        }
    }
}

/// A tappable chord symbol, as shown in the hero palette and the line editor.
struct ChordChip: View {
    let symbol: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(symbol)
                .font(.system(.caption2, design: .monospaced).bold())
                .foregroundStyle(Theme.accent)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.tint(Theme.accent.opacity(0.2)), in: .capsule)
    }
}

import SwiftUI

/// The chord sheet's header: cover art, titles and the song's chords. It fills the
/// top half of the sheet so the first lines of the song sit mid-screen when playback
/// starts, rather than scrolling straight off the top.
struct SongHeroHeader: View {
    let song: Song
    let parsed: ParsedSong
    let chords: [String]
    let onChordTap: (String) -> Void
    let onArtworkTap: (ArtworkPresentation) -> Void
    let onEditDetails: (SongDetailsEditor.Field) -> Void

    private var artworkUrl: URL? { song.artworkUrl.flatMap(URL.init) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Spacer(minLength: 0)
            artwork
            titles
            chordPalette
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .containerRelativeFrame(.vertical, alignment: .bottom) { height, _ in height / 2 }
        .background(alignment: .center) { backdrop }
        .clipShape(.rect(bottomLeadingRadius: 12, bottomTrailingRadius: 12))
        .padding(.bottom, 8)
    }

    @ViewBuilder
    private var artwork: some View {
        if let artworkUrl {
            ArtworkImage(url: artworkUrl)
                .frame(width: 120, height: 120)
                .clipShape(.rect(cornerRadius: 14))
                .shadow(radius: 10)
                .overlay { artworkTapTarget(artworkUrl) }
        }
    }

    /// Measures the thumbnail's screen frame at the moment of the tap so the viewer
    /// zooms out of exactly where it is.
    private func artworkTapTarget(_ url: URL) -> some View {
        GeometryReader { proxy in
            Color.clear.contentShape(.rect).onTapGesture {
                onArtworkTap(ArtworkPresentation(url: url, sourceFrame: proxy.frame(in: .global)))
            }
        }
    }

    /// Either name opens the details editor on the one that was tapped.
    private var titles: some View {
        VStack(alignment: .leading, spacing: 2) {
            Button { onEditDetails(.title) } label: {
                Text(parsed.title ?? song.title)
                    .font(.title2.bold())
                    .lineLimit(2)
            }
            .accessibilityHint("Edit the song's title")
            Button { onEditDetails(.artist) } label: {
                Text(parsed.artist ?? song.artist)
                    .font(.headline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .accessibilityHint("Edit the artist's name")
        }
        .buttonStyle(.plain)
        .multilineTextAlignment(.leading)
        .foregroundStyle(.white)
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

    /// The cover art, blurred and darkened, so the titles have something to sit on.
    @ViewBuilder
    private var backdrop: some View {
        if let artworkUrl {
            ArtworkImage(url: artworkUrl) { Color.clear }
                .scaleEffect(1.2)
                .blur(radius: 30)
                .overlay {
                    LinearGradient(colors: [.black.opacity(0.45), .black.opacity(0.85)],
                                   startPoint: .top, endPoint: .bottom)
                }
                .clipped()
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

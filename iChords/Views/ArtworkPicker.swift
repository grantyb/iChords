import SwiftUI

/// The covers iTunes has for a song, so a lullaby tribute picked by its search
/// ranking can be swapped for the record the song actually came from.
struct ArtworkPicker: View {
    @Environment(\.dismiss) private var dismiss

    let song: Song
    let onChoose: (ArtworkOption) -> Void

    @State private var options: [ArtworkOption] = []
    @State private var loading = true

    private let columns = [GridItem(.adaptive(minimum: 150), spacing: 14)]

    var body: some View {
        NavigationStack {
            content
                .navigationTitle("Choose artwork")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                }
        }
        .task { await load() }
    }

    @ViewBuilder
    private var content: some View {
        if loading {
            ProgressView()
        } else if options.isEmpty {
            ContentUnavailableView(
                "No artwork found",
                systemImage: "photo.on.rectangle",
                description: Text("iTunes has nothing for \(song.artist) — \(song.title).")
            )
        } else {
            grid
        }
    }

    private var grid: some View {
        ScrollView {
            LazyVGrid(columns: columns, spacing: 18) {
                ForEach(options) { option in
                    cover(option)
                }
            }
            .padding(16)
        }
    }

    private func cover(_ option: ArtworkOption) -> some View {
        Button {
            onChoose(option)
            dismiss()
        } label: {
            VStack(alignment: .leading, spacing: 7) {
                thumbnail(option)
                VStack(alignment: .leading, spacing: 1) {
                    Text(option.album).font(.subheadline.weight(.medium)).lineLimit(2)
                    Text(caption(option)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(option.album), \(caption(option))")
    }

    private func thumbnail(_ option: ArtworkOption) -> some View {
        ArtworkImage(url: URL(string: option.thumbnailUrl))
            .aspectRatio(1, contentMode: .fit)
            .clipShape(.rect(cornerRadius: 10))
            .overlay { if isCurrent(option) { currentBadge } }
    }

    /// The cover already saved against the song, so it reads as the one in use rather
    /// than just another option.
    private var currentBadge: some View {
        RoundedRectangle(cornerRadius: 10)
            .strokeBorder(Theme.accent, lineWidth: 3)
            .overlay(alignment: .bottomTrailing) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.title3)
                    .foregroundStyle(.white, Theme.accent)
                    .padding(6)
            }
    }

    private func isCurrent(_ option: ArtworkOption) -> Bool { option.url == song.artworkUrl }

    private func caption(_ option: ArtworkOption) -> String {
        [option.artist, option.year].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private func load() async {
        options = await ITunesService.artworkOptions(artist: song.artist, title: song.title)
        loading = false
    }
}

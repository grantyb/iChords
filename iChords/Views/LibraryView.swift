import SwiftUI
import SwiftData

enum SortOption: String, Codable, CaseIterable, Identifiable {
    case lastPlayedDesc = "Last played (newest)"
    case lastPlayedAsc = "Last played (oldest)"
    case mostPlayed = "Most played"
    case leastPlayed = "Least played"
    case artist = "Artist"
    case songName = "Song name"

    var id: String { rawValue }

    /// The names this sort reads by, filed the way a shelf would file them.
    func order(_ songs: [Song]) -> [Song] {
        switch self {
        case .artist: songs.sorted { $0.shelfKey < $1.shelfKey }
        case .songName: songs.sorted { $0.title.shelfKey < $1.title.shelfKey }
        default: songs
        }
    }

    /// The store can only order by stored values, so the two name sorts are finished
    /// in memory; these keep the rows from jumping while that happens.
    var descriptors: [SortDescriptor<Song>] {
        switch self {
        case .lastPlayedDesc: [SortDescriptor(\.lastPlayedAt, order: .reverse)]
        case .lastPlayedAsc: [SortDescriptor(\.lastPlayedAt, order: .forward)]
        case .mostPlayed: [SortDescriptor(\.sessionCount, order: .reverse), SortDescriptor(\.title)]
        case .leastPlayed: [SortDescriptor(\.sessionCount, order: .forward), SortDescriptor(\.title)]
        case .artist: [SortDescriptor(\.artist), SortDescriptor(\.title)]
        case .songName: [SortDescriptor(\.title)]
        }
    }
}

struct LibraryView: View {
    @Environment(AppState.self) private var appState
    @State private var showSearch = false

    var body: some View {
        SongList(sort: appState.sortOption, favouritesOnly: appState.favouritesOnly) {
            showSearch = true
        }
        .navigationTitle("Chords")
        .toolbar { toolbar }
        .sheet(isPresented: $showSearch) { SearchView() }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) { sortMenu }
        ToolbarSpacer(.flexible, placement: .topBarTrailing)
        ToolbarItem(placement: .topBarTrailing) { favouritesToggle }
        ToolbarItem(placement: .topBarTrailing) {
            Button("Add song", systemImage: "plus") { showSearch = true }
        }
    }

    private var sortMenu: some View {
        @Bindable var state = appState
        return Menu {
            Picker("Sort by", selection: $state.sortOption) {
                ForEach(SortOption.allCases) { Text($0.rawValue).tag($0) }
            }
        } label: {
            Label("Sort by", systemImage: "arrow.up.arrow.down")
        }
    }

    private var favouritesToggle: some View {
        @Bindable var state = appState
        return Toggle(isOn: $state.favouritesOnly) {
            Label("Favourites only", systemImage: appState.favouritesOnly ? "heart.fill" : "heart")
        }
        .toggleStyle(.button)
        .tint(appState.favouritesOnly ? Theme.favourite : nil)
    }
}

/// The songs themselves. A separate view so the fetch can be rebuilt whenever the
/// sort or the favourites filter changes.
private struct SongList: View {
    @Environment(SongFileSync.self) private var fileSync
    @Query private var songs: [Song]
    private let sort: SortOption
    private let favouritesOnly: Bool
    private let onAdd: () -> Void

    @State private var choosingArtworkFor: Song?

    private var leads: SongRow.Lead { sort == .artist ? .artist : .title }

    init(sort: SortOption, favouritesOnly: Bool, onAdd: @escaping () -> Void) {
        self.sort = sort
        self.favouritesOnly = favouritesOnly
        self.onAdd = onAdd
        _songs = Query(
            filter: #Predicate<Song> { $0.deletedAt == nil && (!favouritesOnly || $0.isFavourite) },
            sort: sort.descriptors
        )
    }

    var body: some View {
        List {
            ForEach(sort.order(songs)) { song in
                NavigationLink(value: song.id) { SongRow(song: song, leads: leads) }
                    .swipeActions(edge: .leading) { favouriteButton(song) }
                    .swipeActions(edge: .trailing) { deleteButton(song) }
                    .contextMenu { artworkButton(song) }
            }
        }
        .listStyle(.plain)
        .refreshable { await fileSync.refreshAllAndWait(patience: .seconds(8)) }
        .sheet(item: $choosingArtworkFor) { song in
            ArtworkPicker(song: song, onChoose: song.useArtwork)
        }
        .overlay { if songs.isEmpty { emptyState } }
    }

    @ViewBuilder
    private var emptyState: some View {
        if favouritesOnly {
            ContentUnavailableView("No favourites yet",
                                   systemImage: "heart",
                                   description: Text("Swipe a song to keep it here."))
        } else {
            ContentUnavailableView {
                Label("Your chord library is empty", systemImage: "guitars")
            } description: {
                Text("Find a song and play along with its chords.")
            } actions: {
                Button("Add your first song", action: onAdd)
                    .buttonStyle(.glassProminent)
            }
        }
    }

    private func artworkButton(_ song: Song) -> some View {
        Button("Choose Artwork…", systemImage: "photo.on.rectangle") {
            choosingArtworkFor = song
        }
    }

    private func favouriteButton(_ song: Song) -> some View {
        Button("Favourite", systemImage: song.isFavourite ? "heart.slash" : "heart") {
            song.toggleFavourite()
        }
        .tint(Theme.favourite)
    }

    private func deleteButton(_ song: Song) -> some View {
        Button("Delete", systemImage: "trash", role: .destructive) {
            song.deletedAt = Date()
        }
    }
}

private extension Song {
    /// Artist first, then title, both filed ignoring a leading article.
    var shelfKey: (String, String) { (artist.shelfKey, title.shelfKey) }
}

extension String {
    /// The string as a library would file it: a leading "the", "a" or "an" is ignored,
    /// so The Cure sits under C.
    var shelfKey: String {
        let folded = lowercased()
        for article in ["the ", "an ", "a "] where folded.hasPrefix(article) {
            return String(folded.dropFirst(article.count))
        }
        return folded
    }
}

private struct SongRow: View {
    /// Which of the two names the row is being read down, so sorting by artist puts
    /// the artist where the eye is already scanning.
    enum Lead { case title, artist }

    let song: Song
    let leads: Lead

    private var names: (lead: String, follow: String) {
        switch leads {
        case .title: (song.title, song.artist)
        case .artist: (song.artist, song.title)
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            artwork
            VStack(alignment: .leading, spacing: 2) {
                Text(names.lead)
                    .fontWeight(.semibold)
                    .lineLimit(1)
                Text(names.follow)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                playHistory
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 4)
    }

    /// Play count and last played on one line, so the title keeps the row's width
    /// rather than competing with a column on the right.
    private var playHistory: some View {
        HStack(spacing: 4) {
            if song.sessionCount > 0 {
                Text("^[\(song.sessionCount) play](inflect: true)")
            }
            if let lastPlayed = song.lastPlayedAt {
                if song.sessionCount > 0 { Text("·") }
                Text(lastPlayed, format: .relative(presentation: .numeric, unitsStyle: .abbreviated))
            }
        }
        .font(.caption)
        .foregroundStyle(.tertiary)
        .lineLimit(1)
    }

    private var artwork: some View {
        ArtworkImage(url: song.artworkUrl.flatMap(URL.init))
            .frame(width: 52, height: 52)
            .clipShape(.rect(cornerRadius: 8))
            .overlay(alignment: .bottomTrailing) { favouriteBadge }
    }

    @ViewBuilder
    private var favouriteBadge: some View {
        if song.isFavourite {
            Image(systemName: "heart.fill")
                .font(.caption2)
                .foregroundStyle(Theme.favourite)
                .padding(3)
                .background(.regularMaterial, in: .circle)
                .offset(x: 4, y: 4)
        }
    }
}

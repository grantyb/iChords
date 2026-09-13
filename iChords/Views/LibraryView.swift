import SwiftUI
import SwiftData

enum SortOption: String, CaseIterable {
    case lastPlayedDesc = "Last played (newest)"
    case lastPlayedAsc = "Last played (oldest)"
    case mostPlayed = "Most played"
    case leastPlayed = "Least played"
    case artist = "Artist"
    case songName = "Song name"
}

struct LibraryView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(AppState.self) private var appState
    @Environment(SongFileSync.self) private var fileSync
    @State private var songs: [Song] = []
    @State private var showSortMenu = false
    @State private var hasFavourites = false

    var body: some View {
        @Bindable var state = appState
        VStack(spacing: 0) {
            header
            if !songs.isEmpty || appState.favouritesOnly {
                controls
            }
            songList
        }
        .background(Theme.bg)
        .onAppear { loadSongs() }
        .onChange(of: appState.sortOption) { loadSongs() }
        .onChange(of: appState.favouritesOnly) { loadSongs() }
        .onChange(of: appState.showSearch) {
            if !appState.showSearch { loadSongs() }
        }
        .sheet(isPresented: $state.showSearch) {
            NavigationStack {
                SearchView()
            }
        }
    }

    /// A plain drop-down: an anchored popover rather than a system Menu, whose iOS 26
    /// morphing dismissal hid and clipped the label. The label is sized to the widest
    /// option so it never resizes.
    private var sortMenu: some View {
        Button { showSortMenu = true } label: { sortLabel }
            .popover(isPresented: $showSortMenu, arrowEdge: .top) { sortOptions }
    }

    private var sortOptions: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(SortOption.allCases, id: \.self) { option in
                Button {
                    appState.sortOption = option
                    appState.save()
                    showSortMenu = false
                } label: {
                    HStack {
                        Text(option.rawValue).foregroundColor(Theme.text).lineLimit(1).fixedSize()
                        Spacer(minLength: 24)
                        Image(systemName: "checkmark")
                            .foregroundColor(Theme.accent)
                            .opacity(appState.sortOption == option ? 1 : 0)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                }
                if option != SortOption.allCases.last { Divider().overlay(Theme.surface2) }
            }
        }
        .fixedSize()
        .presentationCompactAdaptation(.popover)
        .presentationBackground(Theme.surface)
    }

    private var sortLabel: some View {
        HStack(spacing: 4) {
            ZStack(alignment: .leading) {
                ForEach(SortOption.allCases, id: \.self) { Text($0.rawValue).hidden() }
                Text(appState.sortOption.rawValue).foregroundColor(Theme.text)
            }
            .font(.subheadline)
            Image(systemName: "chevron.down")
                .font(.caption)
                .foregroundColor(Theme.textDim)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Theme.surface)
        .cornerRadius(6)
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Theme.surface2, lineWidth: 1))
    }

    private var addButton: some View {
        Button {
            appState.showSearch = true
            appState.save()
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "plus")
                    .font(.subheadline.weight(.bold))
                Text("Add")
                    .font(.subheadline.weight(.semibold))
            }
            .foregroundColor(.black)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(Theme.accent)
            .cornerRadius(20)
        }
    }

    private var header: some View {
        HStack {
            Image(systemName: "music.note.list")
                .font(.title.weight(.bold))
                .foregroundColor(Theme.accent)
            Text("Chords")
                .font(.largeTitle.bold())
                .foregroundColor(Theme.text)

            Spacer()

            addButton
        }
        .padding(.horizontal, 16)
        .padding(.top, 16)
        .padding(.bottom, 12)
    }

    private var controls: some View {
        HStack(spacing: 8) {
            sortMenu

            Spacer()

            if hasFavourites {
                Button {
                    appState.favouritesOnly.toggle()
                    appState.save()
                } label: {
                    Image(systemName: appState.favouritesOnly ? "heart.fill" : "heart")
                        .foregroundColor(appState.favouritesOnly ? Theme.heartRed : Theme.textDim)
                        .font(.title3)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 12)
    }

    private var songList: some View {
        Group {
            if songs.isEmpty && !appState.favouritesOnly {
                GeometryReader { geo in
                    let φ: CGFloat = 1.618
                    VStack(spacing: 0) {
                        // Icon + heading in the upper portion of the screen
                        Spacer().frame(height: geo.size.height * 0.18)

                        VStack(spacing: 14) {
                            Image(systemName: "guitars")
                                .font(.system(size: 80))
                                .foregroundColor(Theme.accent.opacity(0.2))

                            Text("Your chord library is empty")
                                .font(.headline)
                                .foregroundColor(Theme.text)
                        }
                        .frame(maxWidth: .infinity)

                        Spacer()

                        // CTA at the golden mean (~61.8% from top)
                        Button {
                            appState.showSearch = true
                            appState.save()
                        } label: {
                            Text("Add your first song")
                                .font(.subheadline.weight(.semibold))
                                .foregroundColor(.white)
                                .padding(.horizontal, 24)
                                .padding(.vertical, 12)
                                .background(Color.blue)
                                .cornerRadius(22)
                        }

                        // Bottom spacer = height / φ² ≈ 38.2% of height
                        Spacer().frame(height: geo.size.height / φ / φ)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if songs.isEmpty && appState.favouritesOnly {
                VStack {
                    Spacer()
                    Text("No favourites yet.")
                        .foregroundColor(Theme.textDim)
                    Spacer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(songs) { song in
                        ZStack {
                            // A hidden link keeps the row tappable without a chevron.
                            NavigationLink(value: song.id) { EmptyView() }.opacity(0)
                            songRow(song)
                        }
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) {
                                deleteSong(song)
                            } label: {
                                Label("Delete", systemImage: "trash")
                            }
                        }
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                        .listRowInsets(EdgeInsets(top: 3, leading: 16, bottom: 3, trailing: 16))
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .refreshable { await fileSync.refreshAllAndWait(patience: .seconds(8)) }
            }
        }
    }

    private func deleteSong(_ song: Song) {
        song.deletedAt = Date()
        loadSongs()
    }

    private func songRow(_ song: Song) -> some View {
        HStack(spacing: 10) {
            artwork(song)
            VStack(alignment: .leading, spacing: 2) {
                Text(song.title)
                    .fontWeight(.semibold)
                    .foregroundColor(Theme.text)
                    .lineLimit(1)
                Text(song.artist)
                    .font(.subheadline)
                    .foregroundColor(Theme.textDim)
                    .lineLimit(1)
            }
            .layoutPriority(1)
            Spacer(minLength: 8)
            lastPlayedLabel(song)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(Theme.surface)
        .cornerRadius(10)
    }

    /// Wraps rather than pushing the title: the title has the higher layout priority, so
    /// "48m ago" becomes two lines before the title gives up any width. The minimum width
    /// is one word wide, so it wraps between words rather than mid-word.
    @ViewBuilder
    private func lastPlayedLabel(_ song: Song) -> some View {
        if let lastPlayed = song.lastPlayedAt {
            Text(formatTimeAgo(lastPlayed))
                .font(.caption2)
                .foregroundColor(Theme.textDim)
                .multilineTextAlignment(.trailing)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
                .frame(minWidth: 30, alignment: .trailing)
                .layoutPriority(-1)
        }
    }

    /// Cover art with one badge in its bottom-left corner carrying both the play count
    /// and whether the song is a favourite.
    private func artwork(_ song: Song) -> some View {
        coverImage(song)
            .frame(width: 52, height: 52)
            .cornerRadius(6)
            .overlay(alignment: .bottomLeading) { playCountBadge(song) }
    }

    private func coverImage(_ song: Song) -> some View {
        ArtworkImage(url: song.artworkUrl.flatMap(URL.init))
    }

    /// Tap to favourite: the count sits in a heart when it is one, a dark disc otherwise.
    private func playCountBadge(_ song: Song) -> some View {
        Button {
            song.toggleFavourite()
        } label: {
            ZStack {
                badgeShape(song)
                Text("\(song.sessionCount)")
                    .font(.system(size: 10, weight: .bold))
                    .monospacedDigit()
                    .foregroundColor(.white)
                    .offset(y: song.isFavourite ? -1 : 0)
            }
            .frame(width: 22, height: 22)
            .padding(2)
        }
        .buttonStyle(.borderless)
    }

    @ViewBuilder
    private func badgeShape(_ song: Song) -> some View {
        if song.isFavourite {
            Image(systemName: "heart.fill")
                .font(.system(size: 22))
                .foregroundColor(Theme.heartRed)
                .shadow(color: .black.opacity(0.5), radius: 1)
        } else {
            Circle().fill(.black.opacity(0.55))
        }
    }

    private func loadSongs() {
        var descriptor = FetchDescriptor<Song>(
            predicate: #Predicate<Song> { $0.deletedAt == nil }
        )

        if appState.favouritesOnly {
            descriptor = FetchDescriptor<Song>(
                predicate: #Predicate<Song> { $0.deletedAt == nil && $0.isFavourite == true }
            )
        }

        switch appState.sortOption {
        case .lastPlayedDesc:
            descriptor.sortBy = [SortDescriptor(\Song.lastPlayedAt, order: .reverse)]
        case .lastPlayedAsc:
            descriptor.sortBy = [SortDescriptor(\Song.lastPlayedAt, order: .forward)]
        case .mostPlayed:
            descriptor.sortBy = [SortDescriptor(\Song.sessionCount, order: .reverse), SortDescriptor(\Song.title, order: .forward)]
        case .leastPlayed:
            descriptor.sortBy = [SortDescriptor(\Song.sessionCount, order: .forward), SortDescriptor(\Song.title, order: .forward)]
        case .artist:
            descriptor.sortBy = [SortDescriptor(\Song.artist, order: .forward), SortDescriptor(\Song.title, order: .forward)]
        case .songName:
            descriptor.sortBy = [SortDescriptor(\Song.title, order: .forward)]
        }

        songs = (try? modelContext.fetch(descriptor)) ?? []

        let favDescriptor = FetchDescriptor<Song>(
            predicate: #Predicate<Song> { $0.deletedAt == nil && $0.isFavourite == true }
        )
        hasFavourites = ((try? modelContext.fetchCount(favDescriptor)) ?? 0) > 0
    }

    private func formatTimeAgo(_ date: Date) -> String {
        let diff = Date().timeIntervalSince(date)
        let mins = Int(diff / 60)
        if mins < 1 { return "just now" }
        if mins < 60 { return "\(mins)m ago" }
        let hours = mins / 60
        if hours < 24 { return "\(hours)h ago" }
        let days = hours / 24
        if days < 7 { return "\(days)d ago" }
        let formatter = DateFormatter()
        formatter.dateFormat = "d MMM"
        return formatter.string(from: date)
    }
}

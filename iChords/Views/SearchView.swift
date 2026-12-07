import SwiftUI
import SwiftData

struct SearchView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss

    @Query(sort: \RecentSearch.searchedAt, order: .reverse)
    private var recentSearches: [RecentSearch]

    @Query(filter: #Predicate<Song> { $0.deletedAt == nil })
    private var librarySongs: [Song]

    @State private var query = ""
    @State private var search: SongSearch?
    @State private var openingResultId: String?
    @State private var showFolderSync = false
    @State private var navigateToSong: Song?

    var body: some View {
        NavigationStack {
            content
                .navigationTitle("Add a song")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { toolbar }
                .navigationDestination(item: $navigateToSong) { PlayView(song: $0) }
                .searchable(text: $query, prompt: "Songs, artists…")
                .onSubmit(of: .search) { startSearch() }
                .onChange(of: query) { if query.isEmpty { search = nil } }
        }
        .sheet(isPresented: $showFolderSync) { FolderSyncView() }
        .onAppear { query = appState.searchQuery }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button("Sync a folder", systemImage: "icloud.and.arrow.down") { showFolderSync = true }
        }
        ToolbarItem(placement: .confirmationAction) {
            Button("Done") { dismiss() }
        }
    }

    // MARK: - Content

    @ViewBuilder
    private var content: some View {
        List {
            if let search {
                let saved = savedSourceIds
                ForEach(search.results) { resultRow($0, isSaved: saved.contains($0.sourceId)) }
                nextPageRow(for: search)
            } else {
                recentSearchesSection
            }
        }
        .listStyle(.plain)
        .overlay { status }
    }

    @ViewBuilder
    private var status: some View {
        if let search, search.results.isEmpty {
            if search.isLoading { ProgressView() } else { ContentUnavailableView.search(text: query) }
        }
    }

    /// Sits below the last hit and fetches another page each time it scrolls into
    /// view, or straight away if the page before it didn't fill the screen.
    @ViewBuilder
    private func nextPageRow(for search: SongSearch) -> some View {
        if search.hasMore && !search.results.isEmpty {
            ProgressView()
                .frame(maxWidth: .infinity)
                .listRowSeparator(.hidden)
                .task(id: search.pagesLoaded) { search.loadMore() }
        }
    }

    @ViewBuilder
    private var recentSearchesSection: some View {
        if !recentSearches.isEmpty {
            Section("Recent searches") {
                ForEach(recentSearches.prefix(10)) { recent in
                    Button(recent.query) {
                        query = recent.query
                        startSearch()
                    }
                    .foregroundStyle(.primary)
                    .swipeActions {
                        Button("Delete", systemImage: "trash", role: .destructive) {
                            modelContext.delete(recent)
                        }
                    }
                }
            }
        }
    }

    /// Source ids of the hits that are already in the library.
    private var savedSourceIds: Set<String> {
        Set(librarySongs.filter { $0.source == SearchResult.source }.compactMap(\.sourceId))
    }

    private func resultRow(_ result: SearchResult, isSaved: Bool) -> some View {
        Button { open(result) } label: {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(result.title).fontWeight(.semibold).lineLimit(1)
                    Text(result.artist).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                    Text(result.detail).font(.caption).foregroundStyle(.tertiary)
                }
                Spacer()
                if openingResultId == result.id {
                    ProgressView()
                } else if isSaved {
                    Label("In library", systemImage: "checkmark.circle.fill")
                        .labelStyle(.iconOnly)
                        .foregroundStyle(Theme.accent)
                }
            }
        }
        .foregroundStyle(.primary)
        .disabled(openingResultId != nil)
    }

    // MARK: - Searching

    private func startSearch() {
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        query = trimmed
        appState.searchQuery = trimmed
        let search = SongSearch(query: trimmed)
        self.search = search

        Task {
            await search.loadNextPage()
            if !search.results.isEmpty { saveRecentSearch(trimmed) }
        }
    }

    /// Keeps the ten most recent distinct queries, newest first.
    private func saveRecentSearch(_ text: String) {
        for duplicate in recentSearches.filter({ $0.query.lowercased() == text.lowercased() }) {
            modelContext.delete(duplicate)
        }
        modelContext.insert(RecentSearch(query: text))
        for old in recentSearches.dropFirst(10) { modelContext.delete(old) }
    }

    private func open(_ result: SearchResult) {
        openingResultId = result.id
        Task {
            navigateToSong = await SearchResultImporter(context: modelContext).song(for: result)
            openingResultId = nil
        }
    }
}

// MARK: - Flow Layout

/// Lays subviews out left to right, wrapping onto a new row when the next one
/// would not fit.
struct FlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        layout(proposal: proposal, subviews: subviews).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let positions = layout(proposal: proposal, subviews: subviews).positions
        for (index, position) in positions.enumerated() {
            subviews[index].place(
                at: CGPoint(x: bounds.minX + position.x, y: bounds.minY + position.y),
                proposal: .unspecified
            )
        }
    }

    private func layout(proposal: ProposedViewSize, subviews: Subviews) -> (size: CGSize, positions: [CGPoint]) {
        let maxWidth = proposal.width ?? .infinity
        var positions: [CGPoint] = []
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x + size.width > maxWidth && x > 0 {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            positions.append(CGPoint(x: x, y: y))
            rowHeight = max(rowHeight, size.height)
            x += size.width + spacing
        }

        return (CGSize(width: maxWidth, height: y + rowHeight), positions)
    }
}

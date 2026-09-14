import SwiftUI
import SwiftData

struct SearchView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss

    @Query(sort: \RecentSearch.searchedAt, order: .reverse)
    private var recentSearches: [RecentSearch]

    @State private var query = ""
    @State private var results: [SearchResult] = []
    @State private var loading = false
    @State private var searched = false
    @State private var openingResultId: String?
    @State private var showFolderSync = false
    @State private var navigateToSong: Song?

    var body: some View {
        @Bindable var state = appState
        NavigationStack {
            content
                .navigationTitle("Add a song")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { toolbar }
                .navigationDestination(item: $navigateToSong) { PlayView(song: $0) }
                .searchable(text: $query, prompt: "Songs, artists…")
                .searchScopes($state.searchSource) {
                    ForEach(SongSource.allCases) { Text($0.label).tag($0) }
                }
                .onSubmit(of: .search) { search() }
                .onChange(of: query) { if query.isEmpty { clearResults() } }
                .onChange(of: appState.searchSource) { sourceChanged() }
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
            if searched {
                ForEach(results) { resultRow($0) }
            } else {
                recentSearchesSection
            }
        }
        .listStyle(.plain)
        .overlay { status }
    }

    @ViewBuilder
    private var status: some View {
        if loading && results.isEmpty {
            ProgressView()
        } else if searched && !loading && results.isEmpty {
            ContentUnavailableView.search(text: query)
        }
    }

    @ViewBuilder
    private var recentSearchesSection: some View {
        if !recentSearches.isEmpty {
            Section("Recent searches") {
                ForEach(recentSearches.prefix(10)) { recent in
                    Button(recent.query) {
                        query = recent.query
                        search()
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

    private func resultRow(_ result: SearchResult) -> some View {
        Button { open(result) } label: {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(result.title).fontWeight(.semibold).lineLimit(1)
                    Text(result.artist).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                    if let detail = result.detail {
                        Text(detail).font(.caption).foregroundStyle(.tertiary)
                    }
                }
                Spacer()
                resultAccessory(result)
            }
        }
        .foregroundStyle(.primary)
        .disabled(openingResultId != nil)
    }

    @ViewBuilder
    private func resultAccessory(_ result: SearchResult) -> some View {
        if openingResultId == result.id {
            ProgressView()
        } else if result.hasChords {
            Text("CHORDS")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(Theme.accent)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .glassEffect(.regular.tint(Theme.accent.opacity(0.2)), in: .capsule)
        }
    }

    // MARK: - Searching

    private func clearResults() {
        results = []
        searched = false
    }

    private func sourceChanged() {
        appState.save()
        if searched { search() }
    }

    private func search() {
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        query = trimmed
        appState.searchQuery = trimmed
        appState.save()
        loading = true
        searched = true

        Task {
            results = (try? await appState.searchSource.search(query: trimmed)) ?? []
            if !results.isEmpty { saveRecentSearch(trimmed) }
            loading = false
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

import Foundation

/// One search of Ultimate Guitar, loaded a page at a time into a single list.
@MainActor
@Observable
final class SongSearch {
    let query: String
    private(set) var results: [SearchResult] = []
    private(set) var isLoading = false
    private(set) var pagesLoaded = 0
    private(set) var hasMore = true
    private var seen = Set<String>()

    init(query: String) { self.query = query }

    /// Loads the next page on its own task, so a view that scrolls away mid-request
    /// doesn't cancel it and make the results look exhausted.
    func loadMore() {
        Task { await loadNextPage() }
    }

    /// Keeps going past pages that add nothing, so an empty list always means no results.
    func loadNextPage() async {
        guard !isLoading, hasMore else { return }
        isLoading = true
        defer { isLoading = false }
        repeat { await appendPage(pagesLoaded + 1) } while results.isEmpty && hasMore
    }

    /// A page that fails to load ends the search rather than being retried forever.
    private func appendPage(_ page: Int) async {
        let found = try? await UltimateGuitarService.search(query: query, page: page)
        results += (found?.results ?? []).filter { seen.insert($0.id).inserted }
        hasMore = found?.hasMore ?? false
        pagesLoaded = page
    }
}

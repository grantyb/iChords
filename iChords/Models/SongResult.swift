import Foundation

/// The hits on one page of search results, and whether another page follows.
struct SearchResultPage {
    let results: [SearchResult]
    let hasMore: Bool
}

/// One Ultimate Guitar hit, with enough to fetch its chords.
struct SearchResult: Identifiable {
    /// Recorded on the saved song, so importing the same hit again finds it.
    static let source = "ultimate-guitar"

    let sourceId: String
    let title: String
    let artist: String
    let votes: Int
    /// Version and rating, to tell apart several sheets for one song.
    let detail: String
    let url: URL?

    var id: String { sourceId }

    func fetchChords() async -> String {
        guard let url else { return "" }
        return await UltimateGuitarService.fetchChords(url: url)
    }
}

struct ITunesSearchResponse: Codable {
    let results: [ITunesResult]
}

struct ITunesResult: Codable {
    let artworkUrl100: String?
    let artistName: String?
    let collectionName: String?
    let trackName: String?
    let releaseDate: String?
}

/// One cover iTunes offers for a song. It carries the release it came from, because
/// a search for a well-known song turns up as many tribute and lullaby records as
/// real ones and the picture alone doesn't say which is which.
struct ArtworkOption: Identifiable, Hashable {
    /// The 600 px cover, saved against the song.
    let url: String
    /// The 300 px cover, for the chooser's grid.
    let thumbnailUrl: String
    let album: String
    let artist: String
    let year: String?

    var id: String { url }

    init?(_ result: ITunesResult) {
        guard let artwork = result.artworkUrl100 else { return nil }
        url = artwork.replacingOccurrences(of: "100x100", with: "600x600")
        thumbnailUrl = artwork.replacingOccurrences(of: "100x100", with: "300x300")
        album = result.collectionName ?? result.trackName ?? "Unknown release"
        artist = result.artistName ?? ""
        year = result.releaseDate.map { String($0.prefix(4)) }
    }
}

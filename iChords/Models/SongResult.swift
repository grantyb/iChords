import Foundation

/// Where a song's chords come from.
enum SongSource: String, Codable, CaseIterable, Identifiable {
    case songsterr = "songsterr"
    case ultimateGuitar = "ultimate-guitar"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .songsterr: "Songsterr"
        case .ultimateGuitar: "Ultimate Guitar"
        }
    }

    func search(query: String) async throws -> [SearchResult] {
        switch self {
        case .songsterr: try await SongsterrService.search(query: query).map(\.searchResult)
        case .ultimateGuitar: try await UltimateGuitarService.search(query: query)
        }
    }
}

/// One hit from any source, with enough to fetch its chords.
struct SearchResult: Identifiable {
    let source: SongSource
    let sourceId: String
    let title: String
    let artist: String
    let hasChords: Bool
    /// Source-specific extra line, e.g. version and rating.
    let detail: String?
    let url: URL?

    var id: String { "\(source.rawValue):\(sourceId)" }

    func fetchChords() async -> String {
        switch source {
        case .songsterr: return await SongsterrService.fetchChords(songId: Int(sourceId) ?? 0)
        case .ultimateGuitar:
            guard let url else { return "" }
            return await UltimateGuitarService.fetchChords(url: url)
        }
    }
}

struct SongsterrResult: Codable, Identifiable {
    let songId: Int
    let title: String
    let artist: String
    let hasChords: Bool?

    var id: Int { songId }

    var searchResult: SearchResult {
        SearchResult(source: .songsterr, sourceId: String(songId), title: title, artist: artist,
                     hasChords: hasChords == true, detail: nil, url: nil)
    }
}

struct SongsterrChordsResponse: Codable {
    let chordpro: String?
    let chordsRevisionId: Int?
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

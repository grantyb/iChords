import Foundation

enum ITunesService {
    /// iTunes ranks its own way, and the top hit for a well-known song is often a
    /// covers record. Asking for the whole page lets the user pick.
    private static let searchLimit = 25

    /// Every cover iTunes offers for the song, best match first, one per release.
    static func artworkOptions(artist: String, title: String) async -> [ArtworkOption] {
        guard let url = searchURL(artist: artist, title: title) else { return [] }
        do {
            let (data, _) = try await URLSession.shared.data(from: url)
            let response = try JSONDecoder().decode(ITunesSearchResponse.self, from: data)
            return distinct(response.results.compactMap(ArtworkOption.init))
        } catch {
            return []
        }
    }

    /// The cover to start a song off with: iTunes' own best match.
    static func fetchArtworkUrl(artist: String, title: String) async -> String? {
        await artworkOptions(artist: artist, title: title).first?.url
    }

    private static func searchURL(artist: String, title: String) -> URL? {
        let term = "\(artist) \(title)"
        guard let encoded = term.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) else { return nil }
        return URL(string: "https://itunes.apple.com/search?term=\(encoded)&entity=song&limit=\(searchLimit)")
    }

    /// Reissues and deluxe editions repeat the same picture; show it once.
    private static func distinct(_ options: [ArtworkOption]) -> [ArtworkOption] {
        var seen = Set<String>()
        return options.filter { seen.insert($0.url).inserted }
    }
}

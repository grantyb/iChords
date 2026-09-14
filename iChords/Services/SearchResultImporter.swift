import Foundation
import SwiftData

/// Turns a search hit into a saved `Song`, fetching its chords and cover art.
@MainActor
struct SearchResultImporter {
    let context: ModelContext

    /// Returns the song already in the library if there is one, otherwise a new one.
    func song(for result: SearchResult) async -> Song {
        if let existing = Song.findBySource(result.source.rawValue, sourceId: result.sourceId, context: context) {
            existing.lastPlayedAt = Date()
            return existing
        }
        return await insertSong(for: result)
    }

    private func insertSong(for result: SearchResult) async -> Song {
        async let chordsTask = result.fetchChords()
        async let artworkTask = ITunesService.fetchArtworkUrl(artist: result.artist, title: result.title)
        let (chords, artworkUrl) = await (chordsTask, artworkTask)
        ImageCache.shared.prefetch(artworkUrl.flatMap(URL.init))

        let song = newSong(for: result, chords: chords, artworkUrl: artworkUrl)
        context.insert(song)
        context.insert(ChordVersion(songId: song.id, text: chords))
        return song
    }

    private func newSong(for result: SearchResult, chords: String, artworkUrl: String?) -> Song {
        let artistSlug = Song.slugify(result.artist)
        let baseSlug = Song.slugify(result.title)
        let song = Song(
            source: result.source.rawValue,
            sourceId: result.sourceId,
            title: result.title,
            artist: result.artist,
            artistSlug: artistSlug,
            titleSlug: Song.uniqueTitleSlug(artistSlug: artistSlug, baseSlug: baseSlug, context: context),
            chords: chords,
            artworkUrl: artworkUrl
        )
        song.lastPlayedAt = Date()
        return song
    }
}

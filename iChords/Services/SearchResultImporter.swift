import Foundation
import SwiftData

/// Turns a search hit into a `Song` to look over, fetching its chords and cover art,
/// and saves it once the user decides to keep it.
@MainActor
struct SearchResultImporter {
    let context: ModelContext

    /// Returns the song already in the library if there is one, otherwise an unsaved
    /// one that stays out of the library until `addToLibrary` is called.
    func song(for result: SearchResult) async -> Song {
        if let existing = Song.findBySource(SearchResult.source, sourceId: result.sourceId, context: context) {
            existing.lastPlayedAt = Date()
            return existing
        }
        return await unsavedSong(for: result)
    }

    func addToLibrary(_ song: Song) {
        context.insert(song)
        context.insert(ChordVersion(songId: song.id, text: song.chords))
        try? context.save()
    }

    private func unsavedSong(for result: SearchResult) async -> Song {
        async let chordsTask = result.fetchChords()
        async let artworkTask = ITunesService.fetchArtworkUrl(artist: result.artist, title: result.title)
        let (chords, artworkUrl) = await (chordsTask, artworkTask)
        ImageCache.shared.prefetch(artworkUrl.flatMap(URL.init))

        return newSong(for: result, chords: chords, artworkUrl: artworkUrl)
    }

    private func newSong(for result: SearchResult, chords: String, artworkUrl: String?) -> Song {
        let artistSlug = Song.slugify(result.artist)
        let baseSlug = Song.slugify(result.title)
        let song = Song(
            source: SearchResult.source,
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

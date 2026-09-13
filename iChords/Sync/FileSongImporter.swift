import Foundation
import SwiftData

/// Creates a library song from a .chordpro file chosen in the document picker and links it.
@MainActor
struct FileSongImporter {
    let context: ModelContext
    let fileSync: SongFileSync

    func importSong(from url: URL) async throws -> Song {
        let file = LinkedFile(url: url)
        try await file.fetchLatest()
        let chords = try file.read()
        let meta = Metadata(chords: chords, fileName: file.displayName)
        let song = makeSong(meta, chords: chords)
        song.artworkUrl = await ITunesService.fetchArtworkUrl(artist: meta.artist, title: meta.title)
        ImageCache.shared.prefetch(song.artworkUrl.flatMap(URL.init))
        context.insert(song)
        context.insert(ChordVersion(songId: song.id, text: chords))
        try fileSync.link(song, to: url)
        return song
    }

    private func makeSong(_ meta: Metadata, chords: String) -> Song {
        let artistSlug = Song.slugify(meta.artist)
        let titleSlug = Song.uniqueTitleSlug(artistSlug: artistSlug, baseSlug: Song.slugify(meta.title), context: context)
        let song = Song(source: "file", title: meta.title, artist: meta.artist,
                        artistSlug: artistSlug, titleSlug: titleSlug, chords: chords)
        song.lastPlayedAt = Date()
        return song
    }

    /// Title and artist from ChordPro directives, falling back to an "Artist - Title.chordpro" file name.
    struct Metadata {
        let title: String
        let artist: String

        init(chords: String, fileName: String) {
            let parsed = ChordProParser.parse(chords)
            let stem = (fileName as NSString).deletingPathExtension
            let parts = stem.components(separatedBy: " - ")
            artist = parsed.artist ?? (parts.count > 1 ? parts[0] : "Unknown artist")
            title = parsed.title ?? (parts.count > 1 ? parts.dropFirst().joined(separator: " - ") : stem)
        }
    }
}

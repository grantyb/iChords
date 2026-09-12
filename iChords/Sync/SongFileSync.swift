import Foundation
import SwiftData

/// Keeps linked songs in step with their external .chordpro files:
/// edits made elsewhere (e.g. VS Code on a Mac via iCloud Drive) are imported,
/// and edits made in the app are written back.
@MainActor
@Observable
final class SongFileSync {
    /// Increments each time a song's text is replaced from its file.
    private(set) var importCount = 0

    private var context: ModelContext?
    private var query: NSMetadataQuery?
    private var observers: [NSObjectProtocol] = []
    private var lastWrittenText: [UUID: String] = [:]

    func start(context: ModelContext) {
        self.context = context
        startWatching()
        refreshAll()
    }

    // MARK: - Linking

    func link(_ song: Song, to url: URL) throws {
        let file = LinkedFile(url: url)
        song.linkedFileBookmark = try file.bookmark()
        song.linkedFileName = file.displayName
        try? file.write(song.chords)
        lastWrittenText[song.id] = song.chords
        try? context?.save()
        query?.enableUpdates()
    }

    func unlink(_ song: Song) {
        song.linkedFileBookmark = nil
        song.linkedFileName = nil
        lastWrittenText[song.id] = nil
        try? context?.save()
    }

    // MARK: - Syncing

    /// Pushes in-app edits out to the file, if the song is linked and the text changed.
    func writeBack(_ song: Song) {
        guard let file = linkedFile(for: song), lastWrittenText[song.id] != song.chords else { return }
        try? file.write(song.chords)
        lastWrittenText[song.id] = song.chords
    }

    enum RefreshResult: Equatable {
        case updated
        case unchanged
        case failed(String)

        var message: String {
            switch self {
            case .updated: "Updated from the file."
            case .unchanged: "The file matches the song already."
            case .failed(let reason): reason
            }
        }
    }

    func refreshAll() {
        for song in linkedSongs() { Task { _ = await refresh(song) } }
    }

    /// Fetches the latest copy of the song's file and imports it if the text differs.
    @discardableResult
    func refresh(_ song: Song) async -> RefreshResult {
        guard let file = linkedFile(for: song) else { return .failed(LinkedFile.SyncError.bookmarkUnresolvable.localizedDescription) }
        do {
            try await file.fetchLatest()
            let text = try file.read()
            guard text != song.chords else { return .unchanged }
            importText(text, into: song)
            return .updated
        } catch {
            return .failed(error.localizedDescription)
        }
    }

    private func importText(_ text: String, into song: Song) {
        guard let context else { return }
        ChordVersion.saveNewVersion(for: song, text: text, context: context)
        lastWrittenText[song.id] = text
        try? context.save()
        importCount += 1
    }

    private func linkedSongs() -> [Song] {
        guard let context else { return [] }
        let descriptor = FetchDescriptor<Song>(
            predicate: #Predicate<Song> { $0.linkedFileBookmark != nil && $0.deletedAt == nil }
        )
        return (try? context.fetch(descriptor)) ?? []
    }

    private func linkedFile(for song: Song) -> LinkedFile? {
        song.linkedFileBookmark.flatMap { try? LinkedFile(bookmark: $0) }
    }

    // MARK: - Watching iCloud Drive

    /// iCloud Drive files the user has opened via the document picker report changes through
    /// the external-documents metadata scope, even without an iCloud entitlement.
    private func startWatching() {
        let query = NSMetadataQuery()
        query.searchScopes = [NSMetadataQueryAccessibleUbiquitousExternalDocumentsScope]
        query.predicate = NSPredicate(format: "%K LIKE '*'", NSMetadataItemFSNameKey)
        for name in [Notification.Name.NSMetadataQueryDidFinishGathering, .NSMetadataQueryDidUpdate] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: query, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refreshAll() }
            })
        }
        query.start()
        self.query = query
    }
}

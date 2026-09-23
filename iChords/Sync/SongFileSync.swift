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

    /// Writes the song's text out to its file regardless of whether it appears to have changed,
    /// so the file can be made to match the app when the two have drifted.
    func push(_ song: Song) -> SyncResult {
        guard let file = linkedFile(for: song) else { return .failed(LinkedFile.SyncError.bookmarkUnresolvable.localizedDescription) }
        do {
            try file.write(song.chords)
            lastWrittenText[song.id] = song.chords
            return .pushed
        } catch {
            return .failed(error.localizedDescription)
        }
    }

    enum SyncResult: Equatable {
        case updated
        case pushed
        case unchanged
        /// The task was cancelled (for example the pull-to-refresh spinner was dismissed); nothing to report.
        case cancelled
        case failed(String)

        var message: String {
            switch self {
            case .updated: "Updated from the file"
            case .pushed: "Saved to the file"
            case .unchanged: "Already up to date. A recent save on the Mac may still be syncing."
            case .cancelled: ""
            case .failed(let reason): reason
            }
        }
    }

    func refreshAll() {
        Task { await refreshAllAndWait() }
    }

    /// Refreshes every linked song concurrently and returns once all have finished.
    func refreshAllAndWait(patience: Duration = .zero) async {
        let tasks = linkedSongs().map { song in Task { await refresh(song, patience: patience) } }
        for task in tasks { await task.value }
    }

    /// Fetches the latest copy of the song's file and imports it if the text differs.
    /// With `patience`, keeps re-fetching for that long before giving up: asking iCloud
    /// to download nudges it to check for a newer version, which can take a few seconds.
    @discardableResult
    func refresh(_ song: Song, patience: Duration = .zero) async -> SyncResult {
        guard let file = linkedFile(for: song) else { return .failed(LinkedFile.SyncError.bookmarkUnresolvable.localizedDescription) }
        do {
            guard let text = try await changedText(of: file, for: song, within: patience) else { return .unchanged }
            importText(text, into: song)
            return .updated
        } catch is CancellationError {
            return .cancelled
        } catch {
            return .failed(error.localizedDescription)
        }
    }

    /// The file's text if it differs from the song, polling until the deadline passes.
    private func changedText(of file: LinkedFile, for song: Song, within patience: Duration) async throws -> String? {
        let deadline = ContinuousClock.now + patience
        while true {
            try await file.fetchLatest()
            let text = try file.read()
            if text != song.chords { return text }
            guard ContinuousClock.now < deadline else { return nil }
            try await Task.sleep(for: .milliseconds(1500))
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

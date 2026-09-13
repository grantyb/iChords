import Foundation
import SwiftData

/// Compares the .chordpro files in a user-chosen folder against the library: which
/// are new, which have changed since they were imported, and which are up to date.
/// Files are matched to songs through the songs' linked-file bookmarks.
@MainActor
@Observable
final class FolderSync {
    enum Status: String {
        case new = "New"
        case changed = "Changed"
        case upToDate = "Up to date"
        case notDownloaded = "Not downloaded"
    }

    struct Entry: Identifiable {
        let url: URL
        let modified: Date?
        var status: Status
        var song: Song?

        var id: String { url.path }
        var name: String { url.deletingPathExtension().lastPathComponent }
        var needsSync: Bool { status != .upToDate }
    }

    private(set) var folderURL: URL?
    private(set) var entries: [Entry] = []
    private(set) var isWorking = false
    private(set) var lastError: String?

    private let context: ModelContext
    private let fileSync: SongFileSync

    init(context: ModelContext, fileSync: SongFileSync, bookmark: Data?) {
        self.context = context
        self.fileSync = fileSync
        folderURL = bookmark.flatMap { try? LinkedFile(bookmark: $0).url }
    }

    var folderName: String? { folderURL?.lastPathComponent }
    var newEntries: [Entry] { entries.filter { $0.status == .new } }
    var changedEntries: [Entry] { entries.filter { $0.status == .changed } }

    // MARK: - Folder

    /// Remembers the folder and returns its bookmark for persisting.
    func choose(folder url: URL) -> Data? {
        folderURL = url
        return try? LinkedFile(url: url).bookmark()
    }

    // MARK: - Scanning

    func scan() async {
        guard let folderURL else { return }
        await working {
            let songsByPath = self.linkedSongsByPath()
            self.entries = self.chordProFiles(in: folderURL)
                .map { self.entry(for: $0, songsByPath: songsByPath) }
                .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        }
    }

    private func chordProFiles(in folder: URL) -> [URL] {
        let keys: [URLResourceKey] = [.contentModificationDateKey, .isRegularFileKey]
        let items = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys)) ?? []
        return items.compactMap(realChordProURL)
    }

    /// Files not yet downloaded from iCloud appear as ".Name.chordpro.icloud"; map them
    /// back to the real name so they can be downloaded on sync.
    private func realChordProURL(_ url: URL) -> URL? {
        var name = url.lastPathComponent
        if name.hasPrefix("."), name.hasSuffix(".icloud") {
            name = String(name.dropFirst().dropLast(".icloud".count))
        }
        guard name.lowercased().hasSuffix(".chordpro"), !name.hasPrefix(".") else { return nil }
        return url.deletingLastPathComponent().appendingPathComponent(name)
    }

    private func entry(for url: URL, songsByPath: [String: Song]) -> Entry {
        let song = songsByPath[url.standardizedFileURL.path]
        let modified = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
        return Entry(url: url, modified: modified, status: status(of: url, song: song), song: song)
    }

    private func status(of url: URL, song: Song?) -> Status {
        guard FileManager.default.fileExists(atPath: url.path) else { return .notDownloaded }
        guard let song else { return .new }
        guard let text = try? LinkedFile(url: url).read() else { return .changed }
        return text == song.chords ? .upToDate : .changed
    }

    private func linkedSongsByPath() -> [String: Song] {
        let descriptor = FetchDescriptor<Song>(predicate: #Predicate<Song> { $0.linkedFileBookmark != nil && $0.deletedAt == nil })
        var byPath: [String: Song] = [:]
        for song in (try? context.fetch(descriptor)) ?? [] {
            guard let bookmark = song.linkedFileBookmark, let url = try? LinkedFile(bookmark: bookmark).url else { continue }
            byPath[url.standardizedFileURL.path] = song
        }
        return byPath
    }

    // MARK: - Syncing

    func sync(_ entries: [Entry]) async {
        await working {
            for entry in entries { await self.sync(entry) }
        }
        await scan()
    }

    /// Imports a new file as a linked song, or refreshes the song a file is linked to.
    private func sync(_ entry: Entry) async {
        do {
            if let song = entry.song {
                _ = await fileSync.refresh(song)
            } else {
                _ = try await FileSongImporter(context: context, fileSync: fileSync).importSong(from: entry.url)
            }
        } catch {
            lastError = "\(entry.name): \(error.localizedDescription)"
        }
    }

    /// Runs `body` with security-scoped access to the folder and the busy flag set.
    private func working(_ body: () async -> Void) async {
        guard let folderURL else { return }
        isWorking = true
        lastError = nil
        let granted = folderURL.startAccessingSecurityScopedResource()
        defer {
            if granted { folderURL.stopAccessingSecurityScopedResource() }
            isWorking = false
        }
        await body()
    }
}

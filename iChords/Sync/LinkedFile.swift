import Foundation

/// A user-chosen file outside the sandbox, reached through a security-scoped bookmark.
struct LinkedFile {
    let url: URL

    init(url: URL) { self.url = url }

    init(bookmark: Data) throws {
        var stale = false
        url = try URL(resolvingBookmarkData: bookmark, bookmarkDataIsStale: &stale)
    }

    var displayName: String { url.lastPathComponent }

    func bookmark() throws -> Data {
        try accessing { try url.bookmarkData() }
    }

    /// True once the file's bytes are on this device. Kicks off a download if they aren't.
    func isDownloaded() -> Bool {
        let values = try? url.resourceValues(forKeys: [.ubiquitousItemDownloadingStatusKey, .isUbiquitousItemKey])
        guard values?.isUbiquitousItem == true else { return true }
        if values?.ubiquitousItemDownloadingStatus == .current { return true }
        try? FileManager.default.startDownloadingUbiquitousItem(at: url)
        return false
    }

    func read() throws -> String {
        try accessing {
            var text: String?
            try coordinate(reading: true) { text = try String(contentsOf: $0, encoding: .utf8) }
            return text ?? ""
        }
    }

    func write(_ text: String) throws {
        try accessing {
            try coordinate(reading: false) { try text.write(to: $0, atomically: true, encoding: .utf8) }
        }
    }

    private func coordinate(reading: Bool, _ body: (URL) throws -> Void) throws {
        var coordinationError: NSError?
        var bodyError: Error?
        let coordinator = NSFileCoordinator()
        let accessor: (URL) -> Void = { do { try body($0) } catch { bodyError = error } }
        if reading {
            coordinator.coordinate(readingItemAt: url, options: [], error: &coordinationError, byAccessor: accessor)
        } else {
            coordinator.coordinate(writingItemAt: url, options: .forReplacing, error: &coordinationError, byAccessor: accessor)
        }
        if let error = coordinationError ?? bodyError { throw error }
    }

    private func accessing<T>(_ body: () throws -> T) rethrows -> T {
        let granted = url.startAccessingSecurityScopedResource()
        defer { if granted { url.stopAccessingSecurityScopedResource() } }
        return try body()
    }
}

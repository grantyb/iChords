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

    /// Asks iCloud to start downloading the file without waiting; lets a batch download in parallel.
    func requestDownload() {
        try? accessing { try FileManager.default.startDownloadingUbiquitousItem(at: url) }
    }

    /// Asks iCloud for the newest version of the file and waits until it is on this device.
    /// Returns immediately for files that aren't in iCloud.
    /// Cancellation is honoured between checks, except that a download which has just
    /// landed is still reported as available rather than thrown away.
    func fetchLatest(timeout: Duration = .seconds(8)) async throws {
        try accessing { try FileManager.default.startDownloadingUbiquitousItem(at: url) }
        let deadline = ContinuousClock.now + timeout
        while try !isCurrent() {
            guard ContinuousClock.now < deadline else { throw SyncError.downloadTimedOut }
            do {
                try await Task.sleep(for: .milliseconds(400))
            } catch {
                if try isCurrent() { return }
                throw error
            }
        }
    }

    private func isCurrent() throws -> Bool {
        try accessing {
            let keys: Set<URLResourceKey> = [.isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey, .ubiquitousItemIsDownloadingKey]
            let values = try url.resourceValues(forKeys: keys)
            guard values.isUbiquitousItem == true else { return true }
            return values.ubiquitousItemDownloadingStatus == .current && values.ubiquitousItemIsDownloading != true
        }
    }

    func read() throws -> String {
        try accessing {
            var text: String?
            try coordinate(reading: true) { text = try String(contentsOf: $0, encoding: .utf8) }
            return (text ?? "").normalisingLineEndings()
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

    enum SyncError: LocalizedError {
        case downloadTimedOut
        case bookmarkUnresolvable

        var errorDescription: String? {
            switch self {
            case .downloadTimedOut: "iCloud didn't finish downloading the file in time. Check the phone is online and try again."
            case .bookmarkUnresolvable: "The linked file can't be found any more. Unlink and link it again."
            }
        }
    }
}

extension String {
    /// Converts Windows (CRLF) and classic Mac (CR) line endings to plain newlines.
    func normalisingLineEndings() -> String {
        replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
    }
}

import Foundation
import SwiftUI

/// The state behind the chord sheet's linked-file button: which dialog or picker is
/// open, what the last sync had to say, and the poll still running behind a pull.
@MainActor
@Observable
final class SongFileLink {
    var showDialog = false
    var picker: DocumentPicker.Mode?
    var error: String?
    var toast: String?

    private var backgroundRefresh: Task<SongFileSync.RefreshResult, Never>?

    // MARK: - Refreshing

    /// Lets the spinner retract after about a second while the fetch carries on behind it.
    func pullToRefresh(_ song: Song, using fileSync: SongFileSync) async {
        Task { await restartBackgroundRefresh(song, using: fileSync) }
        try? await Task.sleep(for: .seconds(1))
    }

    /// Pulling again cancels a poll that is still waiting. One that has already got the
    /// file is left to finish, and if it delivers an update no new attempt is queued.
    private func restartBackgroundRefresh(_ song: Song, using fileSync: SongFileSync) async {
        if let previous = backgroundRefresh {
            previous.cancel()
            if await previous.value == .updated { return }
        }
        let attempt = Task { await refreshInBackground(song, using: fileSync) }
        backgroundRefresh = attempt
        _ = await attempt.value
        if backgroundRefresh == attempt { backgroundRefresh = nil }
    }

    /// A quick check first. If the file hasn't changed, say so and keep polling iCloud
    /// for a while longer, reporting only if it does turn up; giving up is silent.
    private func refreshInBackground(_ song: Song, using fileSync: SongFileSync) async -> SongFileSync.RefreshResult {
        let quick = await fileSync.refresh(song)
        guard quick == .unchanged else { report(quick); return quick }
        show("The file hasn't changed. I'll keep trying in the background and let you know if it updates.")
        let later = await fileSync.refresh(song, patience: .seconds(30))
        if later == .updated { report(later) }
        return later
    }

    // MARK: - Reporting

    /// Failures get an alert; cancellations are silent; anything else is a passing toast.
    func report(_ result: SongFileSync.RefreshResult) {
        if result == .cancelled { return }
        if case .failed = result { error = result.message; return }
        show(result.message)
    }

    private func show(_ message: String) {
        toast = message
        Task {
            try? await Task.sleep(for: .seconds(4))
            if toast == message { toast = nil }
        }
    }

    // MARK: - Exporting

    /// Writes the song's text to a temp file so the export picker can copy it to the
    /// folder the user chooses.
    func exportPicker(for song: Song) -> DocumentPicker.Mode {
        let name = "\(song.artist) - \(song.title)"
            .components(separatedBy: CharacterSet(charactersIn: "/:\\"))
            .joined(separator: "-")
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(name).chordpro")
        try? song.chords.write(to: url, atomically: true, encoding: .utf8)
        return .export(url)
    }
}

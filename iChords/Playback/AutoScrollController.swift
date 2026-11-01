import Foundation

/// Playback state for the auto-scrolling chord sheet.
@MainActor
@Observable
final class AutoScrollController {
    static let minSpeed: Double = 5
    static let maxSpeed: Double = 150
    static let speedStep: Double = 1
    /// Speed a song plays at until the player sets their own.
    static let defaultSpeed: Double = 6

    var isPlaying = false
    var pointsPerSecond: Double = AutoScrollController.defaultSpeed
    /// Latest known content offset, reported by the scroll view when it settles.
    var offset: CGFloat = 0
    /// Offset to restore once the sheet has laid out; cleared after use.
    var pendingRestoreOffset: CGFloat? = nil

    func togglePlay() { isPlaying.toggle() }

    func bumpSpeed(_ delta: Double) {
        pointsPerSecond = min(Self.maxSpeed, max(Self.minSpeed, pointsPerSecond + delta))
    }

    func reachedEnd() { isPlaying = false }
}

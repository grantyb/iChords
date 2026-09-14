import Foundation

/// Lightweight interface state that outlives a launch: how the library is sorted,
/// what was last searched for, and where the user had got to in a song. Every change
/// writes itself back to UserDefaults, so nothing has to remember to save.
@MainActor
@Observable
final class AppState {
    /// Library
    var sortOption: SortOption = .lastPlayedDesc { didSet { save() } }
    var favouritesOnly: Bool = false { didSet { save() } }

    /// Search sheet
    var searchQuery: String = "" { didSet { save() } }
    var searchSource: SongSource = .songsterr { didSet { save() } }
    /// Security-scoped bookmark of the folder of .chordpro files to sync with.
    var chordsFolderBookmark: Data? { didSet { save() } }

    /// Song view
    var activeSongId: String = "" { didSet { save() } }
    var activeSongScrollOffset: Double = 0 { didSet { save() } }

    /// Chord detail sheet
    var chordInstrument: ChordInstrument = .guitar { didSet { save() } }

    init() { load() }

    /// Navigate to a song.
    func openSong(id: UUID) {
        activeSongId = id.uuidString
        activeSongScrollOffset = 0
    }

    /// Return to the library.
    func closeSong() {
        activeSongId = ""
        activeSongScrollOffset = 0
    }

    // MARK: - Persistence

    private static let key = "appState"
    /// Suppresses the writes that loading's own assignments would otherwise trigger.
    private var isLoading = false

    /// Everything worth keeping, in one codable value.
    private struct Stored: Codable {
        var sortOption: SortOption = .lastPlayedDesc
        var favouritesOnly = false
        var searchQuery = ""
        var searchSource: SongSource = .songsterr
        var chordsFolderBookmark: Data?
        var activeSongId = ""
        var activeSongScrollOffset: Double = 0
        var chordInstrument: ChordInstrument = .guitar
    }

    private var stored: Stored {
        Stored(sortOption: sortOption, favouritesOnly: favouritesOnly,
               searchQuery: searchQuery, searchSource: searchSource,
               chordsFolderBookmark: chordsFolderBookmark,
               activeSongId: activeSongId, activeSongScrollOffset: activeSongScrollOffset,
               chordInstrument: chordInstrument)
    }

    private func save() {
        guard !isLoading, let data = try? JSONEncoder().encode(stored) else { return }
        UserDefaults.standard.set(data, forKey: Self.key)
    }

    private func load() {
        guard let stored = decoded() ?? legacy() else { return }
        isLoading = true
        defer { isLoading = false }
        sortOption = stored.sortOption
        favouritesOnly = stored.favouritesOnly
        searchQuery = stored.searchQuery
        searchSource = stored.searchSource
        chordsFolderBookmark = stored.chordsFolderBookmark
        activeSongId = stored.activeSongId
        activeSongScrollOffset = stored.activeSongScrollOffset
        chordInstrument = stored.chordInstrument
    }

    private func decoded() -> Stored? {
        guard let data = UserDefaults.standard.data(forKey: Self.key) else { return nil }
        return try? JSONDecoder().decode(Stored.self, from: data)
    }

    /// Reads the dictionary this state used to be written as, so an upgrade keeps the
    /// folder bookmark and the rest of the user's choices.
    private func legacy() -> Stored? {
        guard let data = UserDefaults.standard.dictionary(forKey: Self.key) else { return nil }
        var stored = Stored()
        stored.sortOption = (data["sortOption"] as? String).flatMap(SortOption.init) ?? stored.sortOption
        stored.favouritesOnly = data["favouritesOnly"] as? Bool ?? false
        stored.searchQuery = data["searchQuery"] as? String ?? ""
        stored.searchSource = (data["searchSource"] as? String).flatMap(SongSource.init) ?? stored.searchSource
        stored.chordsFolderBookmark = data["chordsFolderBookmark"] as? Data
        stored.activeSongId = data["activeSongId"] as? String ?? ""
        stored.activeSongScrollOffset = data["activeSongScrollOffset"] as? Double ?? 0
        stored.chordInstrument = (data["chordInstrument"] as? String).flatMap(ChordInstrument.init) ?? stored.chordInstrument
        return stored
    }
}

enum ChordInstrument: String, Codable, CaseIterable, Identifiable {
    case guitar = "Guitar"
    case fretboard = "Fretboard"
    case piano = "Piano"
    case notation = "Notation"
    var id: String { rawValue }

    /// True for the views that page through guitar positions rather than inversions.
    var showsFretPositions: Bool { self == .guitar || self == .fretboard }
}

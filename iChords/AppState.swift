import Foundation

@MainActor
@Observable
final class AppState {
    // MARK: - Persisted state

    /// Library
    var sortOption: SortOption = .lastPlayedDesc
    var favouritesOnly: Bool = false

    /// Search sheet
    var showSearch: Bool = false
    var searchQuery: String = ""
    var searchSource: SongSource = .songsterr
    /// Security-scoped bookmark of the folder of .chordpro files to sync with.
    var chordsFolderBookmark: Data?

    /// Song view
    var activeSongId: String = ""
    var activeSongScrollOffset: Double = 0

    /// Chord detail sheet
    var chordInstrument: ChordInstrument = .guitar

    // MARK: - Persistence

    private static let key = "appState"

    init() {
        load()
    }

    /// Navigate to a song
    func openSong(id: UUID) {
        activeSongId = id.uuidString
        activeSongScrollOffset = 0
        save()
    }

    /// Return to library
    func closeSong() {
        activeSongId = ""
        activeSongScrollOffset = 0
        save()
    }

    func save() {
        var data: [String: Any] = [
            "sortOption": sortOption.rawValue,
            "favouritesOnly": favouritesOnly,
            "showSearch": showSearch,
            "searchQuery": searchQuery,
            "searchSource": searchSource.rawValue,
            "activeSongId": activeSongId,
            "activeSongScrollOffset": activeSongScrollOffset,
            "chordInstrument": chordInstrument.rawValue,
        ]
        if let chordsFolderBookmark { data["chordsFolderBookmark"] = chordsFolderBookmark }
        UserDefaults.standard.set(data, forKey: Self.key)
    }

    private func load() {
        guard let data = UserDefaults.standard.dictionary(forKey: Self.key) else { return }
        if let raw = data["sortOption"] as? String, let opt = SortOption(rawValue: raw) {
            sortOption = opt
        }
        favouritesOnly = data["favouritesOnly"] as? Bool ?? false
        showSearch = data["showSearch"] as? Bool ?? false
        searchQuery = data["searchQuery"] as? String ?? ""
        if let raw = data["searchSource"] as? String, let source = SongSource(rawValue: raw) {
            searchSource = source
        }
        activeSongId = data["activeSongId"] as? String ?? ""
        activeSongScrollOffset = data["activeSongScrollOffset"] as? Double ?? 0
        if let raw = data["chordInstrument"] as? String, let inst = ChordInstrument(rawValue: raw) {
            chordInstrument = inst
        }
        chordsFolderBookmark = data["chordsFolderBookmark"] as? Data
    }
}

enum ChordInstrument: String, CaseIterable, Identifiable {
    case guitar = "Guitar"
    case fretboard = "Fretboard"
    case piano = "Piano"
    case notation = "Notation"
    var id: String { rawValue }

    /// True for the views that page through guitar positions rather than inversions.
    var showsFretPositions: Bool { self == .guitar || self == .fretboard }
}

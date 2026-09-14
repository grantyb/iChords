import Foundation

/// The two names being edited in the rename alert, and whether it is showing.
@MainActor
@Observable
final class SongRenameDraft {
    var isPresented = false
    var title = ""
    var artist = ""

    /// Opens the alert on the song's current names.
    func begin(with song: Song) {
        title = song.title
        artist = song.artist
        isPresented = true
    }

    var trimmedTitle: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }
    var trimmedArtist: String { artist.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// A song needs both names: the library lists it by them.
    var isValid: Bool { !trimmedTitle.isEmpty && !trimmedArtist.isEmpty }
}

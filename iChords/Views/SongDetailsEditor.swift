import SwiftUI

/// Edits the two names a song goes by. Opened by tapping either of them in the chord
/// sheet's header, with that one already focused.
struct SongDetailsEditor: View {
    enum Field: String, Identifiable {
        case title, artist
        var id: String { rawValue }
    }

    @Environment(\.dismiss) private var dismiss

    let focus: Field
    let onSave: (String, String) -> Void

    @State private var title: String
    @State private var artist: String
    @FocusState private var focused: Field?

    init(song: Song, focus: Field, onSave: @escaping (String, String) -> Void) {
        self.focus = focus
        self.onSave = onSave
        _title = State(initialValue: song.title)
        _artist = State(initialValue: song.artist)
    }

    private var trimmedTitle: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var trimmedArtist: String { artist.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var canSave: Bool { !trimmedTitle.isEmpty && !trimmedArtist.isEmpty }

    var body: some View {
        NavigationStack {
            Form {
                Section("Title") {
                    field("Song name", text: $title, this: .title, next: .artist)
                }
                Section("Artist") {
                    field("Artist name", text: $artist, this: .artist, next: nil)
                }
            }
            .navigationTitle("Song details")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbar }
        }
        .presentationDetents([.medium])
        .onAppear { focused = focus }
    }

    private func field(_ prompt: String, text: Binding<String>, this: Field, next: Field?) -> some View {
        TextField(prompt, text: text)
            .focused($focused, equals: this)
            .textInputAutocapitalization(.words)
            .autocorrectionDisabled()
            .submitLabel(next == nil ? .done : .next)
            .onSubmit {
                if let next { focused = next } else { save() }
            }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button("Cancel") { dismiss() }
        }
        ToolbarItem(placement: .confirmationAction) {
            Button("Save", action: save).disabled(!canSave)
        }
    }

    private func save() {
        guard canSave else { return }
        onSave(trimmedTitle, trimmedArtist)
        dismiss()
    }
}

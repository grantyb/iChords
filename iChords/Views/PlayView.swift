import SwiftUI
import SwiftData

struct PlayView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(AppState.self) private var appState
    @Environment(SongFileSync.self) private var fileSync

    @Bindable var song: Song
    @State private var parsedSong: ParsedSong?
    @State private var sheetLines: [SheetLine] = []
    @State private var scroller = AutoScrollController()
    @State private var selectedChord: ChordSelection?
    @State private var rename = SongRenameDraft()
    @State private var choosingArtwork = false

    @State private var fileLink = SongFileLink()
    @State private var addedToLibrary = false

    // Edit mode
    @State private var isEditing = false
    @State private var editMode = EditModeController()

    var body: some View {
        content
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackgroundVisibility(.hidden, for: .navigationBar)
        .toolbar { toolbarItems }
        .safeAreaBar(edge: .bottom) { if !isEditing { transportBar } }
        .onAppear {
            loadSong()
            Task { await fileSync.refresh(song) }
            if let speed = song.scrollSpeed { scroller.pointsPerSecond = speed }
            scroller.pendingRestoreOffset = CGFloat(appState.activeSongScrollOffset)
            appState.openSong(id: song.id)
        }
        .onDisappear {
            scroller.isPlaying = false
            appState.activeSongScrollOffset = Double(scroller.offset)
            appState.closeSong()
            isEditing = false
        }
        .onChange(of: scroller.pointsPerSecond) { _, speed in
            song.scrollSpeed = speed
            try? modelContext.save()
        }
        .onChange(of: scroller.offset) { _, offset in
            appState.activeSongScrollOffset = Double(offset)
        }
        .sheet(item: Bindable(editMode).editingLine) { line in
            lineEditor(for: line)
        }
        .sheet(item: $selectedChord) { selection in
            ChordDetailSheet(selection: selection)
        }
        .sheet(isPresented: $choosingArtwork) {
            ArtworkPicker(song: song, onChoose: song.useArtwork)
        }
        .alert("Song details", isPresented: Bindable(rename).isPresented) {
            renameFields
        } message: {
            Text("The song's title and artist.")
        }
        .sheet(item: Bindable(fileLink).picker) { mode in
            DocumentPicker(mode: mode) { url in try? fileSync.link(song, to: url) }
        }
        .confirmationDialog(linkDialogTitle,
                            isPresented: Bindable(fileLink).showDialog,
                            titleVisibility: .visible) { linkDialogButtons }
        .alert("File sync", isPresented: Bindable(fileLink).error.isPresent) {
            Button("OK") { fileLink.error = nil }
        } message: {
            Text(fileLink.error ?? "")
        }
        .overlay(alignment: .bottom) { ToastView(text: fileLink.toast).padding(.bottom, 96) }
        .onChange(of: fileSync.importCount) {
            if !isEditing { loadSong() }
        }
    }

    @ViewBuilder
    private var content: some View {
        if let parsed = parsedSong {
            if isEditing {
                editModeContent(parsed)
            } else {
                sheet(parsed)
            }
        } else {
            ProgressView().frame(maxHeight: .infinity)
        }
    }

    @ToolbarContentBuilder
    private var toolbarItems: some ToolbarContent {
        ToolbarItemGroup(placement: .topBarTrailing) {
            if isInLibrary {
                libraryActions
            } else {
                Button("Add to library", systemImage: "plus") { addToLibrary() }
            }
        }
    }

    @ViewBuilder
    private var libraryActions: some View {
        Button("Linked file", systemImage: isLinked ? "icloud.fill" : "icloud") {
            fileLink.showDialog = true
        }
        if isEditing {
            Toggle(isOn: Bindable(editMode).isReordering) {
                Label("Reorder lines", systemImage: "arrow.up.arrow.down")
            }
            .toggleStyle(.button)
        }
        Toggle(isOn: Binding(get: { isEditing }, set: { _ in toggleEditMode() })) {
            Label("Edit", systemImage: "pencil")
        }
        .toggleStyle(.button)
        Toggle(isOn: Binding(get: { song.isFavourite }, set: { _ in song.toggleFavourite() })) {
            Label("Favourite", systemImage: song.isFavourite ? "heart.fill" : "heart")
        }
        .toggleStyle(.button)
        .tint(Theme.favourite)
    }

    // MARK: - Library

    /// A search hit opens as a song that has not been saved; `addedToLibrary` is what
    /// redraws the toolbar, since a model gaining its context is not observed.
    private var isInLibrary: Bool { addedToLibrary || song.modelContext != nil }

    private func addToLibrary() {
        SearchResultImporter(context: modelContext).addToLibrary(song)
        addedToLibrary = true
    }

    // MARK: - Sheet

    private func sheet(_ parsed: ParsedSong) -> some View {
        let refresh: (() async -> Void)? = isLinked
            ? { await fileLink.pullToRefresh(song, using: fileSync) }
            : nil
        return AutoScrollView(controller: scroller, onRefresh: refresh) {
            VStack(alignment: .leading, spacing: 0) {
                heroSection(parsed)
                SongSheetView(lines: sheetLines) { selectChord($0, in: parsed) }
                Spacer().frame(height: 240)
            }
        }
    }

    // MARK: - Transport

    private var transportBar: some View {
        GlassEffectContainer(spacing: 12) {
            HStack(spacing: 12) {
                playButton
                speedControls
            }
        }
        .padding(.horizontal, 16)
    }

    private var playButton: some View {
        Button {
            scroller.togglePlay()
            if scroller.isPlaying { song.recordSession() }
        } label: {
            Label(scroller.isPlaying ? "Pause" : "Play",
                  systemImage: scroller.isPlaying ? "pause.fill" : "play.fill")
                .labelStyle(.iconOnly)
                .font(.title3)
        }
        .buttonStyle(.glassProminent)
        .buttonBorderShape(.circle)
        .controlSize(.large)
        .keyboardShortcut(.space, modifiers: [])
    }

    /// Speed sits in one glass capsule: nudge either way, or drag straight to a rate.
    private var speedControls: some View {
        HStack(spacing: 4) {
            speedButton("minus", key: "-") { scroller.bumpSpeed(-AutoScrollController.speedStep) }
            speedSlider
            speedButton("plus", key: "=") { scroller.bumpSpeed(AutoScrollController.speedStep) }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .glassEffect(.regular, in: .capsule)
    }

    /// The tap target has to be built into the label: a frame put around a plain-styled
    /// button leaves its hit region the size of the glyph, which is a few points across.
    private func speedButton(_ systemImage: String, key: KeyEquivalent, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(systemImage == "plus" ? "Faster" : "Slower", systemImage: systemImage)
                .labelStyle(.iconOnly)
                .font(.body.weight(.semibold))
                .frame(width: 44, height: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .keyboardShortcut(key, modifiers: [])
    }

    private var speedSlider: some View {
        VStack(spacing: 0) {
            Text("\(Int(scroller.pointsPerSecond.rounded())) px/s")
                .font(.caption2)
                .monospacedDigit()
                .foregroundStyle(.secondary)
            Slider(value: Bindable(scroller).pointsPerSecond,
                   in: AutoScrollController.minSpeed...AutoScrollController.maxSpeed)
        }
    }

    private func heroSection(_ parsed: ParsedSong) -> some View {
        SongHeroHeader(
            song: song,
            parsed: parsed,
            chords: ChordProParser.uniqueChords(in: parsed),
            onChordTap: { selectChord($0, in: parsed) },
            onEditDetails: { rename.begin(with: song) },
            onChooseArtwork: { choosingArtwork = true }
        )
    }

    /// Opens the chord sheet on `symbol`, carrying the song's chords so the sheet can
    /// step through them.
    private func selectChord(_ symbol: String, in parsed: ParsedSong) {
        selectedChord = ChordSelection(symbol: symbol, songChords: ChordProParser.uniqueChords(in: parsed))
    }

    /// An alert rather than a sheet: it brings the keyboard up as part of its own
    /// transition, where a sheet settles first and the keyboard follows separately,
    /// dragging the sheet taller with it.
    @ViewBuilder
    private var renameFields: some View {
        TextField("Title", text: Bindable(rename).title)
            .textInputAutocapitalization(.words)
            .autocorrectionDisabled()
        TextField("Artist", text: Bindable(rename).artist)
            .textInputAutocapitalization(.words)
            .autocorrectionDisabled()
        Button("Cancel", role: .cancel) {}
        Button("Save") { applyRename() }.disabled(!rename.isValid)
    }

    private func applyRename() {
        guard rename.isValid else { return }
        apply(title: rename.trimmedTitle, artist: rename.trimmedArtist)
    }

    /// Renames the song in the library, and in the source's own header directives if it
    /// declares any, so the sheet and the linked file agree with the library.
    private func apply(title: String, artist: String) {
        song.title = title
        song.artist = artist
        let rewritten = ChordProHeader.rewriting(title: title, artist: artist, in: song.chords)
        if rewritten != song.chords {
            ChordVersion.saveNewVersion(for: song, text: rewritten, context: modelContext)
            fileSync.writeBack(song)
        }
        try? modelContext.save()
        loadSong()
    }

    // MARK: - Loading

    private func loadSong() {
        var parsed = ChordProParser.parse(song.chords)
        if parsed.artist == nil { parsed.artist = song.artist }
        if parsed.title == nil { parsed.title = song.title }
        parsedSong = parsed
        sheetLines = RawChordPro.sheetLines(from: song.chords)
    }

    // MARK: - File linking

    private var isLinked: Bool { song.linkedFileBookmark != nil }

    private var linkDialogTitle: String {
        if let name = song.linkedFileName { return "Linked to \(name)" }
        return "Keep this song in a file you can edit on your Mac, for example in iCloud Drive."
    }

    @ViewBuilder
    private var linkDialogButtons: some View {
        if isLinked {
            Button("Reload from file") {
                Task { fileLink.report(await fileSync.refresh(song, patience: .seconds(12))) }
            }
            Button("Save to file") { fileLink.report(fileSync.push(song)) }
            Button("Unlink", role: .destructive) { fileSync.unlink(song) }
        } else {
            Button("Save as a new file…") { fileLink.picker = fileLink.exportPicker(for: song) }
            Button("Link an existing file…") { fileLink.picker = .open }
        }
    }

    // MARK: - Edit mode

    private func saveEdits() {
        editMode.save(to: song, context: modelContext)
        fileSync.writeBack(song)
    }

    private func toggleEditMode() {
        if isEditing {
            isEditing = false
            editMode.isReordering = false
            loadSong()
        } else {
            editMode.load(from: song)
            isEditing = true
        }
    }

    private func lineEditor(for line: EditableLine) -> some View {
        let chords = editMode.lines.map(\.text).joined(separator: "\n")
        return LineEditorModal(
            line: line,
            uniqueChords: ChordProParser.uniqueChords(in: ChordProParser.parse(chords)),
            onSave: { newText in
                editMode.update(id: line.id, text: newText)
                saveEdits()
            }
        )
    }

    private func editModeContent(_ parsed: ParsedSong) -> some View {
        SongEditor(controller: editMode, onChange: saveEdits) { heroSection(parsed) }
    }
}

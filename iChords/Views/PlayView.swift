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
    @State private var artworkPresentation: ArtworkPresentation?

    // File linking
    @State private var showLinkDialog = false
    @State private var picker: DocumentPicker.Mode?
    @State private var syncError: String?
    @State private var toast: String?
    @State private var backgroundRefresh: Task<SongFileSync.RefreshResult, Never>?

    // Edit mode
    @State private var isEditing = false
    @State private var editMode = EditModeController()

    var body: some View {
        VStack(spacing: 0) {
            if let parsed = parsedSong {
                if isEditing {
                    editModeContent(parsed)
                } else {
                    sheet(parsed)
                    controls
                }
            } else {
                ProgressView("Loading...")
                    .foregroundColor(Color.secondary)
                    .frame(maxHeight: .infinity)
            }
        }
        .background(Color(.systemBackground))
        .toolbar { toolbarItems }
        .toolbarBackground(Color(.secondarySystemBackground), for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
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
            appState.save()
        }
        .sheet(item: Bindable(editMode).editingLine) { line in
            lineEditor(for: line)
        }
        .sheet(item: $selectedChord) { selection in
            ChordDetailSheet(selection: selection)
        }
        .fullScreenCover(item: $artworkPresentation) { ArtworkViewer(presentation: $0) }
        .sheet(item: $picker) { mode in
            DocumentPicker(mode: mode) { url in try? fileSync.link(song, to: url) }
        }
        .confirmationDialog(linkDialogTitle, isPresented: $showLinkDialog, titleVisibility: .visible) {
            linkDialogButtons
        }
        .alert("File sync", isPresented: Binding(get: { syncError != nil }, set: { if !$0 { syncError = nil } })) {
            Button("OK") { syncError = nil }
        } message: {
            Text(syncError ?? "")
        }
        .overlay(alignment: .bottom) { ToastView(text: toast).padding(.bottom, 96) }
        .onChange(of: fileSync.importCount) {
            if !isEditing { loadSong() }
        }
    }

    @ToolbarContentBuilder
    private var toolbarItems: some ToolbarContent {
        ToolbarItem(placement: .principal) {
            VStack(spacing: 1) {
                Text(song.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(Color.primary)
                    .lineLimit(1)
                Text(song.artist)
                    .font(.caption)
                    .foregroundColor(Color.secondary)
                    .lineLimit(1)
            }
        }
        ToolbarItemGroup(placement: .navigationBarTrailing) {
            Button { showLinkDialog = true } label: {
                Image(systemName: isLinked ? "icloud.fill" : "icloud")
                    .foregroundColor(isLinked ? Theme.accent : Color.secondary)
            }
            Button {
                toggleEditMode()
            } label: {
                Image(systemName: isEditing ? "pencil.slash" : "pencil")
                    .foregroundColor(isEditing ? Theme.accent : Color.secondary)
            }
            Button { song.toggleFavourite() } label: {
                Image(systemName: song.isFavourite ? "heart.fill" : "heart")
                    .foregroundColor(song.isFavourite ? Theme.favourite : Color.secondary)
            }
        }
    }

    // MARK: - Sheet

    private func sheet(_ parsed: ParsedSong) -> some View {
        let refresh: (() async -> Void)? = isLinked ? { await pullToRefresh() } : nil
        return AutoScrollView(controller: scroller, onRefresh: refresh) {
            VStack(alignment: .leading, spacing: 0) {
                heroSection(parsed)
                SongSheetView(lines: sheetLines) { selectChord($0, in: parsed) }
                Spacer().frame(height: 240)
            }
        }
    }

    // MARK: - Controls

    private var controls: some View {
        HStack(spacing: 8) {
            playButton
            speedButton("minus", key: "-") { scroller.bumpSpeed(-AutoScrollController.speedStep) }
            speedSlider
            speedButton("plus", key: "=") { scroller.bumpSpeed(AutoScrollController.speedStep) }
        }
        .padding(.horizontal, 10)
        .padding(.top, 8)
        .background { Color(.secondarySystemBackground).ignoresSafeArea(edges: .bottom) }
        .overlay(alignment: .top) { Rectangle().fill(Color(.tertiarySystemBackground)).frame(height: 1) }
    }

    private var playButton: some View {
        Button {
            scroller.togglePlay()
            if scroller.isPlaying { song.recordSession() }
        } label: {
            ZStack {
                Circle().fill(scroller.isPlaying ? Color(.tertiarySystemBackground) : Theme.accent)
                Image(systemName: scroller.isPlaying ? "pause.fill" : "play.fill")
                    .font(.title3)
                    .foregroundColor(scroller.isPlaying ? Theme.accent : .black)
            }
            .frame(width: 52, height: 52)
        }
        .keyboardShortcut(.space, modifiers: [])
    }

    private func speedButton(_ systemImage: String, key: KeyEquivalent, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.body.weight(.semibold))
                .foregroundColor(Color.primary)
                .frame(width: 44, height: 44)
                .background(Circle().stroke(Color(.tertiarySystemBackground), lineWidth: 1))
        }
        .keyboardShortcut(key, modifiers: [])
    }

    private var speedSlider: some View {
        VStack(spacing: 0) {
            Text("\(Int(scroller.pointsPerSecond.rounded())) px/s")
                .font(.system(.caption2, design: .monospaced))
                .foregroundColor(Color.secondary)
            Slider(value: Bindable(scroller).pointsPerSecond,
                   in: AutoScrollController.minSpeed...AutoScrollController.maxSpeed)
                .tint(Theme.accent)
        }
    }

    /// Fills the top half of the sheet so the first lines sit mid-screen when playback
    /// starts, rather than scrolling straight off the top.
    private func heroSection(_ parsed: ParsedSong) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Spacer(minLength: 0)
            artwork(size: 120, cornerRadius: 14)
                .overlay { artworkTapTarget }
            heroTitles(parsed)
            chordPalette(ChordProParser.uniqueChords(in: parsed))
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .containerRelativeFrame(.vertical, alignment: .bottom) { length, _ in length * 0.5 }
        .background {
            LinearGradient(colors: [Color(.systemBackground).opacity(0.3), Color(.systemBackground).opacity(0.85)],
                           startPoint: .top, endPoint: .bottom)
        }
        .background { blurredArtwork }
        .clipped()
        .cornerRadius(10, corners: [.bottomLeft, .bottomRight])
        .padding(.bottom, 8)
    }

    /// Measures the thumbnail's screen frame at the moment of the tap so the viewer
    /// zooms out of exactly where it is.
    private var artworkTapTarget: some View {
        GeometryReader { proxy in
            Color.clear.contentShape(Rectangle()).onTapGesture {
                guard let url = song.artworkUrl.flatMap(URL.init) else { return }
                let presentation = ArtworkPresentation(url: url, sourceFrame: proxy.frame(in: .global))
                withTransaction(Transaction.instant) { artworkPresentation = presentation }
            }
        }
    }

    private func heroTitles(_ parsed: ParsedSong) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(parsed.title ?? song.title)
                .font(.title2.bold())
                .foregroundColor(.white)
                .lineLimit(2)
            Text(parsed.artist ?? song.artist)
                .font(.headline)
                .foregroundColor(.white.opacity(0.7))
                .lineLimit(1)
        }
    }

    @ViewBuilder
    private func artwork(size: CGFloat, cornerRadius: CGFloat) -> some View {
        if let url = song.artworkUrl.flatMap(URL.init) {
            ArtworkImage(url: url)
                .frame(width: size, height: size)
                .cornerRadius(cornerRadius)
                .shadow(radius: 10)
        }
    }

    @ViewBuilder
    private var blurredArtwork: some View {
        if let url = song.artworkUrl.flatMap(URL.init) {
            ArtworkImage(url: url) { Color.clear }
                .blur(radius: 30)
                .brightness(-0.4)
                .scaleEffect(1.2)
                .clipped()
        }
    }

    /// Opens the chord sheet on `symbol`, carrying the song's chords so the sheet can
    /// step through them.
    private func selectChord(_ symbol: String, in parsed: ParsedSong) {
        selectedChord = ChordSelection(symbol: symbol, songChords: ChordProParser.uniqueChords(in: parsed))
    }

    @ViewBuilder
    private func chordPalette(_ chords: [String]) -> some View {
        if !chords.isEmpty {
            FlowLayout(spacing: 4) {
                ForEach(chords, id: \.self) { chord in
                    Button { selectedChord = ChordSelection(symbol: chord, songChords: chords) } label: {
                        Text(chord)
                            .font(.system(.caption2, design: .monospaced).bold())
                            .foregroundColor(Theme.accent)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Theme.accent.opacity(0.15))
                            .cornerRadius(4)
                    }
                }
            }
        }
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

    /// Lets the spinner retract after about a second while the fetch carries on behind it.
    private func pullToRefresh() async {
        Task { await restartBackgroundRefresh() }
        try? await Task.sleep(for: .seconds(1))
    }

    /// Pulling again cancels a poll that is still waiting. One that has already got the
    /// file is left to finish, and if it delivers an update no new attempt is queued.
    private func restartBackgroundRefresh() async {
        if let previous = backgroundRefresh {
            previous.cancel()
            if await previous.value == .updated { return }
        }
        let attempt = Task { await refreshInBackground() }
        backgroundRefresh = attempt
        _ = await attempt.value
        if backgroundRefresh == attempt { backgroundRefresh = nil }
    }

    /// A quick check first. If the file hasn't changed, say so and keep polling iCloud
    /// for a while longer, reporting only if it does turn up; giving up is silent.
    private func refreshInBackground() async -> SongFileSync.RefreshResult {
        let quick = await fileSync.refresh(song)
        guard quick == .unchanged else { showSyncResult(quick); return quick }
        showToast("The file hasn't changed. I'll keep trying in the background and let you know if it updates.")
        let later = await fileSync.refresh(song, patience: .seconds(30))
        if later == .updated { showSyncResult(later) }
        return later
    }

    /// Failures get an alert; cancellations are silent; anything else is a passing toast.
    private func showSyncResult(_ result: SongFileSync.RefreshResult) {
        if result == .cancelled { return }
        if case .failed = result { syncError = result.message; return }
        showToast(result.message)
    }

    private func showToast(_ message: String) {
        toast = message
        Task {
            try? await Task.sleep(for: .seconds(4))
            if toast == message { toast = nil }
        }
    }

    private var linkDialogTitle: String {
        if let name = song.linkedFileName { return "Linked to \(name)" }
        return "Keep this song in a file you can edit on your Mac, for example in iCloud Drive."
    }

    @ViewBuilder
    private var linkDialogButtons: some View {
        if isLinked {
            Button("Reload from file") { Task { showSyncResult(await fileSync.refresh(song, patience: .seconds(12))) } }
            Button("Unlink", role: .destructive) { fileSync.unlink(song) }
        } else {
            Button("Save as a new file…") { picker = .export(exportTempURL()) }
            Button("Link an existing file…") { picker = .open }
        }
    }

    /// Writes the current text to a temp file so the export picker can copy it to the chosen folder.
    private func exportTempURL() -> URL {
        let safeName = "\(song.artist) - \(song.title)".components(separatedBy: CharacterSet(charactersIn: "/:\\")).joined(separator: "-")
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(safeName).chordpro")
        try? song.chords.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    // MARK: - Edit mode

    private func saveEdits() {
        editMode.save(to: song, context: modelContext)
        fileSync.writeBack(song)
    }

    private func toggleEditMode() {
        if isEditing {
            isEditing = false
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
        List {
            heroSection(parsed)
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)

            ForEach(editMode.lines) { line in
                editModeRow(line)
            }
            .onMove { from, to in
                editMode.move(from: from, to: to)
                saveEdits()
            }

            Color.clear.frame(height: 40)
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
        }
        .listStyle(.plain)
        .background(Color(.systemBackground))
        .scrollContentBackground(.hidden)
        .environment(\.editMode, .constant(.active))
    }

    private func editModeRow(_ line: EditableLine) -> some View {
        HStack(spacing: 0) {
            editModeRowContent(line: line)
                .frame(maxWidth: .infinity, alignment: .leading)
            Spacer(minLength: 8)
            rowButton("trash", tint: Color.secondary.opacity(0.7)) {
                editMode.delete(id: line.id)
                saveEdits()
            }
            rowButton("plus.square.on.square", tint: Theme.accent.opacity(0.8)) {
                editMode.duplicate(id: line.id)
                saveEdits()
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { editMode.editingLine = line }
    }

    private func rowButton(_ systemImage: String, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.callout)
                .foregroundColor(tint)
                .frame(width: 32, height: 32)
        }
        .buttonStyle(.borderless)
    }

    @ViewBuilder
    private func editModeRowContent(line: EditableLine) -> some View {
        let trimmed = line.text.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty {
            HStack(spacing: 6) {
                Image(systemName: "return")
                    .font(.caption2)
                    .foregroundColor(Color(.tertiarySystemBackground))
                Text("blank line")
                    .font(.caption2)
                    .foregroundColor(Color(.tertiarySystemBackground))
            }
            .padding(.vertical, 4)
        } else if RawChordPro.isTabGroup(line.text) {
            VStack(spacing: 0) {
                ForEach(Array(line.text.components(separatedBy: "\n").enumerated()), id: \.offset) { _, tabLine in
                    TabLineView(text: tabLine)
                }
            }
            .padding(.vertical, 2)
        } else if RawChordPro.isSectionHeader(trimmed) {
            Text(editMode.sectionName(trimmed).uppercased())
                .font(.system(.caption, design: .monospaced).bold())
                .foregroundColor(Theme.section)
                .tracking(1)
                .padding(.vertical, 4)
        } else if RawChordPro.isDirective(trimmed) {
            Text(trimmed)
                .font(.system(.caption, design: .monospaced))
                .foregroundColor(Color.secondary)
                .italic()
                .padding(.vertical, 2)
        } else {
            Text(RawChordPro.attributed(trimmed, size: 14))
                .lineLimit(3)
                .padding(.vertical, 2)
        }
    }
}

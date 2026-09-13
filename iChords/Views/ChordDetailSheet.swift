import SwiftUI

/// A tapped chord and every chord the song declares, so the sheet can step through them.
struct ChordSelection: Identifiable {
    let symbol: String
    var songChords: [String] = []
    let id = UUID()

    /// The chords to step through, always including the tapped one.
    var chords: [String] { songChords.contains(symbol) ? songChords : [symbol] }
    var startIndex: Int { chords.firstIndex(of: symbol) ?? 0 }
}

struct ChordDetailSheet: View {
    @Environment(AppState.self) private var appState
    let selection: ChordSelection
    @State private var chordIndex: Int
    @State private var page = 0

    init(selection: ChordSelection) {
        self.selection = selection
        _chordIndex = State(initialValue: selection.startIndex)
    }

    private var symbol: String { selection.chords[chordIndex] }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            if let chord = Chord.parse(symbol) {
                header(chord)
                instrumentPicker
                diagram(chord)
            } else {
                Text("Couldn't read the chord \"\(symbol)\".")
                    .foregroundColor(Theme.textDim)
            }
            Spacer(minLength: 0)
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Theme.bg)
        .preferredColorScheme(.dark)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    /// The chord name, swipeable left and right through the song's other chords.
    private func header(_ chord: Chord) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 12) {
                stepButton("chevron.left", to: chordIndex - 1)
                Text(chord.symbol)
                    .font(.system(size: 34, weight: .bold, design: .rounded))
                    .foregroundColor(Theme.accent)
                    .contentTransition(.identity)
                stepButton("chevron.right", to: chordIndex + 1)
                Spacer()
                if selection.chords.count > 1 {
                    Text("\(chordIndex + 1) of \(selection.chords.count)")
                        .font(.caption)
                        .foregroundColor(Theme.textDim)
                }
            }
            Text(chord.noteNames.joined(separator: "  "))
                .font(.system(.subheadline, design: .monospaced))
                .foregroundColor(Theme.textDim)
            if !chord.quality.isRecognised {
                Text("Unfamiliar chord type; showing a plain triad.")
                    .font(.caption)
                    .foregroundColor(Theme.sectionColor)
            }
        }
        .contentShape(Rectangle())
        .simultaneousGesture(chordSwipe)
    }

    @ViewBuilder
    private func stepButton(_ icon: String, to index: Int) -> some View {
        if selection.chords.count > 1 {
            Button { show(index) } label: {
                Image(systemName: icon)
                    .font(.title3.weight(.semibold))
                    .foregroundColor(Theme.textDim)
                    .frame(width: 34, height: 40)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    /// Swiping the name moves to the song's next or previous chord, wrapping around.
    private var chordSwipe: some Gesture {
        DragGesture(minimumDistance: 24)
            .onEnded { value in
                guard abs(value.translation.width) > abs(value.translation.height) else { return }
                show(chordIndex + (value.translation.width < 0 ? 1 : -1))
            }
    }

    private func show(_ index: Int) {
        let count = selection.chords.count
        guard count > 1 else { return }
        chordIndex = (index % count + count) % count
        page = 0
    }

    private var instrumentPicker: some View {
        @Bindable var state = appState
        return Picker("Instrument", selection: $state.chordInstrument) {
            ForEach(ChordInstrument.allCases) { Text($0.rawValue).tag($0) }
        }
        .pickerStyle(.segmented)
        .onChange(of: appState.chordInstrument) { appState.save() }
    }

    private func diagram(_ chord: Chord) -> some View {
        let pages = pages(for: chord)
        return VStack(spacing: 6) {
            pager(pages)
            caption(pages)
        }
        .onChange(of: appState.chordInstrument) { old, new in
            // Guitar and fretboard share pages, as do piano and notation.
            if old.showsFretPositions != new.showsFretPositions || page >= pages.count { page = 0 }
        }
    }

    private func pager(_ pages: [DiagramPage]) -> some View {
        TabView(selection: $page) {
            ForEach(pages) { $0.content.frame(maxWidth: .infinity).tag($0.id) }
        }
        .tabViewStyle(.page(indexDisplayMode: .never))
        .frame(height: appState.chordInstrument == .guitar ? 250 : 150)
    }

    @ViewBuilder
    private func caption(_ pages: [DiagramPage]) -> some View {
        if let current = pages.first(where: { $0.id == page }) ?? pages.first {
            HStack {
                Text(current.caption)
                Spacer()
                if pages.count > 1 { Text("\(current.id + 1) of \(pages.count)  ‹ swipe ›") }
            }
            .font(.caption)
            .foregroundColor(Theme.textDim)
        }
    }

    private func pages(for chord: Chord) -> [DiagramPage] {
        switch appState.chordInstrument {
        case .guitar: return guitarPages(chord)
        case .fretboard: return fretboardPages(chord)
        case .piano: return pianoPages(chord)
        case .notation: return notationPages(chord)
        }
    }

    private func guitarPages(_ chord: Chord) -> [DiagramPage] {
        positionPages(chord) { AnyView(GuitarChordDiagram(voicing: $0)) }
    }

    private func fretboardPages(_ chord: Chord) -> [DiagramPage] {
        positionPages(chord) { AnyView(FretboardDiagram(voicing: $0)) }
    }

    /// One page per guitar position; the guitar and fretboard views share page numbers.
    private func positionPages(_ chord: Chord, render: (GuitarVoicing) -> AnyView) -> [DiagramPage] {
        let voicings = GuitarVoicings.voicings(for: chord)
        guard !voicings.isEmpty else {
            return [DiagramPage(id: 0, caption: "No guitar shape known for this chord.", content: AnyView(EmptyView()))]
        }
        return voicings.enumerated().map { i, v in
            DiagramPage(id: i, caption: positionCaption(v), content: render(v))
        }
    }

    private func positionCaption(_ voicing: GuitarVoicing) -> String {
        voicing.baseFret == 1 ? "Open position" : "\(Self.ordinal(voicing.baseFret)) fret"
    }

    private func pianoPages(_ chord: Chord) -> [DiagramPage] {
        voicingPages(chord) { AnyView(PianoChordDiagram(chord: chord, keys: $0)) }
    }

    private func notationPages(_ chord: Chord) -> [DiagramPage] {
        voicingPages(chord) { AnyView(StaffChordDiagram(chord: chord, keys: $0)) }
    }

    /// One page per inversion; the piano and notation views share page numbers.
    private func voicingPages(_ chord: Chord, render: ([Int]) -> AnyView) -> [DiagramPage] {
        chord.pianoVoicings.enumerated().map { i, keys in
            DiagramPage(id: i, caption: inversionCaption(chord, i), content: render(keys))
        }
    }

    private func inversionCaption(_ chord: Chord, _ index: Int) -> String {
        if chord.bassPitchClass != nil { return "Bass note lowest" }
        return index == 0 ? "Root position" : "\(Self.ordinal(index)) inversion"
    }

    private static func ordinal(_ n: Int) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .ordinal
        return formatter.string(from: NSNumber(value: n)) ?? "\(n)"
    }
}

/// One swipeable alternative in the chord sheet.
private struct DiagramPage: Identifiable {
    let id: Int
    let caption: String
    let content: AnyView
}

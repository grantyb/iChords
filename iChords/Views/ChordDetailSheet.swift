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
    @State private var page: Int?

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
                diagrams(chord)
            } else {
                Text("Couldn't read the chord \"\(symbol)\".")
                    .foregroundStyle(.secondary)
                Spacer()
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    // MARK: - Header

    private func header(_ chord: Chord) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            // The name takes the slack between the chevrons, so stepping to a shorter
            // chord doesn't drag the buttons across the sheet.
            HStack(spacing: 12) {
                stepButton("chevron.left", to: chordIndex - 1)
                Text(chord.symbol)
                    .font(.system(size: 34, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.accent)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                stepButton("chevron.right", to: chordIndex + 1)
                if selection.chords.count > 1 {
                    Text("\(chordIndex + 1) of \(selection.chords.count)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Text(chord.noteNames.joined(separator: "  "))
                .font(.subheadline)
                .monospaced()
                .foregroundStyle(.secondary)
            if !chord.quality.isRecognised {
                Text("Unfamiliar chord type; showing a plain triad.")
                    .font(.caption)
                    .foregroundStyle(Theme.section)
            }
        }
    }

    @ViewBuilder
    private func stepButton(_ icon: String, to index: Int) -> some View {
        if selection.chords.count > 1 {
            Button(icon == "chevron.left" ? "Previous chord" : "Next chord", systemImage: icon) {
                show(index)
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.glass)
            .buttonBorderShape(.circle)
        }
    }

    /// Steps to another of the song's chords, wrapping around at either end.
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
    }

    // MARK: - Diagrams

    private func diagrams(_ chord: Chord) -> some View {
        let captions = self.captions(for: chord)
        return VStack(spacing: 6) {
            pager(chord, count: captions.count)
            caption(captions)
        }
        .onChange(of: appState.chordInstrument) { old, new in
            // Guitar and fretboard share pages, as do piano and notation.
            if old.showsFretPositions != new.showsFretPositions { page = 0 }
        }
    }

    private func pager(_ chord: Chord, count: Int) -> some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 0) {
                ForEach(0..<count, id: \.self) { index in
                    diagram(chord, at: index)
                        .containerRelativeFrame(.horizontal)
                        .id(index)
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        .scrollPosition(id: $page)
        .scrollIndicators(.hidden)
    }

    @ViewBuilder
    private func diagram(_ chord: Chord, at index: Int) -> some View {
        switch appState.chordInstrument {
        case .guitar:
            if let voicing = voicings(chord)[safe: index] { GuitarChordDiagram(voicing: voicing) }
        case .fretboard:
            if let voicing = voicings(chord)[safe: index] { FretboardDiagram(voicing: voicing) }
        case .piano:
            if let keys = chord.pianoVoicings[safe: index] { PianoChordDiagram(chord: chord, keys: keys) }
        case .notation:
            if let keys = chord.pianoVoicings[safe: index] { StaffChordDiagram(chord: chord, keys: keys) }
        }
    }

    @ViewBuilder
    private func caption(_ captions: [String]) -> some View {
        let index = min(page ?? 0, captions.count - 1)
        if captions.indices.contains(index) {
            HStack {
                Text(captions[index])
                Spacer()
                if captions.count > 1 { Text("\(index + 1) of \(captions.count)") }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }

    // MARK: - Pages

    private func voicings(_ chord: Chord) -> [GuitarVoicing] { GuitarVoicings.voicings(for: chord) }

    private func captions(for chord: Chord) -> [String] {
        appState.chordInstrument.showsFretPositions ? positionCaptions(chord) : inversionCaptions(chord)
    }

    /// One page per guitar position; the guitar and fretboard views share page numbers.
    private func positionCaptions(_ chord: Chord) -> [String] {
        let voicings = voicings(chord)
        guard !voicings.isEmpty else { return ["No guitar shape known for this chord."] }
        return voicings.map { $0.baseFret == 1 ? "Open position" : "\(Self.ordinal($0.baseFret)) fret" }
    }

    /// One page per inversion; the piano and notation views share page numbers.
    private func inversionCaptions(_ chord: Chord) -> [String] {
        chord.pianoVoicings.indices.map { index in
            if chord.bassPitchClass != nil { return "Bass note lowest" }
            return index == 0 ? "Root position" : "\(Self.ordinal(index)) inversion"
        }
    }

    private static func ordinal(_ n: Int) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .ordinal
        return formatter.string(from: NSNumber(value: n)) ?? "\(n)"
    }
}

extension Collection {
    subscript(safe index: Index) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}

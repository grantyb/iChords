import SwiftUI

/// Wrapper so a tapped chord symbol can drive `.sheet(item:)`.
struct ChordSelection: Identifiable {
    let symbol: String
    var id: String { symbol }
}

struct ChordDetailSheet: View {
    @Environment(AppState.self) private var appState
    let symbol: String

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

    private func header(_ chord: Chord) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(chord.symbol)
                .font(.system(size: 34, weight: .bold, design: .rounded))
                .foregroundColor(Theme.accent)
            Text(chord.noteNames.joined(separator: "  "))
                .font(.system(.subheadline, design: .monospaced))
                .foregroundColor(Theme.textDim)
            if !chord.quality.isRecognised {
                Text("Unfamiliar chord type; showing a plain triad.")
                    .font(.caption)
                    .foregroundColor(Theme.sectionColor)
            }
        }
    }

    private var instrumentPicker: some View {
        @Bindable var state = appState
        return Picker("Instrument", selection: $state.chordInstrument) {
            ForEach(ChordInstrument.allCases) { Text($0.rawValue).tag($0) }
        }
        .pickerStyle(.segmented)
        .onChange(of: appState.chordInstrument) { appState.save() }
    }

    @ViewBuilder
    private func diagram(_ chord: Chord) -> some View {
        switch appState.chordInstrument {
        case .guitar: guitarDiagram(chord)
        case .fretboard: FretboardDiagram(chord: chord).frame(maxWidth: .infinity)
        case .piano: PianoChordDiagram(chord: chord).frame(maxWidth: .infinity)
        }
    }

    @ViewBuilder
    private func guitarDiagram(_ chord: Chord) -> some View {
        if let voicing = GuitarVoicings.voicing(for: chord) {
            GuitarChordDiagram(voicing: voicing)
                .frame(maxHeight: 260)
                .frame(maxWidth: .infinity)
        } else {
            Text("No guitar shape known for this chord.")
                .font(.subheadline)
                .foregroundColor(Theme.textDim)
                .frame(maxWidth: .infinity, minHeight: 120)
        }
    }
}

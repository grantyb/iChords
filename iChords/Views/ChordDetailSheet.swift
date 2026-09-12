import SwiftUI

/// Wrapper so a tapped chord symbol can drive `.sheet(item:)`.
struct ChordSelection: Identifiable {
    let symbol: String
    var id: String { symbol }
}

struct ChordDetailSheet: View {
    let symbol: String

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            if let chord = Chord.parse(symbol) {
                header(chord)
                diagrams(chord)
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

    private func diagrams(_ chord: Chord) -> some View {
        HStack(alignment: .top, spacing: 24) {
            guitarColumn(chord)
            pianoColumn(chord)
        }
    }

    private func guitarColumn(_ chord: Chord) -> some View {
        VStack(spacing: 6) {
            if let voicing = GuitarVoicings.voicing(for: chord) {
                GuitarChordDiagram(voicing: voicing)
                    .frame(width: 136)
            } else {
                Text("No guitar shape known")
                    .font(.caption)
                    .foregroundColor(Theme.textDim)
                    .frame(width: 136, height: 170)
            }
            caption("Guitar")
        }
    }

    private func pianoColumn(_ chord: Chord) -> some View {
        VStack(spacing: 6) {
            PianoChordDiagram(chord: chord)
                .frame(maxWidth: .infinity)
            caption("Piano")
        }
    }

    private func caption(_ text: String) -> some View {
        Text(text.uppercased())
            .font(.caption2.weight(.semibold))
            .tracking(1)
            .foregroundColor(Theme.textDim)
    }
}

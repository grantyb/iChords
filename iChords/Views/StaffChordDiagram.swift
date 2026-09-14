import SwiftUI

/// The chord written on a treble staff: one whole note per voiced note, with
/// accidentals, ledger lines, and seconds nudged aside so they don't overlap.
struct StaffChordDiagram: View {
    let chord: Chord
    /// Semitones above middle C, as `Chord.pianoVoicings` produces.
    var keys: [Int]

    init(chord: Chord, keys: [Int]? = nil) {
        self.chord = chord
        self.keys = keys ?? chord.pianoKeys
    }

    /// The voicing dropped an octave when it would otherwise sit above the staff, so
    /// the lowest note always falls between G below middle C and the F sharp above it.
    /// That is the range chord dictionaries use, and it keeps the chord on the staff.
    private var staffKeys: [Int] {
        guard let lowest = keys.min(), lowest > 6 else { return keys }
        return keys.map { $0 - 12 }
    }

    var body: some View {
        Canvas { context, size in
            let staff = Staff(size: size)
            drawLines(context, staff)
            drawClef(context, staff)
            drawNotes(context, staff)
        }
        .aspectRatio(2.2, contentMode: .fit)
    }

    // MARK: - Geometry

    /// A treble staff. Positions count diatonic steps from C0, so the bottom line
    /// (E4) is 30 and each step up is half a line gap.
    private struct Staff {
        static let bottomLine = 30
        static let topLine = 38

        let spacing: CGFloat
        let bottomLineY: CGFloat
        let left: CGFloat
        let width: CGFloat
        let noteX: CGFloat

        init(size: CGSize) {
            // Sits high in the canvas: chords hang below the staff more often than above.
            spacing = size.height / 10
            bottomLineY = size.height * 0.58
            left = 0
            width = size.width
            noteX = size.width * 0.45
        }

        func y(_ position: Int) -> CGFloat {
            bottomLineY - CGFloat(position - Self.bottomLine) * spacing / 2
        }
    }

    // MARK: - Staff

    private func drawLines(_ context: GraphicsContext, _ s: Staff) {
        var path = Path()
        for position in stride(from: Staff.bottomLine, through: Staff.topLine, by: 2) {
            path.move(to: CGPoint(x: s.left, y: s.y(position)))
            path.addLine(to: CGPoint(x: s.left + s.width, y: s.y(position)))
        }
        context.stroke(path, with: .color(Color.secondary), lineWidth: 1)
    }

    /// The treble clef glyph, sized so it spans the staff and curls below it.
    private func drawClef(_ context: GraphicsContext, _ s: Staff) {
        let label = Text(verbatim: "\u{1D11E}")
            .font(.system(size: s.spacing * 7.4))
            .foregroundColor(Color.primary)
        context.draw(context.resolve(label), at: CGPoint(x: s.left + s.spacing * 1.6, y: s.y(34)), anchor: .center)
    }

    // MARK: - Notes

    private func drawNotes(_ context: GraphicsContext, _ s: Staff) {
        let notes = StaffNote.notes(for: staffKeys, flats: chord.prefersFlats)
        for (index, note) in notes.enumerated() {
            let offset = isSecond(notes, at: index) ? s.spacing * 1.35 : 0
            let center = CGPoint(x: s.noteX + offset, y: s.y(note.position))
            drawLedgerLines(context, s, for: note.position, around: center)
            drawNotehead(context, at: center, spacing: s.spacing)
            if let accidental = note.accidental {
                drawAccidental(context, accidental, at: center, spacing: s.spacing, shifted: offset > 0)
            }
        }
    }

    /// True when this note sits one step above the one below it, so it must move aside.
    private func isSecond(_ notes: [StaffNote], at index: Int) -> Bool {
        index > 0 && notes[index].position - notes[index - 1].position == 1
    }

    private func drawNotehead(_ context: GraphicsContext, at center: CGPoint, spacing: CGFloat) {
        var layer = context
        layer.translateBy(x: center.x, y: center.y)
        layer.rotate(by: .degrees(-18))
        let rect = CGRect(x: -spacing * 0.72, y: -spacing * 0.45, width: spacing * 1.44, height: spacing * 0.9)
        layer.stroke(Path(ellipseIn: rect), with: .color(Color.primary), lineWidth: spacing * 0.3)
    }

    private func drawAccidental(_ context: GraphicsContext, _ symbol: String, at center: CGPoint, spacing: CGFloat, shifted: Bool) {
        let label = Text(symbol)
            .font(.system(size: spacing * 2.1, weight: .medium))
            .foregroundColor(Theme.accent)
        let x = center.x - spacing * (shifted ? 2.3 : 1.2)
        context.draw(context.resolve(label), at: CGPoint(x: x, y: center.y), anchor: .center)
    }

    /// Short lines carrying notes that sit above or below the staff.
    private func drawLedgerLines(_ context: GraphicsContext, _ s: Staff, for position: Int, around center: CGPoint) {
        var path = Path()
        for line in ledgerPositions(for: position) {
            path.move(to: CGPoint(x: center.x - s.spacing, y: s.y(line)))
            path.addLine(to: CGPoint(x: center.x + s.spacing, y: s.y(line)))
        }
        context.stroke(path, with: .color(Color.secondary), lineWidth: 1)
    }

    private func ledgerPositions(for position: Int) -> [Int] {
        if position < Staff.bottomLine {
            return Array(stride(from: Staff.bottomLine - 2, through: position, by: -2))
        }
        if position > Staff.topLine {
            return Array(stride(from: Staff.topLine + 2, through: position, by: 2))
        }
        return []
    }
}

/// One note on the staff: where it sits, and any accidental in front of it.
private struct StaffNote {
    let position: Int
    let accidental: String?

    /// Letter and accidental for each pitch class, spelled with sharps or with flats.
    private static let sharpSpellings: [(letter: Int, accidental: String?)] = [
        (0, nil), (0, "♯"), (1, nil), (1, "♯"), (2, nil), (3, nil),
        (3, "♯"), (4, nil), (4, "♯"), (5, nil), (5, "♯"), (6, nil),
    ]
    private static let flatSpellings: [(letter: Int, accidental: String?)] = [
        (0, nil), (1, "♭"), (1, nil), (2, "♭"), (2, nil), (3, nil),
        (4, "♭"), (4, nil), (5, "♭"), (5, nil), (6, "♭"), (6, nil),
    ]

    /// `keys` are semitones above middle C, lowest first.
    static func notes(for keys: [Int], flats: Bool) -> [StaffNote] {
        keys.sorted().map { key in
            let octave = Int(floor(Double(key) / 12)) + 4
            let spelling = (flats ? flatSpellings : sharpSpellings)[((key % 12) + 12) % 12]
            return StaffNote(position: octave * 7 + spelling.letter, accidental: spelling.accidental)
        }
    }
}

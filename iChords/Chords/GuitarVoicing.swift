import Foundation

/// One way to play a chord on a six-string guitar in standard tuning.
/// Arrays run low E to high e; a nil fret is a muted string; finger 0 means open/unfingered.
struct GuitarVoicing: Equatable {
    let frets: [Int?]
    let fingers: [Int]

    init(frets: [Int?], fingers: [Int]) {
        self.frets = frets
        self.fingers = fingers
    }

    var lowestFrettedFret: Int { frets.compactMap { $0 }.filter { $0 > 0 }.min() ?? 1 }
    var highestFret: Int { frets.compactMap { $0 }.max() ?? 0 }

    /// Fret shown at the top of the diagram; open chords start at 1.
    var baseFret: Int {
        highestFret <= 4 ? 1 : lowestFrettedFret
    }

    /// Parses a `ChordShapeTable` entry: "x,0,2,2,2,0|123". Fingers are consumed one
    /// digit per fretted string; strings past the end of the digits are unfingered.
    init?(encoded: String) {
        let parts = encoded.split(separator: "|", omittingEmptySubsequences: false)
        guard parts.count == 2 else { return nil }
        let frets = parts[0].split(separator: ",").map { $0 == "x" ? nil : Int($0) }
        guard frets.count == 6 else { return nil }
        var digits = parts[1].compactMap { $0.wholeNumberValue }
        let fingers = frets.map { fret -> Int in
            guard let fret, fret > 0, !digits.isEmpty else { return 0 }
            return digits.removeFirst()
        }
        self.init(frets: frets, fingers: fingers)
    }
}

/// Looks up or derives a playable voicing for a chord.
enum GuitarVoicings {
    /// The most compact voicing, or nil if the chord type has no known shape.
    static func voicing(for chord: Chord) -> GuitarVoicing? { voicings(for: chord).first }

    /// Every known position for the chord, lowest on the neck first. Slash chords
    /// without their own open shape fall back to the plain chord's positions.
    static func voicings(for chord: Chord) -> [GuitarVoicing] {
        guard chord.quality.isRecognised else { return standInVoicings(for: chord) }
        let table = tableVoicings(for: chord)
        var found = table.isEmpty ? movableVoicings(for: chord) : table
        if let open = openShapes[chord.symbol] {
            found.insert(open, at: 0)
        } else if chord.bassName != nil, let plain = Chord.parse(chord.rootName + chord.quality.suffix) {
            return voicings(for: plain)
        }
        return deduplicated(found)
    }

    /// An unfamiliar chord type gets the shapes of the plain triad shown in its place.
    private static func standInVoicings(for chord: Chord) -> [GuitarVoicing] {
        let bass = chord.bassName.map { "/" + $0 } ?? ""
        guard let triad = Chord.parse(chord.rootName + chord.quality.shapeSuffix + bass) else { return [] }
        return voicings(for: triad)
    }

    // MARK: - Chord dictionary shapes

    private static let tableSuffixes = ["maj7": "Maj7", "maj9": "Maj9", "maj11": "Maj11", "maj13": "Maj13"]

    private static func tableVoicings(for chord: Chord) -> [GuitarVoicing] {
        let root = NoteName.name(for: chord.rootPitchClass, flats: true)
        let suffix = tableSuffixes[chord.quality.suffix] ?? chord.quality.suffix
        return (ChordShapeTable.shapes[root + suffix] ?? []).compactMap(GuitarVoicing.init(encoded:))
    }

    private static func deduplicated(_ voicings: [GuitarVoicing]) -> [GuitarVoicing] {
        var seen: [GuitarVoicing] = []
        for v in voicings where !seen.contains(where: { $0.frets == v.frets }) { seen.append(v) }
        return seen
    }

    // MARK: - Movable shapes

    /// Relative frets from the root fret; nil = muted. Root string is index 0 (low E) or 1 (A).
    private struct Shape {
        let rootString: Int
        let offsets: [Int?]
        let fingers: [Int]
    }

    private static func movableVoicings(for chord: Chord) -> [GuitarVoicing] {
        let shapes = shapes[chord.quality.suffix] ?? []
        return shapes.flatMap { realiseAll($0, root: chord.rootPitchClass) }
            .sorted { $0.highestFret < $1.highestFret }
    }

    /// The shape at every root position that keeps all frets within reach.
    private static func realiseAll(_ shape: Shape, root: Int) -> [GuitarVoicing] {
        let openPitch = shape.rootString == 0 ? 4 : 9   // E or A
        let lowestOffset = shape.offsets.compactMap { $0 }.min() ?? 0
        var rootFret = ((root - openPitch) % 12 + 12) % 12
        if rootFret + lowestOffset < 0 { rootFret += 12 }
        return stride(from: rootFret, through: 15, by: 12).compactMap { realise(shape, at: $0) }
    }

    private static func realise(_ shape: Shape, at rootFret: Int) -> GuitarVoicing? {
        guard rootFret + (shape.offsets.compactMap { $0 }.max() ?? 0) <= 15 else { return nil }
        let frets = shape.offsets.map { $0.map { rootFret + $0 } }
        return GuitarVoicing(frets: frets, fingers: shape.fingers)
    }

    private static let shapes: [String: [Shape]] = [
        "": [Shape(rootString: 0, offsets: [0, 2, 2, 1, 0, 0], fingers: [1, 3, 4, 2, 1, 1]),
             Shape(rootString: 1, offsets: [nil, 0, 2, 2, 2, 0], fingers: [0, 1, 2, 3, 4, 1])],
        "m": [Shape(rootString: 0, offsets: [0, 2, 2, 0, 0, 0], fingers: [1, 3, 4, 1, 1, 1]),
              Shape(rootString: 1, offsets: [nil, 0, 2, 2, 1, 0], fingers: [0, 1, 3, 4, 2, 1])],
        "7": [Shape(rootString: 0, offsets: [0, 2, 0, 1, 0, 0], fingers: [1, 3, 1, 2, 1, 1]),
              Shape(rootString: 1, offsets: [nil, 0, 2, 0, 2, 0], fingers: [0, 1, 3, 1, 4, 1])],
        "m7": [Shape(rootString: 0, offsets: [0, 2, 0, 0, 0, 0], fingers: [1, 3, 1, 1, 1, 1]),
               Shape(rootString: 1, offsets: [nil, 0, 2, 0, 1, 0], fingers: [0, 1, 3, 1, 2, 1])],
        "maj7": [Shape(rootString: 0, offsets: [0, nil, 1, 1, 0, nil], fingers: [1, 0, 3, 4, 2, 0]),
                 Shape(rootString: 1, offsets: [nil, 0, 2, 1, 2, 0], fingers: [0, 1, 3, 2, 4, 1])],
        "dim": [Shape(rootString: 1, offsets: [nil, 0, 1, 2, 1, nil], fingers: [0, 1, 2, 4, 3, 0])],
        "dim7": [Shape(rootString: 1, offsets: [nil, 0, 1, 2, 1, 2], fingers: [0, 1, 2, 4, 3, 4])],
        "m7b5": [Shape(rootString: 1, offsets: [nil, 0, 1, 0, 1, nil], fingers: [0, 1, 3, 2, 4, 0])],
        "aug": [Shape(rootString: 0, offsets: [0, nil, 2, 1, 1, nil], fingers: [1, 0, 4, 2, 3, 0]),
                Shape(rootString: 1, offsets: [nil, 0, 3, 2, 2, 1], fingers: [0, 1, 4, 2, 3, 1])],
        "sus2": [Shape(rootString: 1, offsets: [nil, 0, 2, 2, 0, 0], fingers: [0, 1, 3, 4, 1, 1])],
        "sus4": [Shape(rootString: 0, offsets: [0, 2, 2, 2, 0, 0], fingers: [1, 2, 3, 4, 1, 1]),
                 Shape(rootString: 1, offsets: [nil, 0, 2, 2, 3, 0], fingers: [0, 1, 2, 3, 4, 1])],
        "7sus4": [Shape(rootString: 1, offsets: [nil, 0, 2, 0, 3, 0], fingers: [0, 1, 3, 1, 4, 1])],
        "add9": [Shape(rootString: 1, offsets: [nil, 0, -1, 2, 0, nil], fingers: [0, 2, 1, 4, 3, 0])],
        "madd9": [Shape(rootString: 1, offsets: [nil, 0, 2, 4, 1, 0], fingers: [0, 1, 3, 4, 2, 1])],
        "6": [Shape(rootString: 1, offsets: [nil, 0, 2, 2, 2, 2], fingers: [0, 1, 3, 3, 3, 3])],
        "m6": [Shape(rootString: 1, offsets: [nil, 0, 2, 2, 1, 2], fingers: [0, 1, 3, 4, 2, 4])],
        "9": [Shape(rootString: 1, offsets: [nil, 0, -1, 0, 0, 0], fingers: [0, 2, 1, 3, 3, 3])],
        "m9": [Shape(rootString: 1, offsets: [nil, 0, -2, 0, 0, 0], fingers: [0, 2, 1, 3, 3, 3])],
        "maj9": [Shape(rootString: 1, offsets: [nil, 0, -1, 1, 0, nil], fingers: [0, 2, 1, 4, 3, 0])],
        "mmaj9": [Shape(rootString: 1, offsets: [nil, 0, -2, 1, 0, nil], fingers: [0, 2, 1, 4, 3, 0])],
        "5": [Shape(rootString: 0, offsets: [0, 2, 2, nil, nil, nil], fingers: [1, 3, 4, 0, 0, 0]),
              Shape(rootString: 1, offsets: [nil, 0, 2, 2, nil, nil], fingers: [0, 1, 3, 4, 0, 0])],
    ]

    // MARK: - Open chords

    private static func open(_ frets: [Int?], _ fingers: [Int]) -> GuitarVoicing {
        GuitarVoicing(frets: frets, fingers: fingers)
    }

    private static let openShapes: [String: GuitarVoicing] = [
        "C": open([nil, 3, 2, 0, 1, 0], [0, 3, 2, 0, 1, 0]),
        "D": open([nil, nil, 0, 2, 3, 2], [0, 0, 0, 1, 3, 2]),
        "E": open([0, 2, 2, 1, 0, 0], [0, 2, 3, 1, 0, 0]),
        "F": open([nil, nil, 3, 2, 1, 1], [0, 0, 3, 2, 1, 1]),
        "G": open([3, 2, 0, 0, 0, 3], [2, 1, 0, 0, 0, 3]),
        "A": open([nil, 0, 2, 2, 2, 0], [0, 0, 1, 2, 3, 0]),
        "Am": open([nil, 0, 2, 2, 1, 0], [0, 0, 2, 3, 1, 0]),
        "Dm": open([nil, nil, 0, 2, 3, 1], [0, 0, 0, 2, 3, 1]),
        "Em": open([0, 2, 2, 0, 0, 0], [0, 2, 3, 0, 0, 0]),
        "A7": open([nil, 0, 2, 0, 2, 0], [0, 0, 2, 0, 3, 0]),
        "B7": open([nil, 2, 1, 2, 0, 2], [0, 2, 1, 3, 0, 4]),
        "C7": open([nil, 3, 2, 3, 1, 0], [0, 3, 2, 4, 1, 0]),
        "D7": open([nil, nil, 0, 2, 1, 2], [0, 0, 0, 2, 1, 3]),
        "E7": open([0, 2, 0, 1, 0, 0], [0, 2, 0, 1, 0, 0]),
        "G7": open([3, 2, 0, 0, 0, 1], [3, 2, 0, 0, 0, 1]),
        "Am7": open([nil, 0, 2, 0, 1, 0], [0, 0, 2, 0, 1, 0]),
        "Dm7": open([nil, nil, 0, 2, 1, 1], [0, 0, 0, 2, 1, 1]),
        "Em7": open([0, 2, 0, 0, 0, 0], [0, 2, 0, 0, 0, 0]),
        "Cmaj7": open([nil, 3, 2, 0, 0, 0], [0, 3, 2, 0, 0, 0]),
        "Dmaj7": open([nil, nil, 0, 2, 2, 2], [0, 0, 0, 1, 1, 1]),
        "Amaj7": open([nil, 0, 2, 1, 2, 0], [0, 0, 2, 1, 3, 0]),
        "Emaj7": open([0, 2, 1, 1, 0, 0], [0, 3, 1, 2, 0, 0]),
        "Fmaj7": open([nil, nil, 3, 2, 1, 0], [0, 0, 3, 2, 1, 0]),
        "Gmaj7": open([3, 2, 0, 0, 0, 2], [3, 2, 0, 0, 0, 1]),
        "Asus2": open([nil, 0, 2, 2, 0, 0], [0, 0, 1, 2, 0, 0]),
        "Dsus2": open([nil, nil, 0, 2, 3, 0], [0, 0, 0, 1, 2, 0]),
        "D7sus2": open([nil, nil, 0, 2, 1, 0], [0, 0, 0, 2, 1, 0]),
        "Esus4": open([0, 2, 2, 2, 0, 0], [0, 1, 2, 3, 0, 0]),
        "Asus4": open([nil, 0, 2, 2, 3, 0], [0, 0, 1, 2, 3, 0]),
        "Dsus4": open([nil, nil, 0, 2, 3, 3], [0, 0, 0, 1, 2, 3]),
        "Cadd9": open([nil, 3, 2, 0, 3, 0], [0, 2, 1, 0, 3, 0]),
        "Ammaj9": open([nil, 0, 6, 5, 5, 7], [0, 0, 2, 1, 1, 4]),
        "Bmadd11": open([nil, 2, 0, 4, 0, 0], [0, 1, 0, 3, 0, 0]),
        "Em7b5": open([0, 1, 0, 0, 3, 0], [0, 1, 0, 0, 3, 0]),
        "D/F#": open([2, 0, 0, 2, 3, 2], [1, 0, 0, 2, 4, 3]),
        "G/B": open([nil, 2, 0, 0, 0, 3], [0, 1, 0, 0, 0, 3]),
        "Gmaj7/B": open([nil, 2, 0, 0, 0, 2], [0, 1, 0, 0, 0, 2]),
        "C/G": open([3, 3, 2, 0, 1, 0], [3, 4, 2, 0, 1, 0]),
        "C/E": open([0, 3, 2, 0, 1, 0], [0, 3, 2, 0, 1, 0]),
        "Am/G": open([3, 0, 2, 2, 1, 0], [4, 0, 2, 3, 1, 0]),
        "F/C": open([nil, 3, 3, 2, 1, 1], [0, 3, 4, 2, 1, 1]),
    ]
}

import Foundation

/// A chord symbol broken into its root, quality, and optional slash bass.
struct Chord: Equatable {
    let symbol: String
    let rootName: String
    let rootPitchClass: Int
    let quality: ChordQuality
    let bassName: String?
    let bassPitchClass: Int?

    private static let pattern = try! NSRegularExpression(pattern: #"^([A-G])([#b]?)([^/]*)(?:/([A-G][#b]?))?$"#)

    static func parse(_ symbol: String) -> Chord? {
        let trimmed = symbol.trimmingCharacters(in: CharacterSet(charactersIn: "[] "))
        let range = NSRange(trimmed.startIndex..., in: trimmed)
        guard let m = pattern.firstMatch(in: trimmed, range: range) else { return nil }
        let root = group(1, in: m, of: trimmed) + group(2, in: m, of: trimmed)
        let bass = m.range(at: 4).location == NSNotFound ? nil : group(4, in: m, of: trimmed)
        return Chord(
            symbol: trimmed,
            rootName: root,
            rootPitchClass: NoteName.pitchClass(of: root) ?? 0,
            quality: ChordQuality.named(group(3, in: m, of: trimmed)),
            bassName: bass,
            bassPitchClass: bass.flatMap(NoteName.pitchClass(of:))
        )
    }

    private static func group(_ i: Int, in match: NSTextCheckingResult, of text: String) -> String {
        guard let r = Range(match.range(at: i), in: text) else { return "" }
        return String(text[r])
    }

    /// Pitch classes sounding in the chord, root first, bass note included if present.
    var pitchClasses: [Int] {
        var classes = quality.intervals.map { (rootPitchClass + $0) % 12 }
        if let bass = bassPitchClass, !classes.contains(bass) { classes.insert(bass, at: 0) }
        return classes
    }

    /// Keys to highlight on a two-octave keyboard, as semitones above its low C.
    /// Root position stacked upward from the root; a slash bass sits below the
    /// remaining chord tones, which are placed in the lowest octave above it.
    var pianoKeys: [Int] {
        guard let bass = bassPitchClass, bass != rootPitchClass else { return rootPositionKeys }
        let upper = pitchClasses.filter { $0 != bass }.map { $0 > bass ? $0 : $0 + 12 }.sorted()
        return foldIntoKeyboard([bass] + upper)
    }

    /// Root position followed by each inversion. Slash chords and chords with more
    /// than four notes offer only their single voicing.
    var pianoVoicings: [[Int]] {
        let root = rootPositionKeys
        guard bassPitchClass == nil, root.count <= 4 else { return [pianoKeys] }
        return (0..<root.count).map { inversion in
            foldIntoKeyboard(Array(root.dropFirst(inversion)) + root.prefix(inversion).map { $0 + 12 })
        }
    }

    private var rootPositionKeys: [Int] {
        foldIntoKeyboard(quality.intervals.map { rootPitchClass + $0 })
    }

    /// Keeps the voicing on the two-octave diagram: drop it an octave when it fits,
    /// otherwise show only the overflowing keys an octave lower.
    private func foldIntoKeyboard(_ keys: [Int]) -> [Int] {
        guard let top = keys.max(), top >= 24 else { return keys }
        if let bottom = keys.min(), bottom >= 12 { return keys.map { $0 - 12 } }
        return keys.map { $0 >= 24 ? $0 - 12 : $0 }
    }

    var prefersFlats: Bool { rootName.hasSuffix("b") || (bassName?.hasSuffix("b") ?? false) }

    var noteNames: [String] {
        pitchClasses.map { NoteName.name(for: $0, flats: prefersFlats) }
    }
}

enum NoteName {
    private static let sharps = ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]
    private static let flats  = ["C", "Db", "D", "Eb", "E", "F", "Gb", "G", "Ab", "A", "Bb", "B"]

    static func pitchClass(of name: String) -> Int? {
        sharps.firstIndex(of: name) ?? flats.firstIndex(of: name)
    }

    static func name(for pitchClass: Int, flats useFlats: Bool) -> String {
        (useFlats ? flats : sharps)[((pitchClass % 12) + 12) % 12]
    }
}

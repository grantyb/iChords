import Foundation

/// The interval structure of a chord, keyed by its canonical suffix (e.g. "m7").
struct ChordQuality: Equatable {
    let suffix: String
    let intervals: [Int]
    let isRecognised: Bool

    private static let table: [String: [Int]] = [
        "": [0, 4, 7],
        "m": [0, 3, 7],
        "7": [0, 4, 7, 10],
        "m7": [0, 3, 7, 10],
        "maj7": [0, 4, 7, 11],
        "dim": [0, 3, 6],
        "dim7": [0, 3, 6, 9],
        "m7b5": [0, 3, 6, 10],
        "aug": [0, 4, 8],
        "sus2": [0, 2, 7],
        "sus4": [0, 5, 7],
        "7sus4": [0, 5, 7, 10],
        "7sus2": [0, 2, 7, 10],
        "add9": [0, 4, 7, 14],
        "madd9": [0, 3, 7, 14],
        "madd11": [0, 3, 7, 17],
        "6": [0, 4, 7, 9],
        "m6": [0, 3, 7, 9],
        "9": [0, 4, 7, 10, 14],
        "m9": [0, 3, 7, 10, 14],
        "maj9": [0, 4, 7, 11, 14],
        "mmaj9": [0, 3, 7, 11, 14],
        "11": [0, 4, 7, 10, 14, 17],
        "m11": [0, 3, 7, 10, 14, 17],
        "maj11": [0, 4, 7, 11, 14, 17],
        "13": [0, 4, 7, 10, 14, 21],
        "m13": [0, 3, 7, 10, 14, 21],
        "maj13": [0, 4, 7, 11, 14, 21],
        "69": [0, 4, 7, 9, 14],
        "7b5": [0, 4, 6, 10],
        "7b9": [0, 4, 7, 10, 13],
        "7#9": [0, 4, 7, 10, 15],
        "5": [0, 7],
    ]

    private static let aliases: [String: String] = [
        "maj": "", "M": "", "major": "",
        "min": "m", "-": "m", "minor": "m",
        "M7": "maj7", "Maj7": "maj7", "ma7": "maj7", "Δ7": "maj7", "Δ": "maj7",
        "mi7": "m7", "min7": "m7", "-7": "m7",
        "°": "dim", "o": "dim", "°7": "dim7", "o7": "dim7",
        "ø": "m7b5", "ø7": "m7b5", "m7-5": "m7b5",
        "+": "aug", "#5": "aug",
        "sus": "sus4", "4": "sus4", "2": "sus2",
        "add2": "add9", "2add9": "add9", "madd2": "madd9", "madd4": "madd11",
        "M9": "maj9", "Maj9": "maj9",
        "mM9": "mmaj9", "mMaj9": "mmaj9", "minmaj9": "mmaj9", "-maj9": "mmaj9",
        "Maj11": "maj11", "M11": "maj11", "Maj13": "maj13", "M13": "maj13",
        "6/9": "69", "6add9": "69", "7-5": "7b5", "7+9": "7#9",
    ]

    static func named(_ raw: String) -> ChordQuality {
        let cleaned = raw.replacingOccurrences(of: "(", with: "").replacingOccurrences(of: ")", with: "")
        let canonical = aliases[cleaned] ?? cleaned
        if let intervals = table[canonical] {
            return ChordQuality(suffix: canonical, intervals: intervals, isRecognised: true)
        }
        return fallback(for: cleaned)
    }

    /// The suffix whose shapes to draw: an unfamiliar type borrows its stand-in triad's.
    var shapeSuffix: String {
        if isRecognised { return suffix }
        return intervals == Self.table["m"] ? "m" : ""
    }

    /// Unknown suffix: guess a minor or major triad so the diagrams still show something useful.
    private static func fallback(for raw: String) -> ChordQuality {
        let minor = raw.hasPrefix("m") && !raw.hasPrefix("maj")
        return ChordQuality(suffix: raw, intervals: table[minor ? "m" : ""]!, isRecognised: false)
    }
}

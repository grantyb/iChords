import Foundation

/// Turns Ultimate Guitar's tab markup into ChordPro.
///
/// UG marks chords as `[ch]Am[/ch]`, wraps chord-over-lyric pairs in `[tab]…[/tab]`,
/// and writes section names as bare `[Verse 1]` lines. Chords sitting above a lyric
/// line are folded into it at the same column, so `[Am]` lands inline where it was
/// aligned; section names become Markdown headings the sheet already understands.
/// Authors sometimes paste lyrics with HTML entities still encoded (`she&rsquo;s`), so
/// those are decoded first, before columns are counted.
enum UltimateGuitarConverter {
    private static let chordTag = try! NSRegularExpression(pattern: #"\[ch\](.*?)\[/ch\]"#)
    private static let sectionLine = try! NSRegularExpression(pattern: #"^\s*\[([^\[\]]+)\]\s*$"#)

    struct Metadata {
        var title: String?
        var artist: String?
        var key: String?
        var capo: Int?
    }

    static func chordPro(from content: String, metadata: Metadata = Metadata()) -> String {
        let body = convertBody(content.decodingHTMLEntities.normalisingLineEndings())
        return (directives(metadata) + [body]).joined(separator: "\n")
    }

    private static func directives(_ m: Metadata) -> [String] {
        var lines: [String] = []
        if let title = m.title { lines.append("{title: \(title)}") }
        if let artist = m.artist { lines.append("{artist: \(artist)}") }
        if let key = m.key, !key.isEmpty { lines.append("{key: \(key)}") }
        if let capo = m.capo, capo > 0 { lines.append("{capo: \(capo)}") }
        return lines
    }

    // MARK: - Body

    private static func convertBody(_ text: String) -> String {
        let stripped = text
            .replacingOccurrences(of: "[tab]", with: "")
            .replacingOccurrences(of: "[/tab]", with: "")
        return mergeChordLines(stripped.components(separatedBy: "\n"))
            .map(convertLine)
            .joined(separator: "\n")
            .trimmingCharacters(in: .newlines)
    }

    /// Folds each chord-only line into the lyric line beneath it.
    private static func mergeChordLines(_ lines: [String]) -> [String] {
        var result: [String] = []
        var i = 0
        while i < lines.count {
            let line = lines[i]
            if isChordOnly(line), i + 1 < lines.count, isLyric(lines[i + 1]) {
                result.append(merge(chordLine: line, into: lines[i + 1]))
                i += 2
            } else {
                result.append(line)
                i += 1
            }
        }
        return result
    }

    private static func isChordOnly(_ line: String) -> Bool {
        line.contains("[ch]") && chordTag.stringByReplacingMatches(in: line, range: fullRange(line), withTemplate: "")
            .trimmingCharacters(in: .whitespaces).isEmpty
    }

    private static func isLyric(_ line: String) -> Bool {
        !line.contains("[ch]") && !line.trimmingCharacters(in: .whitespaces).isEmpty && !isSectionHeading(line)
    }

    /// Places each chord at the column it occupied above the lyric, padding the lyric if needed.
    private static func merge(chordLine: String, into lyric: String) -> String {
        var merged = Array(lyric)
        for chord in chordPlacements(chordLine).reversed() {
            while merged.count < chord.column { merged.append(" ") }
            merged.insert(contentsOf: "[\(chord.symbol)]", at: chord.column)
        }
        return String(merged)
    }

    /// Chord symbols and the column each starts at once the tags are removed.
    private static func chordPlacements(_ line: String) -> [(symbol: String, column: Int)] {
        var placements: [(String, Int)] = []
        var column = 0
        var cursor = line.startIndex
        for match in chordTag.matches(in: line, range: fullRange(line)) {
            guard let whole = Range(match.range, in: line), let inner = Range(match.range(at: 1), in: line) else { continue }
            column += line.distance(from: cursor, to: whole.lowerBound)
            placements.append((String(line[inner]), column))
            column += line.distance(from: inner.lowerBound, to: inner.upperBound)
            cursor = whole.upperBound
        }
        return placements
    }

    // MARK: - Lines

    private static func convertLine(_ line: String) -> String {
        if let heading = sectionName(line) { return "# \(heading)" }
        return chordTag.stringByReplacingMatches(in: line, range: fullRange(line), withTemplate: "[$1]")
    }

    private static func isSectionHeading(_ line: String) -> Bool { sectionName(line) != nil }

    private static func sectionName(_ line: String) -> String? {
        guard !line.contains("[ch]"), let match = sectionLine.firstMatch(in: line, range: fullRange(line)),
              let range = Range(match.range(at: 1), in: line) else { return nil }
        return String(line[range])
    }

    private static func fullRange(_ s: String) -> NSRange { NSRange(s.startIndex..., in: s) }
}

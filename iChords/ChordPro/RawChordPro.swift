import SwiftUI

enum SheetLineKind {
    case blank
    case tab([String])
    case directive(String)
    case section(String)
    case text(String)
}

struct SheetLine: Identifiable {
    let id: Int
    let kind: SheetLineKind
}

/// Classifies and styles raw ChordPro source lines without reinterpreting their layout.
enum RawChordPro {
    private static let tabLinePattern = try! NSRegularExpression(pattern: #"^[A-Ga-g]#?\|"#)
    private static let sectionPattern = try! NSRegularExpression(
        pattern: #"^(Chorus|Verse|Bridge|Intro|Outro|Pre-Chorus|Interlude|Solo|Tag)(\s*\d*)\s*:?\s*$"#,
        options: .caseInsensitive
    )
    private static let chordPattern = try! NSRegularExpression(pattern: #"\[([^\]]*)\]"#)
    private static let hiddenDirectives: Set<String> = ["title", "t", "artist", "subtitle", "st"]

    // MARK: - Classification

    static func isTabLine(_ text: String) -> Bool {
        let t = text.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return false }
        return tabLinePattern.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)) != nil
    }

    /// True when a (possibly multi-line) block begins with a tab line.
    static func isTabGroup(_ text: String) -> Bool {
        isTabLine(text.components(separatedBy: "\n").first ?? text)
    }

    /// Headings are Markdown-style `# Title` lines, `{start_of_...}` directives, or
    /// bare names from the common-section list (Verse 2, Chorus:, Solo).
    static func isSectionHeader(_ text: String) -> Bool {
        let t = text.trimmingCharacters(in: .whitespaces)
        return isMarkdownHeading(t)
            || sectionPattern.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)) != nil
            || t.hasPrefix("{start_of_")
    }

    static func isMarkdownHeading(_ text: String) -> Bool {
        text.trimmingCharacters(in: .whitespaces).hasPrefix("#")
    }

    /// The display title for a heading line: `## Instrumental:` becomes `Instrumental`,
    /// `{start_of_verse: Verse 1}` becomes `Verse 1`.
    static func sectionTitle(_ text: String) -> String {
        let t = text.trimmingCharacters(in: .whitespaces)
        if let r = t.range(of: #"(?<=:\s)[\w ]+(?=\})"#, options: .regularExpression) { return String(t[r]) }
        let stripped = t.drop { $0 == "#" }.trimmingCharacters(in: .whitespaces)
        return stripped.hasSuffix(":") ? String(stripped.dropLast()).trimmingCharacters(in: .whitespaces) : stripped
    }

    static func isDirective(_ text: String) -> Bool {
        let t = text.trimmingCharacters(in: .whitespaces)
        return t.hasPrefix("{") && t.hasSuffix("}")
    }

    private static func isHiddenDirective(_ text: String) -> Bool {
        guard isDirective(text) else { return false }
        let body = text.trimmingCharacters(in: .whitespaces).dropFirst().dropLast()
        let key = body.prefix { $0 != ":" && $0 != " " }.lowercased()
        return hiddenDirectives.contains(key)
    }

    // MARK: - Sheet lines

    /// Splits raw source into displayable lines, grouping consecutive tab rows.
    static func sheetLines(from raw: String) -> [SheetLine] {
        let rows = raw.normalisingLineEndings().components(separatedBy: "\n")
        var result: [SheetLine] = []
        var i = 0
        while i < rows.count {
            if isTabLine(rows[i]) {
                let end = tabGroupEnd(in: rows, from: i)
                result.append(SheetLine(id: i, kind: .tab(Array(rows[i..<end]))))
                i = end
            } else {
                if let kind = classify(rows[i]) { result.append(SheetLine(id: i, kind: kind)) }
                i += 1
            }
        }
        return result
    }

    private static func tabGroupEnd(in rows: [String], from start: Int) -> Int {
        var j = start + 1
        while j < rows.count && isTabLine(rows[j]) { j += 1 }
        return j
    }

    private static func classify(_ row: String) -> SheetLineKind? {
        let trimmed = row.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty { return .blank }
        if isHiddenDirective(trimmed) { return nil }
        if isSectionHeader(trimmed) { return .section(isMarkdownHeading(trimmed) ? sectionTitle(trimmed) : trimmed) }
        if isDirective(trimmed) { return .directive(trimmed) }
        return .text(trimmed)
    }

    // MARK: - Styling

    /// Styles a raw line with inline `[chord]` markers highlighted in place.
    /// When `tappable`, each chord carries a `chordURL` link so a Text can report taps via `openURL`.
    static func attributed(_ raw: String, size: CGFloat, tappable: Bool = false) -> AttributedString {
        var result = AttributedString()
        let ns = raw as NSString
        var lastEnd = 0
        for match in chordPattern.matches(in: raw, range: NSRange(location: 0, length: ns.length)) {
            result += lyricRun(ns.substring(with: NSRange(location: lastEnd, length: match.range.location - lastEnd)), size: size)
            result += chordRun(ns.substring(with: match.range), size: size, tappable: tappable)
            lastEnd = match.range.location + match.range.length
        }
        result += lyricRun(ns.substring(from: lastEnd), size: size)
        return result
    }

    // MARK: - Chord tap links

    private static let chordURLScheme = "ichords-chord"

    static func chordURL(for symbol: String) -> URL? {
        var components = URLComponents()
        components.scheme = chordURLScheme
        components.host = "chord"
        components.queryItems = [URLQueryItem(name: "symbol", value: symbol)]
        return components.url
    }

    /// The chord symbol encoded by `chordURL(for:)`, or nil for any other URL.
    static func chordSymbol(from url: URL) -> String? {
        guard url.scheme == chordURLScheme,
              let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems else { return nil }
        return items.first { $0.name == "symbol" }?.value
    }

    private static func lyricRun(_ text: String, size: CGFloat) -> AttributedString {
        var part = AttributedString(text)
        part.foregroundColor = Color.primary
        part.font = Font.system(size: size)
        return part
    }

    private static func chordRun(_ text: String, size: CGFloat, tappable: Bool) -> AttributedString {
        var part = AttributedString(text)
        part.foregroundColor = Theme.accent
        part.font = Font.system(size: size, weight: .bold, design: .monospaced)
        if tappable { part.link = chordURL(for: String(text.dropFirst().dropLast())) }
        return part
    }
}

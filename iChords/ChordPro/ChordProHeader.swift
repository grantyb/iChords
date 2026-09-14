import Foundation

/// The `{title:}` and `{artist:}` directives a ChordPro source declares in its header.
///
/// `Song` keeps the library's own record of both names, but the sheet prefers what the
/// source declares — so a rename has to reach the directives too, or the header, and the
/// linked file behind it, would go on showing the old name.
enum ChordProHeader {
    private static let titleKeys: Set<String> = ["title", "t"]
    private static let artistKeys: Set<String> = ["artist"]

    private static let directive = try! NSRegularExpression(
        pattern: #"^(\s*)\{\s*(\w+)\s*[:\s]\s*(.*?)\s*\}(\s*)$"#
    )

    /// `source` with its title and artist directives rewritten. A source that declares
    /// neither comes back untouched: there is nothing in it to keep in step.
    static func rewriting(title: String, artist: String, in source: String) -> String {
        source
            .components(separatedBy: "\n")
            .map { rewriting(line: $0, title: title, artist: artist) }
            .joined(separator: "\n")
    }

    private static func rewriting(line: String, title: String, artist: String) -> String {
        guard let match = directive.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
              let key = capture(2, of: match, in: line) else { return line }
        switch key.lowercased() {
        case let folded where titleKeys.contains(folded): return rewritten(line, match, key: key, value: title)
        case let folded where artistKeys.contains(folded): return rewritten(line, match, key: key, value: artist)
        default: return line
        }
    }

    /// Keeps the line's indentation, the key as it was spelled, and any trailing
    /// carriage return, so only the value changes.
    private static func rewritten(_ line: String, _ match: NSTextCheckingResult, key: String, value: String) -> String {
        let indent = capture(1, of: match, in: line) ?? ""
        let trailing = capture(4, of: match, in: line) ?? ""
        return "\(indent){\(key): \(value)}\(trailing)"
    }

    private static func capture(_ index: Int, of match: NSTextCheckingResult, in line: String) -> String? {
        Range(match.range(at: index), in: line).map { String(line[$0]) }
    }
}

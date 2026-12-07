import Foundation

enum HTMLEntities {
    private static let pattern = try! NSRegularExpression(pattern: #"&(#x[0-9a-fA-F]+|#[0-9]+|[a-zA-Z]+);"#)
    private static let named: [String: String] = [
        "quot": "\"", "apos": "'", "lt": "<", "gt": ">", "nbsp": "\u{00A0}",
        "lsquo": "\u{2018}", "rsquo": "\u{2019}", "ldquo": "\u{201C}", "rdquo": "\u{201D}",
        "hellip": "\u{2026}", "ndash": "\u{2013}", "mdash": "\u{2014}", "eacute": "\u{00E9}", "egrave": "\u{00E8}",
        "agrave": "\u{00E0}", "ntilde": "\u{00F1}", "uuml": "\u{00FC}", "ouml": "\u{00F6}", "auml": "\u{00E4}",
        "deg": "\u{00B0}", "copy": "\u{00A9}", "times": "\u{00D7}",
    ]

    /// Decodes numeric and common named entities; `&amp;` is done last so it can't
    /// create new entities. Unknown names are left as they are.
    static func decode(_ text: String) -> String {
        let ns = NSMutableString(string: text)
        for match in pattern.matches(in: text, range: NSRange(location: 0, length: ns.length)).reversed() {
            let name = ns.substring(with: match.range(at: 1))
            guard name != "amp", let replacement = character(named: name) else { continue }
            ns.replaceCharacters(in: match.range, with: replacement)
        }
        return (ns as String).replacingOccurrences(of: "&amp;", with: "&")
    }

    private static func character(named name: String) -> String? {
        if name.hasPrefix("#x"), let code = UInt32(name.dropFirst(2), radix: 16) { return Unicode.Scalar(code).map { String($0) } }
        if name.hasPrefix("#"), let code = UInt32(name.dropFirst()) { return Unicode.Scalar(code).map { String($0) } }
        return named[name]
    }
}

extension String {
    var decodingHTMLEntities: String { HTMLEntities.decode(self) }
}

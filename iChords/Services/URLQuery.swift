import Foundation

extension URL {
    /// A URL with its query values properly escaped.
    ///
    /// `addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed)` leaves "&", "+"
    /// and "=" alone — they are legal *in* a query, but not *inside a value*, so an
    /// artist like "Echo & the Bunnymen" ends the parameter at the ampersand and the
    /// server sees a search for "Echo".
    init?(_ base: String, query: KeyValuePairs<String, String>) {
        guard var components = URLComponents(string: base) else { return nil }
        components.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        // URLComponents escapes the rest but leaves "+", which these services read as a space.
        components.percentEncodedQuery = components.percentEncodedQuery?
            .replacingOccurrences(of: "+", with: "%2B")
        guard let url = components.url else { return nil }
        self = url
    }
}

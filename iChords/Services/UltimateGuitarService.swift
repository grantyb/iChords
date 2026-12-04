import Foundation

/// Scrapes Ultimate Guitar's website. Every page embeds its data as JSON in a
/// `js-store` element, so search, artist and tab pages are all read the same way.
/// Requests use a desktop browser user agent; the mobile site omits the data.
enum UltimateGuitarService {
    private static let userAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/128.0 Safari/537.36"
    private static let host = "https://www.ultimate-guitar.com"

    private static let chordsTypeFilter = "300"

    /// A page of chords tabs matching the title, most-voted first. The first page
    /// also carries the chords catalogue of any artist whose name matches.
    static func search(query: String, page: Int) async throws -> SearchResultPage {
        async let byTitle = searchPage(["search_type": "title", "type": chordsTypeFilter,
                                        "value": query, "page": String(page)])
        async let byArtist = artistTabs(matching: query, page: page)
        let titlePage = try await byTitle
        let tabs = try await deduplicated(titlePage.results + byArtist)
            .filter(\.isChords)
            .sorted { $0.votes ?? 0 > $1.votes ?? 0 }
        return SearchResultPage(results: tabs.map(\.searchResult), hasMore: titlePage.hasMore)
    }

    /// The tab's content converted to ChordPro, or empty if the page can't be read.
    static func fetchChords(url: URL) async -> String {
        guard let page = try? await load(TabPage.self, from: url) else { return "" }
        let view = page.tab_view
        let metadata = UltimateGuitarConverter.Metadata(
            title: page.tab.song_name, artist: page.tab.artist_name,
            key: page.tab.tonality_name, capo: view.meta?.capo)
        return UltimateGuitarConverter.chordPro(from: view.wiki_tab.content, metadata: metadata)
    }

    // MARK: - Pages

    private static func searchPage(_ query: KeyValuePairs<String, String>) async throws -> SearchPage {
        guard let url = URL("\(host)/search.php", query: query) else { throw URLError(.badURL) }
        return try await load(SearchPage.self, from: url)
    }

    private static func artistTabs(matching query: String, page: Int) async throws -> [Tab] {
        guard page == 1 else { return [] }
        return try await artistTabs(for: searchPage(["search_type": "bands", "value": query]).results)
    }

    /// First page of chords for each matching artist, fetched concurrently.
    private static func artistTabs(for artists: [Tab]) async throws -> [Tab] {
        let urls = artists.prefix(3).compactMap { $0.artist_url.flatMap { URL(string: host + $0 + "?filter=chords") } }
        return try await withThrowingTaskGroup(of: [Tab].self) { group in
            for url in urls { group.addTask { (try? await load(ArtistPage.self, from: url))?.tabs ?? [] } }
            return try await group.reduce(into: []) { $0 += $1 }
        }
    }

    private static func deduplicated(_ tabs: [Tab]) -> [Tab] {
        var seen = Set<Int>()
        return tabs.filter { tab in
            guard let id = tab.id else { return false }
            return seen.insert(id).inserted
        }
    }

    // MARK: - Loading

    private static func load<Page: Decodable>(_ type: Page.Type, from url: URL) async throws -> Page {
        var request = URLRequest(url: url)
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        let (data, _) = try await URLSession.shared.data(for: request)
        let json = try storeJSON(in: String(decoding: data, as: UTF8.self))
        return try JSONDecoder().decode(Store<Page>.self, from: json).store.page.data
    }

    /// The JSON from `<div class="js-store" data-content="…">`, with HTML entities decoded.
    private static func storeJSON(in html: String) throws -> Data {
        guard let start = html.range(of: "class=\"js-store\" data-content=\""),
              let end = html[start.upperBound...].range(of: "\"") else { throw URLError(.cannotParseResponse) }
        return Data(decodingHTMLEntities(String(html[start.upperBound..<end.lowerBound])).utf8)
    }

    private static let entityPattern = try! NSRegularExpression(pattern: #"&(#x[0-9a-fA-F]+|#[0-9]+|[a-zA-Z]+);"#)
    private static let namedEntities: [String: String] = [
        "quot": "\"", "apos": "'", "lt": "<", "gt": ">", "nbsp": "\u{00A0}",
        "lsquo": "\u{2018}", "rsquo": "\u{2019}", "ldquo": "\u{201C}", "rdquo": "\u{201D}",
        "hellip": "\u{2026}", "ndash": "\u{2013}", "mdash": "\u{2014}", "eacute": "\u{00E9}", "egrave": "\u{00E8}",
        "agrave": "\u{00E0}", "ntilde": "\u{00F1}", "uuml": "\u{00FC}", "ouml": "\u{00F6}", "auml": "\u{00E4}",
        "deg": "\u{00B0}", "copy": "\u{00A9}", "times": "\u{00D7}",
    ]

    /// Decodes numeric and common named entities; `&amp;` is done last so it can't
    /// create new entities. Unknown names are left as they are.
    private static func decodingHTMLEntities(_ text: String) -> String {
        let ns = NSMutableString(string: text)
        for match in entityPattern.matches(in: text, range: NSRange(location: 0, length: ns.length)).reversed() {
            let name = ns.substring(with: match.range(at: 1))
            guard name != "amp", let replacement = decodeEntity(named: name) else { continue }
            ns.replaceCharacters(in: match.range, with: replacement)
        }
        return (ns as String).replacingOccurrences(of: "&amp;", with: "&")
    }

    private static func decodeEntity(named name: String) -> String? {
        if name.hasPrefix("#x"), let code = UInt32(name.dropFirst(2), radix: 16) { return Unicode.Scalar(code).map { String($0) } }
        if name.hasPrefix("#"), let code = UInt32(name.dropFirst()) { return Unicode.Scalar(code).map { String($0) } }
        return namedEntities[name]
    }

    // MARK: - Page models

    private struct Store<Page: Decodable>: Decodable { let store: Outer; struct Outer: Decodable { let page: Inner }; struct Inner: Decodable { let data: Page } }

    private struct SearchPage: Decodable {
        let results: [Tab]
        let pagination: Pagination?
        struct Pagination: Decodable { let total: Int?; let current: Int? }

        var hasMore: Bool { (pagination?.current ?? 1) < (pagination?.total ?? 1) }
    }

    private struct ArtistPage: Decodable {
        let other_tabs: [Tab]?
        let album_tabs: [Tab]?
        let feat_tabs: [Tab]?
        var tabs: [Tab] { (other_tabs ?? []) + (album_tabs ?? []) + (feat_tabs ?? []) }
    }

    private struct TabPage: Decodable {
        let tab: Tab
        let tab_view: TabView
        struct TabView: Decodable {
            let wiki_tab: WikiTab
            /// Sometimes an empty array rather than an object, so decode leniently.
            let meta: Meta?
            struct WikiTab: Decodable { let content: String }
            struct Meta: Decodable { let capo: Int? }

            private enum CodingKeys: String, CodingKey { case wiki_tab, meta }

            init(from decoder: Decoder) throws {
                let container = try decoder.container(keyedBy: CodingKeys.self)
                wiki_tab = try container.decode(WikiTab.self, forKey: .wiki_tab)
                meta = try? container.decode(Meta.self, forKey: .meta)
            }
        }
    }

    /// A search hit, an artist's tab, or the tab on its own page; artists only carry a name and URL.
    private struct Tab: Decodable {
        let id: Int?
        let song_name: String?
        let artist_name: String?
        let type: String?
        let tab_url: String?
        let artist_url: String?
        let rating: Double?
        let votes: Int?
        let version: Int?
        let tonality_name: String?

        var isChords: Bool { type == "Chords" && tab_url?.contains("/tab/") == true }

        var searchResult: SearchResult {
            SearchResult(sourceId: String(id ?? 0), title: song_name ?? "",
                         artist: artist_name ?? "", detail: detail, url: tab_url.flatMap(URL.init))
        }

        private var detail: String {
            var parts = ["v\(version ?? 1)"]
            if let rating { parts.append(String(format: "★ %.1f", rating)) }
            if let votes { parts.append("\(votes) votes") }
            return parts.joined(separator: " · ")
        }
    }
}

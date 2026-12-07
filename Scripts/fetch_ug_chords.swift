// Fetches chords from Ultimate Guitar as .chordpro files, using the app's own service
// and converter so the output matches an in-app import exactly.
//
// Build and run (needs network, so outside any sandbox):
//   cp Scripts/fetch_ug_chords.swift /tmp/main.swift && swiftc -o /tmp/fetch_ug_chords /tmp/main.swift \
//     iChords/Services/UltimateGuitarService.swift iChords/Services/URLQuery.swift \
//     iChords/Models/SongResult.swift iChords/ChordPro/UltimateGuitarConverter.swift iChords/ChordPro/HTMLEntities.swift \
//     iChords/Sync/LinkedFile.swift
//   /tmp/fetch_ug_chords <output dir> <list file>
//
// The list file has one song per line as "Title | Artist".
import Foundation

struct Request {
    let title: String
    let artist: String
}

/// Lowercase alphanumerics only, with "&" read as "and", so punctuation and spacing don't matter.
func normalise(_ text: String) -> String {
    text.lowercased().replacingOccurrences(of: "&", with: "and")
        .unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }.map(String.init).joined()
}

func similarity(_ a: String, _ b: String) -> Double {
    let x = Array(normalise(a)), y = Array(normalise(b))
    guard !x.isEmpty, !y.isEmpty else { return 0 }
    if x.count >= 4, y.count >= 4, String(x).contains(String(y)) || String(y).contains(String(x)) { return 1 }
    var previous = Array(0...y.count)
    for (i, cx) in x.enumerated() {
        var current = [i + 1]
        for (j, cy) in y.enumerated() {
            current.append(min(previous[j + 1] + 1, current[j] + 1, previous[j] + (cx == cy ? 0 : 1)))
        }
        previous = current
    }
    return 1 - Double(previous[y.count]) / Double(max(x.count, y.count))
}

func matches(_ result: SearchResult, _ request: Request) -> Bool {
    similarity(result.artist, request.artist) >= 0.75 && similarity(result.title, request.title) >= 0.75
}

/// Best hit: the most-voted match. Tries the title,
/// then the artist's catalogue for titles that are common words.
func find(_ request: Request) async throws -> SearchResult? {
    for query in [request.title, request.artist] {
        let hits = try await UltimateGuitarService.search(query: query, page: 1).results.filter { matches($0, request) }
        if let hit = hits.max(by: { $0.votes < $1.votes }) { return hit }
    }
    return nil
}

func safeFileName(_ name: String) -> String {
    name.components(separatedBy: CharacterSet(charactersIn: "/:\\")).joined(separator: "-")
}

func parseRequests(_ path: String) throws -> [Request] {
    try String(contentsOfFile: path, encoding: .utf8).split(separator: "\n").compactMap { line in
        let parts = line.split(separator: "|", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
        return parts.count == 2 ? Request(title: parts[0], artist: parts[1]) : nil
    }
}

func fetch(_ request: Request, into directory: URL) async throws -> String {
    guard let hit = try await find(request), let url = hit.url else { return "NOT FOUND  \(request.title) — \(request.artist)" }
    let chords = await UltimateGuitarService.fetchChords(url: url)
    guard !chords.isEmpty else { return "EMPTY      \(request.title) — \(request.artist)" }
    let file = directory.appendingPathComponent(safeFileName("\(hit.artist) - \(hit.title)") + ".chordpro")
    try chords.write(to: file, atomically: true, encoding: .utf8)
    return "OK         \(file.lastPathComponent)  (\(hit.detail ?? ""))"
}

let arguments = CommandLine.arguments
guard arguments.count == 3 else {
    print("usage: fetch_ug_chords <output dir> <list file>")
    exit(1)
}
let directory = URL(fileURLWithPath: arguments[1])
let requests = try parseRequests(arguments[2])

let done = DispatchSemaphore(value: 0)
Task {
    for request in requests {
        do { print(try await fetch(request, into: directory)) } catch { print("FAILED     \(request.title) — \(request.artist): \(error.localizedDescription)") }
    }
    done.signal()
}
done.wait()

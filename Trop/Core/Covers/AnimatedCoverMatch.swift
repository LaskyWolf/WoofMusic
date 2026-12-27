import Foundation

/// The album or song whose animated cover is wanted.
struct AnimatedCoverQuery: Hashable, Sendable {
    var artist: String
    var album: String?
    var title: String?
}

/// Square for a cover in a card or on a page, 3:4 for the edge-to-edge player and the Lock Screen.
enum AnimatedCoverShape: String, Sendable {
    case square = "motionDetailSquare"
    case tall = "motionDetailTall"
}

/// Finds an album's animated cover in Apple Music's public search results, album pages and video playlists.
enum AnimatedCoverMatch {
    private struct Results: Decodable {
        struct Item: Decodable {
            let artistName: String?
            let trackName: String?
            let collectionName: String?
            let collectionViewUrl: String?
        }
        let results: [Item]
    }

    /// The pages of the albums that really match, the same edition first. A search also returns tributes and karaoke.
    static func albumPages(in data: Data, for query: AnimatedCoverQuery) -> [URL] {
        guard let items = try? JSONDecoder().decode(Results.self, from: data).results else { return [] }
        let matches = items.filter { item in
            guard isSameArtist(query.artist, item.artistName ?? "") else { return false }
            if let album = query.album { return plain(album) == plain(item.collectionName ?? "") }
            return plain(query.title ?? "") == plain(item.trackName ?? "")
        }
        let wanted = (query.album ?? "").lowercased()
        let sameEdition = matches.filter { $0.collectionName?.lowercased() == wanted }
        let pages = (sameEdition + matches).compactMap { item -> URL? in
            guard var parts = item.collectionViewUrl.flatMap(URLComponents.init(string:)) else { return nil }
            parts.query = nil
            return parts.url.flatMap(trusted)
        }
        return pages.reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
    }

    static func video(in page: String, _ shape: AnimatedCoverShape) -> URL? {
        value(of: "video", in: page, shape).flatMap(URL.init(string:)).flatMap(trusted)
    }

    /// The video's first frame as a picture.
    static func preview(in page: String, _ shape: AnimatedCoverShape) -> URL? {
        let size = shape == .tall ? "900x1200" : "1000x1000"
        return value(of: "url", in: page, shape)
            .flatMap { URL(string: $0.replacingOccurrences(of: "{w}x{h}bb.{f}", with: size + "bb.jpg")) }
            .flatMap(trusted)
    }

    private struct Version {
        let width: Int
        let isHEVC: Bool
        let rate: Int
        let uri: String
    }

    /// The sharpest version of at most 3 Mbit/s, about 8 MB.
    static func version(in playlist: String, at address: URL) -> URL? {
        let lines = playlist.components(separatedBy: .newlines)
        let versions = zip(lines, lines.dropFirst()).compactMap { info, uri -> Version? in
            guard info.hasPrefix("#EXT-X-STREAM-INF"),
                  let rate = info.firstMatch(of: #/[:,]BANDWIDTH=(\d+)/#).flatMap({ Int($0.1) }), rate <= 3_000_000,
                  let width = info.firstMatch(of: #/RESOLUTION=(\d+)x/#).flatMap({ Int($0.1) }) else { return nil }
            return Version(width: width, isHEVC: info.contains("hvc1"), rate: rate, uri: uri)
        }
        let best = versions.max { ($0.width, $0.isHEVC ? 1 : 0, $0.rate) < ($1.width, $1.isHEVC ? 1 : 0, $1.rate) }
        return best.flatMap { URL(string: $0.uri, relativeTo: address)?.absoluteURL }.flatMap(trusted)
    }

    /// The one unprotected MP4 file the playlist's parts are cut from.
    static func file(in playlist: String, at address: URL) -> URL? {
        guard !playlist.contains("#EXT-X-KEY"),
              let name = playlist.firstMatch(of: #/#EXT-X-MAP:URI="([^"]+)"/#).map({ String($0.1) }) else { return nil }
        let parts = Set(playlist.components(separatedBy: .newlines).filter { !$0.isEmpty && !$0.hasPrefix("#") })
        guard parts == [name] else { return nil }
        return URL(string: name, relativeTo: address).flatMap { trusted($0.absoluteURL) }
    }

    /// Without capitals, accents, punctuation, and notes such as "(Deluxe Edition)", "(feat. X)" or "- Single".
    /// "(Taylor's Version)" and "(Live)" stay: those have other covers.
    static func plain(_ name: String) -> String {
        name.lowercased()
            .replacing(#/\s*[(\[][^)\]]*\b(deluxe|edition|expanded|remaster|remastered|bonus|explicit|feat|ft|featuring)\b[^)\]]*[)\]]/#, with: "")
            .replacing(#/\s+-\s+(single|ep)$/#, with: "")
            .folding(options: .diacriticInsensitive, locale: nil)
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    private static func isSameArtist(_ wanted: String, _ found: String) -> Bool {
        let wanted = plain(wanted)
        guard !wanted.isEmpty else { return false }
        return plain(found) == wanted || found.split(separator: #/\s*(,|&|\bfeat\.|\bx\b)\s*/#).contains { plain(String($0)) == wanted }
    }

    /// The first `"key":"…"` after the shape's name in the page's data.
    private static func value(of key: String, in page: String, _ shape: AnimatedCoverShape) -> String? {
        guard let start = page.range(of: "\"\(shape.rawValue)\":{")?.upperBound else { return nil }
        let data = page[start...].prefix(3000)
        guard let from = data.range(of: "\"\(key)\":\"")?.upperBound,
              let end = data[from...].firstIndex(of: "\"") else { return nil }
        return data[from..<end].replacingOccurrences(of: "\\u002F", with: "/")
    }

    /// Only Apple's own servers, over HTTPS.
    private static func trusted(_ url: URL) -> URL? {
        guard url.scheme == "https", let host = url.host() else { return nil }
        return [".apple.com", ".mzstatic.com"].contains(where: host.hasSuffix) ? url : nil
    }
}

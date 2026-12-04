//
//  GeniusProvider.swift
//  Trop
//
//  Created by 686udjie on 17/07/2026.
//

// https://github.com/spicetify/cli/blob/main/CustomApps/lyrics-plus/ProviderGenius.js

import Foundation

struct GeniusProvider: LyricsProvider {
    let id = "genius"
    let name = "Genius"

    private let searchBase = "https://genius.com/api/search/song"

    func fetch(query: LyricsQuery) async throws -> [LyricLine] {
        // A network error is passed on, so being offline is not taken for "no lyrics".
        var networkError: (any Error)?
        for title in titleVariants(query.title) {
            do {
                let lines = try await fetchOnce(artist: query.artist, title: title)
                if !lines.isEmpty { return lines }
            } catch is LyricsError {
                continue
            } catch {
                networkError = error
            }
        }
        throw networkError ?? LyricsError.notFound
    }

    // MARK: - Search + scrape

    private func fetchOnce(artist: String, title: String) async throws -> [LyricLine] {
        let url = try searchURL(artist: artist, title: title)
        var request = URLRequest(url: url)
        applyHeaders(to: &request)

        let data = try await LyricsHTTP.get(request)
        let decoded = try JSONDecoder().decode(GeniusSearchResponse.self, from: data)
        let hits = decoded.response.sections
            .compactMap { $0.hits }
            .flatMap { $0 }
        guard let first = hits.first else {
            throw LyricsError.notFound
        }

        return try await fetchLyricsPage(urlString: first.result.url)
    }

    private func fetchLyricsPage(urlString: String) async throws -> [LyricLine] {
        guard let url = URL(string: urlString) else { throw LyricsError.invalidURL }
        var request = URLRequest(url: url)
        applyHeaders(to: &request)

        let data = try await LyricsHTTP.get(request)
        guard let html = String(data: data, encoding: .utf8) else {
            throw LyricsError.decodingFailed
        }

        let containers = extractLyricsContainers(html)
        guard !containers.isEmpty else {
            throw LyricsError.notFound
        }

        let combined = containers.joined(separator: "<br>")
        let text = htmlToText(combined)
        let lines = LyricsText.plainLines(text)

        guard !lines.isEmpty else { throw LyricsError.notFound }
        return lines
    }

    // MARK: - URL building

    private func searchURL(artist: String, title: String) throws -> URL {
        guard var components = URLComponents(string: searchBase) else { throw LyricsError.invalidURL }
        components.queryItems = [
            URLQueryItem(name: "per_page", value: "20"),
            URLQueryItem(name: "q", value: "\(artist) \(title)")
        ]
        guard let url = components.url else { throw LyricsError.invalidURL }
        return url
    }

    private func applyHeaders(to request: inout URLRequest) {
        request.setValue(
            "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0 Safari/537.36",
            forHTTPHeaderField: "User-Agent"
        )
        request.setValue("en-US,en;q=0.9", forHTTPHeaderField: "Accept-Language")
        request.setValue("text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8", forHTTPHeaderField: "Accept")
    }

    // MARK: - Title variants

    private func titleVariants(_ title: String) -> [String] {
        var variants: [String] = []
        func add(_ value: String) {
            let v = value.trimmingCharacters(in: .whitespacesAndNewlines)
            if !v.isEmpty, !variants.contains(v) { variants.append(v) }
        }

        add(title)
        // Strip parenthetical / bracketed extra info: (feat. X), [Remastered], etc.
        add(stripBrackets(title))
        // Strip trailing "feat./ft./featuring" clauses
        add(title.replacingOccurrences(of: #"(?i)\s*(feat\.?|ft\.?|featuring).*$"#, with: "", options: .regularExpression))
        return variants
    }

    private func stripBrackets(_ title: String) -> String {
        title
            .replacingOccurrences(of: #"\(.*?)"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\[.*?\]"#, with: "", options: .regularExpression)
    }

    // MARK: - HTML extraction

    private func extractLyricsContainers(_ html: String) -> [String] {
        var results: [String] = []
        let marker = "data-lyrics-container=\"true\""
        var scan = html.startIndex

        while let markerRange = html.range(of: marker, range: scan..<html.endIndex) {
            // Find the closing '>' of the opening tag
            guard let tagClose = html[markerRange.upperBound...].firstIndex(of: ">") else { break }
            let (inner, end) = containerContents(html, from: html.index(after: tagClose))
            if let inner { results.append(inner) }
            scan = end
        }
        return results
    }

    /// Walks nested divs from just inside a container's opening tag. Returns
    /// the container's contents when its closing tag is found, and where the
    /// walk stopped.
    private func containerContents(_ html: String, from innerStart: String.Index) -> (inner: String?, end: String.Index) {
        var pos = innerStart
        var depth = 1
        while pos < html.endIndex, depth > 0 {
            let rest = html[pos...]
            if rest.hasPrefix("<div") {
                depth += 1
                guard let gt = rest.firstIndex(of: ">") else { break }
                pos = html.index(after: gt)
            } else if rest.hasPrefix("</div>") {
                depth -= 1
                pos = html.index(pos, offsetBy: 6)
            } else {
                pos = html.index(after: pos)
            }
        }
        guard depth == 0 else { return (nil, pos) }
        // `pos` is past the closing `</div>`: cut before it.
        return (String(html[innerStart..<html.index(pos, offsetBy: -6)]), pos)
    }

    /// Convert a fragment of Genius lyrics HTML into plain text.
    private func htmlToText(_ html: String) -> String {
        html
            .replacingOccurrences(of: #"<br\s*/?>"#, with: "\n", options: .regularExpression)
            .replacingOccurrences(of: #"</p>"#, with: "\n", options: .regularExpression)
            .replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
            .decodingHTMLEntities()
    }
}

// MARK: - Search response models

private struct GeniusSearchResponse: Decodable {
    let response: Response

    struct Response: Decodable {
        let sections: [Section]
    }

    struct Section: Decodable {
        let hits: [Hit]?
    }

    struct Hit: Decodable {
        let result: Result
    }

    struct Result: Decodable {
        let url: String
    }
}

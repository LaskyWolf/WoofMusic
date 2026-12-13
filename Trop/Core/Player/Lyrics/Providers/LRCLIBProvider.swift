//
//  LRCLIBProvider.swift
//  Trop
//
//  Created by 686udjie on 16/07/2026.
//

import Foundation

struct LRCLIBProvider: LyricsProvider {
    let id = "lrclib"
    let name = "LRCLIB"

    private let baseURL = "https://lrclib.net/api/get"

    func fetch(query: LyricsQuery) async throws -> [LyricLine] {
        var components = URLComponents(string: baseURL)!
        var items = [
            URLQueryItem(name: "track_name", value: query.title),
            URLQueryItem(name: "artist_name", value: query.artist),
            URLQueryItem(name: "album_name", value: query.album ?? "")
        ]
        if query.durationSeconds > 0 {
            items.append(URLQueryItem(name: "duration", value: String(query.durationSeconds)))
        }
        components.queryItems = items

        guard let url = components.url else { throw LyricsError.invalidURL }
        let json = try await LyricsHTTP.getJSON(URLRequest(url: url))

        if let instrumental = json["instrumental"] as? Bool, instrumental {
            return [LyricLine(text: "♪ Instrumental ♪", startTime: nil)]
        }

        if let synced = json["syncedLyrics"] as? String, !synced.isEmpty {
            let lines = LyricsParsing.parseLrc(synced)
            if !lines.isEmpty { return lines }
        }

        if let plain = json["plainLyrics"] as? String, !plain.isEmpty {
            let lines = LyricsText.plainLines(plain)
            if !lines.isEmpty { return lines }
        }

        throw LyricsError.notFound
    }
}

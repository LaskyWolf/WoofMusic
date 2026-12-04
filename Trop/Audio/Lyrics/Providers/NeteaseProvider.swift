//
//  NeteaseProvider.swift
//  Trop
//
//  Created by 686udjie on 16/07/2026.
//

// https://github.com/spicetify/cli/blob/main/CustomApps/lyrics-plus/ProviderNetease.js
// yrc word timing: https://github.com/chenmozhijin/LDDC/blob/main/LDDC/core/parser/yrc.py

import Foundation

struct NeteaseProvider: LyricsProvider {
    let id = "netease"
    let name = "Netease"

    // Netease's own public web API; needs no login.
    private let searchURL = "https://music.163.com/api/search/get"
    private let lyricURL = "https://music.163.com/api/song/lyric"

    func fetch(query: LyricsQuery) async throws -> [LyricLine] {
        let keyword = "\(normalize(query.title)) \(query.artist)"
        let songs = try await searchSongs(url: try searchRequestURL(keyword: keyword))
        // Reject weak matches
        guard let songId = bestSongId(in: songs, query: query) else { throw LyricsError.notFound }
        return try await fetchLyrics(songId: "\(songId)")
    }

    private func searchRequestURL(keyword: String) throws -> URL {
        guard var components = URLComponents(string: searchURL) else { throw LyricsError.invalidURL }
        components.queryItems = [
            URLQueryItem(name: "limit", value: "10"),
            URLQueryItem(name: "type", value: "1"),
            URLQueryItem(name: "s", value: keyword)
        ]
        guard let url = components.url else { throw LyricsError.invalidURL }
        return url
    }

    private func searchSongs(url: URL) async throws -> [[String: Any]] {
        let json = try await LyricsHTTP.getJSON(URLRequest(url: url))
        guard let result = json["result"] as? [String: Any],
              let songs = result["songs"] as? [[String: Any]],
              !songs.isEmpty else {
            throw LyricsError.notFound
        }
        return songs
    }

    /// Scores every candidate and returns the best one's id; nil when even
    /// the best is a weak match.
    private func bestSongId(in songs: [[String: Any]], query: LyricsQuery) -> Any? {
        let title = normalize(query.title)
        let artist = normalize(query.artist)
        let album = normalize(query.album ?? "")
        let duration = Int(query.duration * 1000)

        var bestIndex = 0
        var bestScore = -Double.infinity
        for (i, song) in songs.enumerated() {
            let score = matchScore(song, title: title, artist: artist, album: album, duration: duration)
            if score > bestScore {
                bestScore = score
                bestIndex = i
            }
        }
        guard bestScore > 0 else { return nil }
        return songs[bestIndex]["id"]
    }

    /// How well a search result matches the query; `duration` in milliseconds.
    private func matchScore(_ song: [String: Any], title: String, artist: String, album: String, duration: Int) -> Double {
        var score = titleScore(normalize(songName(song)), title: title) + artistScore(songArtists(song), artist: artist)
        if !album.isEmpty, normalize(albumName(song)) == album { score += 40 }
        let length = songDuration(song)
        if duration > 0, length > 0 {
            score += max(0, 30 - Double(abs(length - duration)) / 1000)
        }
        return score
    }

    private func titleScore(_ name: String, title: String) -> Double {
        if name == title { return 100 }
        if name.contains(title) || title.contains(name) { return 60 }
        return -30
    }

    private func artistScore(_ artists: [String], artist: String) -> Double {
        guard !artist.isEmpty else { return 0 }
        return artists.contains { $0.contains(artist) || artist.contains($0) } ? 80 : -20
    }

    private func fetchLyrics(songId: String) async throws -> [LyricLine] {
        guard var components = URLComponents(string: lyricURL) else { throw LyricsError.invalidURL }
        // -1 asks for each lyric kind: lrc, klyric, tlyric and yrc (word-timed).
        components.queryItems = ["lv", "kv", "tv", "yv"].map { URLQueryItem(name: $0, value: "-1") }
            + [URLQueryItem(name: "id", value: songId)]
        guard let url = components.url else { throw LyricsError.invalidURL }

        let json = try await LyricsHTTP.getJSON(URLRequest(url: url))

        // Word-timed lyrics: the current yrc format, then the legacy klyric
        if let yrc = json["yrc"] as? [String: Any],
           let lyric = yrc["lyric"] as? String,
           !lyric.isEmpty {
            let lines = LyricsParsing.parseWordTimedLines(lyric, offsetsFromLineStart: false)
            if !lines.isEmpty { return lines }
        }
        if let klyric = json["klyric"] as? [String: Any],
           let lyric = klyric["lyric"] as? String,
           !lyric.isEmpty {
            let lines = LyricsParsing.parseKlyric(lyric)
            if !lines.isEmpty { return lines }
        }

        // Synced lyrics (LRC)
        if let lrc = json["lrc"] as? [String: Any],
           let lyric = lrc["lyric"] as? String,
           !lyric.isEmpty {
            let lines = LyricsParsing.parseLrc(lyric)
            if !lines.isEmpty { return lines }
        }

        // Plain lyrics fallback
        if let tlyric = json["tlyric"] as? [String: Any],
           let lyric = tlyric["lyric"] as? String,
           !lyric.isEmpty {
            let lines = LyricsParsing.parseLrc(lyric)
            if !lines.isEmpty { return lines }
        }

        throw LyricsError.notFound
    }

    // MARK: - Helpers

    private func songName(_ song: [String: Any]) -> String {
        song["name"] as? String ?? ""
    }

    private func albumName(_ song: [String: Any]) -> String {
        (song["album"] as? [String: Any])?["name"] as? String ?? ""
    }

    private func songArtists(_ song: [String: Any]) -> [String] {
        (song["artists"] as? [[String: Any]] ?? []).compactMap { ($0["name"] as? String).map(normalize) }
    }

    private func songDuration(_ song: [String: Any]) -> Int {
        song["duration"] as? Int ?? 0
    }

    /// normalize: lowercase, trim, strip common extra info
    private func normalize(_ text: String) -> String {
        text.lowercased()
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: #"\s*\(.*?\)\s*"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"\s*\[.*?\]\s*"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

//
//  MusixmatchProvider.swift
//  Trop
//
//  Created by 686udjie on 16/07/2026.
//

// https://github.com/spicetify/cli/blob/main/CustomApps/lyrics-plus/ProviderMusixmatch.js

import Foundation

struct MusixmatchProvider: LyricsProvider {
    let id = "musixmatch"
    let name = "Musixmatch"

    private let baseURL = "https://apic-appmobile.musixmatch.com/ws/1.1/macro.subtitles.get"
    private let tokenURL = "https://apic-appmobile.musixmatch.com/ws/1.1/token.get?app_id=mac-ios-v2.0&"

    // Guest token is fetched once and reused across requests.
    private static var guestToken: String?

    func fetch(query: LyricsQuery) async throws -> [LyricLine] {
        let token = try await fetchToken()
        var components = URLComponents(string: baseURL)!
        let dur = Int(query.duration)
        components.queryItems = [
            URLQueryItem(name: "format", value: "json"),
            URLQueryItem(name: "namespace", value: "lyrics_richsynched"),
            URLQueryItem(name: "subtitle_format", value: "mxm"),
            URLQueryItem(name: "app_id", value: "mac-ios-v2.0"),
            URLQueryItem(name: "q_track", value: query.title),
            URLQueryItem(name: "q_artist", value: query.artist),
            URLQueryItem(name: "q_artists", value: query.artist),
            URLQueryItem(name: "q_album", value: query.album ?? ""),
            URLQueryItem(name: "q_duration", value: String(dur)),
            URLQueryItem(name: "f_subtitle_length", value: String(dur)),
            URLQueryItem(name: "usertoken", value: token),
            // Adds word timing ("track.richsync.get") to the same macro response.
            URLQueryItem(name: "optional_calls", value: "track.richsync"),
            URLQueryItem(name: "richsync_compact_type", value: "words"),
            URLQueryItem(name: "part", value: "track_lyrics_translation_status,track_structure,track_performer_tagging")
        ]

        guard let url = components.url else { throw LyricsError.invalidURL }
        var request = URLRequest(url: url)
        applyHeaders(to: &request)

        let json = try await LyricsHTTP.getJSON(request)
        return try Self.parse(json)
    }

    // MARK: - Token

    private func fetchToken() async throws -> String {
        if let cached = Self.guestToken { return cached }
        guard let url = URL(string: tokenURL) else { throw LyricsError.invalidURL }
        var request = URLRequest(url: url)
        applyHeaders(to: &request)

        let json = try await LyricsHTTP.getJSON(request)
        guard let message = json["message"] as? [String: Any],
              let body = message["body"] as? [String: Any],
              let token = body["user_token"] as? String, !token.isEmpty else {
            throw LyricsError.notFound
        }
        Self.guestToken = token
        return token
    }

    // MARK: - Parsing

    /// The best lyrics in a macro response: word-synced, then line-synced, then plain.
    /// Restricted lyrics, and a track the matcher did not find, are not found.
    static func parse(_ json: [String: Any]) throws -> [LyricLine] {
        let macro = ((json["message"] as? [String: Any])?["body"] as? [String: Any])?["macro_calls"] as? [String: Any] ?? [:]
        let matcher = call("matcher.track.get", in: macro)
        guard matcher.status == 200 else { throw LyricsError.notFound }
        if (matcher.body["track"] as? [String: Any])?["instrumental"] as? Bool == true {
            return [LyricLine(text: "♪ Instrumental ♪", startTime: nil)]
        }
        let lyrics = call("track.lyrics.get", in: macro).body["lyrics"] as? [String: Any]
        if lyrics?["restricted"] as? Bool == true { throw LyricsError.notFound }

        let candidates: [() -> [LyricLine]] = [
            { richsyncLines(call("track.richsync.get", in: macro)) },
            { subtitleLines(call("track.subtitles.get", in: macro).body) },
            { (lyrics?["lyrics_body"] as? String).map(LyricsText.plainLines) ?? [] }
        ]
        for candidate in candidates {
            let lines = candidate()
            if !lines.isEmpty { return lines }
        }
        throw LyricsError.notFound
    }

    /// One call of the macro response: its status code and body.
    private static func call(_ name: String, in macro: [String: Any]) -> (status: Int?, body: [String: Any]) {
        let message = (macro[name] as? [String: Any])?["message"] as? [String: Any]
        return ((message?["header"] as? [String: Any])?["status_code"] as? Int, message?["body"] as? [String: Any] ?? [:])
    }

    private static func richsyncLines(_ call: (status: Int?, body: [String: Any])) -> [LyricLine] {
        guard call.status == 200,
              let body = (call.body["richsync"] as? [String: Any])?["richsync_body"] as? String else { return [] }
        return LyricsParsing.parseRichsync(body)
    }

    /// Lines from the first subtitle, a JSON list of `{text, time: {total}}`.
    private static func subtitleLines(_ body: [String: Any]) -> [LyricLine] {
        let subtitle = ((body["subtitle_list"] as? [[String: Any]])?.first?["subtitle"] as? [String: Any])?["subtitle_body"] as? String
        guard let data = subtitle?.data(using: .utf8),
              let items = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return [] }
        return items.compactMap { item in
            guard let text = item["text"] as? String,
                  !text.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
            let time = (item["time"] as? [String: Any])?["total"] as? Double ?? 0
            return LyricLine(text: text, startTime: time > 0 ? time : nil)
        }
    }

    // MARK: - Headers

    private func applyHeaders(to request: inout URLRequest) {
        request.setValue("apic-appmobile.musixmatch.com", forHTTPHeaderField: "Host")
        request.setValue("apic-appmobile.musixmatch.com", forHTTPHeaderField: "authority")
        request.setValue("x-mxm-token-guid=", forHTTPHeaderField: "X-Cookie")
        request.setValue("10.1.1", forHTTPHeaderField: "x-mxm-app-version")
        request.setValue("Musixmatch/2025120901 CFNetwork/3860.300.31 Darwin/25.2.0", forHTTPHeaderField: "X-User-Agent")
        request.setValue("en-US,en;q=0.9", forHTTPHeaderField: "Accept-Language")
        request.setValue("keep-alive", forHTTPHeaderField: "Connection")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
    }
}

//
//  MusicLink.swift
//  Trop
//

import Foundation

private struct OdesliResponse: Decodable {
    struct Platform: Decodable {
        let url: String
    }

    let linksByPlatform: [String: Platform]
}

/// A YouTube or YouTube Music link, read from its text alone, with no network call.
enum MusicLink: Equatable {
    case song(videoId: String)
    case playlist(id: String)
    case album(browseId: String)
    case artist(browseId: String)
    case podcast(browseId: String)
    /// Names its song only on the page behind it; `MusicLinkOpener` looks it up.
    case shazam(URL)

    /// Reads woofmusic://open?url=<encoded link>.
    init?(openURL: URL) {
        guard let link = Self.wrappedLink(in: openURL) else { return nil }
        self.init(link: link)
    }

    /// The link inside woofmusic://open?url=<encoded link>.
    static func wrappedLink(in openURL: URL) -> URL? {
        URLComponents(url: openURL, resolvingAgainstBaseURL: false)?.queryItems?
            .first { $0.name == "url" }?.value
            .flatMap(URL.init(string:))
    }

    /// True for Spotify and Apple Music links. Only these may go to Odesli, so
    /// other links the user shares stay on the iPhone.
    static func isConvertible(_ link: URL) -> Bool {
        guard let parts = URLComponents(url: link, resolvingAgainstBaseURL: false),
              ["http", "https"].contains(parts.scheme?.lowercased()) else { return false }
        return ["open.spotify.com", "music.apple.com", "geo.music.apple.com"].contains(parts.host?.lowercased())
    }

    /// The YouTube link in an Odesli reply, preferring YouTube Music.
    init?(odesliResponse: Data) {
        guard let links = try? JSONDecoder().decode(OdesliResponse.self, from: odesliResponse).linksByPlatform else { return nil }
        for platform in ["youtubeMusic", "youtube"] {
            if let url = links[platform].flatMap({ URL(string: $0.url) }), let link = MusicLink(link: url) {
                self = link
                return
            }
        }
        return nil
    }

    init?(link: URL) {
        guard let parts = URLComponents(url: link, resolvingAgainstBaseURL: false),
              ["http", "https"].contains(parts.scheme?.lowercased()),
              let host = parts.host?.lowercased() else { return nil }
        let path = parts.path.split(separator: "/").map(String.init)
        guard let found = Self.link(host: host, path: path, parts: parts, url: link) else { return nil }
        self = found
    }

    private static let youTubeHosts: Set = ["youtube.com", "www.youtube.com", "m.youtube.com", "music.youtube.com"]

    /// The link on a YouTube or Shazam host; nil for other hosts.
    private static func link(host: String, path: [String], parts: URLComponents, url: URL) -> MusicLink? {
        if host == "youtu.be" { return path.count == 1 ? MusicLink(videoId: path[0]) : nil }
        if youTubeHosts.contains(host) { return youTubeLink(path: path, parts: parts) }
        return ShazamLink.isShazam(host: host, path: path) ? .shazam(url) : nil
    }

    /// A youtube.com path: /watch, /playlist, a video under /shorts, /embed or /live, or a browse page.
    private static func youTubeLink(path: [String], parts: URLComponents) -> MusicLink? {
        let second = path.count == 2 ? path[1] : nil
        switch path.first {
        case "watch": return watchLink(parts)
        case "playlist": return MusicLink(playlistId: query("list", in: parts) ?? "")
        case "shorts", "embed", "live": return second.flatMap { MusicLink(videoId: $0) }
        // The app's own artist share links use /channel; YouTube Music shares podcasts as /podcast.
        case "browse", "channel", "podcast": return second.flatMap { MusicLink(browseId: $0) }
        default: return nil
        }
    }

    /// A /watch link plays its video; without one it opens its playlist.
    private static func watchLink(_ parts: URLComponents) -> MusicLink? {
        if let videoId = query("v", in: parts) { return MusicLink(videoId: videoId) }
        return MusicLink(playlistId: query("list", in: parts) ?? "")
    }

    private static func query(_ name: String, in parts: URLComponents) -> String? {
        parts.queryItems?.first { $0.name == name }?.value
    }

    private init?(videoId: String) {
        guard videoId.count == 11, Self.isId(videoId) else { return nil }
        self = .song(videoId: videoId)
    }

    private init?(playlistId: String) {
        guard Self.isId(playlistId) else { return nil }
        self = .playlist(id: playlistId)
    }

    private init?(browseId: String) {
        guard Self.isId(browseId) else { return nil }
        if browseId.hasPrefix("MPREb_") {
            self = .album(browseId: browseId)
        } else if browseId.hasPrefix("UC") || browseId.hasPrefix("MPCH") {
            self = .artist(browseId: browseId)
        } else if browseId.hasPrefix("VL") {
            self = .playlist(id: browseId)
        } else if browseId.hasPrefix("MPSP") {
            self = .podcast(browseId: browseId)
        } else {
            return nil
        }
    }

    private static func isId(_ text: String) -> Bool {
        !text.isEmpty && text.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_" || $0 == "-") }
    }
}

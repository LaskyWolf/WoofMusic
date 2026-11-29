//
//  VideoMatch.swift
//  Trop
//

import Foundation

/// Tells whether a music video is the video of a song. When in doubt they stay apart:
/// with two different recordings joined, Show Video would play the wrong one.
enum VideoMatch {
    struct Track {
        var title: String
        var artists: [String]
        /// Seconds, or 0 when unknown.
        var duration: Int
    }

    /// Seconds a video can cut from its song, or add as an intro and credits.
    private static let maxCut = 30
    private static let maxAdded = 120

    /// Words that name a different recording, or a video that isn't the song itself.
    private static let versionWords = #"\b(live|remix(ed)?|mix|acoustic|unplugged|cover|karaoke|instrumental|demo|slowed|reverb|sped|nightcore|"#
        + #"extended|version|session|edit|performance|rehearsal|dance|choreography|8d|orchestral|piano|reprise|teaser|trailer|reaction|making)\b"#

    static func isSameSong(_ song: Track, video: Track) -> Bool {
        let title = key(song)
        guard !title.isEmpty, title == key(video), versions(song) == versions(video) else { return false }
        guard !artistKeys(song).isDisjoint(with: artistKeys(video)) else { return false }
        guard song.duration > 0, video.duration > 0 else { return true }
        return (song.duration - maxCut...song.duration + maxAdded).contains(video.duration)
    }

    /// The title without credits and upload tags. Videos often start with the artist: "Artist - Song".
    private static func key(_ track: Track) -> String {
        var title = track.title
        for name in track.artists where !name.isEmpty {
            guard let prefix = title.range(of: name, options: [.anchored, .caseInsensitive]) else { continue }
            let rest = title[prefix.upperBound...].drop(while: \.isWhitespace)
            if let separator = rest.first, "-–—:".contains(separator) {
                title = rest.dropFirst().trimmingCharacters(in: .whitespaces)
                break
            }
        }
        return SongTitle.key(SongTitle.display(title))
    }

    /// Read from the full title: `SongTitle.display` also drops tags such as "(Live Video)".
    private static func versions(_ track: Track) -> Set<String> {
        let title = track.title.lowercased()
        var found: Set<String> = []
        var start = title.startIndex
        while let match = title.range(of: versionWords, options: .regularExpression, range: start..<title.endIndex) {
            found.insert(String(title[match]))
            start = match.upperBound
        }
        return found
    }

    private static func artistKeys(_ track: Track) -> Set<String> {
        Set(track.artists.map { SongTitle.key($0.folding(options: .diacriticInsensitive, locale: nil)) }.filter { !$0.isEmpty })
    }
}

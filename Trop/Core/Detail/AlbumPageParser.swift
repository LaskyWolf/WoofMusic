//
//  AlbumPageParser.swift
//  Trop
//

import Foundation

/// Reads an album's browse response: the header (title, artists, year, song count, duration,
/// cover, playlist id) and the track rows. Two-column albums use a responsive header with the
/// tracks in the secondary column; older single-column ones a detail header.
enum AlbumPageParser {
    private static let unknownTitle = "Unknown Album"

    /// Year, song count and length from a header's subtitles.
    private struct Meta {
        var year: Int?
        var songCount = 0
        var duration = 0

        /// "2013", "12 songs", "1:14:05" or "1 hour, 14 minutes" from the second subtitle,
        /// then the year from the subtitle ("Album • 2013") when the second one has none.
        mutating func read(_ header: [String: Any]) {
            for text in AlbumPageParser.runTexts(header["secondSubtitle"]) {
                if let found = AlbumPageParser.year(text) {
                    year = found
                } else if ["song", "track"].contains(where: { text.lowercased().contains($0) }) {
                    songCount = text.components(separatedBy: CharacterSet.decimalDigits.inverted).compactMap(Int.init).first ?? songCount
                } else if let parsed = DurationFormat.parseClock(text) ?? DurationFormat.parseSpoken(text) {
                    duration = parsed
                }
            }
            if year == nil { year = AlbumPageParser.runTexts(header["subtitle"]).compactMap(AlbumPageParser.year).last }
        }
    }

    static func parse(_ json: [String: Any], browseId: String) -> AlbumDetailInfo {
        let firstSection = BrowseLens.firstSectionItem(json)
        let responsive = firstSection?["musicResponsiveHeaderRenderer"] as? [String: Any]
        var meta = Meta()
        var title = responsive.flatMap { InnerTubeJSON.runsText($0["title"] as? [String: Any]) }
        var artists: [YTArtist] = []
        var thumbnailUrl: String?
        var playlistId: String?
        if let responsive {
            artists = credits(responsive["straplineTextOne"])
            if artists.isEmpty { artists = credits(responsive["subtitle"]) }
            meta.read(responsive)
            thumbnailUrl = InnerTubeJSON.musicThumbnailURL(responsive)
        }
        if title == nil, let legacy = (json["header"] as? [String: Any])?["musicDetailHeaderRenderer"] as? [String: Any] {
            title = InnerTubeJSON.runsText(legacy["title"] as? [String: Any])
            artists += credits(legacy["subtitle"])
            meta.read(legacy)
            thumbnailUrl = thumbnailUrl ?? InnerTubeJSON.musicThumbnailURL(legacy)
            playlistId = menuPlaylistId(legacy)
        }
        let songs = trackRows(json, firstSection: firstSection).compactMap { row -> SongItem? in
            guard let renderer = row["musicResponsiveListItemRenderer"] as? [String: Any], var song = SongItem.from(renderer) else { return nil }
            // Album track rows carry no cover of their own, and no artists when they are the album's.
            song.thumbnailUrl = song.thumbnailUrl ?? thumbnailUrl
            if song.artists.isEmpty { song.artists = artists }
            return song
        }
        return AlbumDetailInfo(
            title: title ?? unknownTitle,
            artists: artists,
            year: meta.year,
            songCount: meta.songCount == 0 ? songs.count : meta.songCount,
            duration: meta.duration,
            thumbnailUrl: thumbnailUrl,
            playlistId: playlistId ?? microformatPlaylistId(json),
            browseId: browseId,
            songs: songs
        )
    }

    /// Track rows: in the secondary column of a two-column album (else its first section),
    /// or across the sections of a single-column one.
    private static func trackRows(_ json: [String: Any], firstSection: [String: Any]?) -> [[String: Any]] {
        guard let twoColumn = (json["contents"] as? [String: Any])?["twoColumnBrowseResultsRenderer"] as? [String: Any] else {
            return (BrowseLens.browseSections(json) ?? []).flatMap(shelfRows)
        }
        let secondary = ((twoColumn["secondaryContents"] as? [String: Any])?["sectionListRenderer"] as? [String: Any])?["contents"] as? [[String: Any]]
        let rows = (secondary ?? []).flatMap(shelfRows)
        return rows.isEmpty ? firstSection.map(shelfRows) ?? [] : rows
    }

    private static func shelfRows(_ section: [String: Any]) -> [[String: Any]] {
        let shelf = section["musicPlaylistShelfRenderer"] as? [String: Any] ?? section["musicShelfRenderer"] as? [String: Any]
        return shelf?["contents"] as? [[String: Any]] ?? []
    }

    /// The playlist the album plays as, from the legacy header's menu (the last one listed).
    private static func menuPlaylistId(_ header: [String: Any]) -> String? {
        let items = ((header["menu"] as? [String: Any])?["menuRenderer"] as? [String: Any])?["items"] as? [[String: Any]] ?? []
        return items.compactMap { item in
            let navigation = (item["menuNavigationItemRenderer"] as? [String: Any])?["navigationEndpoint"] as? [String: Any]
            return (navigation?["watchEndpoint"] as? [String: Any])?["playlistId"] as? String
        }.last
    }

    /// The `list` parameter of the canonical URL: https://music.youtube.com/playlist?list=OLAK5uy_…
    private static func microformatPlaylistId(_ json: [String: Any]) -> String? {
        let microformat = (json["microformat"] as? [String: Any])?["microformatDataRenderer"] as? [String: Any]
        return (microformat?["urlCanonical"] as? String)
            .flatMap { URLComponents(string: $0)?.queryItems?.first { $0.name == "list" }?.value }
    }

    private static func credits(_ text: Any?) -> [YTArtist] {
        let runs = (text as? [String: Any])?["runs"] as? [[String: Any]] ?? []
        return ArtistCredits.parse(runs: runs).map { YTArtist(name: $0.name, id: $0.browseId) }
    }

    fileprivate static func runTexts(_ text: Any?) -> [String] {
        ((text as? [String: Any])?["runs"] as? [[String: Any]] ?? []).compactMap { ($0["text"] as? String)?.trimmingCharacters(in: .whitespaces) }
    }

    fileprivate static func year(_ text: String) -> Int? {
        guard text.count == 4, let value = Int(text), value > 1900, value < 2100 else { return nil }
        return value
    }
}

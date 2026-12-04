//
//  YTItem.swift
//  Trop
//
//  Created by 686udjie on 01/07/2026.
//

import Foundation

struct YTArtist: Codable, Hashable {
    var name: String
    var id: String?
}

/// Bare 4-digit release year segment.
private func parseYear(_ text: String) -> Int? {
    let trimmed = text.trimmingCharacters(in: .whitespaces)
    guard trimmed.count == 4, let year = Int(trimmed), year > 1900, year < 2100 else { return nil }
    return year
}

/// Subtitle stats scraped from a result's runs.
private struct ItemStats {
    var viewCount: Int64?
    var year: Int?
    var startsWithVideo = false
}

/// Scans subtitle segments for view counts and years.
private func extractItemStats(from segments: [[String]]) -> ItemStats {
    var stats = ItemStats()
    for seg in segments {
        for text in seg {
            if stats.viewCount == nil, let v = CountFormat.parseCompactCount(text) { stats.viewCount = v }
            if stats.year == nil, let y = parseYear(text) { stats.year = y }
        }
    }
    stats.startsWithVideo = segments.first?.first?
        .trimmingCharacters(in: .whitespaces).lowercased() == "video"
    return stats
}

enum YTItem {
    case song(SongItem)
    case album(AlbumItem)
    case artist(ArtistItem)
    case playlist(PlaylistItem)
    case podcast(PodcastItem)
    case episode(EpisodeItem)

    var id: String {
        switch self {
        case .song(let s): return s.videoId
        case .album(let a): return a.browseId
        case .artist(let a): return a.browseId
        case .playlist(let p): return p.id
        case .podcast(let p): return p.browseId
        case .episode(let e): return e.videoId
        }
    }

    var title: String {
        switch self {
        case .song(let s): return s.title
        case .album(let a): return a.title
        case .artist(let a): return a.name
        case .playlist(let p): return p.title
        case .podcast(let p): return p.title
        case .episode(let e): return e.title
        }
    }

    var thumbnailUrl: String? {
        switch self {
        case .song(let s): return s.thumbnailUrl
        case .album(let a): return a.thumbnailUrl
        case .artist(let a): return a.thumbnailUrl
        case .playlist(let p): return p.thumbnailUrl
        case .podcast(let p): return p.thumbnailUrl
        case .episode(let e): return e.thumbnailUrl
        }
    }

    var videoId: String? {
        switch self {
        case .song(let s): return s.videoId
        case .episode(let e): return e.videoId
        default: return nil
        }
    }

    static func fromResponsiveListItem(_ renderer: [String: Any]) -> YTItem? {
        guard let flexColumns = renderer["flexColumns"] as? [[String: Any]], !flexColumns.isEmpty else { return nil }

        let title = flexText(flexColumns, index: 0) ?? "Unknown"
        let thumbnailUrl = extractResponsiveThumbnail(renderer)
        let pageType = HomePageParser.extractPageType(renderer)
        let hasWatch = HomePageParser.hasWatchEndpoint(renderer)

        if let episode = responsiveEpisode(renderer, flexColumns: flexColumns, title: title, thumbnailUrl: thumbnailUrl, pageType: pageType) {
            return .episode(episode)
        }
        if hasWatch || pageType == nil, let song = SongItem.from(renderer) {
            return .song(song)
        }
        guard let browseId = extractTwoRowBrowseId(renderer) else {
            return hasWatch ? SongItem.from(renderer).map { .song($0) } : nil
        }

        switch pageType {
        case "MUSIC_PAGE_TYPE_ALBUM", "MUSIC_PAGE_TYPE_AUDIOBOOK":
            let runs = flexTextRuns(flexColumns, index: 1)
            return .album(AlbumItem(
                browseId: browseId,
                title: title,
                artists: ArtistCredits.parse(runs: runs).map { YTArtist(name: $0.name, id: $0.browseId) },
                year: releaseYear(in: splitRunsBySeparator(runs)),
                thumbnailUrl: thumbnailUrl,
                playlistId: extractPlaylistId(renderer),
                isExplicit: false
            ))
        case "MUSIC_PAGE_TYPE_ARTIST":
            return .artist(ArtistItem(browseId: browseId, name: title, thumbnailUrl: thumbnailUrl, isSubscribed: false))
        case "MUSIC_PAGE_TYPE_PLAYLIST":
            let author = splitRunsBySeparator(flexTextRuns(flexColumns, index: 1)).first?.joined(separator: " ")
            return .playlist(PlaylistItem(id: browseId, title: title, author: author, thumbnailUrl: thumbnailUrl, songCount: nil))
        case "MUSIC_PAGE_TYPE_PODCAST_SHOW_DETAIL_PAGE":
            return .podcast(PodcastItem(browseId: browseId, title: title, author: nil, thumbnailUrl: thumbnailUrl))
        case "MUSIC_PAGE_TYPE_NON_MUSIC_AUDIO_TRACK_PAGE":
            return EpisodeItem.from(renderer).map { .episode($0) }
        default:
            return fromBrowseId(browseId, title: title, thumbnailUrl: thumbnailUrl)
        }
    }

    /// A podcast episode: a non-music audio track, a row whose subtitle starts with "Episode",
    /// or one that links to its show. Nil for other rows and for episodes without a video id.
    private static func responsiveEpisode(
        _ renderer: [String: Any], flexColumns: [[String: Any]], title: String, thumbnailUrl: String?, pageType: String?
    ) -> EpisodeItem? {
        let subtitleRuns = flexTextRuns(flexColumns, index: 1)
        let isEpisode = pageType == "MUSIC_PAGE_TYPE_NON_MUSIC_AUDIO_TRACK_PAGE"
            || (subtitleRuns.first?["text"] as? String)?.trimmingCharacters(in: .whitespaces) == "Episode"
            || subtitleRuns.contains { HomePageParser.extractPageType($0) == "MUSIC_PAGE_TYPE_PODCAST_SHOW_DETAIL_PAGE" }
        guard isEpisode, let videoId = extractVideoId(renderer), !videoId.isEmpty else { return nil }
        // The show's name is the subtitle's last part.
        let podcastName = splitRunsBySeparator(subtitleRuns).last?.joined(separator: " ")
        return EpisodeItem(
            videoId: videoId,
            title: title,
            artists: podcastName.map { [YTArtist(name: ArtistCredits.cleanedName($0))] } ?? [],
            duration: DurationFormat.parseRendererDuration(renderer),
            thumbnailUrl: thumbnailUrl,
            publishDate: nil
        )
    }

    /// The last subtitle part that is a plausible year.
    private static func releaseYear(in segments: [[String]]) -> Int? {
        segments.compactMap { $0.first.flatMap(Int.init) }.last { $0 > 1900 && $0 < 2100 }
    }

    /// A row without a page type, recognised by its browse id: liked or user playlists, channels, albums.
    private static func fromBrowseId(_ browseId: String, title: String, thumbnailUrl: String?) -> YTItem? {
        if browseId.hasPrefix("FElike_") || browseId.hasPrefix("VL") {
            return .playlist(PlaylistItem(id: browseId, title: title, author: nil, thumbnailUrl: thumbnailUrl, songCount: nil))
        }
        if browseId.hasPrefix("UC") {
            return .artist(ArtistItem(browseId: browseId, name: title, thumbnailUrl: thumbnailUrl, isSubscribed: false))
        }
        if browseId.hasPrefix("MPREb_") {
            return .album(AlbumItem(
                browseId: browseId, title: title, artists: [], year: nil, thumbnailUrl: thumbnailUrl, playlistId: nil, isExplicit: false
            ))
        }
        return nil
    }
}

/// Who added a song to a shared playlist.
struct PlaylistContributor: Codable, Hashable {
    var name: String
    var isOwner: Bool
    var avatarUrl: String?

    /// `contributorsAvatars` of a playlist row. The owner is the first avatar of
    /// the playlist header; avatars are matched on the image URL without its
    /// size suffix, which is the same in the header and in the rows.
    static func from(_ renderer: [String: Any], ownerAvatarUrl: String?) -> PlaylistContributor? {
        guard let stack = (renderer["contributorsAvatars"] as? [String: Any])?["avatarStackViewModel"] as? [String: Any],
              let avatar = ((stack["avatars"] as? [[String: Any]])?.first)?["avatarViewModel"] as? [String: Any],
              let name = avatar["accessibilityText"] as? String, !name.isEmpty else { return nil }
        let url = (((avatar["image"] as? [String: Any])?["sources"] as? [[String: Any]])?.first)?["url"] as? String
        let isOwner = ownerAvatarUrl != nil && url.map(imageKey) == ownerAvatarUrl.map(imageKey)
        return PlaylistContributor(name: name, isOwner: isOwner, avatarUrl: url)
    }

    static func imageKey(_ url: String) -> String {
        String(url.prefix { $0 != "=" })
    }
}

extension YTItem {
    var isMusicVideo: Bool {
        if case .song(let song) = self { song.isMusicVideo } else { false }
    }
}

extension [YTItem] {
    /// A shelf of music videos only, which shows wide cards.
    var areAllVideos: Bool { !isEmpty && allSatisfy(\.isMusicVideo) }

    /// A shelf of songs only, which shows rows. Music videos are songs too, but a shelf of them shows cards.
    var areSongsOnly: Bool {
        !isEmpty && !areAllVideos && allSatisfy { if case .song = $0 { true } else { false } }
    }
}

struct SongItem: Codable, Hashable {
    var videoId: String
    var title: String
    var artists: [YTArtist]
    var album: String?
    var albumId: String?
    var duration: Int
    var thumbnailUrl: String?
    var isExplicit: Bool
    var playlistId: String?
    var likeStatus: String?
    /// Parsed subtitle stats (search results only; nil when absent).
    /// Optional so previously persisted queues keep decoding.
    var viewCount: Int64?
    var year: Int?
    var isVideo: Bool?
    /// Watch-endpoint music type (`MUSIC_VIDEO_TYPE_ATV` for auto-generated
    /// art-tracks), when the row carried one. Nil for stored rows parsed
    /// before this existed — previously persisted queues keep decoding.
    var musicVideoType: String?
    /// Set on rows of a shared playlist.
    var addedBy: PlaylistContributor?
    /// True when YouTube Music greys the row out. Optional so previously
    /// persisted queues keep decoding.
    var isUnavailable: Bool?
    /// The id of this row in its playlist, for moving or removing it. A song listed twice has two.
    var setVideoId: String?

    /// The types with a moving picture. Songs have a still cover, and uploads have no video.
    static let videoTypes: Set<String> = [
        "MUSIC_VIDEO_TYPE_OMV", "MUSIC_VIDEO_TYPE_UGC", "MUSIC_VIDEO_TYPE_OFFICIAL_SOURCE_MUSIC"
    ]

    /// A row without a type can still say "Video" in its subtitle.
    var isMusicVideo: Bool { musicVideoType.map { Self.videoTypes.contains($0) } ?? (isVideo == true) }

    /// Saved songs keep all their artists in one name, so each part counts too.
    var matchTrack: VideoMatch.Track {
        let names = artists.flatMap { artist in
            [artist.name] + artist.name.components(separatedBy: CharacterSet(charactersIn: ",&"))
                .map { $0.trimmingCharacters(in: .whitespaces) }
        }
        return VideoMatch.Track(title: title, artists: names, duration: duration)
    }

    /// Unavailable songs show greyed out and never enter the queue or the download counts.
    var isAvailable: Bool { isUnavailable != true }

    static func from(_ renderer: [String: Any]) -> SongItem? {
        guard let videoId = extractVideoId(renderer) else {
            return nil
        }
        let duration = DurationFormat.parseRendererDuration(renderer)
        let playlistId = extractPlaylistId(renderer)

        var song: SongItem?
        if let flexColumns = renderer["flexColumns"] as? [[String: Any]] {
            song = fromResponsiveListItem(renderer: renderer, flexColumns: flexColumns, videoId: videoId, duration: duration, playlistId: playlistId)
        } else {
            song = fromTwoRowItem(renderer: renderer, videoId: videoId, duration: duration, playlistId: playlistId)
        }
        if renderer["musicItemRendererDisplayPolicy"] as? String == "MUSIC_ITEM_RENDERER_DISPLAY_POLICY_GREY_OUT" {
            song?.isUnavailable = true
        }
        return song
    }

    /// Artists of a list row: every artist name from the first segment that has one on,
    /// or the first segment's names when no segment has any.
    private static func responsiveArtists(segments: [[String]], runs: [[String: Any]]) -> [YTArtist] {
        guard let first = segments.first else { return [] }
        let artistSegments = segments.drop { seg in seg.allSatisfy { !ArtistCredits.isArtistName($0) } }
        let credits = ArtistCredits.parse(runs: runs)
        return (artistSegments.isEmpty ? [first] : Array(artistSegments)).flatMap { segment in
            segment.filter { ArtistCredits.isArtistName($0) }.map { rawText in
                let name = ArtistCredits.cleanedName(rawText)
                return YTArtist(name: name, id: credits.first { $0.name == name }?.browseId)
            }
        }
    }

    private static func fromResponsiveListItem(
        renderer: [String: Any],
        flexColumns: [[String: Any]],
        videoId: String,
        duration: Int,
        playlistId: String?
    ) -> SongItem? {
        let title = flexText(flexColumns, index: 0) ?? "Unknown"
        let runs = flexTextRuns(flexColumns, index: 1)
        let segments = splitRunsBySeparator(runs)
        let artists = responsiveArtists(segments: segments, runs: runs)

        // Album = first run in any subtitle column that opens an album page. Position
        // is unreliable: those slots also hold views, durations and featured artists.
        let albumRun = flexColumns.indices.dropFirst()
            .flatMap { flexTextRuns(flexColumns, index: $0) }
            .first { albumBrowseId($0) != nil }
        let album = (albumRun?["text"] as? String)?.trimmingCharacters(in: .whitespaces)
        let albumId = albumRun.flatMap(albumBrowseId)

        let thumbnailUrl = extractResponsiveThumbnail(renderer)
        let stats = extractItemStats(from: segments)
        return SongItem(
            videoId: videoId, title: title, artists: artists, album: album, albumId: albumId,
            duration: duration, thumbnailUrl: thumbnailUrl, isExplicit: false, playlistId: playlistId,
            viewCount: stats.viewCount, year: stats.year, isVideo: stats.startsWithVideo ? true : nil,
            musicVideoType: VideoAvailability.rowMusicVideoType(renderer)
        )
    }

    private static func fromTwoRowItem(renderer: [String: Any], videoId: String, duration: Int, playlistId: String?) -> SongItem? {
        let title = InnerTubeJSON.runsText(renderer["title"] as? [String: Any]) ?? "Unknown"
        let thumbnailUrl = extractTwoRowThumbnail(renderer)
        let runs = (renderer["subtitle"] as? [String: Any]).flatMap { $0["runs"] as? [[String: Any]] }
        let artists = runs.map { ArtistCredits.parse(runs: $0).map { YTArtist(name: $0.name, id: $0.browseId) } } ?? []
        let albumRun = runs.flatMap(Self.albumLink(in:))
        let subSegments = subtitleSegments(runs ?? [])
        let stats = extractItemStats(from: subSegments)
        return SongItem(
            videoId: videoId, title: title, artists: artists, album: albumRun?.name, albumId: albumRun?.id,
            duration: duration, thumbnailUrl: thumbnailUrl, isExplicit: false, playlistId: playlistId,
            viewCount: stats.viewCount, year: stats.year, isVideo: stats.startsWithVideo ? true : nil,
            musicVideoType: VideoAvailability.rowMusicVideoType(renderer)
        )
    }

    /// The last subtitle run that links to an album page.
    private static func albumLink(in runs: [[String: Any]]) -> (name: String, id: String)? {
        runs.reversed().lazy.compactMap { run -> (name: String, id: String)? in
            guard let name = (run["text"] as? String)?.trimmingCharacters(in: .whitespaces),
                  !name.isEmpty, name != "•",
                  let nav = run["navigationEndpoint"] as? [String: Any],
                  let browse = nav["browseEndpoint"] as? [String: Any],
                  let id = browse["browseId"] as? String, id.hasPrefix("MPREb_") else { return nil }
            return (name, id)
        }.first
    }

    /// Subtitle texts grouped by the dots between them.
    private static func subtitleSegments(_ runs: [[String: Any]]) -> [[String]] {
        var segments: [[String]] = [[]]
        for text in runs.compactMap({ ($0["text"] as? String)?.trimmingCharacters(in: .whitespaces) }) {
            if text == "•" || text == "·" {
                segments.append([])
            } else if !text.isEmpty {
                segments[segments.count - 1].append(text)
            }
        }
        return segments
    }
}

struct AlbumItem {
    var browseId: String
    var title: String
    var artists: [YTArtist]
    var year: Int?
    var thumbnailUrl: String?
    var playlistId: String?
    var isExplicit: Bool

    static func from(_ renderer: [String: Any]) -> AlbumItem? {
        guard let browseId = extractTwoRowBrowseId(renderer) else { return nil }
        let title = InnerTubeJSON.runsText(renderer["title"] as? [String: Any]) ?? "Unknown"
        let thumbnailUrl = extractTwoRowThumbnail(renderer)
        return AlbumItem(
            browseId: browseId,
            title: title,
            artists: [],
            thumbnailUrl: thumbnailUrl,
            playlistId: extractPlaylistId(renderer),
            isExplicit: false
        )
    }
}

struct ArtistItem {
    var browseId: String
    var name: String
    var thumbnailUrl: String?
    var isSubscribed: Bool

    static func from(_ renderer: [String: Any]) -> ArtistItem? {
        guard let browseId = extractTwoRowBrowseId(renderer) else { return nil }
        let name = InnerTubeJSON.runsText(renderer["title"] as? [String: Any]) ?? "Unknown"
        let thumbnailUrl = extractTwoRowThumbnail(renderer)
        return ArtistItem(browseId: browseId, name: name, thumbnailUrl: thumbnailUrl, isSubscribed: false)
    }
}

struct PlaylistItem {
    var id: String
    var title: String
    var author: String?
    var thumbnailUrl: String?
    var songCount: Int?

    static func from(_ renderer: [String: Any]) -> PlaylistItem? {
        guard let browseId = extractTwoRowBrowseId(renderer) else { return nil }
        let title = InnerTubeJSON.runsText(renderer["title"] as? [String: Any]) ?? "Unknown"
        let thumbnailUrl = extractTwoRowThumbnail(renderer)
        let subtitleRuns = InnerTubeJSON.runsTexts(renderer["subtitle"] as? [String: Any])
        return PlaylistItem(
            id: browseId,
            title: title,
            author: subtitleRuns.first,
            thumbnailUrl: thumbnailUrl
        )
    }
}

struct PodcastItem {
    var browseId: String
    var title: String
    var author: String?
    var thumbnailUrl: String?

    static func from(_ renderer: [String: Any]) -> PodcastItem? {
        guard let browseId = extractTwoRowBrowseId(renderer) else { return nil }
        let title = InnerTubeJSON.runsText(renderer["title"] as? [String: Any]) ?? "Unknown"
        let thumbnailUrl = extractTwoRowThumbnail(renderer)
        return PodcastItem(browseId: browseId, title: title, thumbnailUrl: thumbnailUrl)
    }
}

struct EpisodeItem {
    var videoId: String
    var title: String
    var artists: [YTArtist]
    var duration: Int
    var thumbnailUrl: String?
    var publishDate: String?
    var descriptionText: String?
    var viewsText: String?

    static func from(_ renderer: [String: Any]) -> EpisodeItem? {
        guard let videoId = extractVideoId(renderer) else { return nil }
        let title = InnerTubeJSON.runsText(renderer["title"] as? [String: Any]) ?? "Unknown"
        let thumbnailUrl = extractTwoRowThumbnail(renderer)
        let listed = DurationFormat.parseRendererDuration(renderer)
        let duration = listed == 0 ? progressDuration(renderer) : listed
        let (viewsText, publishDate) = subtitleDetails(renderer)
        return EpisodeItem(
            videoId: videoId,
            title: title,
            artists: podcastName.map { [YTArtist(name: ArtistCredits.cleanedName($0))] } ?? [],
            duration: DurationFormat.parseRendererDuration(renderer),
            thumbnailUrl: thumbnailUrl,
            publishDate: nil
        )
    }

    /// The last subtitle part that is a plausible year.
    private static func releaseYear(in segments: [[String]]) -> Int? {
        segments.compactMap { $0.first.flatMap(Int.init) }.last { $0 > 1900 && $0 < 2100 }
    }

    /// A row without a page type, recognised by its browse id: liked or user playlists, channels, albums.
    private static func fromBrowseId(_ browseId: String, title: String, thumbnailUrl: String?) -> YTItem? {
        if browseId.hasPrefix("FElike_") || browseId.hasPrefix("VL") {
            return .playlist(PlaylistItem(id: browseId, title: title, author: nil, thumbnailUrl: thumbnailUrl, songCount: nil))
        }
        if browseId.hasPrefix("UC") {
            return .artist(ArtistItem(browseId: browseId, name: title, thumbnailUrl: thumbnailUrl, isSubscribed: false))
        }
        if browseId.hasPrefix("MPREb_") {
            return .album(AlbumItem(
                browseId: browseId, title: title, artists: [], year: nil, thumbnailUrl: thumbnailUrl, playlistId: nil, isExplicit: false
            ))
        }
        return nil
    }
}

/// Who added a song to a shared playlist.
struct PlaylistContributor: Codable, Hashable {
    var name: String
    var isOwner: Bool
    var avatarUrl: String?

    /// `contributorsAvatars` of a playlist row. The owner is the first avatar of
    /// the playlist header; avatars are matched on the image URL without its
    /// size suffix, which is the same in the header and in the rows.
    static func from(_ renderer: [String: Any], ownerAvatarUrl: String?) -> PlaylistContributor? {
        guard let stack = (renderer["contributorsAvatars"] as? [String: Any])?["avatarStackViewModel"] as? [String: Any],
              let avatar = ((stack["avatars"] as? [[String: Any]])?.first)?["avatarViewModel"] as? [String: Any],
              let name = avatar["accessibilityText"] as? String, !name.isEmpty else { return nil }
        let url = (((avatar["image"] as? [String: Any])?["sources"] as? [[String: Any]])?.first)?["url"] as? String
        let isOwner = ownerAvatarUrl != nil && url.map(imageKey) == ownerAvatarUrl.map(imageKey)
        return PlaylistContributor(name: name, isOwner: isOwner, avatarUrl: url)
    }

    static func imageKey(_ url: String) -> String {
        String(url.prefix { $0 != "=" })
    }
}

extension YTItem {
    var isMusicVideo: Bool {
        if case .song(let song) = self { song.isMusicVideo } else { false }
    }
}

extension [YTItem] {
    /// A shelf of music videos only, which shows wide cards.
    var areAllVideos: Bool { !isEmpty && allSatisfy(\.isMusicVideo) }

    /// A shelf of songs only, which shows rows. Music videos are songs too, but a shelf of them shows cards.
    var areSongsOnly: Bool {
        !isEmpty && !areAllVideos && allSatisfy { if case .song = $0 { true } else { false } }
    }
}

struct SongItem: Codable, Hashable {
    var videoId: String
    var title: String
    var artists: [YTArtist]
    var album: String?
    var albumId: String?
    var duration: Int
    var thumbnailUrl: String?
    var isExplicit: Bool
    var playlistId: String?
    var likeStatus: String?
    /// Parsed subtitle stats (search results only; nil when absent).
    /// Optional so previously persisted queues keep decoding.
    var viewCount: Int64?
    var year: Int?
    var isVideo: Bool?
    /// Watch-endpoint music type (`MUSIC_VIDEO_TYPE_ATV` for auto-generated
    /// art-tracks), when the row carried one. Nil for stored rows parsed
    /// before this existed — previously persisted queues keep decoding.
    var musicVideoType: String?
    /// Set on rows of a shared playlist.
    var addedBy: PlaylistContributor?
    /// True when YouTube Music greys the row out. Optional so previously
    /// persisted queues keep decoding.
    var isUnavailable: Bool?
    /// The id of this row in its playlist, for moving or removing it. A song listed twice has two.
    var setVideoId: String?

    /// The types with a moving picture. Songs have a still cover, and uploads have no video.
    static let videoTypes: Set<String> = [
        "MUSIC_VIDEO_TYPE_OMV", "MUSIC_VIDEO_TYPE_UGC", "MUSIC_VIDEO_TYPE_OFFICIAL_SOURCE_MUSIC"
    ]

    /// A row without a type can still say "Video" in its subtitle.
    var isMusicVideo: Bool { musicVideoType.map { Self.videoTypes.contains($0) } ?? (isVideo == true) }

    /// Saved songs keep all their artists in one name, so each part counts too.
    var matchTrack: VideoMatch.Track {
        let names = artists.flatMap { artist in
            [artist.name] + artist.name.components(separatedBy: CharacterSet(charactersIn: ",&"))
                .map { $0.trimmingCharacters(in: .whitespaces) }
        }
        return VideoMatch.Track(title: title, artists: names, duration: duration)
    }

    /// Unavailable songs show greyed out and never enter the queue or the download counts.
    var isAvailable: Bool { isUnavailable != true }

    static func from(_ renderer: [String: Any]) -> SongItem? {
        guard let videoId = extractVideoId(renderer) else {
            return nil
        }
        let duration = DurationFormat.parseRendererDuration(renderer)
        let playlistId = extractPlaylistId(renderer)

        var song: SongItem?
        if let flexColumns = renderer["flexColumns"] as? [[String: Any]] {
            song = fromResponsiveListItem(renderer: renderer, flexColumns: flexColumns, videoId: videoId, duration: duration, playlistId: playlistId)
        } else {
            song = fromTwoRowItem(renderer: renderer, videoId: videoId, duration: duration, playlistId: playlistId)
        }
        if renderer["musicItemRendererDisplayPolicy"] as? String == "MUSIC_ITEM_RENDERER_DISPLAY_POLICY_GREY_OUT" {
            song?.isUnavailable = true
        }
        return song
    }

    /// Artists of a list row: every artist name from the first segment that has one on,
    /// or the first segment's names when no segment has any.
    private static func responsiveArtists(segments: [[String]], runs: [[String: Any]]) -> [YTArtist] {
        guard let first = segments.first else { return [] }
        let artistSegments = segments.drop { seg in seg.allSatisfy { !ArtistCredits.isArtistName($0) } }
        let credits = ArtistCredits.parse(runs: runs)
        return (artistSegments.isEmpty ? [first] : Array(artistSegments)).flatMap { segment in
            segment.filter { ArtistCredits.isArtistName($0) }.map { rawText in
                let name = ArtistCredits.cleanedName(rawText)
                return YTArtist(name: name, id: credits.first { $0.name == name }?.browseId)
            }
        }
    }

    private static func fromResponsiveListItem(
        renderer: [String: Any],
        flexColumns: [[String: Any]],
        videoId: String,
        duration: Int,
        playlistId: String?
    ) -> SongItem? {
        let title = flexText(flexColumns, index: 0) ?? "Unknown"
        let runs = flexTextRuns(flexColumns, index: 1)
        let segments = splitRunsBySeparator(runs)
        let artists = responsiveArtists(segments: segments, runs: runs)

        // Album = first run in any subtitle column that opens an album page. Position
        // is unreliable: those slots also hold views, durations and featured artists.
        let albumRun = flexColumns.indices.dropFirst()
            .flatMap { flexTextRuns(flexColumns, index: $0) }
            .first { albumBrowseId($0) != nil }
        let album = (albumRun?["text"] as? String)?.trimmingCharacters(in: .whitespaces)
        let albumId = albumRun.flatMap(albumBrowseId)

        let thumbnailUrl = extractResponsiveThumbnail(renderer)
        let stats = extractItemStats(from: segments)
        return SongItem(
            videoId: videoId, title: title, artists: artists, album: album, albumId: albumId,
            duration: duration, thumbnailUrl: thumbnailUrl, isExplicit: false, playlistId: playlistId,
            viewCount: stats.viewCount, year: stats.year, isVideo: stats.startsWithVideo ? true : nil,
            musicVideoType: VideoAvailability.rowMusicVideoType(renderer)
        )
    }

    private static func fromTwoRowItem(renderer: [String: Any], videoId: String, duration: Int, playlistId: String?) -> SongItem? {
        let title = InnerTubeJSON.runsText(renderer["title"] as? [String: Any]) ?? "Unknown"
        let thumbnailUrl = extractTwoRowThumbnail(renderer)
        let runs = (renderer["subtitle"] as? [String: Any]).flatMap { $0["runs"] as? [[String: Any]] }
        let artists = runs.map { ArtistCredits.parse(runs: $0).map { YTArtist(name: $0.name, id: $0.browseId) } } ?? []
        let albumRun = runs.flatMap(Self.albumLink(in:))
        let subSegments = subtitleSegments(runs ?? [])
        let stats = extractItemStats(from: subSegments)
        return SongItem(
            videoId: videoId, title: title, artists: artists, album: albumRun?.name, albumId: albumRun?.id,
            duration: duration, thumbnailUrl: thumbnailUrl, isExplicit: false, playlistId: playlistId,
            viewCount: stats.viewCount, year: stats.year, isVideo: stats.startsWithVideo ? true : nil,
            musicVideoType: VideoAvailability.rowMusicVideoType(renderer)
        )
    }

    /// The last subtitle run that links to an album page.
    private static func albumLink(in runs: [[String: Any]]) -> (name: String, id: String)? {
        runs.reversed().lazy.compactMap { run -> (name: String, id: String)? in
            guard let name = (run["text"] as? String)?.trimmingCharacters(in: .whitespaces),
                  !name.isEmpty, name != "•",
                  let nav = run["navigationEndpoint"] as? [String: Any],
                  let browse = nav["browseEndpoint"] as? [String: Any],
                  let id = browse["browseId"] as? String, id.hasPrefix("MPREb_") else { return nil }
            return (name, id)
        }.first
    }

    /// Subtitle texts grouped by the dots between them.
    private static func subtitleSegments(_ runs: [[String: Any]]) -> [[String]] {
        var segments: [[String]] = [[]]
        for text in runs.compactMap({ ($0["text"] as? String)?.trimmingCharacters(in: .whitespaces) }) {
            if text == "•" || text == "·" {
                segments.append([])
            } else if !text.isEmpty {
                segments[segments.count - 1].append(text)
            }
        }
        return segments
    }
}

struct AlbumItem {
    var browseId: String
    var title: String
    var artists: [YTArtist]
    var year: Int?
    var thumbnailUrl: String?
    var playlistId: String?
    var isExplicit: Bool

    static func from(_ renderer: [String: Any]) -> AlbumItem? {
        guard let browseId = extractTwoRowBrowseId(renderer) else { return nil }
        let title = InnerTubeJSON.runsText(renderer["title"] as? [String: Any]) ?? "Unknown"
        let thumbnailUrl = extractTwoRowThumbnail(renderer)
        return AlbumItem(
            browseId: browseId,
            title: title,
            artists: [],
            thumbnailUrl: thumbnailUrl,
            playlistId: extractPlaylistId(renderer),
            isExplicit: false
        )
    }
}

struct ArtistItem {
    var browseId: String
    var name: String
    var thumbnailUrl: String?
    var isSubscribed: Bool

    static func from(_ renderer: [String: Any]) -> ArtistItem? {
        guard let browseId = extractTwoRowBrowseId(renderer) else { return nil }
        let name = InnerTubeJSON.runsText(renderer["title"] as? [String: Any]) ?? "Unknown"
        let thumbnailUrl = extractTwoRowThumbnail(renderer)
        return ArtistItem(browseId: browseId, name: name, thumbnailUrl: thumbnailUrl, isSubscribed: false)
    }
}

struct PlaylistItem {
    var id: String
    var title: String
    var author: String?
    var thumbnailUrl: String?
    var songCount: Int?

    static func from(_ renderer: [String: Any]) -> PlaylistItem? {
        guard let browseId = extractTwoRowBrowseId(renderer) else { return nil }
        let title = InnerTubeJSON.runsText(renderer["title"] as? [String: Any]) ?? "Unknown"
        let thumbnailUrl = extractTwoRowThumbnail(renderer)
        let subtitleRuns = InnerTubeJSON.runsTexts(renderer["subtitle"] as? [String: Any])
        return PlaylistItem(
            id: browseId,
            title: title,
            author: subtitleRuns.first,
            thumbnailUrl: thumbnailUrl
        )
    }
}

struct PodcastItem {
    var browseId: String
    var title: String
    var author: String?
    var thumbnailUrl: String?

    static func from(_ renderer: [String: Any]) -> PodcastItem? {
        guard let browseId = extractTwoRowBrowseId(renderer) else { return nil }
        let title = InnerTubeJSON.runsText(renderer["title"] as? [String: Any]) ?? "Unknown"
        let thumbnailUrl = extractTwoRowThumbnail(renderer)
        return PodcastItem(browseId: browseId, title: title, thumbnailUrl: thumbnailUrl)
    }
}

struct EpisodeItem {
    var videoId: String
    var title: String
    var artists: [YTArtist]
    var duration: Int
    var thumbnailUrl: String?
    var publishDate: String?
    var descriptionText: String?
    var viewsText: String?

    static func from(_ renderer: [String: Any]) -> EpisodeItem? {
        guard let videoId = extractVideoId(renderer) else { return nil }
        let title = InnerTubeJSON.runsText(renderer["title"] as? [String: Any]) ?? "Unknown"
        let thumbnailUrl = extractTwoRowThumbnail(renderer)
        var duration = DurationFormat.parseRendererDuration(renderer)
        if duration == 0,
           let progress = renderer["playbackProgress"] as? [String: Any],
           let progressRenderer = progress["musicPlaybackProgressRenderer"] as? [String: Any],
           let durationText = InnerTubeJSON.runsText(progressRenderer["durationText"] as? [String: Any]),
           !durationText.isEmpty {
            duration = DurationFormat.parseClock(durationText)
                ?? DurationFormat.parseSpoken(durationText)
                ?? 0
        }
        // Subtitle runs carry "views • date" alongside the duration.
        var publishDate: String?
        var viewsText: String?
        if let flexColumns = renderer["flexColumns"] as? [[String: Any]] {
            for run in flexTextRuns(flexColumns, index: 1) {
                guard let text = run["text"] as? String else { continue }
                let trimmed = text.trimmingCharacters(in: .whitespaces)
                if trimmed.isEmpty || trimmed == "•" || trimmed.contains(":") { continue }
                let lower = trimmed.lowercased()
                if lower.contains("view") || lower.contains("listening") || lower.contains("download") {
                    viewsText = viewsText ?? trimmed
                } else if publishDate == nil {
                    publishDate = trimmed
                }
            }
        }
        return EpisodeItem(
            videoId: videoId,
            title: title,
            artists: [],
            duration: duration,
            thumbnailUrl: thumbnailUrl,
            publishDate: publishDate,
            descriptionText: InnerTubeJSON.runsText(renderer["description"] as? [String: Any]),
            viewsText: viewsText
        )
    }

    /// The length a played episode shows under its progress bar.
    private static func progressDuration(_ renderer: [String: Any]) -> Int {
        guard let progress = renderer["playbackProgress"] as? [String: Any],
              let progressRenderer = progress["musicPlaybackProgressRenderer"] as? [String: Any],
              let durationText = InnerTubeJSON.runsText(progressRenderer["durationText"] as? [String: Any]),
              !durationText.isEmpty else { return 0 }
        return DurationFormat.parseClock(durationText) ?? DurationFormat.parseSpoken(durationText) ?? 0
    }

    /// Subtitle runs carry "views • date" alongside the duration.
    private static func subtitleDetails(_ renderer: [String: Any]) -> (views: String?, date: String?) {
        let flexColumns = renderer["flexColumns"] as? [[String: Any]] ?? []
        let texts = flexTextRuns(flexColumns, index: 1)
            .compactMap { ($0["text"] as? String)?.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && $0 != "•" && !$0.contains(":") }
        let isViews = { (text: String) in
            let lower = text.lowercased()
            return lower.contains("view") || lower.contains("listening") || lower.contains("download")
        }
        return (texts.first(where: isViews), texts.first { !isViews($0) })
    }
}

// MARK: - Web URL

extension SongItem {
    var webUrl: String {
        "https://music.youtube.com/watch?v=\(videoId)"
    }

    var artistNamesDisplay: String {
        artists.filter { !$0.name.isEmpty }.map(\.name).joined(separator: ", ")
    }

    /// "Artists • m:ss" subtitle line used by song rows.
    func subtitleLine(duration: Int) -> String {
        let durationStr = duration.formattedDuration
        let artists = artistNamesDisplay
        if artists.isEmpty { return durationStr }
        if durationStr.isEmpty { return artists }
        return "\(artists) • \(durationStr)"
    }

    var firstAlbumBrowseId: String? {
        albumId
    }
}

extension EpisodeItem {
    var webUrl: String {
        "https://music.youtube.com/watch?v=\(videoId)"
    }
}

extension YTItem {
    var firstAlbumBrowseId: String? {
        switch self {
        case .song(let s): return s.firstAlbumBrowseId
        default: return nil
        }
    }

    var webUrl: String? {
        switch self {
        case .song(let s): return s.webUrl
        case .episode(let e): return e.webUrl
        case .album(let a):
            guard let pid = a.playlistId else { return nil }
            return "https://music.youtube.com/playlist?list=\(pid)"
        case .artist(let a):
            return "https://music.youtube.com/channel/\(a.browseId)"
        case .playlist(let p):
            return "https://music.youtube.com/playlist?list=\(p.id)"
        case .podcast:
            return nil
        }
    }
}

// MARK: - Convenience Conversions

extension EpisodeItem {
    func toSongItem() -> SongItem {
        SongItem(
            videoId: videoId,
            title: title,
            artists: artists,
            album: nil,
            albumId: nil,
            duration: duration,
            thumbnailUrl: thumbnailUrl,
            isExplicit: false,
            playlistId: nil,
            likeStatus: nil,
            // The player response rarely names the type: the first clients
            // tried are not YouTube Music ones. The queue item carries it instead.
            musicVideoType: "MUSIC_VIDEO_TYPE_PODCAST_EPISODE"
        )
    }
}

// MARK: - Extract Helpers

private func extractVideoId(_ renderer: [String: Any]) -> String? {
    // 1. Top-level videoId (rare, search result items)
    if let videoId = renderer["videoId"] as? String { return videoId }

    // 2. playlistItemData.videoId — primary for playlist / album track rows
    if let pid = renderer["playlistItemData"] as? [String: Any],
       let videoId = pid["videoId"] as? String { return videoId }

    // 3. flexColumns[0] run navigationEndpoint.watchEndpoint.videoId
    if let flexColumns = renderer["flexColumns"] as? [[String: Any]],
       let firstCol = flexColumns.first,
       let colRenderer = firstCol["musicResponsiveListItemFlexColumnRenderer"] as? [String: Any],
       let runs = (colRenderer["text"] as? [String: Any])?["runs"] as? [[String: Any]],
       let firstRun = runs.first,
       let nav = firstRun["navigationEndpoint"] as? [String: Any],
       let watch = nav["watchEndpoint"] as? [String: Any],
       let videoId = watch["videoId"] as? String { return videoId }

    // 4. overlay musicPlayButtonRenderer.playNavigationEndpoint.watchEndpoint.videoId
    if let overlay = renderer["overlay"] as? [String: Any],
       let overlayRenderer = overlay["musicItemThumbnailOverlayRenderer"] as? [String: Any],
       let content = overlayRenderer["content"] as? [String: Any],
       let playButton = content["musicPlayButtonRenderer"] as? [String: Any],
       let nav = playButton["playNavigationEndpoint"] as? [String: Any],
       let watch = nav["watchEndpoint"] as? [String: Any],
       let videoId = watch["videoId"] as? String { return videoId }

    // 5. navigationEndpoint.watchEndpoint.videoId (legacy)
    if let nav = renderer["navigationEndpoint"] as? [String: Any],
       let watch = nav["watchEndpoint"] as? [String: Any],
       let videoId = watch["videoId"] as? String { return videoId }

    return nil
}

private func extractTwoRowBrowseId(_ renderer: [String: Any]) -> String? {
    guard let nav = renderer["navigationEndpoint"] as? [String: Any],
          let browse = nav["browseEndpoint"] as? [String: Any],
          let bid = browse["browseId"] as? String else { return nil }
    return bid
}

private func extractPlaylistId(_ renderer: [String: Any]) -> String? {
    guard let nav = renderer["navigationEndpoint"] as? [String: Any],
          let watch = nav["watchEndpoint"] as? [String: Any],
          let pid = watch["playlistId"] as? String else { return nil }
    return pid
}

private func extractTwoRowThumbnail(_ renderer: [String: Any]) -> String? {
    if let thumb = InnerTubeJSON.nestedThumbnailURL(renderer) {
        return thumb
    }
    if let thumbRenderer = renderer["thumbnailRenderer"] as? [String: Any],
       let musicThumb = thumbRenderer["musicThumbnailRenderer"] as? [String: Any] {
        return InnerTubeJSON.nestedThumbnailURL(musicThumb)
    }
    return nil
}

// MARK: - Responsive List Item Helpers

private func flexText(_ flexColumns: [[String: Any]], index: Int) -> String? {
    guard index < flexColumns.count else { return nil }
    let col = flexColumns[index]
    let flexRenderer = (col["musicResponsiveListItemFlexColumnRenderer"] as? [String: Any])
        ?? (col["musicResponsiveListItemColumnRenderer"] as? [String: Any])
    guard let textDict = flexRenderer?["text"] as? [String: Any],
          let runs = textDict["runs"] as? [[String: Any]],
          let first = runs.first,
          let text = first["text"] as? String else { return nil }
    return text
}

/// Browse id of a run that opens an album page (`MPREb_` id or album page type).
func albumBrowseId(_ run: [String: Any]) -> String? {
    guard let nav = run["navigationEndpoint"] as? [String: Any],
          let browse = nav["browseEndpoint"] as? [String: Any],
          let bid = browse["browseId"] as? String else { return nil }
    let configs = browse["browseEndpointContextSupportedConfigs"] as? [String: Any]
    let musicConfig = configs?["browseEndpointContextMusicConfig"] as? [String: Any]
    let pageType = musicConfig?["pageType"] as? String
    return bid.hasPrefix("MPREb_") || pageType == "MUSIC_PAGE_TYPE_ALBUM" ? bid : nil
}

private func flexTextRuns(_ flexColumns: [[String: Any]], index: Int) -> [[String: Any]] {
    guard index < flexColumns.count else { return [] }
    let col = flexColumns[index]
    let flexRenderer = (col["musicResponsiveListItemFlexColumnRenderer"] as? [String: Any])
        ?? (col["musicResponsiveListItemColumnRenderer"] as? [String: Any])
    guard let textDict = flexRenderer?["text"] as? [String: Any],
          let runs = textDict["runs"] as? [[String: Any]] else { return [] }
    return runs
}

private func splitRunsBySeparator(_ runs: [[String: Any]]) -> [[String]] {
    let separators: Set<String> = ["•", "·", ",", "&", "and", "feat.", "ft.", "featuring"]
    var segments: [[String]] = []
    var current: [String] = []
    for run in runs {
        guard let text = run["text"] as? String else { continue }
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        if separators.contains(trimmed.lowercased()) {
            if !current.isEmpty {
                segments.append(current)
                current = []
            }
        } else if !trimmed.isEmpty {
            current.append(trimmed)
        }
    }
    if !current.isEmpty {
        segments.append(current)
    }
    return segments
}

private func extractResponsiveThumbnail(_ renderer: [String: Any]) -> String? {
    if let thumbnail = renderer["thumbnail"] as? [String: Any] {
        if let musicThumb = thumbnail["musicThumbnailRenderer"] as? [String: Any],
           let url = InnerTubeJSON.nestedThumbnailURL(musicThumb) {
            return url
        }
        if let url = InnerTubeJSON.lastThumbnailURL(thumbnail["thumbnails"] as? [[String: Any]]) {
            return url
        }
    }
    return nil
}

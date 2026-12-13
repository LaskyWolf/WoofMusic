//
//  RadioParser.swift
//  Trop
//

import Foundation

/// Reads a song radio from YouTube Music's `next` answer and shapes it by the radio options.
enum RadioParser {
    /// A radio never takes more than this from one answer.
    static let maxSongs = 50

    /// The rows of the queue panel, nil when the answer has none.
    static func panel(_ json: [String: Any]) -> [[String: Any]]? {
        let tabs = dig(json, "contents", "singleColumnMusicWatchNextResultsRenderer", "tabbedRenderer", "watchNextTabbedResultsRenderer")?["tabs"]
        let tab = (tabs as? [[String: Any]])?.first
        return dig(tab, "tabRenderer", "content", "musicQueueRenderer", "content", "playlistPanelRenderer")?["contents"] as? [[String: Any]]
    }

    /// The panel's songs, and which one is playing.
    static func songs(in panel: [[String: Any]]) -> (songs: [SongItem], current: Int) {
        var songs: [SongItem] = []
        var current: Int?
        for entry in panel where songs.count < maxSongs {
            guard let renderer = entry["playlistPanelVideoRenderer"] as? [String: Any], let song = song(renderer) else { continue }
            if current == nil, renderer["selected"] as? Bool == true { current = songs.count }
            songs.append(song)
        }
        return (songs, current ?? 0)
    }

    /// The endless Automix playlist that continues the radio, from the panel's last row.
    static func automix(in panel: [[String: Any]]) -> (videoId: String?, playlistId: String)? {
        let renderer = dig(panel.last, "automixPreviewVideoRenderer", "content", "automixPlaylistVideoRenderer")
        guard let endpoint = dig(renderer, "navigationEndpoint", "watchPlaylistEndpoint"),
              let playlistId = endpoint["playlistId"] as? String else { return nil }
        return (endpoint["videoId"] as? String, playlistId)
    }

    static func song(_ renderer: [String: Any]) -> SongItem? {
        guard let videoId = renderer["videoId"] as? String else { return nil }
        let byline = renderer["longBylineText"] as? [String: Any] ?? renderer["shortBylineText"] as? [String: Any]
        return SongItem(
            videoId: videoId,
            title: InnerTubeJSON.runsText(renderer["title"] as? [String: Any]) ?? "Unknown",
            artists: ArtistCredits.parse(runs: InnerTubeJSON.rawRuns(byline)).map { YTArtist(name: $0.name, id: $0.browseId) },
            duration: DurationFormat.parseRendererDuration(renderer),
            thumbnailUrl: InnerTubeJSON.nestedThumbnailURL(renderer),
            isExplicit: hasExplicitBadge(renderer),
            musicVideoType: VideoAvailability.rowMusicVideoType(renderer)
        )
    }

    static func hasExplicitBadge(_ renderer: [String: Any]) -> Bool {
        let badges = renderer["badges"] as? [[String: Any]] ?? []
        return badges.contains { dig($0, "musicInlineBadgeRenderer", "icon")?["iconType"] as? String == "MUSIC_EXPLICIT_BADGE" }
    }

    /// The radio after its style, explicit filter and length. Nil when nothing is left.
    /// Variety keeps the first two songs and shuffles the rest; Deep Cuts skips the closest three.
    static func shaped(_ songs: [SongItem], current: Int, options: RadioOptions) -> (songs: [SongItem], currentIndex: Int)? {
        var result = songs
        switch options.style {
        case .similar:
            break
        case .variety where result.count > 2:
            result = Array(result.prefix(2)) + result.dropFirst(2).shuffled()
        case .deepCuts where result.count > 5:
            result = Array(result.dropFirst(3))
        case .variety, .deepCuts:
            break
        }
        if !options.allowExplicit { result.removeAll(where: \.isExplicit) }
        result = Array(result.prefix(max(1, options.limit)))
        guard !result.isEmpty else { return nil }
        return (result, min(current, result.count - 1))
    }

    /// Up to 10 songs from an artist page's song shelves.
    static func relatedItems(_ json: [String: Any]) -> [YTItem]? {
        let rows = (BrowseLens.browseSections(json) ?? [])
            .compactMap { dig($0, "musicShelfRenderer")?["contents"] as? [[String: Any]] }
            .joined()
            .compactMap { ($0["musicResponsiveListItemRenderer"] as? [String: Any]).flatMap(SongItem.from) }
        let items = rows.prefix(10).map(YTItem.song)
        return items.isEmpty ? nil : Array(items)
    }

    /// The dictionary at `keys` under `node`.
    private static func dig(_ node: Any?, _ keys: String...) -> [String: Any]? {
        keys.reduce(node as? [String: Any]) { $0?[$1] as? [String: Any] }
    }
}

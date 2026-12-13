//
//  ArtistPageParser.swift
//  Trop
//

import Foundation

/// Reads an artist's browse response: the header (immersive or responsive) with its subscription,
/// the top songs shelf, the About shelf, and the carousels of albums, singles, videos, playlists
/// and related artists.
enum ArtistPageParser {
    private static let unknownName = "Unknown Artist"

    static func parse(_ json: [String: Any], browseId: String) -> ArtistDetailInfo {
        let headers = json["header"] as? [String: Any]
        let header = headers?["musicImmersiveHeaderRenderer"] as? [String: Any] ?? headers?["musicResponsiveHeaderRenderer"] as? [String: Any]
        let subscription = header.map(subscription) ?? (isSubscribed: nil, count: nil)
        let headerName = header.flatMap { InnerTubeJSON.runsText($0["title"] as? [String: Any]) }
        let headerThumbnail = header.flatMap { InnerTubeJSON.musicThumbnailURL($0) }
        // The microformat fills in what the header lacks, and then its description too.
        let microformat = headerName == nil || headerThumbnail == nil
            ? (json["microformat"] as? [String: Any])?["microformatDataRenderer"] as? [String: Any]
            : nil
        var info = ArtistDetailInfo(
            name: headerName ?? microformat?["title"] as? String ?? unknownName,
            thumbnailUrl: headerThumbnail
                ?? ((microformat?["thumbnail"] as? [String: Any])?["thumbnails"] as? [[String: Any]])?.last?["url"] as? String,
            subscriberCountText: subscription.count,
            descriptionText: microformat?["description"] as? String,
            isSubscribed: subscription.isSubscribed ?? false,
            browseId: browseId,
            songs: [],
            albums: []
        )
        for section in BrowseLens.browseSections(json) ?? [] {
            add(section, to: &info)
        }
        return info
    }

    /// One section: the songs shelf, the About shelf (it beats the microformat text), or a carousel.
    private static func add(_ section: [String: Any], to info: inout ArtistDetailInfo) {
        if let items = (section["musicShelfRenderer"] as? [String: Any])?["contents"] as? [[String: Any]] {
            info.songs += items.compactMap { ($0["musicResponsiveListItemRenderer"] as? [String: Any]).flatMap(SongItem.from) }
        }
        if let about = InnerTubeJSON.runsText((section["musicDescriptionShelfRenderer"] as? [String: Any])?["description"] as? [String: Any]),
           !about.isEmpty {
            info.descriptionText = about
        }
        if let carousel = section["musicCarouselShelfRenderer"] as? [String: Any] {
            let shelfTitle = carouselTitle(carousel)
            for item in carousel["contents"] as? [[String: Any]] ?? [] {
                guard let tile = item["musicTwoRowItemRenderer"] as? [String: Any] else { continue }
                add(tile, shelfTitle: shelfTitle, to: &info)
            }
        }
    }

    /// Routes one carousel tile into albums, singles, videos, playlists or related artists by its
    /// page type, and by shelf and subtitle words for singles and EPs, which share the album page type.
    private static func add(_ tile: [String: Any], shelfTitle: String, to info: inout ArtistDetailInfo) {
        let pageType = HomePageParser.extractPageType(tile)
        switch pageType {
        case "MUSIC_PAGE_TYPE_ALBUM", "MUSIC_PAGE_TYPE_AUDIOBOOK":
            guard let album = AlbumItem.from(tile) else { return }
            if isSingleOrEP(shelfTitle: shelfTitle, tile: tile) {
                info.singles.append(album)
            } else {
                info.albums.append(album)
            }
        case "MUSIC_PAGE_TYPE_ARTIST", "MUSIC_PAGE_TYPE_USER_CHANNEL":
            info.relatedArtists += ArtistItem.from(tile).map { [$0] } ?? []
        case "MUSIC_PAGE_TYPE_PLAYLIST":
            info.playlists += PlaylistItem.from(tile).map { [$0] } ?? []
        default:
            // Music videos expose a watch endpoint instead of a browse page.
            if pageType == "MUSIC_PAGE_TYPE_VIDEO" || HomePageParser.hasWatchEndpoint(tile), let video = SongItem.from(tile) {
                info.videos.append(video)
            }
        }
    }

    private static let singleOrEPWords: Set<String> = ["single", "singles", "ep", "eps"]

    /// "Singles & EPs" as the shelf title, or "Single • 2024" as the subtitle.
    private static func isSingleOrEP(shelfTitle: String, tile: [String: Any]) -> Bool {
        let texts = [shelfTitle] + InnerTubeJSON.runsTexts(tile["subtitle"] as? [String: Any])
        return texts.contains { text in
            text.lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted).contains(where: singleOrEPWords.contains)
        }
    }

    /// The subscribed state and subscriber count. Payloads vary: the state is in `subscriptionButton`,
    /// the count in `subscriptionButton2`, and older responses use a notification toggle.
    /// The first button that has a value wins.
    private static func subscription(_ header: [String: Any]) -> (isSubscribed: Bool?, count: String?) {
        let countKeys = [
            "subscribeButtonRenderer": ["subscriberCountWithSubscribeText", "longSubscriberCountText", "shortSubscriberCountText"],
            "subscriptionNotificationToggleButtonRenderer": ["subscribedText"]
        ]
        let renderers = ["subscriptionButton2", "subscriptionButton"]
            .compactMap { header[$0] as? [String: Any] }
            .flatMap { button in
                ["subscribeButtonRenderer", "subscriptionNotificationToggleButtonRenderer"].compactMap { name in
                    (button[name] as? [String: Any]).map { (renderer: $0, keys: countKeys[name] ?? []) }
                }
            }
        let isSubscribed = renderers.lazy.compactMap { $0.renderer["subscribed"] as? Bool }.first
        let count = renderers.lazy
            .flatMap { entry in entry.keys.lazy.compactMap { InnerTubeJSON.runsText(entry.renderer[$0] as? [String: Any]) } }
            .first { !$0.isEmpty }
        return (isSubscribed, count)
    }

    private static func carouselTitle(_ carousel: [String: Any]) -> String {
        let header = (carousel["header"] as? [String: Any])?["musicCarouselShelfBasicHeaderRenderer"] as? [String: Any]
        return InnerTubeJSON.runsText(header?["title"] as? [String: Any]) ?? "Unknown"
    }
}

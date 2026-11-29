//
//  SearchParser.swift
//  Trop
//
//  Created by 686udjie on 03/07/2026.
//

import Foundation

struct SearchSection: Identifiable {
    let id = UUID()
    var title: String
    var items: [YTItem]
    /// The top result card's subtitle after its kind word, such as
    /// "12.3M monthly audience" for an artist.
    var subtitle: String?
}

enum SearchParser {

    /// Shelves the app can't play or open; their results are dropped.
    private static let unsupportedSections: Set<String> = ["Episodes"]

    private static let topResultTitle = "Top result"
    /// Videos that aren't the video of a listed song: live versions, covers and the like.
    static let otherVersionsTitle = "Other Versions"

    static func parseSearchResults(from json: [String: Any]) -> [SearchSection] {
        guard let contents = json["contents"] as? [String: Any] else { return [] }

        let sectionList: [[String: Any]]?

        if let tabbed = contents["tabbedSearchResultsRenderer"] as? [String: Any],
           let tabs = tabbed["tabs"] as? [[String: Any]],
           let firstTab = tabs.first,
           let tabRenderer = firstTab["tabRenderer"] as? [String: Any],
           let content = tabRenderer["content"] as? [String: Any],
           let slr = content["sectionListRenderer"] as? [String: Any] {

            sectionList = slr["contents"] as? [[String: Any]]

        } else if let slr = contents["sectionListRenderer"] as? [String: Any] {
            sectionList = slr["contents"] as? [[String: Any]]
        } else {
            sectionList = nil
        }

        guard let list = sectionList else { return [] }

        var allSections: [SearchSection] = []

        for sectionDict in list {

            // MARK: Top result
            if let cardShelf = sectionDict["musicCardShelfRenderer"] as? [String: Any] {

                let basicHeader = (cardShelf["header"] as? [String: Any])?["musicCardShelfHeaderBasicRenderer"] as? [String: Any]
                let title = runsText(basicHeader?["title"]) ?? topResultTitle

                var items: [YTItem] = []

                if let top = parseTopResult(from: cardShelf) {
                    items.append(top)
                }

                if let cardContents = cardShelf["contents"] as? [[String: Any]] {
                    for itemDict in cardContents {
                        if let renderer = itemDict["musicResponsiveListItemRenderer"] as? [String: Any],
                           let item = YTItem.fromResponsiveListItem(renderer),
                           items.first?.id != item.id {
                            items.append(item)
                        }
                    }
                }

                if !items.isEmpty {
                    allSections.append(SearchSection(title: title, items: items, subtitle: topResultDetail(from: cardShelf)))
                }
            }

            // MARK: Shelf
            if let shelf = sectionDict["musicShelfRenderer"] as? [String: Any] {

                let items: [YTItem] = (shelf["contents"] as? [[String: Any]] ?? []).compactMap { dict in
                    guard let renderer = dict["musicResponsiveListItemRenderer"] as? [String: Any] else {
                        return nil
                    }
                    return YTItem.fromResponsiveListItem(renderer)
                }

                guard !items.isEmpty else { continue }

                if let title = runsText(shelf["title"]) {
                    allSections.append(SearchSection(title: title, items: items))
                } else {
                    allSections.append(contentsOf: groupItemsByType(items))
                }
            }

            // MARK: Fallback section
            if let itemSection = sectionDict["itemSectionRenderer"] as? [String: Any] {

                let items: [YTItem] = (itemSection["contents"] as? [[String: Any]] ?? []).compactMap { dict in
                    guard let renderer = dict["musicResponsiveListItemRenderer"] as? [String: Any] else {
                        return nil
                    }
                    return YTItem.fromResponsiveListItem(renderer)
                }

                if !items.isEmpty {
                    allSections.append(contentsOf: groupItemsByType(items))
                }
            }
        }

        let sectionOrder = [
            topResultTitle,
            "Songs",
            otherVersionsTitle,
            "Albums",
            "Artists",
            "Playlists",
            "Podcasts",
            "Profiles"
        ]

        let supported = mergingVideos(in: allSections.filter { !unsupportedSections.contains($0.title) })
        let grouped = Dictionary(grouping: supported, by: { $0.title })

        let merged = grouped.map { key, value in
            SearchSection(title: key, items: value.flatMap { $0.items }, subtitle: value.first?.subtitle)
        }
        .sorted {
            (sectionOrder.firstIndex(of: $0.title) ?? 999) <
            (sectionOrder.firstIndex(of: $1.title) ?? 999)
        }
        return merged
    }

    // MARK: - Private

    /// Leaves out each video whose song is also in the results. The other videos go to
    /// their own section, except the top result, which stays where it is.
    private static func mergingVideos(in sections: [SearchSection]) -> [SearchSection] {
        let songs = sections.flatMap(\.items).compactMap { item -> VideoMatch.Track? in
            guard case .song(let song) = item, !song.isMusicVideo else { return nil }
            return song.matchTrack
        }
        var others: [YTItem] = []
        var merged: [SearchSection] = []
        for var section in sections {
            let staysHere = section.title == topResultTitle
            section.items = section.items.filter { item in
                guard case .song(let video) = item, video.isMusicVideo else { return true }
                guard !songs.contains(where: { VideoMatch.isSameSong($0, video: video.matchTrack) }) else { return false }
                if !staysHere { others.append(item) }
                return staysHere
            }
            if !section.items.isEmpty { merged.append(section) }
        }
        if !others.isEmpty { merged.append(SearchSection(title: otherVersionsTitle, items: others)) }
        return merged
    }

    private static func groupItemsByType(_ items: [YTItem]) -> [SearchSection] {
        var groups: [String: [YTItem]] = [:]

        for item in items {
            let key: String

            switch item {
            case .song: key = "Songs"
            case .album: key = "Albums"
            case .artist: key = "Artists"
            case .playlist: key = "Playlists"
            case .podcast: key = "Podcasts"
            case .episode: key = "Episodes"
            }

            groups[key, default: []].append(item)
        }

        return ["Songs", "Albums", "Artists", "Playlists", "Podcasts"].compactMap { name in
            guard let items = groups[name], !items.isEmpty else { return nil }
            return SearchSection(title: name, items: items)
        }
    }

    private static func parseTopResult(from cardShelf: [String: Any]) -> YTItem? {

        // ✅ FIX: no ?? operator (avoids tuple parsing crash)
        var nav: [String: Any]?

        if let onTap = cardShelf["onTap"] as? [String: Any] {
            nav = onTap
        } else if let navigationEndpoint = cardShelf["navigationEndpoint"] as? [String: Any] {
            nav = navigationEndpoint
        }

        let title = runsText(cardShelf["title"]) ?? "Unknown"
        let thumbnailUrl = InnerTubeJSON.musicThumbnailURL(cardShelf)

        if let watch = nav?["watchEndpoint"] as? [String: Any],
           let videoId = watch["videoId"] as? String {
            // "Video • Artist • 12M views • 4:23"
            let runs = ((cardShelf["subtitle"] as? [String: Any])?["runs"] as? [[String: Any]]) ?? []
            return .song(SongItem(
                videoId: videoId,
                title: title,
                artists: ArtistCredits.parse(runs: runs).map { YTArtist(name: $0.name, id: $0.browseId) },
                album: nil,
                duration: (runs.last?["text"] as? String).flatMap(DurationFormat.parseClock) ?? 0,
                thumbnailUrl: thumbnailUrl,
                isExplicit: false,
                playlistId: watch["playlistId"] as? String,
                musicVideoType: VideoAvailability.rowMusicVideoType(["navigationEndpoint": nav ?? [:]])
            ))
        }

        guard let browse = nav?["browseEndpoint"] as? [String: Any],
              let browseId = browse["browseId"] as? String else { return nil }

        let supportedConfigs = browse["browseEndpointContextSupportedConfigs"] as? [String: Any]
        let musicConfig = supportedConfigs?["browseEndpointContextMusicConfig"] as? [String: Any]
        let pageType = musicConfig?["pageType"] as? String

        let album = AlbumItem(
            browseId: browseId,
            title: title,
            artists: [],
            year: nil,
            thumbnailUrl: thumbnailUrl,
            playlistId: nil,
            isExplicit: false
        )
        let artist = ArtistItem(
            browseId: browseId,
            name: title,
            thumbnailUrl: thumbnailUrl,
            isSubscribed: false
        )
        let playlist = PlaylistItem(
            id: browseId.replacingOccurrences(of: "VL", with: ""),
            title: title,
            author: nil,
            thumbnailUrl: thumbnailUrl,
            songCount: nil
        )

        switch pageType {
        case "MUSIC_PAGE_TYPE_ALBUM", "MUSIC_PAGE_TYPE_AUDIOBOOK":
            return .album(album)

        case "MUSIC_PAGE_TYPE_ARTIST", "MUSIC_PAGE_TYPE_USER_CHANNEL":
            return .artist(artist)

        case "MUSIC_PAGE_TYPE_PLAYLIST":
            return .playlist(playlist)

        case "MUSIC_PAGE_TYPE_PODCAST_SHOW_DETAIL_PAGE":
            return .podcast(PodcastItem(
                browseId: browseId,
                title: title,
                author: nil,
                thumbnailUrl: thumbnailUrl
            ))

        default:
            if browseId.hasPrefix("VL") {
                return .playlist(playlist)
            } else if browseId.hasPrefix("UC") || browseId.hasPrefix("MPCH") {
                return .artist(artist)
            } else if browseId.hasPrefix("MPREb_") {
                return .album(album)
            }

            return nil
        }
    }

    /// The card's subtitle runs ("Artist", " • ", "12.3M monthly audience")
    /// without the leading kind word and the separators.
    private static func topResultDetail(from cardShelf: [String: Any]) -> String? {
        let runs = ((cardShelf["subtitle"] as? [String: Any])?["runs"] as? [[String: Any]]) ?? []
        let details = runs.dropFirst()
            .compactMap { $0["text"] as? String }
            .filter { $0.trimmingCharacters(in: .whitespaces) != "•" }
        return details.isEmpty ? nil : details.joined(separator: " • ")
    }

    private static func runsText(_ value: Any?) -> String? {
        guard let dict = value as? [String: Any],
              let runs = dict["runs"] as? [[String: Any]],
              let first = runs.first else { return nil }

        return first["text"] as? String
    }
}

//
//  SearchParser.swift
//  Trop
//
//  Created by 686udjie on 03/07/2026.
//

import Foundation

/// Each title is listed once, so it's the id. The rows stay in place when more results arrive.
struct SearchSection: Identifiable {
    var id: String { title }
    var title: String
    var items: [YTItem]
    /// The top result card's subtitle after its kind word, such as
    /// "12.3M monthly audience" for an artist.
    var subtitle: String?
}

enum SearchParser {

    /// Shelves the app can't play or open; their results are dropped.
    private static let unsupportedSections: Set<String> = ["Episodes"]

    static let topResultTitle = "Top result"
    static let videosTitle = "Videos"

    static func parseSearchResults(from json: [String: Any]) -> [SearchSection] {
        let contents = json["contents"] as? [String: Any]
        let tab = ((contents?["tabbedSearchResultsRenderer"] as? [String: Any])?["tabs"] as? [[String: Any]])?.first
        let sectionList = ((tab?["tabRenderer"] as? [String: Any])?["content"] as? [String: Any])?["sectionListRenderer"] as? [String: Any]
            ?? contents?["sectionListRenderer"] as? [String: Any]
        let allSections = (sectionList?["contents"] as? [[String: Any]] ?? []).flatMap(sections)

        let sectionOrder = [
            topResultTitle,
            "Songs",
            videosTitle,
            "Albums",
            "Artists",
            "Playlists",
            "Podcasts",
            "Profiles"
        ]

        let supported = movingVideos(in: allSections.filter { !unsupportedSections.contains($0.title) })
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

    /// The sections one response section adds: the top result card, a titled shelf, or rows grouped by kind.
    private static func sections(_ section: [String: Any]) -> [SearchSection] {
        if let card = section["musicCardShelfRenderer"] as? [String: Any] {
            return topResultSection(card).map { [$0] } ?? []
        }
        if let shelf = section["musicShelfRenderer"] as? [String: Any] {
            let items = rowItems(shelf)
            guard !items.isEmpty else { return [] }
            return runsText(shelf["title"]).map { [SearchSection(title: $0, items: items)] } ?? groupItemsByType(items)
        }
        if let itemSection = section["itemSectionRenderer"] as? [String: Any] {
            return groupItemsByType(rowItems(itemSection))
        }
        return []
    }

    /// The top result, then the rows under it, without repeating it.
    private static func topResultSection(_ card: [String: Any]) -> SearchSection? {
        let header = (card["header"] as? [String: Any])?["musicCardShelfHeaderBasicRenderer"] as? [String: Any]
        var items = parseTopResult(from: card).map { [$0] } ?? []
        // The songs under an artist card leave their own artist out ("Song • 1:36"): they are that artist's.
        var owner: YTArtist?
        if case .artist(let artist)? = items.first { owner = YTArtist(name: artist.name, id: artist.browseId) }
        items += rowItems(card).filter { $0.id != items.first?.id }.map { item in
            guard case .song(var song) = item, song.artists.isEmpty, let owner else { return item }
            song.artists = [owner]
            return .song(song)
        }
        guard !items.isEmpty else { return nil }
        return SearchSection(title: runsText(header?["title"]) ?? topResultTitle, items: items, subtitle: topResultDetail(from: card))
    }

    private static func rowItems(_ shelf: [String: Any]) -> [YTItem] {
        (shelf["contents"] as? [[String: Any]] ?? []).compactMap { row in
            (row["musicResponsiveListItemRenderer"] as? [String: Any]).flatMap(YTItem.fromResponsiveListItem)
        }
    }

    /// Moves the videos to their own section, once each. A video that is the top result
    /// also stays there, unless its song is in the results.
    static func movingVideos(in sections: [SearchSection]) -> [SearchSection] {
        let songs = sections.flatMap(\.items).compactMap { item -> VideoMatch.Track? in
            guard case .song(let song) = item, !song.isMusicVideo else { return nil }
            return song.matchTrack
        }
        var seen = Set<String>()
        let videos = sections.flatMap(\.items).filter { isMusicVideo($0) && seen.insert($0.id).inserted }
        var others = sections.compactMap { withoutVideos($0, songs: songs) }
        if !videos.isEmpty { others.append(SearchSection(title: videosTitle, items: videos)) }
        return others
    }

    /// The section without its music videos, or nil when nothing is left. The top result
    /// keeps its video unless the video's song is in the results.
    private static func withoutVideos(_ section: SearchSection, songs: [VideoMatch.Track]) -> SearchSection? {
        var section = section
        let topId = section.title == topResultTitle ? section.items.first?.id : nil
        section.items = section.items.filter { item in
            guard case .song(let video) = item, video.isMusicVideo else { return true }
            return item.id == topId && !songs.contains { VideoMatch.isSameSong($0, video: video.matchTrack) }
        }
        return section.items.isEmpty ? nil : section
    }

    private static func isMusicVideo(_ item: YTItem) -> Bool {
        guard case .song(let song) = item else { return false }
        return song.isMusicVideo
    }

    // MARK: - Private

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
        let nav = cardShelf["onTap"] as? [String: Any] ?? cardShelf["navigationEndpoint"] as? [String: Any] ?? [:]
        let title = runsText(cardShelf["title"]) ?? "Unknown"
        let thumbnailUrl = InnerTubeJSON.musicThumbnailURL(cardShelf)
        if let watch = nav["watchEndpoint"] as? [String: Any], let videoId = watch["videoId"] as? String {
            return topResultSong(cardShelf, nav: nav, watch: watch, videoId: videoId, title: title, thumbnailUrl: thumbnailUrl)
        }
        guard let browse = nav["browseEndpoint"] as? [String: Any],
              let browseId = browse["browseId"] as? String else { return nil }
        return topResultPage(browse, browseId: browseId, title: title, thumbnailUrl: thumbnailUrl)
    }

    /// A song or video card: "Video • Artist • 12M views • 4:23".
    private static func topResultSong(
        _ cardShelf: [String: Any], nav: [String: Any], watch: [String: Any],
        videoId: String, title: String, thumbnailUrl: String?
    ) -> YTItem {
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
            musicVideoType: VideoAvailability.rowMusicVideoType(["navigationEndpoint": nav])
        ))
    }

    /// An album, artist, playlist or podcast card, by its page type or else its browse id prefix.
    private static func topResultPage(
        _ browse: [String: Any], browseId: String, title: String, thumbnailUrl: String?
    ) -> YTItem? {
        let album = YTItem.album(AlbumItem(
            browseId: browseId, title: title, artists: [], year: nil,
            thumbnailUrl: thumbnailUrl, playlistId: nil, isExplicit: false
        ))
        let artist = YTItem.artist(ArtistItem(browseId: browseId, name: title, thumbnailUrl: thumbnailUrl, isSubscribed: false))
        let playlist = YTItem.playlist(PlaylistItem(
            id: LibraryBrowseParser.normalizePlaylistId(browseId),
            title: title, author: nil, thumbnailUrl: thumbnailUrl, songCount: nil
        ))
        let config = (browse["browseEndpointContextSupportedConfigs"] as? [String: Any])?["browseEndpointContextMusicConfig"] as? [String: Any]
        switch config?["pageType"] as? String {
        case "MUSIC_PAGE_TYPE_ALBUM", "MUSIC_PAGE_TYPE_AUDIOBOOK": return album
        case "MUSIC_PAGE_TYPE_ARTIST", "MUSIC_PAGE_TYPE_USER_CHANNEL": return artist
        case "MUSIC_PAGE_TYPE_PLAYLIST": return playlist
        case "MUSIC_PAGE_TYPE_PODCAST_SHOW_DETAIL_PAGE":
            return .podcast(PodcastItem(browseId: browseId, title: title, author: nil, thumbnailUrl: thumbnailUrl))
        default:
            if browseId.hasPrefix("VL") { return playlist }
            if browseId.hasPrefix("UC") || browseId.hasPrefix("MPCH") { return artist }
            if browseId.hasPrefix("MPREb_") { return album }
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

    /// True when the query is the artist's name or a part of it, ignoring case,
    /// accents and punctuation: "weeknd" and "the weeknd", not "blinding lights".
    static func isSearch(_ query: String, forArtist name: String) -> Bool {
        let query = comparable(query)
        return !query.isEmpty && comparable(name).contains(query)
    }

    private static func comparable(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .filter { $0.isLetter || $0.isNumber }
    }

    /// Takes the text suggestions. The answer's other section lists songs and
    /// artists, which have no `searchEndpoint`.
    static func parseSuggestions(_ data: Data) -> [String] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let sections = root["contents"] as? [[String: Any]] else { return [] }
        return sections.flatMap { section -> [String] in
            let shelf = section["searchSuggestionsSectionRenderer"] as? [String: Any]
            let items = shelf?["contents"] as? [[String: Any]] ?? []
            return items.compactMap { item in
                let suggestion = (item["searchSuggestionRenderer"] ?? item["historySuggestionRenderer"]) as? [String: Any]
                let endpoint = suggestion?["navigationEndpoint"] as? [String: Any]
                return (endpoint?["searchEndpoint"] as? [String: Any])?["query"] as? String
            }
        }
    }
}

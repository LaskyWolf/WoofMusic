//
//  PodcastPageParser.swift
//  Trop
//

import Foundation

/// Turns a podcast show's browse response into its header and episodes.
enum PodcastPageParser {}

/// Header fields extracted from the podcast browse response.
private struct ParsedPodcastHeader {
    var title = "Unknown Podcast"
    var author: String?
    var descriptionText: String?
    var thumbnailUrl: String?
    var isSubscribed = false
}

/// Subtitle metadata for one episode row.
private struct ParsedEpisodeMeta {
    var publishDate: String?
    var viewsText: String?
    var duration = 0
}

extension PodcastPageParser {
    static func parsePodcastDetail(from json: [String: Any], browseId: String) -> PodcastDetailInfo {
        let header = parsePodcastHeader(from: json)
        var episodes = collectPodcastEpisodes(from: json)

        // Episodes carry no artist runs; stamp the show name so queue rows,
        // the mini player and menus show it (matching the big player author).
        if !episodes.isEmpty {
            let showName = header.author ?? header.title
            episodes = episodes.map { episode in
                var stamped = episode
                if stamped.artists.isEmpty {
                    stamped.artists = [YTArtist(name: showName)]
                }
                return stamped
            }
        }

        return PodcastDetailInfo(
            title: header.title,
            author: header.author,
            descriptionText: header.descriptionText,
            thumbnailUrl: header.thumbnailUrl,
            browseId: browseId,
            isSubscribed: header.isSubscribed,
            episodes: episodes
        )
    }
}

// MARK: - Podcast header parsing

extension PodcastPageParser {
    /// Reads title/author/description/artwork/subscribed state from the
    /// immersive header, responsive header and microformat fallbacks.
    private static func parsePodcastHeader(from json: [String: Any]) -> ParsedPodcastHeader {
        var header = ParsedPodcastHeader()

        let firstTabSection = BrowseLens.firstSectionItem(json)
            .flatMap { $0["itemSectionRenderer"] as? [String: Any] }
            .flatMap { ($0["contents"] as? [[String: Any]])?.first }
            ?? BrowseLens.firstSectionItem(json)

        // Podcast show pages render an immersive header at the top level
        // (title, show description, artwork) — this is where the full
        // show blurb lives.
        if let topHeader = json["header"] as? [String: Any],
           let immersive = topHeader["musicImmersiveHeaderRenderer"] as? [String: Any] {
            applyImmersiveHeader(immersive, to: &header)
        }

        let renderer: [String: Any]? =
            firstTabSection?["musicResponsiveHeaderRenderer"] as? [String: Any]
            ?? (json["header"] as? [String: Any]).flatMap {
                $0["musicDetailHeaderRenderer"] as? [String: Any]
                ?? $0["musicResponsiveHeaderRenderer"] as? [String: Any]
            }
        if let renderer {
            applyResponsiveHeader(renderer, to: &header)
        }

        // Last resort: microformat description (always present on browse pages).
        if header.descriptionText == nil || header.descriptionText?.isEmpty == true {
            let microformat = (json["microformat"] as? [String: Any])?["microformatDataRenderer"] as? [String: Any]
            header.descriptionText = microformat?["description"] as? String
        }
        return header
    }

    private static func applyImmersiveHeader(_ immersive: [String: Any], to header: inout ParsedPodcastHeader) {
        header.title = InnerTubeJSON.runsText(immersive["title"] as? [String: Any]) ?? header.title
        if header.thumbnailUrl == nil {
            header.thumbnailUrl = InnerTubeJSON.musicThumbnailURL(immersive)
        }
        if let descDict = immersive["description"] as? [String: Any] {
            let shelf = descDict["musicDescriptionShelfRenderer"] as? [String: Any]
            if let desc = ((shelf?["description"] as? [String: Any]).flatMap({ InnerTubeJSON.runsText($0) })
                ?? InnerTubeJSON.runsText(descDict)), !desc.isEmpty {
                header.descriptionText = desc
            }
        }
        if header.author == nil {
            header.author = InnerTubeJSON.runsTexts(immersive["subtitle"] as? [String: Any]).first
                ?? InnerTubeJSON.runsTexts(immersive["straplineTextOne"] as? [String: Any]).first
        }
    }

    private static func applyResponsiveHeader(_ renderer: [String: Any], to header: inout ParsedPodcastHeader) {
        header.title = InnerTubeJSON.runsText(renderer["title"] as? [String: Any]) ?? header.title
        header.thumbnailUrl = header.thumbnailUrl ?? InnerTubeJSON.musicThumbnailURL(renderer)

        // The show blurb is usually nested one level deeper:
        // description.musicDescriptionShelfRenderer.description.runs.
        // Never clobber the immersive-header description already found.
        if header.descriptionText == nil {
            let shelf = (renderer["description"] as? [String: Any])?["musicDescriptionShelfRenderer"] as? [String: Any]
            header.descriptionText = (shelf?["description"] as? [String: Any])
                .flatMap { InnerTubeJSON.runsText($0) }
                ?? (renderer["description"] as? [String: Any])
                .flatMap { InnerTubeJSON.runsText($0) }
                ?? (renderer["descriptionText"] as? [String: Any])
                .flatMap { InnerTubeJSON.runsText($0) }
                ?? renderer["description"] as? String
        }

        applyHeaderButtons(renderer, to: &header)
        applyHeaderSubtitle(renderer, to: &header)
    }

    /// Subscribed state from the header action buttons, when present.
    private static func applyHeaderButtons(_ renderer: [String: Any], to header: inout ParsedPodcastHeader) {
        guard let buttons = renderer["buttons"] as? [[String: Any]] else { return }
        for button in buttons {
            if let toggle = button["toggleButtonRenderer"] as? [String: Any],
               let toggled = toggle["isToggled"] as? Bool, toggled {
                header.isSubscribed = true
            }
            if let subscribe = button["subscribeButtonRenderer"] as? [String: Any],
               let subscribed = subscribe["subscribed"] as? Bool {
                header.isSubscribed = subscribed
            }
        }
    }

    private static func applyHeaderSubtitle(_ renderer: [String: Any], to header: inout ParsedPodcastHeader) {
        header.author = header.author ?? straplineText(renderer)
        applySubtitleParts(renderer, to: &header)
        header.descriptionText = header.descriptionText ?? secondSubtitleText(renderer)
    }

    private static func straplineText(_ renderer: [String: Any]) -> String? {
        let runs = (renderer["straplineTextOne"] as? [String: Any])?["runs"] as? [[String: Any]]
        return runs?.first?["text"] as? String
    }

    /// The first subtitle part is the author when nothing named one yet.
    private static func applySubtitleParts(_ renderer: [String: Any], to header: inout ParsedPodcastHeader) {
        guard header.author == nil || header.descriptionText == nil else { return }
        for part in subtitleParts(renderer) {
            if header.author == nil {
                header.author = part
            } else if header.descriptionText == nil, part.count > 3 {
                // Second distinct subtitle run is often the show blurb.
                header.descriptionText = part
            }
        }
    }

    /// The second subtitle, unless it only counts the episodes.
    private static func secondSubtitleText(_ renderer: [String: Any]) -> String? {
        guard let text = InnerTubeJSON.runsText(renderer["secondSubtitle"] as? [String: Any]),
              !text.isEmpty,
              !text.localizedCaseInsensitiveContains("episode") else { return nil }
        return text
    }

    /// The trimmed texts of the subtitle's runs, without empty runs and "•" separators.
    private static func subtitleParts(_ renderer: [String: Any]) -> [String] {
        let runs = (renderer["subtitle"] as? [String: Any])?["runs"] as? [[String: Any]] ?? []
        return runs.compactMap { $0["text"] as? String }
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && $0 != "•" }
    }
}

// MARK: - Podcast episode parsing

extension PodcastPageParser {
    /// Podcast episodes use musicMultiRowListItemRenderer inside
    /// secondaryContents.sectionListRenderer.contents[].musicShelfRenderer.contents
    /// or musicPlaylistShelfRenderer.contents.
    static func collectPodcastEpisodes(from json: [String: Any]) -> [EpisodeItem] {
        // Primary: twoColumnBrowseResultsRenderer.secondaryContents; fallback: the single-column layout.
        let twoColumn = (json["contents"] as? [String: Any])?["twoColumnBrowseResultsRenderer"] as? [String: Any]
        let secondary = ((twoColumn?["secondaryContents"] as? [String: Any])?["sectionListRenderer"] as? [String: Any])?["contents"]
        let found = episodes(inSections: secondary as? [[String: Any]] ?? [])
        return found.isEmpty ? episodes(inSections: BrowseLens.browseSections(json) ?? []) : found
    }

    /// Shelves sit directly in a section or inside its item section.
    private static func episodes(inSections sections: [[String: Any]]) -> [EpisodeItem] {
        sections.flatMap { section in
            guard let inner = (section["itemSectionRenderer"] as? [String: Any])?["contents"] as? [[String: Any]] else {
                return parseShelfContents(section)
            }
            return inner.flatMap(parseShelfContents)
        }
    }

    private static func parseShelfContents(_ shelfDict: [String: Any]) -> [EpisodeItem] {
        if let shelf = shelfDict["musicShelfRenderer"] as? [String: Any],
           let contents = shelf["contents"] as? [[String: Any]] {
            return parseContentItems(contents)
        }
        if let shelf = shelfDict["musicPlaylistShelfRenderer"] as? [String: Any],
           let contents = shelf["contents"] as? [[String: Any]] {
            return parseContentItems(contents)
        }
        return []
    }

    private static func parseContentItems(_ contentItems: [[String: Any]]) -> [EpisodeItem] {
        var result: [EpisodeItem] = []
        for item in contentItems {
            if let multiRow = item["musicMultiRowListItemRenderer"] as? [String: Any],
               let episode = parseMultiRowEpisode(multiRow) {
                result.append(episode)
            } else if let responsive = item["musicResponsiveListItemRenderer"] as? [String: Any],
                      let episode = EpisodeItem.from(responsive) {
                result.append(episode)
            }
        }
        return result
    }

    static func parseMultiRowEpisode(_ renderer: [String: Any]) -> EpisodeItem? {
        guard let onTap = renderer["onTap"] as? [String: Any],
              let watch = onTap["watchEndpoint"] as? [String: Any],
              let videoId = watch["videoId"] as? String else { return nil }

        let title = InnerTubeJSON.runsText(renderer["title"] as? [String: Any]) ?? "Unknown"
        let thumbnailUrl = multiRowThumbnailUrl(renderer)
        var duration = progressRendererDuration(renderer)
        let meta = episodeSubtitleMeta(renderer, fallbackDuration: duration == 0)
        if duration == 0 { duration = meta.duration }

        // Per-episode description snippet (shown under the title like YTM).
        let episodeDescription = (renderer["description"] as? [String: Any])
            .flatMap { InnerTubeJSON.runsText($0) }
            ?? renderer["description"] as? String

        return EpisodeItem(
            videoId: videoId,
            title: title,
            artists: [],
            duration: duration,
            thumbnailUrl: thumbnailUrl,
            publishDate: meta.publishDate,
            descriptionText: episodeDescription,
            viewsText: meta.viewsText
        )
    }

    private static func multiRowThumbnailUrl(_ renderer: [String: Any]) -> String? {
        guard let thumbRenderer = renderer["thumbnail"] as? [String: Any],
              let musicThumb = thumbRenderer["musicThumbnailRenderer"] as? [String: Any],
              let thumb = musicThumb["thumbnail"] as? [String: Any],
              let thumbnails = thumb["thumbnails"] as? [[String: Any]],
              let last = thumbnails.last,
              let url = last["url"] as? String else { return nil }
        return url
    }

    /// Most reliable duration source: the playback progress renderer.
    private static func progressRendererDuration(_ renderer: [String: Any]) -> Int {
        guard let progress = renderer["playbackProgress"] as? [String: Any],
              let progressRenderer = progress["musicPlaybackProgressRenderer"] as? [String: Any],
              let durationText = InnerTubeJSON.runsText(progressRenderer["durationText"] as? [String: Any]),
              !durationText.isEmpty else { return 0 }
        return DurationFormat.parseClock(durationText)
            ?? DurationFormat.parseSpoken(durationText)
            ?? 0
    }

    /// Subtitle format: "17k views • 4 hr ago • 1 hr 23 mins".
    private static func episodeSubtitleMeta(
        _ renderer: [String: Any],
        fallbackDuration: Bool
    ) -> ParsedEpisodeMeta {
        var meta = ParsedEpisodeMeta()
        for part in subtitleParts(renderer) {
            readSubtitlePart(part, into: &meta, fallbackDuration: fallbackDuration)
        }
        return meta
    }

    /// Files one subtitle part as the date, the duration or the views. The first date wins.
    private static func readSubtitlePart(_ part: String, into meta: inout ParsedEpisodeMeta, fallbackDuration: Bool) {
        let lower = part.lowercased()
        // Relative date ("4 hr ago") — never a duration.
        if lower.contains("ago") {
            meta.publishDate = meta.publishDate ?? part
            return
        }
        if readDuration(part, into: &meta, fallbackDuration: fallbackDuration) { return }
        if ["view", "listening", "download"].contains(where: { lower.contains($0) }) {
            meta.viewsText = part
        } else {
            meta.publishDate = meta.publishDate ?? part
        }
    }

    /// True when the part is a duration: any clock text ("1:23:45"), or spoken text
    /// ("1 hr 23 mins") while a duration is still wanted. Fills it in only while wanted.
    private static func readDuration(_ part: String, into meta: inout ParsedEpisodeMeta, fallbackDuration: Bool) -> Bool {
        let wanted = fallbackDuration && meta.duration == 0
        if part.contains(":") {
            if wanted { meta.duration = DurationFormat.parseClock(part) ?? 0 }
            return true
        }
        guard wanted, let spoken = DurationFormat.parseSpoken(part) else { return false }
        meta.duration = spoken
        return true
    }
}

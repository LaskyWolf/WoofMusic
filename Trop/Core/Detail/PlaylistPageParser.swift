//
//  PlaylistPageParser.swift
//  Trop
//

import Foundation

/// Reads a playlist's browse response: the header (title, author, song count, duration, cover,
/// description, collaborators) from the first page, and the songs from the rows of every page.
/// InnerTube moves these fields between renderers over time, so each one has fallbacks.
enum PlaylistPageParser {
    /// videoId → playlistSetVideoId, the per-row id YouTube needs to remove a song.
    static func setVideoIds(_ rows: [[String: Any]]) -> [String: String] {
        var ids: [String: String] = [:]
        for row in rows {
            guard let renderer = row["musicResponsiveListItemRenderer"] as? [String: Any],
                  let item = renderer["playlistItemData"] as? [String: Any],
                  let videoId = item["videoId"] as? String,
                  let setVideoId = item["playlistSetVideoId"] as? String else { continue }
            ids[videoId] = ids[videoId] ?? setVideoId
        }
        return ids
    }

    /// `rows` were collected across every continuation page, without their continuation markers.
    static func parse(firstPage json: [String: Any], rows: [[String: Any]], playlistId: String) -> PlaylistDetailInfo {
        let section = firstSection(json)
        let header = headerRenderer(json, section: section)
        let facepile = (header?["facepile"] as? [String: Any])?["avatarStackViewModel"] as? [String: Any]
        let author = header.map(author) ?? Author()
        let counts = header.map(countAndDuration) ?? (songs: 0, duration: 0)
        let panel = collaboratorsPanel(facepile)
        let isCollaborative = (panel?["identifier"] as? [String: Any])?["tag"] as? String == "PAplaylist_collaborate"
        let avatarUrls = (facepile?["avatars"] as? [[String: Any]])?.compactMap(avatarURL) ?? []
        let songs = rows.compactMap { song(from: $0, ownerAvatarUrl: avatarUrls.first) }
        // The songs' own lengths are more precise than the header's total.
        let songDuration = songs.reduce(0) { $0 + $1.duration }

        return PlaylistDetailInfo(
            title: InnerTubeJSON.runsText(header?["title"] as? [String: Any]) ?? "Unknown Playlist",
            authorName: author.name,
            authorBrowseId: author.browseId,
            authorAvatarUrl: author.avatarUrl,
            descriptionText: (header?["description"] as? [String: Any]).flatMap { InnerTubeJSON.runsText($0) },
            songCount: counts.songs == 0 ? songs.count : counts.songs,
            duration: songDuration > 0 ? songDuration : counts.duration,
            thumbnailUrl: header.flatMap { InnerTubeJSON.musicThumbnailURL($0) },
            playlistId: playlistId,
            songs: songs,
            collaboratorAvatarUrls: isCollaborative || avatarUrls.count > 1 ? avatarUrls : [],
            collaboratorsPanelParams: (panel?["globalConfiguration"] as? [String: Any])?["params"] as? String,
            isEditable: section?["musicEditablePlaylistDetailHeaderRenderer"] != nil
                || (json["header"] as? [String: Any])?["musicEditablePlaylistDetailHeaderRenderer"] != nil,
            isCollaborative: isCollaborative
        )
    }

    /// The first item of the first tab, unwrapped from an item section when there is one.
    private static func firstSection(_ json: [String: Any]) -> [String: Any]? {
        let inner = BrowseLens.firstSectionItem(json)
        return inner
            .flatMap { $0["itemSectionRenderer"] as? [String: Any] }
            .flatMap { ($0["contents"] as? [[String: Any]])?.first }
            ?? inner
    }

    /// The header: in the first section (plain or editable playlist), or at the top (older responses).
    private static func headerRenderer(_ json: [String: Any], section: [String: Any]?) -> [String: Any]? {
        func detail(_ wrapper: [String: Any]?) -> [String: Any]? {
            wrapper?["musicDetailHeaderRenderer"] as? [String: Any] ?? wrapper?["musicResponsiveHeaderRenderer"] as? [String: Any]
        }
        let editable = (section?["musicEditablePlaylistDetailHeaderRenderer"] as? [String: Any])?["header"] as? [String: Any]
        return section?["musicResponsiveHeaderRenderer"] as? [String: Any]
            ?? detail(editable)
            ?? detail(json["header"] as? [String: Any])
    }

    private struct Author {
        var name: String?
        var browseId: String?
        var avatarUrl: String?
    }

    /// From the strapline, else the facepile (playlists the account made), else the subtitle.
    private static func author(_ header: [String: Any]) -> Author {
        if let run = ((header["straplineTextOne"] as? [String: Any])?["runs"] as? [[String: Any]])?.first,
           let text = run["text"] as? String {
            return Author(name: text, browseId: browseId(run["navigationEndpoint"]))
        }
        if let stack = (header["facepile"] as? [String: Any])?["avatarStackViewModel"] as? [String: Any] {
            let onTap = ((stack["rendererContext"] as? [String: Any])?["commandContext"] as? [String: Any])?["onTap"] as? [String: Any]
            let avatarUrl = (stack["avatars"] as? [[String: Any]])?.first.flatMap(avatarURL)
            if let name = (stack["text"] as? [String: Any])?["content"] as? String {
                return Author(name: name, browseId: browseId(onTap?["innertubeCommand"]), avatarUrl: avatarUrl)
            }
            var author = subtitleAuthor(header)
            author.avatarUrl = avatarUrl
            return author
        }
        return subtitleAuthor(header)
    }

    /// The first linked name in the subtitle, else its first text.
    private static func subtitleAuthor(_ header: [String: Any]) -> Author {
        var author = Author()
        let runs = (header["subtitle"] as? [String: Any])?["runs"] as? [[String: Any]] ?? []
        for run in runs {
            guard let text = (run["text"] as? String)?.trimmingCharacters(in: .whitespaces), !text.isEmpty, text != "•" else { continue }
            if let id = browseId(run["navigationEndpoint"]) { return Author(name: text, browseId: id) }
            if author.name == nil { author.name = text }
        }
        return author
    }

    /// Song count and total seconds from the second subtitle: "20 songs", "1:14:05", "1 hour, 14 minutes".
    private static func countAndDuration(_ header: [String: Any]) -> (songs: Int, duration: Int) {
        var result = (songs: 0, duration: 0)
        let runs = (header["secondSubtitle"] as? [String: Any])?["runs"] as? [[String: Any]] ?? []
        for text in runs.compactMap({ ($0["text"] as? String)?.trimmingCharacters(in: .whitespaces) }) {
            if ["song", "track", "video"].contains(where: { text.lowercased().contains($0) }) {
                if let count = text.components(separatedBy: CharacterSet.decimalDigits.inverted).compactMap(Int.init).first {
                    result.songs = count
                }
            } else if let parsed = DurationFormat.parseClock(text) ?? DurationFormat.parseSpoken(text) {
                result.duration = parsed
            }
        }
        return result
    }

    /// The panel the facepile opens, which lists a shared playlist's collaborators.
    private static func collaboratorsPanel(_ facepile: [String: Any]?) -> [String: Any]? {
        let onTap = ((facepile?["rendererContext"] as? [String: Any])?["commandContext"] as? [String: Any])?["onTap"] as? [String: Any]
        return (onTap?["innertubeCommand"] as? [String: Any])?["showEngagementPanelEndpoint"] as? [String: Any]
    }

    private static func avatarURL(_ avatar: [String: Any]) -> String? {
        let image = (avatar["avatarViewModel"] as? [String: Any])?["image"] as? [String: Any]
        return (image?["sources"] as? [[String: Any]])?.first?["url"] as? String
    }

    private static func browseId(_ endpoint: Any?) -> String? {
        ((endpoint as? [String: Any])?["browseEndpoint"] as? [String: Any])?["browseId"] as? String
    }

    /// A track row, with who added it and its per-row id.
    private static func song(from row: [String: Any], ownerAvatarUrl: String?) -> SongItem? {
        guard let renderer = row["musicResponsiveListItemRenderer"] as? [String: Any], var song = SongItem.from(renderer) else { return nil }
        song.addedBy = PlaylistContributor.from(renderer, ownerAvatarUrl: ownerAvatarUrl)
        song.setVideoId = (renderer["playlistItemData"] as? [String: Any])?["playlistSetVideoId"] as? String
        return song
    }
}

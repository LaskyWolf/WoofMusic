//
//  YTItem+Entities.swift
//  Trop
//
//  Items built from stored rows, kept apart from YTItem so its parsing builds without the database.
//

import Foundation

extension SongItem {
    init(entity: SongEntity) {
        self.videoId = entity.id
        self.title = entity.title.isEmpty ? "Unknown" : entity.title
        self.artists = entity.artistName.map { [YTArtist(name: ArtistCredits.cleanedName($0))] } ?? []
        self.album = entity.albumName
        self.albumId = nil
        self.duration = entity.duration
        self.thumbnailUrl = entity.thumbnailUrl
        self.isExplicit = false
        self.playlistId = nil
        self.likeStatus = nil
        self.musicVideoType = entity.isEpisode ? "MUSIC_VIDEO_TYPE_PODCAST_EPISODE"
            : entity.isUploaded ? MusicUploads.musicVideoType : nil
        self.isUnavailable = entity.isUnavailable ? true : nil
    }

    init(entity: DownloadedTrackEntity) {
        self.videoId = entity.id
        self.title = entity.title
        self.artists = entity.artist
            .split(separator: ",")
            .map { YTArtist(name: ArtistCredits.cleanedName(String($0).trimmingCharacters(in: .whitespaces))) }
            .filter { !$0.name.isEmpty }
        self.album = nil
        self.albumId = nil
        self.duration = entity.duration
        self.thumbnailUrl = entity.thumbnailUrl
        self.isExplicit = false
        self.playlistId = nil
        self.likeStatus = nil
    }
}

extension AlbumItem {
    init(entity: AlbumEntity) {
        self.browseId = entity.id
        self.title = entity.title
        self.artists = []
        self.year = nil
        self.thumbnailUrl = entity.thumbnailUrl
        self.playlistId = entity.playlistId
        self.isExplicit = false
    }
}

extension ArtistItem {
    init(entity: ArtistEntity) {
        self.browseId = entity.id
        self.name = entity.name
        self.thumbnailUrl = entity.thumbnailUrl
        self.isSubscribed = entity.bookmarkedAt != nil
    }
}

extension PlaylistItem {
    init(entity: PlaylistEntity) {
        self.id = entity.id
        self.title = entity.name
        self.author = nil
        self.thumbnailUrl = entity.thumbnailUrl
        self.songCount = entity.remoteSongCount
    }
}

extension Sequence where Element == SongEntity {
    /// Maps stored songs to player items.
    func toSongItems() -> [SongItem] {
        map { SongItem(entity: $0) }
    }
}
